#!/usr/bin/perl
# BlueOnyx Jailkit desired-state helpers.
#
# Single source of truth for host /etc/jailkit/jk_lsh.ini and its projection
# into every siteAdmin and user chroot. Callers: vsite_shell, user_shell,
# jailkit_integrity.pl, Active Monitor.
#
package Jailkit;

use strict;
use warnings;
use Base::HomeDir qw(homedir_get_group_dir);
use Fcntl qw(:DEFAULT);
use File::Path qw(make_path);
use POSIX qw(strftime);

use Exporter 'import';
our @EXPORT_OK = qw(
    POLICY_FILE
    reconcile
    status
    collect_sites
    policy_only_ok
);

use constant POLICY_FILE => '/etc/jailkit/jk_lsh.ini';
use constant SOCKETD_FILE => '/etc/jailkit/jk_socketd.ini';
use constant STATE_DIR   => '/var/lib/sausalito/jailkit';
use constant STAMP_FULL  => STATE_DIR . '/last-integrity-full';
use constant STAMP_POL   => STATE_DIR . '/last-policy-reconcile';
use constant LOCK_FILE   => STATE_DIR . '/integrity.lock';

use constant MARK_A_BEGIN => '# BEGIN BLUEONYX MANAGED JAILKIT POLICY';
use constant MARK_A_END   => '# END BLUEONYX MANAGED JAILKIT POLICY';
use constant MARK_B_BEGIN => '# --- BlueOnyx managed: BEGIN (do not edit inside this block) ---';
use constant MARK_B_END   => '# --- BlueOnyx managed: END ---';

# GUI Shell.enabled mapping (vsite):
#   1 = "Chrooted SFTP, SCP and RSYNC"     -> jk_lsh limited transfer
#   2 = "Chrooted Shell, SFTP, SCP and RSYNC" -> bash in jail; SFTP still needs tools
#   3 = Full Shell Access (no jail) - not listed in policy groups
#   0 / orphan jail on disk -> treat as transfer-only (restrictive)
#
# jk_lsh 2.x does NOT merge "include = DEFAULT". It picks [user] / [group g] /
# [DEFAULT] and reads keys only from that section. Every [group siteN] MUST
# carry its own executables= and paths= or SFTP dies with
# "section group siteN does not have a key executables".
my @TRANSFER_EXECS = (
    '/usr/libexec/openssh/sftp-server',
    '/usr/bin/scp',
    '/usr/bin/sftp',
    '/usr/bin/rsync',
    '/usr/bin/ssh',
    '/usr/bin/id',
    '/bin/ls',
    '/bin/pwd',
);
# Mode 2: transfer tools + interactive shells commonly present in chroot.
my @SHELL_JAIL_EXECS = (
    @TRANSFER_EXECS,
    '/bin/bash',
    '/bin/sh',
);
my @DEFAULT_EXECS = @TRANSFER_EXECS;  # DEFAULT fallback = transfer-only
my $DEFAULT_PATHS = '/bin, /usr/bin, /usr/libexec/openssh';

#
# reconcile(%opts)
#   cce              => CCE object (required unless dry inventory-only)
#   policy_only      => 1  (default) host INI + mirror
#   full             => 1  also binary/ldd repair (like old integrity)
#   site             => 'siteN' optional scope for full binary repair only.
#                       Host policy and the jail mirror always cover every site.
#   include_orphans  => 1 (default) disk jails + jk_chrootsh users
#   dry_run          => 1
#   quiet            => 1
#   force            => 1 ignore full-run 24h stamp when full+if_due style
# Returns: hashref { ok => 0|1, errors => N, messages => [], sites => [...] }
#
sub reconcile {
    my (%opts) = @_;
    my $cce = $opts{cce};
    my $quiet = $opts{quiet} ? 1 : 0;
    my $dry = $opts{dry_run} ? 1 : 0;
    my $full = $opts{full} ? 1 : 0;
    my $policy_only = exists $opts{policy_only} ? ($opts{policy_only} ? 1 : 0) : 1;
    $policy_only = 1 if !$full;    # full implies policy first
    my $include_orphans = exists $opts{include_orphans} ? ($opts{include_orphans} ? 1 : 0) : 1;
    my $site_scope = $opts{site} || '';

    my @messages;
    my $say = sub {
        my ($m) = @_;
        push @messages, $m;
        print $m unless $quiet;
    };

    my $result = {
        ok       => 1,
        errors   => 0,
        messages => \@messages,
        sites    => [],
    };

    unless ($cce) {
        $result->{ok} = 0;
        $result->{errors}++;
        $say->("ERROR: Jailkit::reconcile needs a CCE handle\n");
        return $result;
    }

    my $lock_fh;
    if (!$dry) {
        eval { make_path(STATE_DIR, { mode => 0755 }); };
        if (!sysopen($lock_fh, LOCK_FILE, O_WRONLY | O_CREAT | O_EXCL, 0644)) {
            if ($!{EEXIST}) {
                $say->("Jailkit reconcile: lock busy, skipping\n");
                return $result;
            }
            $result->{ok} = 0;
            $result->{errors}++;
            $say->("ERROR: lock " . LOCK_FILE . ": $!\n");
            return $result;
        }
    }

    my $unlock = sub {
        if ($lock_fh) {
            close($lock_fh);
            unlink(LOCK_FILE) if -e LOCK_FILE;
            $lock_fh = undef;
        }
    };

    my $info = collect_sites($cce, include_orphans => $include_orphans);
    my @sites = @{$info->{sites} || []};
    # Scope must not shrink the host policy or the mirror. write_host_policy
    # rebuilds the whole managed block, and status cmp's every jail INI
    # against that one host file. A user Shell save (or --site) used to
    # leave only [group siteN] on the host and cmp=0 on every other jail.
    # Scope limits full_repair only. Do not invent a shell=>'0' group for
    # a name collect_sites did not return: that would be the wrong allowlist.
    my @repair_sites = @sites;
    if ($site_scope) {
        @repair_sites = grep { $_ eq $site_scope } @sites;
    }
    $result->{sites} = \@sites;

    if (!@sites) {
        $say->("No jailed Vsites (CCE or disk orphans) found.\n");
        # Still rewrite host managed block empty groups? Keep DEFAULT only.
    }

    # --- host policy ---
    my $host_ok = write_host_policy(
        POLICY_FILE,
        \@sites,
        dry_run   => $dry,
        say       => $say,
        site_data => ($info->{site_data} || {}),
    );
    if (!$host_ok) {
        $result->{errors}++;
        $result->{ok} = 0;
        $say->("ERROR: could not write " . POLICY_FILE . "\n");
        $unlock->();
        return $result;
    }

    # --- project into jails ---
    for my $name (@sites) {
        my $data = $info->{site_data}{$name} || {
            root => homedir_get_group_dir($name) || "/home/.sites/$name",
        };
        my $site_root = $data->{root} || "/home/.sites/$name";
        my $user_root = $site_root . '/home';

        for my $root ($site_root, $user_root) {
            next unless jail_tree_present($root) || ($data->{cce} && ($data->{shell} eq '1' || $data->{shell} eq '2'));
            # If CCE wants jail but tree missing, full mode may create; policy_only only
            # mirrors when something jail-like exists OR etc/ is there.
            unless (jail_tree_present($root) || -d "$root/etc" || -d $root) {
                next;
            }
            my $rc = install_jk_lsh_ini_into_jail($root, POLICY_FILE, dry_run => $dry, say => $say);
            if (!$rc) {
                # Not an error if root does not exist yet (no jail created).
                if (-d $root && (jail_tree_present($root) || -d "$root/etc")) {
                    $result->{errors}++;
                    $result->{ok} = 0;
                    $say->("ERROR: mirror failed for $root\n");
                }
            }
        }
    }

    if ($full) {
        my $ferr = full_repair($cce, $info, \@repair_sites, dry_run => $dry, quiet => $quiet, say => $say);
        if ($ferr) {
            $result->{errors} += $ferr;
            $result->{ok} = 0;
        }
        if (!$dry) {
            eval { make_path(STATE_DIR, { mode => 0755 }); };
            if (open(my $fh, '>', STAMP_FULL)) {
                print $fh strftime("%Y-%m-%d %H:%M:%S\n", localtime);
                close($fh);
            }
        }
    }

    # jk_socketd.ini: only live jail dev/log paths (no ghost sites).
    my $skip_socketd = $opts{skip_socketd} ? 1 : 0;
    if (!$skip_socketd) {
        my $sres = reconcile_socketd(
            $info,
            dry_run  => $dry,
            say      => $say,
            restart  => (exists $opts{restart_socketd} ? $opts{restart_socketd} : 1),
        );
        if (!$sres->{ok}) {
            $result->{errors} += ($sres->{errors} || 1);
            $result->{ok} = 0;
        }
        $result->{socketd_paths} = $sres->{paths};
        $result->{socketd_changed} = $sres->{changed};
    }

    if (!$dry) {
        eval { make_path(STATE_DIR, { mode => 0755 }); };
        if (open(my $fh, '>', STAMP_POL)) {
            print $fh strftime("%Y-%m-%d %H:%M:%S\n", localtime);
            close($fh);
        }
    }

    $unlock->();
    return $result;
}

#
# status($cce) - read-only drift report
# Returns hashref:
#   ok, drift, host_has_default, missing_groups[], jails[], orphans[], messages[]
#
sub status {
    my ($cce) = @_;
    my $info = collect_sites($cce, include_orphans => 1);
    my @sites = @{$info->{sites} || []};
    my @messages;
    my @missing_groups;
    my @jails;
    my $drift = 0;

    my ($host_default, $host_groups) = read_host_sections(POLICY_FILE);
    my $host_has_default = $host_default ? 1 : 0;
    if (!$host_has_default) {
        $drift = 1;
        push @messages, POLICY_FILE . ': missing [DEFAULT]';
    }

    my $group_keys = read_group_section_keys(POLICY_FILE);

    for my $name (@sites) {
        if (!$host_groups->{$name}) {
            push @missing_groups, $name;
            $drift = 1;
            push @messages, "host policy missing [group $name]";
        }
        elsif (!$group_keys->{$name} || !$group_keys->{$name}{executables}) {
            $drift = 1;
            push @messages, "host [group $name] missing executables= (jk_lsh will reject SFTP)";
        }
        my $data = $info->{site_data}{$name} || {};
        my $site_root = $data->{root} || "/home/.sites/$name";
        for my $kind (qw(siteAdmin users)) {
            my $root = ($kind eq 'siteAdmin') ? $site_root : ($site_root . '/home');
            next unless jail_tree_present($root) || -f "$root/etc/jailkit/jk_lsh.ini";
            my $ini = "$root/etc/jailkit/jk_lsh.ini";
            my $entry = {
                site   => $name,
                kind   => $kind,
                root   => $root,
                exists => (-f $ini ? 1 : 0),
                cmp_ok => 0,
                has_default => 0,
            };
            if (-f $ini) {
                my ($jd) = read_host_sections($ini);
                $entry->{has_default} = $jd ? 1 : 0;
                if (-f POLICY_FILE && -s POLICY_FILE) {
                    my $rc = system('/usr/bin/cmp', '-s', POLICY_FILE, $ini);
                    $entry->{cmp_ok} = (($rc >> 8) == 0) ? 1 : 0;
                }
            }
            if (!$entry->{exists} || !$entry->{has_default} || !$entry->{cmp_ok}) {
                $drift = 1;
                push @messages,
                    sprintf('%s %s jail: exists=%d default=%d cmp=%d',
                        $name, $kind, $entry->{exists}, $entry->{has_default}, $entry->{cmp_ok});
            }
            push @jails, $entry;
        }
    }

    # Users with jk_chrootsh whose site lacks host group
    my @orphan_users;
    if (open(my $fh, '-|', '/usr/bin/getent', 'passwd')) {
        while (my $line = <$fh>) {
            chomp $line;
            my ($u, undef, undef, undef, undef, $home, $shell) = split(/:/, $line);
            next unless defined $shell && $shell =~ /jk_chrootsh/;
            my $site = '';
            if ($home && $home =~ m{/home/\.sites/(site\d+)/}) {
                $site = $1;
            }
            next unless $site;
            if (!$host_groups->{$site}) {
                push @orphan_users, { user => $u, site => $site, home => $home };
                $drift = 1;
            }
        }
        close($fh);
    }

    # socketd.ini vs live jail dev/log
    my ($sock_ok, $sock_msgs, $sock_extra, $sock_missing) = socketd_status($info);
    if (!$sock_ok) {
        $drift = 1;
        push @messages, @{$sock_msgs};
    }

    return {
        ok               => ($drift ? 0 : 1),
        drift            => $drift,
        host_has_default => $host_has_default,
        missing_groups   => \@missing_groups,
        jails            => \@jails,
        orphan_users     => \@orphan_users,
        sites            => \@sites,
        messages         => \@messages,
        orphans_cce      => [ grep { $info->{site_data}{$_}{orphan} } @sites ],
        socketd_ok       => $sock_ok,
        socketd_extra    => $sock_extra,
        socketd_missing  => $sock_missing,
    };
}

sub policy_only_ok {
    my ($cce, %opts) = @_;
    my $r = reconcile(%opts, cce => $cce, policy_only => 1, full => 0);
    return $r->{ok} ? 1 : 0;
}

#
# collect_sites($cce, include_orphans => 1)
#
sub collect_sites {
    my ($cce, %opts) = @_;
    my $include_orphans = exists $opts{include_orphans} ? $opts{include_orphans} : 1;

    my %site_data;
    my %want;

    for my $oid ($cce->find('Vsite')) {
        my ($ok, $vsite) = $cce->get($oid);
        next unless $ok && $vsite->{name};
        next if $vsite->{suspend};
        my ($sok, $shell) = $cce->get($oid, 'Shell');
        next unless $sok;
        my $en = $shell->{enabled} // '0';
        my $root = homedir_get_group_dir($vsite->{name}, $vsite->{volume})
            || ("/home/.sites/" . $vsite->{name});
        $site_data{$vsite->{name}} = {
            name   => $vsite->{name},
            oid    => $oid,
            shell  => $en,
            root   => $root,
            cce    => 1,
            orphan => 0,
            volume => $vsite->{volume},
        };
        if ($en eq '1' || $en eq '2') {
            $want{$vsite->{name}} = 1;
        }
    }

    if ($include_orphans) {
        # Disk jail trees
        for my $dir (glob('/home/.sites/site*')) {
            next unless -d $dir;
            my ($name) = $dir =~ m{/(site\d+)$};
            next unless $name;
            if (jail_tree_present($dir) || jail_tree_present("$dir/home")) {
                $want{$name} = 1;
                if (!$site_data{$name}) {
                    $site_data{$name} = {
                        name   => $name,
                        shell  => '0',
                        root   => $dir,
                        cce    => 0,
                        orphan => 1,
                    };
                }
                else {
                    # CCE site with shell off but jail still on disk
                    if ($site_data{$name}{shell} ne '1' && $site_data{$name}{shell} ne '2') {
                        $site_data{$name}{orphan} = 1;
                    }
                }
            }
        }
        # Host users still on jk_chrootsh
        if (open(my $fh, '-|', '/usr/bin/getent', 'passwd')) {
            while (my $line = <$fh>) {
                chomp $line;
                my (undef, undef, undef, undef, undef, $home, $shell) = split(/:/, $line);
                next unless defined $shell && $shell =~ /jk_chrootsh/;
                if ($home && $home =~ m{/home/\.sites/(site\d+)/}) {
                    my $name = $1;
                    $want{$name} = 1;
                    $site_data{$name} ||= {
                        name   => $name,
                        shell  => '0',
                        root   => "/home/.sites/$name",
                        cce    => 0,
                        orphan => 1,
                    };
                    $site_data{$name}{orphan} = 1
                        if ($site_data{$name}{shell} ne '1' && $site_data{$name}{shell} ne '2');
                }
            }
            close($fh);
        }
    }

    my @sites = sort {
        my ($na) = $a =~ /(\d+)/;
        my ($nb) = $b =~ /(\d+)/;
        ($na || 0) <=> ($nb || 0) || $a cmp $b
    } keys %want;

    return { sites => \@sites, site_data => \%site_data };
}

sub jail_tree_present {
    my ($root) = @_;
    return 0 unless defined $root && $root ne '' && $root ne '/' && -d $root;
    return 1 if -f "$root/etc/passwd";
    return 1 if -d "$root/etc/jailkit";
    return 1 if -d "$root/usr" && -d "$root/etc";
    return 1 if -e "$root/usr/sbin/jk_lsh" || -e "$root/bin/bash";
    return 0;
}

sub read_host_sections {
    my ($file) = @_;
    my $has_default = 0;
    my %groups;
    return (0, \%groups) unless $file && -f $file;
    open(my $fh, '<', $file) or return (0, \%groups);
    while (my $line = <$fh>) {
        if ($line =~ /^\s*\[DEFAULT\]\s*$/) {
            $has_default = 1;
        }
        elsif ($line =~ /^\s*\[group\s+([^\]]+)\]\s*$/) {
            $groups{$1} = 1;
        }
    }
    close($fh);
    return ($has_default, \%groups);
}

# Map group name -> { executables => 1/0, paths => 1/0 } for drift checks.
sub read_group_section_keys {
    my ($file) = @_;
    my %map;
    return \%map unless $file && -f $file;
    open(my $fh, '<', $file) or return \%map;
    my $group = '';
    while (my $line = <$fh>) {
        if ($line =~ /^\s*\[group\s+([^\]]+)\]\s*$/) {
            $group = $1;
            $map{$group} ||= { executables => 0, paths => 0 };
            next;
        }
        if ($line =~ /^\s*\[/) {
            $group = '';
            next;
        }
        next unless $group;
        if ($line =~ /^\s*executables\s*=\s*(\S+)/i) {
            $map{$group}{executables} = 1 if $1 ne '';
        }
        elsif ($line =~ /^\s*paths\s*=\s*(\S+)/i) {
            $map{$group}{paths} = 1 if $1 ne '';
        }
    }
    close($fh);
    return \%map;
}

sub strip_managed_blocks {
    my ($txt) = @_;
    $txt = '' unless defined $txt;
    # Style A
    $txt =~ s/\Q@{[MARK_A_BEGIN]}\E.*?\Q@{[MARK_A_END]}\E\n?//s;
    # Style B (legacy vsite_shell)
    $txt =~ s/# --- BlueOnyx managed: BEGIN.*?# --- BlueOnyx managed: END ---\n?//s;
    # Older alternate begin
    $txt =~ s/# --- BlueOnyx managed: BEGIN.*?\n//s;
    return $txt;
}

# Remove uncommented duplicate [DEFAULT] stanzas left outside managed block
# (stock jailkit template often ships one). Keep comments.
sub strip_loose_default_sections {
    my ($txt) = @_;
    $txt = '' unless defined $txt;
    my @out;
    my @lines = split(/(?<=\n)/, $txt, -1);
    my $in_default = 0;
    for my $line (@lines) {
        if ($line =~ /^\s*\[DEFAULT\]\s*$/) {
            $in_default = 1;
            next;
        }
        if ($in_default) {
            if ($line =~ /^\s*\[/) {
                $in_default = 0;
                # fall through to handle new section
            }
            elsif ($line =~ /^\s*#/ || $line =~ /^\s*$/) {
                # drop blank/comment inside loose DEFAULT? keep comments that
                # were between sections - actually drop content of loose DEFAULT
                next if $line =~ /^\s*(executables|paths|allow_word_expansion|umask|loglevel|include)\s*=/i;
                next if $line =~ /^\s*$/;
                next if $line =~ /^\s*#/;
                next;
            }
            else {
                next if $line =~ /^\s*(executables|paths|allow_word_expansion|umask|loglevel|include)\s*=/i;
                next;
            }
        }
        if (!$in_default) {
            if ($line =~ /^\s*\[DEFAULT\]\s*$/) {
                $in_default = 1;
                next;
            }
            push @out, $line;
        }
    }
    return join('', @out);
}

sub parse_existing_default {
    my ($txt) = @_;
    my %default;
    my $section = '';
    for my $line (split(/\n/, $txt // '')) {
        if ($line =~ /^\s*\[([^\]]+)\]\s*$/) {
            $section = $1;
            next;
        }
        next unless $section eq 'DEFAULT';
        if ($line =~ /^\s*(executables|paths|allow_word_expansion|umask|loglevel)\s*=\s*(.*?)\s*$/) {
            $default{$1} = $2;
        }
    }
    return \%default;
}

sub build_managed_block {
    my ($sites_ref, $default, $site_data) = @_;
    $default ||= {};
    $site_data ||= {};
    my $paths = $default->{paths} || $DEFAULT_PATHS;
    my $allow = exists $default->{allow_word_expansion}
        ? $default->{allow_word_expansion} : '0';
    my $umask = exists $default->{umask} ? $default->{umask} : '022';
    my $loglevel = exists $default->{loglevel} ? $default->{loglevel} : '0';

    # DEFAULT: transfer-only fallback when no group section matches.
    my $def_execs = join(', ', @DEFAULT_EXECS);
    my $xfer_execs = join(', ', @TRANSFER_EXECS);
    my $shell_execs = join(', ', @SHELL_JAIL_EXECS);

    my $out = '';
    $out .= MARK_A_BEGIN . "\n";
    $out .= "# Auto-generated by Jailkit.pm - do not edit inside this block\n";
    $out .= "# Per-group keys are mandatory (jk_lsh does not honor include=).\n";
    $out .= "[DEFAULT]\n";
    $out .= "loglevel = $loglevel\n";
    $out .= "allow_word_expansion = $allow\n";
    $out .= "umask = $umask\n";
    $out .= "paths = $paths\n";
    $out .= "executables = $def_execs\n";
    for my $s (@{$sites_ref || []}) {
        next unless $s;
        my $mode = '1';
        if (ref $site_data eq 'HASH' && ref $site_data->{$s} eq 'HASH') {
            my $en = $site_data->{$s}{shell};
            $mode = $en if defined $en && $en ne '';
        }
        # 2 = chrooted full shell+transfer; everything else jailed -> transfer
        my $execs = ($mode eq '2') ? $shell_execs : $xfer_execs;
        $out .= "[group $s]\n";
        $out .= "loglevel = $loglevel\n";
        $out .= "allow_word_expansion = $allow\n";
        $out .= "umask = $umask\n";
        $out .= "paths = $paths\n";
        $out .= "executables = $execs\n";
    }
    $out .= MARK_A_END . "\n";
    return $out;
}

sub write_host_policy {
    my ($file, $sites_ref, %opts) = @_;
    my $dry = $opts{dry_run} ? 1 : 0;
    my $say = $opts{say} || sub { };
    my $site_data = $opts{site_data} || {};

    my $existing = '';
    if (-f $file) {
        if (open(my $fh, '<', $file)) {
            local $/;
            $existing = <$fh>;
            close($fh);
        }
    }

    # Prefer DEFAULT settings from previous managed or loose content
    my $before_strip = $existing;
    $existing = strip_managed_blocks($existing);
    my $default = parse_existing_default($before_strip);
    if (!keys %{$default}) {
        $default = parse_existing_default($existing);
    }
    $existing = strip_loose_default_sections($existing);

    # Keep a short vendor comment header if file was only comments
    $existing =~ s/\s+\z/\n/;
    if ($existing !~ /\n\z/) {
        $existing .= "\n" if $existing ne '';
    }

    my $managed = build_managed_block($sites_ref, $default, $site_data);
    my $new = $existing . $managed;

    if ($dry) {
        $say->("dry-run: would write $file (" . scalar(@{$sites_ref || []}) . " groups)\n");
        return 1;
    }

    my $dir = $file;
    $dir =~ s{/[^/]+$}{};
    if ($dir && !-d $dir) {
        system('/bin/mkdir', '-p', $dir);
    }

    my $tmp = "$file.$$.tmp";
    open(my $out, '>', $tmp) or return 0;
    print $out $new;
    close($out) or return 0;
    chmod(0644, $tmp);
    rename($tmp, $file) or do {
        unlink($tmp);
        return 0;
    };
    $say->("Updated $file groups: " . join(',', @{$sites_ref || []}) . "\n");
    return 1;
}

sub install_jk_lsh_ini_into_jail {
    my ($jailroot, $src, %opts) = @_;
    my $dry = $opts{dry_run} ? 1 : 0;
    my $say = $opts{say} || sub { };

    return 0 if (!defined $jailroot || $jailroot eq '' || $jailroot eq '/');
    return 0 if (!-d $jailroot);
    return 0 if (!defined $src || !-f $src || !-s $src);

    # Touch trees that look like a jail or already have etc/
    return 0 if (!-d "$jailroot/etc" && !-d "$jailroot/usr" && !-d "$jailroot/bin"
        && !jail_tree_present($jailroot));

    my $dest_dir = "$jailroot/etc/jailkit";
    if (!-d $dest_dir) {
        return 0 if $dry;
        system('/bin/mkdir', '-p', $dest_dir);
        return 0 unless -d $dest_dir;
        chmod(0755, $dest_dir);
    }

    my $dest = "$dest_dir/jk_lsh.ini";
    my $need = 1;
    if (-f $dest && -s $dest) {
        my $rc = system('/usr/bin/cmp', '-s', $src, $dest);
        $need = 0 if (($rc >> 8) == 0);
    }

    if (!$need) {
        return 1;
    }

    $say->("  Syncing host jk_lsh.ini into $dest\n");
    return 1 if $dry;

    my $tmp = "$dest.$$.tmp";
    my $data = '';
    open(my $in, '<', $src) or return 0;
    {
        local $/;
        $data = <$in>;
    }
    close($in);
    open(my $out, '>', $tmp) or return 0;
    print $out $data;
    close($out) or return 0;
    chmod(0644, $tmp);
    rename($tmp, $dest) or do { unlink($tmp); return 0; };
    return 1;
}

# --- full binary repair (from former jailkit_integrity.pl) ---

sub full_repair {
    my ($cce, $info, $sites_ref, %opts) = @_;
    my $dry = $opts{dry_run} ? 1 : 0;
    my $say = $opts{say} || sub { };
    my $errors = 0;

    my ($lines_dummy, $default, undef, $policy_execs) = _read_policy_defaults(POLICY_FILE);
    my %required = map { $_ => 1 } @{$policy_execs || []};

    for my $site (@{$sites_ref || []}) {
        my $data = $info->{site_data}{$site} || next;
        my $en = $data->{shell} // '0';
        $required{'/usr/sbin/jk_lsh'} = 1 if $en eq '1';
        $required{'/bin/bash'} = 1 if $en eq '2';
    }

    my %ldd_cache;
    for my $site (@{$sites_ref || []}) {
        my $data = $info->{site_data}{$site} || next;
        next unless $data->{cce} && ($data->{shell} eq '1' || $data->{shell} eq '2');
        $say->("Checking Vsite $site\n");

        my @users = $cce->find('User', { site => $site });
        my %jails = (
            siteAdmin => { root => $data->{root}, users => [] },
            users     => { root => $data->{root} . '/home', users => [] },
        );
        for my $oid (@users) {
            my ($ok, $user) = $cce->get($oid);
            my ($sok, $shell) = $cce->get($oid, 'Shell');
            next unless $ok && $sok && ($shell->{enabled} eq '1' || $shell->{enabled} eq '2');
            my $is_admin = ($user->{capLevels} || '') =~ /&siteAdmin&/;
            my $bucket = $is_admin ? 'siteAdmin' : 'users';
            push @{$jails{$bucket}->{users}}, [$user->{name}, $shell->{enabled}];
        }

        for my $kind (qw(siteAdmin users)) {
            my $jail = $jails{$kind};
            unless (-d $jail->{root}) {
                $say->(" Missing Jail $kind ($jail->{root})\n");
                $errors++ unless _repair_jail($jail->{root}, "$site/$kind", [], dry => $dry, say => $say);
                if (-d $jail->{root}) {
                    install_jk_lsh_ini_into_jail($jail->{root}, POLICY_FILE, dry_run => $dry, say => $say)
                        or $errors++;
                }
                next;
            }
            $say->(" Checking Jail $kind ($jail->{root})\n");
            install_jk_lsh_ini_into_jail($jail->{root}, POLICY_FILE, dry_run => $dry, say => $say)
                or do { $say->("  ERROR: policy sync $kind\n"); $errors++; };

            my $broken = 0;
            my @missing;
            for my $binary (keys %required) {
                unless (-x $binary) {
                    $say->("  ERROR: host executable missing: $binary\n");
                    $errors++;
                    next;
                }
                $ldd_cache{$binary} ||= [ _jail_libraries($binary) ];
                for my $library (@{ $ldd_cache{$binary} }) {
                    if ($library eq '__JAILKIT_LDD_MISSING__') {
                        $broken = 1;
                        next;
                    }
                    next if -e $jail->{root} . $library;
                    $say->("  Missing $library in $kind jail\n");
                    $broken = 1;
                    push @missing, $library;
                }
                unless (-e $jail->{root} . $binary) {
                    $say->("  Missing $binary in $kind jail\n");
                    $broken = 1;
                    push @missing, $binary;
                }
            }
            if ($broken && !_repair_jail($jail->{root}, "$site/$kind", \@missing, dry => $dry, say => $say)) {
                $errors++;
            }
            # jk_init may refresh vendor ini - project again
            install_jk_lsh_ini_into_jail($jail->{root}, POLICY_FILE, dry_run => $dry, say => $say);
        }
    }
    return $errors;
}

sub _read_policy_defaults {
    my ($file) = @_;
    my @lines;
    my %default;
    my %groups;
    my $section = '';
    if (open(my $fh, '<', $file)) {
        while (my $line = <$fh>) {
            push @lines, $line;
            if ($line =~ /^\s*\[([^\]]+)\]\s*$/) {
                $section = $1;
                next;
            }
            next unless $section eq 'DEFAULT';
            if ($line =~ /^\s*(executables|paths|allow_word_expansion)\s*=\s*(.*?)\s*$/) {
                $default{$1} = $2;
            }
        }
        close($fh);
    }
    for my $line (@lines) {
        if ($line =~ /^\s*\[group\s+([^\]]+)\]\s*$/) {
            $groups{$1} = 1;
        }
    }
    my @execs = split(/\s*,\s*/, $default{executables} || '');
    @execs = grep { $_ ne '' } @execs;
    @execs = @DEFAULT_EXECS unless @execs;
    my @paths = split(/\s*,\s*/, $default{paths} || '');
    @paths = grep { $_ ne '' } @paths;
    @paths = ('/bin', '/usr/bin', '/usr/libexec/openssh') unless @paths;
    return (\@lines, \%default, \%groups, \@execs, \@paths);
}

sub _jail_libraries {
    my ($binary) = @_;
    my @libraries;
    return @libraries unless -x $binary;
    open(my $fh, '-|', '/usr/bin/ldd', $binary) or return @libraries;
    while (my $line = <$fh>) {
        if ($line =~ /not found/) {
            push @libraries, '__JAILKIT_LDD_MISSING__';
        }
        elsif ($line =~ /=>\s+(\/\S+)/) {
            push @libraries, $1;
        }
        elsif ($line =~ /^\s*(\/\S+)\s+\(0x/) {
            push @libraries, $1;
        }
    }
    close($fh);
    my %seen;
    return grep { !$seen{$_}++ } @libraries;
}

sub _repair_jail {
    my ($root, $label, $missing, %opts) = @_;
    my $dry = $opts{dry} ? 1 : 0;
    my $say = $opts{say} || sub { };
    my $ok = 1;

    my $run = sub {
        my (@cmd) = @_;
        return 1 if $dry;
        my $pid = fork();
        return 0 unless defined $pid;
        if ($pid == 0) {
            exec @cmd;
            exit 127;
        }
        waitpid($pid, 0);
        return ($? == 0);
    };

    if (!-d $root) {
        $say->("  Creating $label with jk_init...\n");
        $ok = $run->(
            '/usr/sbin/jk_init', '-j', $root, '-k',
            'basicshell', 'editors', 'extendedshell', 'netutils',
            'ssh', 'sftp', 'scp', 'pico', 'id', 'logbasics', 'jk_lsh'
        );
        $say->("  ERROR: jk_init failed for $label\n") unless $ok;
    }
    for my $path (@{ $missing || [] }) {
        $say->("  Copying $path into $label with jk_cp...\n");
        my $copied = $run->('/usr/sbin/jk_cp', '-v', '-f', $root, $path);
        if (!$copied) {
            $say->("  ERROR: jk_cp failed for $path in $label\n");
            $ok = 0;
        }
    }
    return $ok;
}


# ----------------------------------------------------------------------
# jk_socketd.ini desired state
# ----------------------------------------------------------------------

sub socketd_paths_for_sites {
    my ($info, %opts) = @_;
    my $create_dev = $opts{create_dev} ? 1 : 0;
    my @paths;
    my %seen;
    for my $name (@{ $info->{sites} || [] }) {
        my $data = $info->{site_data}{$name} || {};
        my $site_root = $data->{root} || "/home/.sites/$name";
        for my $root ($site_root, "$site_root/home") {
            next unless jail_tree_present($root) || -d "$root/etc";
            next unless -d $root;
            # Need a real jail-ish tree before advertising dev/log
            next unless (-f "$root/etc/passwd" || -d "$root/etc/jailkit" || -d "$root/usr");
            my $dev = "$root/dev";
            if (!-d $dev) {
                # Only mutate during real reconcile - never from status() or dry-run.
                if ($create_dev) {
                    eval { make_path($dev, { mode => 0755 }); };
                }
            }
            next unless -d $dev;
            my $log = "$dev/log";
            push @paths, $log unless $seen{$log}++;
        }
    }
    @paths = sort @paths;
    return @paths;
}

sub build_socketd_content {
    my (@paths) = @_;
    my $content = '';
    for my $p (@paths) {
        $content .= "[$p]\n";
        $content .= "base=512\n";
        $content .= "peak=2048\n";
        $content .= "interval=10\n\n";
    }
    return $content;
}

sub read_socketd_sections {
    my ($file) = @_;
    my @secs;
    return @secs unless $file && -f $file;
    open(my $fh, '<', $file) or return @secs;
    while (my $line = <$fh>) {
        if ($line =~ /^\s*\[(.+)\]\s*$/) {
            push @secs, $1;
        }
    }
    close($fh);
    return @secs;
}

sub socketd_status {
    my ($info) = @_;
    my @want = socketd_paths_for_sites($info);  # read-only: no create_dev
    my %want = map { $_ => 1 } @want;
    my @have = read_socketd_sections(SOCKETD_FILE);
    my %have = map { $_ => 1 } @have;
    my @extra = grep { !$want{$_} } @have;
    my @missing = grep { !$have{$_} } @want;
    my @msgs;
    push @msgs, "socketd extra: $_" for @extra;
    push @msgs, "socketd missing: $_" for @missing;
    # path listed but parent missing on disk
    for my $p (@have) {
        my $dir = $p;
        $dir =~ s{/log\z}{};
        if (!-d $dir) {
            push @msgs, "socketd path without dev/: $p";
            push @extra, $p unless grep { $_ eq $p } @extra;
        }
    }
    my $ok = (@extra || @missing || grep { /without dev/ } @msgs) ? 0 : 1;
    return ($ok, \@msgs, \@extra, \@missing);
}

#
# reconcile_socketd($info, dry_run =>, say =>, restart => 1)
#
sub reconcile_socketd {
    my ($info, %opts) = @_;
    my $dry = $opts{dry_run} ? 1 : 0;
    my $say = $opts{say} || sub { };
    my $do_restart = exists $opts{restart} ? $opts{restart} : 1;
    my @paths = socketd_paths_for_sites(
        $info,
        create_dev => (!$dry ? 1 : 0),
    );
    my $content = build_socketd_content(@paths);
    my $file = SOCKETD_FILE;
    my $changed = 1;
    if (-f $file) {
        open(my $fh, '<', $file);
        local $/;
        my $old = <$fh> // '';
        close($fh);
        $changed = 0 if $old eq $content;
    }
    elsif ($content eq '') {
        $changed = 0 if !-e $file || (-f $file && -s $file == 0);
        # ensure empty file exists for ConditionFileNotEmpty semantics when no jails
        if (!-e $file && !$dry) {
            open(my $out, '>', $file);
            close($out);
            chmod(0644, $file);
            $changed = 1;
        }
    }

    my $result = { ok => 1, errors => 0, paths => \@paths, changed => $changed };

    if ($changed) {
        if ($dry) {
            $say->("dry-run: would write $file with " . scalar(@paths) . " socket entries\n");
        }
        else {
            $say->("Updated $file with " . scalar(@paths) . " socket entries\n");
        }
        if (!$dry) {
            my $dir = $file;
            $dir =~ s{/[^/]+\z}{};
            eval { make_path($dir, { mode => 0755 }); } if $dir && !-d $dir;
            my $tmp = "$file.$$.tmp";
            if (open(my $out, '>', $tmp)) {
                print $out $content;
                close($out) or do {
                    $result->{ok} = 0;
                    $result->{errors}++;
                    unlink($tmp);
                    return $result;
                };
                chmod(0644, $tmp);
                if (!rename($tmp, $file)) {
                    unlink($tmp);
                    $result->{ok} = 0;
                    $result->{errors}++;
                    return $result;
                }
            }
            else {
                $result->{ok} = 0;
                $result->{errors}++;
                return $result;
            }
        }
        if ($do_restart && !$dry) {
            restart_jailkit_service($say);
        }
    }
    else {
        $say->("$file already matches desired socket list (" . scalar(@paths) . ")\n")
            if $opts{verbose};
    }
    return $result;
}

# Works for native systemd unit and EL8 SysV-generator jailkit.
sub restart_jailkit_service {
    my ($say) = @_;
    $say ||= sub { };
    if (-x '/usr/bin/systemctl') {
        # Prefer unit name without forcing .service path; works for sysv-generator too.
        my $rc = system('/usr/bin/systemctl', '--job-mode=flush', 'restart', 'jailkit');
        if (($rc >> 8) != 0) {
            $say->("WARN: systemctl restart jailkit failed (rc=" . ($rc >> 8) . ")\n");
            # fallback service(8)
            system('/sbin/service', 'jailkit', 'restart') if -x '/sbin/service';
        }
        else {
            $say->("Restarted jailkit (systemctl)\n");
        }
        return;
    }
    if (-x '/sbin/service') {
        system('/sbin/service', 'jailkit', 'restart');
        $say->("Restarted jailkit (service)\n");
        return;
    }
    if (-x '/etc/rc.d/init.d/jailkit') {
        system('/etc/rc.d/init.d/jailkit', 'restart');
        $say->("Restarted jailkit (init.d)\n");
    }
}


# full stamp age helper for CLI
sub full_due {
    my ($max_age) = @_;
    $max_age ||= 86400;
    return 1 unless -e STAMP_FULL;
    return ((time() - (stat(STAMP_FULL))[9]) >= $max_age) ? 1 : 0;
}

1;

# Copyright (c) 2008-2026 Michael Stauber, SOLARSPEED.NET
# Copyright (c) 2008-2026 Team BlueOnyx, BLUEONYX.IT
# All Rights Reserved.
