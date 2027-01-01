#!/usr/bin/sh

# Disable some services that do not need to be on
/bin/echo "Disabling unneeded services ..."
services="smartd autofs irqbalance netfs microcode_ctl mdchk kudzu iscsid iscsi sysstat ip6tables auditd kdump lldpad fcoe atd messagebus lldpad fcoe cups netfs portreserve atd"
for service in $services; do
  systemctl disable $service.service &>/dev/null || :
done

# Remount /tmp to be non-executable!
# Safety first: never proceed with an empty live fstab if bak is good.
# (ISO first-boot class: live 0 bytes / bak intact - do not edit a void.)
# Atomic install helper: never `cat > live` (truncates before write).
_bx_atomic_install() {
  # $1=verified source, $2=live path
  _src=$1; _dst=$2
  [ -s "$_src" ] || return 1
  _stage=$(mktemp "${_dst}.stage.XXXXXX") || return 1
  if ! cp "$_src" "$_stage" || [ ! -s "$_stage" ]; then
    rm -f "$_stage"; return 1
  fi
  chmod 0644 "$_stage" 2>/dev/null || true
  sync "$_stage" 2>/dev/null || sync 2>/dev/null || true
  if ! mv -f "$_stage" "$_dst"; then
    rm -f "$_stage"; return 1
  fi
  [ -s "$_dst" ] || return 1
  return 0
}
if [ ! -s /etc/fstab ] && [ -s /etc/fstab.bak ]; then
  /bin/echo "Restoring empty /etc/fstab from /etc/fstab.bak"
  _bx_atomic_install /etc/fstab.bak /etc/fstab || true
fi
if [ -s /etc/fstab ]; then
  # Skip /tmp rewrite when the mount line already has noexec (re-entry from
  # %post + runonce must not touch fstab again).
  _tmp_line=$(awk '($1 !~ /^#/ && $2 == "/tmp") { print; exit }' /etc/fstab)
  if [ -n "$_tmp_line" ] && echo "$_tmp_line" | grep -q 'noexec'; then
    /bin/echo "Remount /tmp: noexec already set - no-op"
  else
  /bin/echo "Remount /tmp to be non-executable"
  # Line-oriented /tmp option inject. Candidate + atomic rename only.
  cp -p /etc/fstab /etc/fstab.bak 2>/dev/null || true
  _fstab_before=$(wc -c < /etc/fstab | tr -d ' ')
  _cand=/etc/fstab.candidate.$$
  /usr/bin/perl -e '
    open my $in, "<", "/etc/fstab" or exit 1;
    my $out = "";
    while (my $l = <$in>) {
      if ($l !~ /^\s*#/ && $l =~ /\s\/tmp\s/ && $l =~ /\sdefaults/ && $l !~ /noexec/) {
        $l =~ s/\sdefaults/\tdefaults,noexec,nosuid,rw/;
      }
      $out .= $l;
    }
    close $in;
    exit 1 if length($out) < 1;
    open my $oh, ">", $ARGV[0] or exit 1;
    print $oh $out;
    close $oh or exit 1;
  ' "$_cand" && [ -s "$_cand" ] \
    && [ "$(wc -c < "$_cand" | tr -d ' ')" -ge $((_fstab_before / 2)) ] \
    && _bx_atomic_install "$_cand" /etc/fstab \
    && rm -f "$_cand" \
    || {
      /bin/echo "fstab /tmp edit failed; restoring bak if needed"
      rm -f "$_cand"
      if [ ! -s /etc/fstab ] && [ -s /etc/fstab.bak ]; then
        _bx_atomic_install /etc/fstab.bak /etc/fstab || true
      fi
    }
  unset _fstab_before _cand
  fi
  /bin/mount -o remount /tmp >/dev/null 2>&1 || true
  unset _tmp_line
fi

# Add "httpd" to /etc/passwd & /etc/shadow & /etc/group for backwards compatibility
/bin/cat /etc/passwd | /bin/grep apache | /bin/sed -e "s/apache/httpd/" >> /etc/passwd
/bin/cat /etc/shadow | /bin/grep apache | /bin/sed -e "s/apache/httpd/" >> /etc/shadow
/bin/cat /etc/group | /bin/grep apache | /bin/sed -e "s/apache/httpd/" >> /etc/group

# Fix all "tmp" directories to point to /tmp
/bin/rm -Rf /var/tmp >/dev/null 2>&1
/bin/rm -Rf /home/tmp >/dev/null 2>&1
/bin/ln -s /tmp /var/tmp >/dev/null 2>&1
/bin/ln -s /tmp /home/tmp >/dev/null 2>&1

/bin/echo "Fixing /etc/profile and /root/.bashrc"
# Add some aliases, and fix the ones on the box
HAVEALIASES=$(cat /etc/profile|grep "pico"|wc -l)
if [ "$HAVEALIASES" -eq "0" ];then
  /bin/echo "alias rm=\"rm -f\"" >> /etc/profile
  /bin/echo "alias lsd=\"ls -ld */\"" >> /etc/profile
  /bin/echo "alias pico=\"pico -w\"" >> /etc/profile
fi

# Rehash CCEd:
/usr/sausalito/sbin/cced.init rehash &>/dev/null || :

if [ -d /usr/sausalito/codb/objects ];then
  PRESETUPDONE=$(find /usr/sausalito/codb/objects/ -name .isLicenseAccepted| wc -l)
  if [ "$PRESETUPDONE" -eq "1" ];then
    SETUPDONE=$(find /usr/sausalito/codb/objects/ -name .isLicenseAccepted|xargs cat )
    if [ "$SETUPDONE" -eq "0" ];then
      echo "Initial setup has not been finished yet! Editing /root/.bashrc"

      # Not in OpenVZ CTs!
      if [ ! -e /proc/user_beancounters ] && [ ! -e /dev/incus/sock ];then
        HAVEBASHRC=$(cat /root/.bashrc|grep "network_settings.sh"|wc -l)
        if [ "$HAVEBASHRC" -eq "0" ];then
          /bin/echo "# Added by initServices.sh" > /root/.bashrc
          /bin/echo "# Source global definitions" >> /root/.bashrc
          /bin/echo "if [ -f /etc/bashrc ]; then" >> /root/.bashrc
          /bin/echo "        . /etc/bashrc" >> /root/.bashrc
          /bin/echo "fi" >> /root/.bashrc

          # Not in Incus CTs!
          if [ ! -e /dev/incus/sock ]; then
            /bin/echo "/bin/echo \"\"" >> /root/.bashrc
            /bin/echo "/bin/echo \"To change your network settings from the command line, run\"" >> /root/.bashrc
            /bin/echo "/bin/echo \"the command /root/network_settings.sh\"" >> /root/.bashrc
            /bin/echo "/bin/echo \"\"" >> /root/.bashrc
            /bin/echo "/bin/echo \"To remove this notice, edit /root/.bashrc\"" >> /root/.bashrc
            /bin/echo "/bin/echo \"\"" >> /root/.bashrc
            /bin/echo "/root/network_settings.sh" >> /root/.bashrc
          fi
        fi
      fi
    else
      echo "Initial setup has already been finished. Not editing /root/.bashrc"
    fi
  fi
else
  # The CODB setting .isLicenseAccepted doesn't exist (yet). So this is a fresh install and we
  # are editing /root/.bashrc no matter what:
  echo "Initial setup has not been finished yet! Editing /root/.bashrc"

  # Not in OpenVZ CTs!
  if [ ! -e /proc/user_beancounters ] && [ ! -e /dev/incus/sock ];then
    HAVEBASHRC=$(cat /root/.bashrc|grep "network_settings.sh"|wc -l)
    if [ "$HAVEBASHRC" -eq "0" ];then
      /bin/echo "# Added by initServices.sh" > /root/.bashrc
      /bin/echo "# Source global definitions" >> /root/.bashrc
      /bin/echo "if [ -f /etc/bashrc ]; then" >> /root/.bashrc
      /bin/echo "        . /etc/bashrc" >> /root/.bashrc
      /bin/echo "fi" >> /root/.bashrc

      # Not in Incus CTs!
      if [ ! -e /dev/incus/sock ]; then
        # Tell people how to reconfigure network via the CLI
        /bin/echo "/bin/echo \"\"" >> /root/.bashrc
        /bin/echo "/bin/echo \"To change your network settings from the command line, run\"" >> /root/.bashrc
        /bin/echo "/bin/echo \"the command /root/network_settings.sh\"" >> /root/.bashrc
        /bin/echo "/bin/echo \"\"" >> /root/.bashrc
        /bin/echo "/bin/echo \"To remove this notice, edit /root/.bashrc\"" >> /root/.bashrc
        /bin/echo "/bin/echo \"\"" >> /root/.bashrc
        /bin/echo "/root/network_settings.sh" >> /root/.bashrc
      fi
    fi
  fi
fi

# Change MAIL environment variable
/bin/echo "Setting Mailbox environment in /etc/profile"
/usr/bin/perl -pi -e 's/MAIL=.*/MAIL=\"\$HOME\/mbox\"/' /etc/profile

/bin/echo "Applying various post-install fixes"
# Fix a small networking problem.  If you don't enable this, you get route for 169.254/16 network
echo "NOZEROCONF=yes" >> /etc/sysconfig/network

# Turn off IPV6:
/bin/echo "alias net-pf-10 off" >> /etc/modprobe.d/net-pf-10.conf

# Allow logins via the serial interface for root
/bin/echo "ttyS0" >> /etc/securetty

# Make new pkg install directory, if it doesn't exist!
if [ ! -e /home/.pkg_install_tmp ]; then mkdir -p /home/.pkg_install_tmp; fi

# Make /usr/sausalito/yumcce, if it doesn't exist!
if [ ! -e /usr/sausalito/yumcce ]; then mkdir -p /usr/sausalito/yumcce; fi

# Allow locate to run:
if [ -f /etc/updatedb.conf ]; then
  /usr/bin/perl -pi -e "s/DAILY_UPDATE=no/DAILY_UPDATE=yes/" /etc/updatedb.conf
fi

# Lets make the crontab file more like the Cobalt use to be!
/bin/mkdir -p /etc/cron.half-hourly
/bin/mkdir -p /etc/cron.quarter-hourly
/bin/mkdir -p /etc/cron.quarter-daily
echo "04,34 * * * * root run-parts /etc/cron.half-hourly" >> /etc/crontab
echo "03,18,33,48 * * * * root run-parts /etc/cron.quarter-hourly" >> /etc/crontab
echo "05 0,6,12,18 * * * root run-parts /etc/cron.quarter-daily" >> /etc/crontab

## Fix /etc/ld.so.conf:
LIB=/usr/sausalito/lib
/bin/cp /etc/ld.so.conf /etc/ld.so.conf.bak
/bin/grep "^$LIB[[:space:]]*$" /etc/ld.so.conf > /dev/null || /bin/echo $LIB >> /etc/ld.so.conf
/sbin/ldconfig

## Enable all needed services:
/bin/echo "Enabling all needed services ..."
onservices="cced.init httpd admserv admserv-init.service admserv-php-fpm.service xinetd mariadb named-chroot network saslauthd monitorix goaccess"
for service in $onservices; do
  service=${service%.service}
  systemctl enable "$service.service" >/dev/null 2>&1 || :
done

# Change MySQL database store to /home if it is a separate partition:
/bin/echo "Setting up MariaDB ..."
chmod 755 /var/lib/mysql
HAVEHOME=$(mount|grep "/home"|wc -l)
if [ "$HAVEHOME" -eq "1" ];then
  systemctl stop mariadb.service &>/dev/null || :
  /bin/rm -Rf /var/lib/mysql >/dev/null 2>&1
  /bin/mkdir -p /home/mysql
  /bin/ln -s /home/mysql/ /var/lib/mysql
  /usr/bin/mysql_install_db >/dev/null 2>&1
  /bin/chown mysql:mysql -Rf /home/mysql
  chmod 755 /home/mysql
fi

# Fix MariaDB logfile:
touch /var/log/mariadb/mariadb.log
chown mysql:mysql /var/log/mariadb/mariadb.log

/bin/echo "Applying network related configurations ..."
GATEWAY=`ip r | grep default | cut -d ' ' -f 3`
GATEWAYPRESENT=`ip r | grep default | cut -d ' ' -f 3|wc -l`

if [ "$GATEWAYPRESENT" == "1" ]; then
  # IF we have a gateway already, then we stored it:
  echo "GATEWAY=$GATEWAY" >> /etc/sysconfig/network
fi

### Directory permissions/ownership fix for ISO install:

if [ ! -d /usr/sausalito/license ];then 
  /bin/mkdir /usr/sausalito/license 
fi

if [ -d /usr/sausalito/license ];then 
  /bin/chmod 700 /usr/sausalito/license/ 
  /bin/chown admserv:admserv /usr/sausalito/license
fi

if [ ! -d /usr/sausalito/capcache ];then 
    /bin/mkdir /usr/sausalito/capcache 
fi
if [ -d /usr/sausalito/capcache ];then 
    /bin/chmod 700 /usr/sausalito/capcache/ 
    /bin/chown admserv:admserv /usr/sausalito/capcache
fi

if [ ! -d /usr/sausalito/sessions ];then 
    /bin/mkdir /usr/sausalito/sessions 
fi

if [ -d /usr/sausalito/sessions ];then
    /bin/chmod 700 /usr/sausalito/sessions/ 
    /bin/chown admserv:admserv /usr/sausalito/sessions
fi

if [ -d /usr/sausalito/ui/chorizo/ci4/writable ];then
  /bin/chown -R admserv:admserv /usr/sausalito/ui/chorizo/ci4/writable
fi

if [ ! -f /var/log/gui-debug.log ];then
  touch /var/log/gui-debug.log
fi

if [ -f /var/log/gui-debug.log ];then
  chown admserv:admserv /var/log/gui-debug.log
  chmod 0600 /var/log/gui-debug.log
fi

### Firstboot setup:

# Do we have an already configured and active eth0?
NMRUNNING=$(systemctl is-active NetworkManager|grep ^active|wc -l)
if [ "$NMRUNNING" -gt "0" ];then
  # We *must* have NetworkManager running for this stuff:

  # Configure the network:
  /usr/sausalito/sbin/network_apply_settings.pl > /tmp/network_debug.log
fi

# Not in OpenVZ CTs!
if [ ! -e /proc/user_beancounters ] && [ ! -e /dev/incus/sock ];then
  # Factory console stamp: credentials on /etc/issue until nmtui or wizard.
  touch /etc/.bx-factory-console
  if [ -x /usr/sausalito/sbin/bx_update_issue.sh ]; then
    /usr/sausalito/sbin/bx_update_issue.sh || :
  fi
fi

# Only mess with Grub if we're NOT in an OpenVZ or Incus Container:
if [ ! -e /proc/user_beancounters ] && [ ! -e /dev/incus/sock ]; then

  /bin/echo "Applying changes to Grub configuration ..."

  # Set grub to noisy and remove 'rhgb quiet':
  if [ -f /etc/default/grub ];then
    /bin/sed -i -e 's@ rhgb quiet@@' /etc/default/grub

    # Remove these, but add them again later:
    /bin/sed -i -e 's@ biosdevname=0@@' /etc/default/grub
    /bin/sed -i -e 's@ net.ifnames=0@@' /etc/default/grub
    /bin/sed -i -e 's@ rootflags=uquota,grpquota@@' /etc/default/grub
  fi
  if [ -f /boot/grub2/grub.cfg ];then
    /bin/sed -i -e 's@ rhgb quiet@@' /boot/grub2/grub.cfg
  fi
  if [ -f /etc/grub2.cfg ];then
    /bin/sed -i -e 's@ rhgb quiet@@' /etc/grub2.cfg
  fi
  /bin/echo "Grub options 'rhgb quiet' have been removed."


  if [ ! -L /etc/mtab ];then
      cp /etc/mtab /etc/mtab.bak
      /bin/rm -f /etc/mtab
      ln -s /proc/self/mounts /etc/mtab
  fi

  if [ ! -L /etc/grub2.cfg ];then
    if [ -f /boot/grub2/grub.cfg ];then
      cp /boot/grub2/grub.cfg /boot/grub2/grub.cfg.bak
      mv /etc/grub2.cfg /boot/grub2/grub.cfg
      ln -s /boot/grub2/grub.cfg /etc/grub2.cfg
    fi
  fi

  # Do we have XFS filesystem?
  HAVEXFS=$(mount|grep "type xfs"|wc -l)

  # Fix Grub for real and deploy it:
  if [ -f /etc/default/grub ];then
          NEEDFIX=`cat /etc/default/grub | grep ^GRUB_CMDLINE_LINUX|grep name|wc -l`
          CURRARGS=`cat /etc/default/grub | grep ^GRUB_CMDLINE_LINUX|cut -d \" -f2`
          if [ "$HAVEXFS" -gt "0" ];then
            NEWARGS="$CURRARGS net.ifnames=0 biosdevname=0 selinux=0 rootflags=uquota,grpquota"
            /bin/echo "Grub options 'biosdevname=0', 'net.ifnames=0', 'selinux=0' and 'rootflags=uquota,pquota,grpquota' have been set."
          else
            NEWARGS="$CURRARGS net.ifnames=0 biosdevname=0 selinux=0"
            /bin/echo "Grub options 'biosdevname=0', 'net.ifnames=0' and 'selinux=0' have been set."
          fi
          if [ $NEEDFIX -eq 0 ]; then
                  # Line-level replace only. Never cat|grep >/tmp + mv over grub
                  # (that pattern zeroed /etc/default/grub on ISO first boot when
                  # the temp landed empty). Edit GRUB_CMDLINE_LINUX in place via
                  # a verified candidate, then copy contents back.
                  _grub=/etc/default/grub
                  _grub_cand=$(mktemp /etc/default/grub.cand.XXXXXX) || true
                  if [ -n "$_grub_cand" ] && [ -s "$_grub" ]; then
                    cp -p "$_grub" "${_grub}.bak" 2>/dev/null || true
                    if grep -q '^GRUB_CMDLINE_LINUX=' "$_grub"; then
                      sed -e "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"$NEWARGS\"|" "$_grub" > "$_grub_cand"
                    else
                      cat "$_grub" > "$_grub_cand"
                      echo "GRUB_CMDLINE_LINUX=\"$NEWARGS\"" >> "$_grub_cand"
                    fi
                    if [ -s "$_grub_cand" ] && grep -q '^GRUB_CMDLINE_LINUX=' "$_grub_cand"; then
                      # Atomic rename of verified candidate (never cat > live).
                      _grub_stage=$(mktemp "${_grub}.stage.XXXXXX") || true
                      if [ -n "$_grub_stage" ] && cp "$_grub_cand" "$_grub_stage" && [ -s "$_grub_stage" ]; then
                        chmod 0644 "$_grub_stage" 2>/dev/null || true
                        sync "$_grub_stage" 2>/dev/null || sync 2>/dev/null || true
                        mv -f "$_grub_stage" "$_grub" || rm -f "$_grub_stage"
                      else
                        /bin/echo "grub stage failed; leaving $_grub untouched"
                        rm -f "$_grub_stage"
                      fi
                      unset _grub_stage
                    else
                      /bin/echo "grub candidate bad; leaving $_grub untouched"
                    fi
                    rm -f "$_grub_cand"
                  fi
                  unset _grub _grub_cand
          fi
  else
          if [ "$HAVEXFS" -gt "0" ];then
            NEWARGS="$CURRARGS net.ifnames=0 biosdevname=0 selinux=0 rootflags=uquota,grpquota"
            /bin/echo "Grub options 'biosdevname=0', 'net.ifnames=0', 'selinux=0' and 'rootflags=uquota,pquota,grpquota' have been set."
          else
            NEWARGS="$CURRARGS net.ifnames=0 biosdevname=0 selinux=0"
            /bin/echo "Grub options 'biosdevname=0', 'selinux=0' and 'net.ifnames=0' have been set."
          fi
          # Missing grub file: create with a single write, not append-to-void races.
          if [ ! -s /etc/default/grub ]; then
            echo "GRUB_CMDLINE_LINUX=\"$NEWARGS\"" > /etc/default/grub
            chmod 0644 /etc/default/grub 2>/dev/null || true
          else
            echo "GRUB_CMDLINE_LINUX=\"$NEWARGS\"" >> /etc/default/grub
          fi
  fi

  # Deploy Grub:
  if [ -d /sys/firmware/efi ];then
          # For EFI: derive the ESP device, its partition and the vendor
          # directory from the running system. The old code assumed CentOS on
          # /dev/sda, so both calls failed on every install (the ESP directory
          # is EFI/almalinux and the disk is usually NVMe).
          ESP_MNT="/boot/efi"
          ESP_SRC=$(findmnt -no SOURCE "$ESP_MNT" 2>/dev/null)
          [ -z "$ESP_SRC" ] && ESP_SRC=$(awk '$2 == "/boot/efi" { print $1; exit }' /proc/mounts 2>/dev/null)
          ESP_DISK=""
          ESP_PART=""
          case "$ESP_SRC" in
            /dev/nvme*|/dev/mmcblk*|/dev/md*)
                  ESP_DISK=$(echo "$ESP_SRC" | sed -e 's/p[0-9]*$//')
                  ESP_PART=$(echo "$ESP_SRC" | sed -e 's/^.*p//')
                  ;;
            /dev/*)
                  ESP_DISK=$(echo "$ESP_SRC" | sed -e 's/[0-9]*$//')
                  ESP_PART=$(echo "$ESP_SRC" | sed -e 's/^[^0-9]*//')
                  ;;
          esac
          case "$ESP_PART" in
            ''|*[!0-9]*) ESP_PART="" ;;
          esac

          # Vendor directory that is really present on the ESP (almalinux,
          # not centos).
          EFI_VENDOR=""
          if [ -d "$ESP_MNT/EFI" ]; then
                  for d in almalinux redhat centos; do
                          if [ -d "$ESP_MNT/EFI/$d" ]; then
                                  EFI_VENDOR="$d"
                                  break
                          fi
                  done
                  if [ -z "$EFI_VENDOR" ]; then
                          EFI_VENDOR=$(ls -1 "$ESP_MNT/EFI" 2>/dev/null | grep -viE '^(BOOT|Microsoft)$' | head -1)
                  fi
          fi

          # Loader filename differs: shimx64.efi on AlmaLinux, shim.efi on the
          # old CentOS layout.
          EFI_LOADER=""
          if [ -n "$EFI_VENDOR" ]; then
                  for f in shimx64.efi shim.efi grubx64.efi grub.efi; do
                          if [ -f "$ESP_MNT/EFI/$EFI_VENDOR/$f" ]; then
                                  EFI_LOADER="$f"
                                  break
                          fi
                  done
          fi

          # Recreate the NVRAM entry only when it is really gone. With -c on
          # every run this would add a duplicate entry on each boot.
          if [ -n "$ESP_DISK" ] && [ -n "$ESP_PART" ] && [ -n "$EFI_VENDOR" ] && [ -n "$EFI_LOADER" ]; then
                  if ! efibootmgr 2>/dev/null | grep -q "BlueOnyx 5212R"; then
                          efibootmgr -c -d "$ESP_DISK" -p "$ESP_PART" -L "BlueOnyx 5212R" \
                                  -l "\\EFI\\$EFI_VENDOR\\$EFI_LOADER" >/dev/null 2>&1 || :
                  fi
          fi

          # On EFI the ESP grub.cfg is only a chainload stub; the config it
          # loads is /boot/grub2/grub.cfg. Do not run mkconfig against the
          # stub, or kernel updates (which write /boot/grub2/grub.cfg) would
          # be ignored.
          if [ -f /usr/sbin/grub2-mkconfig ];then
            grub2-mkconfig -o /boot/grub2/grub.cfg >/dev/null 2>&1 || :
          fi
  else
          # Non-EFI:
          # Run grub2-mkconfig -o /boot/grub2/grub.cfg
          if [ -f /usr/sbin/grub2-mkconfig ];then
            grub2-mkconfig -o /boot/grub2/grub.cfg >/dev/null 2>&1 || :
          fi
  fi
fi

###

# CentOS and their bloody appstreams break /etc/httpd/conf.d/php.conf.
PHPBROKEN=`cat /etc/httpd/conf.d/php.conf | grep "#    Require all denied" | wc -l`
if [ $PHPBROKEN = "0" ]; then
  perl -0777 -i.bak -pe 's/#<Files ".user.ini">\n    Require all denied\n#<\/Files>/#<Files ".user.ini">\n#    Require all denied\n#<\/Files>/igs' /etc/httpd/conf.d/php.conf
fi

if [ -f /usr/sausalito/sbin/hotfixes.sh ];then
  /bin/echo "Applying Swatch hotfixes ..."
  /usr/sausalito/sbin/hotfixes.sh &>/dev/null || :
fi

if [ -d /usr/sausalito/codb ] && [ ! -d /home/.users/admin ];then
  # This could bit us in the ass. Hopefully not.
  # At the end of the YUM groupinstall blueonyx we want to remove
  # the CODB database completly. Because the RPM install could already
  # have caused a partial CODB population from POST-install scriptlets.
  # BUT: We never, never - ever - want to delete this directory once the
  # server has finisted initial setup. So we check for the presence of the
  # 'admin' accounts home directory. If 'admin' is absent, it should be safe
  # to wipe CODB.
  /bin/echo "Resetting CODB database ..."
  systemctl daemon-reload &>/dev/null || :
  systemctl stop cced.construct.service &>/dev/null || :
  systemctl stop cced.init.service &>/dev/null || :
  rm -Rf /usr/sausalito/codb
  systemctl enable cced.construct.service &>/dev/null || :
  systemctl enable cced.init.service &>/dev/null || :
fi

if [ ! -f /usr/share/ssl/certs/sendmail-2048.dh ];then
  /bin/echo "Creating 2048 Bit Diffie Hellman Parameter file."
  /bin/echo "Please note: This *will* take time. It *may* take several minutes."
  /usr/bin/openssl dhparam -out /usr/share/ssl/certs/sendmail-2048.dh 2048
  /bin/echo "Created /usr/share/ssl/certs/sendmail-2048.dh - moving on."
fi

# Not in OpenVZ CTs!
if [ ! -f /proc/user_beancounters ];then
  /bin/echo "Enabling NetworkManager ..."
  systemctl enable NetworkManager

  # We run this only once!
  if [ ! -f /tmp/network_debug.log ];then
    /usr/sausalito/sbin/network_apply_settings.pl > /tmp/network_debug.log
  fi
fi

if [ -f /usr/sausalito/scripts/enableQuota.sh ] && [ ! -e /dev/incus/sock ];then
  /usr/sausalito/scripts/enableQuota.sh &>/tmp/enableQuota.log || :
fi

# Create a file in /tmp to show us that we did run:
touch /tmp/initServices.sh.hasrun

/bin/echo ""
# Not in OpenVZ CTs!
if [ ! -e /proc/user_beancounters ];then
  /bin/echo "All changes applied. Please revise your network settings "
else
  /bin/echo "All changes applied. Please revise your network settings "
fi
/bin/echo "to see if it is still configured correctly. After you have done so please reboot"
/bin/echo "and then login as 'root' via SSH or the command line to finish the setup."
