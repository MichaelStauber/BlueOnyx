
Name: sendmailanalyzer
Epoch: 0
Version: 9.0
Release: 10%{?dist}
Summary: Sendmail/Postfix log analyser with graphical reports, modified for BlueOnyx 520XR.

Group: System Environment/Daemons
License: GPLv3+
URL: http://sareport.darold.net/
Source0: sendmailanalyzer-%{version}.tar.gz
BuildArch: noarch
BuildRoot: %(mktemp -ud %{_tmppath}/sendmailanalyzer-%{version}-%{release}-XXXXXX)

Requires: libpng
Requires: gd
Requires: httpd
Requires: perl(:MODULE_COMPAT_%(eval "`perl -V:version`"; echo $version))
#Requires: vixie-cron
Requires: perl-JSON

%description
sendmailanalyzer continuously read your mail log file to generate
periodical HTML and graph reports. All reports are shown throught
a CGI web interface. It reports all you ever wanted to know about
email trafic on your network. You can also use it in ISP environment
with per domain report.

%prep
%setup -q -n sendmailanalyzer-%{version}

%build
# create default crontab entry
cat > sendmailanalyzer.cron << _EOF1_
# Sendmail log reporting daily cache
0 1 * * *     root  /usr/bin/sa_cache > /dev/null 2>&1
# Daemon restart after maillog logrotate (cron jobs at 4:04 every day)
# Feel free to replace this line by an entry in /etc/logrotate.d/syslog
4 4 * * *     root  /usr/bin/systemctl restart sendmailanalyzer.service > /dev/null 2>&1
# On huge MTA you may want to have five minutes caching
*/5 * * * *   root  /usr/bin/sa_cache -a > /dev/null 2>&1

_EOF1_

# create default httpd configuration
cat > httpd-sendmailanalyzer.conf << _EOF2_
#
# By default sendmailanalyzer statistics are only accessible via the BlueOnyx 520XR GUI.
# That is the reason the below config is entirely commented out. DO NOT CHANGE THAT!
# 
#Alias /sareport /var/www/sendmailanalyzer
#
#<Directory /var/www/sendmailanalyzer>
#    Options ExecCGI
#    AddHandler cgi-script .cgi
#    DirectoryIndex sa_report.cgi
#    Order deny,allow
#    Deny from all
#    Allow from 127.0.0.1
#    Allow from ::1
#    # Allow from .example.com
#
#</Directory>

_EOF2_

# Make Perl and SendmailAnalyzer distrib files
perl Makefile.PL \
    INSTALLDIRS=vendor \
    QUIET=1 \
    LOGFILE=/var/log/maillog \
    BINDIR=/usr/bin \
    CONFDIR=/etc \
    PIDDIR=/var/run \
    BASEDIR=/home/.sendmailanalyzer \
    HTMLDIR=/var/www/sendmailanalyzer \
    MANDIR=/usr/share/man/man3 \
    DOCDIR=/usr/share/doc/sendmailanalyzer-9.0 \
    DESTDIR=%{buildroot} < /dev/null
make

%install
rm -rf %{buildroot}
# set up path structure
install -d -m 0755 %{buildroot}/usr/bin
install -d -m 0755 %{buildroot}/etc
install -d -m 0755 %{buildroot}/var/lib/sendmailanalyzer
install -d -m 0755 %{buildroot}/home/.sendmailanalyzer
install -d -m 0755 %{buildroot}/var/run
install -d -m 0755 %{buildroot}/var/www/sendmailanalyzer
install -d -m 0755 %{buildroot}/var/www/sendmailanalyzer/lang
install -d -m 0755 %{buildroot}/usr/lib/systemd/system

# Make distrib files
make install \
    DESTDIR=%{buildroot}

# Remove empty perl directory
rm -rf %{buildroot}/usr/lib

# Remove unnecessary Perl build artifacts
rm -f %{buildroot}/usr/lib64/perl5/perllocal.pod
rm -rf %{buildroot}/usr/lib64/perl5/vendor_perl/auto/sendmailanalyzer

install -D -m 0644 sendmailanalyzer.cron \
    %{buildroot}/etc/cron.d/sendmailanalyzer
install -D -m 0644 doc/sendmailanalyzer.3 \
    %{buildroot}/usr/share/man/man3/sendmailanalyzer.3
install -D -m 0644 doc/sa_cache.3 \
    %{buildroot}/usr/share/man/man3/sa_cache.3
install -D -m 0644 salogo.png \
    %{buildroot}/var/www/sendmailanalyzer/salogo.png
install -D -m 0644 flotr2.js \
    %{buildroot}/var/www/sendmailanalyzer/flotr2.js
install -Dpm 0644 start_scripts/sendmailanalyzer.service %{buildroot}/usr/lib/systemd/system/sendmailanalyzer.service
install -Dpm 0755 sa_to_php.pl %{buildroot}/var/lib/sendmailanalyzer/sa_to_php.pl
install -Dpm 0755 sa_to_php.pl %{buildroot}/home/.sendmailanalyzer/sa_to_php.pl
install -D -m 0644 sa_to_php.xml %{buildroot}/etc/ccewrap.d/sa_to_php.xml

%clean
rm -rf %{buildroot}

%post
if [ $1 -eq 1 ]; then
    /usr/bin/systemctl daemon-reload &>/dev/null || :
    /usr/bin/systemctl enable sendmailanalyzer.service &>/dev/null || :
    /usr/bin/systemctl restart sendmailanalyzer.service &>/dev/null || :
fi

if [ $1 -eq 2 ]; then
    /usr/bin/systemctl daemon-reload &>/dev/null || :
    /usr/bin/systemctl restart sendmailanalyzer.service &>/dev/null || :
fi

%pre
if [ -d /var/lib/sendmailanalyzer ]; then
	if [ ! -d /home/.sendmailanalyzer ]; then
		mkdir /home/.sendmailanalyzer
		mv -f /var/lib/sendmailanalyzer/* /home/.sendmailanalyzer/
	fi
fi

%preun
if [ $1 -eq 0 ]; then
    /usr/bin/systemctl stop sendmailanalyzer.service &>/dev/null || :
    /usr/bin/systemctl disable sendmailanalyzer.service &>/dev/null || :
    /usr/bin/systemctl daemon-reload &>/dev/null || :
fi

%files
%defattr(0644,root,root,0755)
%doc %{_docdir}/sendmailanalyzer-%{version}/ChangeLog
%doc %{_docdir}/sendmailanalyzer-%{version}/INSTALL
%doc %{_docdir}/sendmailanalyzer-%{version}/README
%doc %{_docdir}/sendmailanalyzer-%{version}/sendmailanalyzer.conf.sample
%attr(0755,root,root) /usr/bin/sendmailanalyzer
%attr(0755,root,root) /usr/bin/sa_cache
%attr(0644,root,root) /usr/share/man/man3/sendmailanalyzer.3.gz
%attr(0644,root,root) /usr/share/man/man3/sa_cache.3.gz
%attr(0644,root,root) /var/www/sendmailanalyzer/salogo.png
%attr(0755,root,root) /var/www/sendmailanalyzer/sa_report.cgi
%attr(0644,root,root) /var/www/sendmailanalyzer/flotr2.js
%attr(0644,root,root) /var/www/sendmailanalyzer/lang/ERROR_CODE
%attr(0644,root,root) /var/www/sendmailanalyzer/lang/en_US
%attr(0644,root,root) /var/www/sendmailanalyzer/lang/fr_FR
%attr(0644,root,root) /var/www/sendmailanalyzer/lang/sp_SP
%attr(0644,root,root) /var/www/sendmailanalyzer/lang/bg_BG
%attr(0644,root,root) /var/www/sendmailanalyzer/lang/de_DE
%attr(0644,root,root) /var/www/sendmailanalyzer/lang/pt_BR
%attr(0644,root,root) /usr/lib/systemd/system/sendmailanalyzer.service
%config(noreplace) /etc/sendmailanalyzer.conf
%config(noreplace) /etc/cron.d/sendmailanalyzer
%dir /home/.sendmailanalyzer
%dir /var/run
%dir /var/www/sendmailanalyzer
%attr(0755,root,root) /var/lib/sendmailanalyzer/sa_to_php.pl
%attr(0755,root,root) /home/.sendmailanalyzer/sa_to_php.pl
%config(noreplace) /etc/ccewrap.d/sa_to_php.xml
%attr(0644,root,root) /usr/share/perl5/vendor_perl/sa_to_php.pl

%changelog

* Fri Jan 01 2027 Michael Stauber <mstauber@solarspeed.net> 9.0-10
- Added capability to /etc/ccewrap.d/sa_to_php.xml
- Build moved into base-sitestats.mod/src/sendmailanalyzer-9.0

* Fri Jun 20 2025 Michael Stauber <mstauber@solarspeed.net>
- [9.0-9] Rebuilt for 5212R

* Mon Mar 09 2015 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX07]: Moved /var/lib/sendmailanalazer to new location
  /home/.sendmailanalyzer, but kept the skelleton of it for
  compatability with the GUI.
- Added pre-install script for migration of the data.

* Sun Jan 25 2015 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX07]: Modified build for BlueOnyx 5209R.
- Fixed Systemd Unit file for 5209R on EL7.

* Sat Dec 20 2014 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX06]: Modified build for BlueOnyx 5209R.
- Added Systemd Unit file for 5209R on EL7.

* Thu Jun 26 2014 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX05]: Modified build for BlueOnyx 520XR.
- Modified sa_cache regexp again. That should do it.

* Thu Jun 26 2014 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX04]: Modified build for BlueOnyx 520XR.
- Added /etc/ccewrap.d/sa_to_php.xml

* Thu Jun 26 2014 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX03]: Modified build for BlueOnyx 520XR.
- Modified sa_cache with a better regexp to escape things that
  break our hash delimiters.

* Wed Jun 25 2014 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX02]: Modified build for BlueOnyx 520XR.
- Added requirement for perl-JSON as sa_to_php.pl needs it.

* Wed Jun 25 2014 Michael Stauber <mstauber@solarspeed.net>
- [9.0-2BX01]: Modified build for BlueOnyx 520XR.
- Modified sendmailanalyzer to replace a few things in the cache.pm files.
- CCE-aware sa_cache to automatically poll email server aliases of Vsites.
- Added Perl to PHP wrapper /var/lib/sendmailanalyzer/sa_to_php.pl
- Activated cronjobs by default.
- Automatically start sendmailanalyzer on RPM install.
- Removed Apache config as we most surely do NOT want it on the public Apache.

* Mon Dec 23 2013 Igor Vuk
- Remove a rogue tab character, add pt_BR translation

* Tue May 07 2013 Gilles Darold
- Upgrade for 9.0 changes

* Sun Jan 06 2013 Gilles Darold
- Add man page for sa_cache.

* Mon Dec 31 2012 Igor Vuk
- Fix the .sample file install in doc folder.

* Mon Dec 24 2012 Gilles Darold
- Copy sendmailanalyzer.conf in _sysconfdir and sendmailanalyzer.conf.sample
  in _docdir

* Wed Dec 19 2012 Igor Vuk
- Update change of sendmailanalyzer.conf in sendmailanalyzer.conf.sample

* Wed Jan 20 2010 Gilles Darold <gilles@darold.net>
- Fix overide of http-sendmailanalyzer.conf

* Wed Dec 30 2009 Gilles Darold <gilles@darold.net>
- first packaging attempt
