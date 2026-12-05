# $Id: Makefile 352 2004-05-28 02:10:53Z shibuya $
#
# Makefile to install handlers.  Right now, it's a bit perl-specific,
# but it can be easily generalized.
#
# supported targets:
#		all -- does nothing
#		install -- installs everything
#		install_links -- creates links instead of copies of files (for dbging)
#		rpm -- rolls an rpm for this stuff

SCRIPTS=sbin/force_php_pool_update.pl sbin/fix_vsite_php_dir_perms.pl sbin/fix_302_httpd_redirects.pl sbin/fix_web-and-email-server-aliasses.pl sbin/set_default_php_settings.pl sbin/toggle_ssl.pl sbin/SSL_fixer.pl sbin/phptoggle.pl sbin/switch_php_to_fpm.pl

ifdef CCETOPDIR
include $(CCETOPDIR)/devel/defines.mk
else
include /usr/sausalito/devel/defines.mk
endif

INSTALL = /usr/bin/install -m 0700 -o root 
PWD = $(shell pwd)

install: install_etc install_httpdconf install_sbin install_fpm

install_etc: 
	mkdir -p $(PREFIX)/etc/ccewrap.d/base/apache
	install -m 0600 -o root etc/suexec.conf $(PREFIX)/etc/
	install -m 0644 -o root ccewrap/apache.xml $(PREFIX)/etc/ccewrap.d/base/apache/apache.xml

install_httpdconf:
	mkdir -p $(PREFIX)/etc/httpd/conf.d
	mkdir -p $(PREFIX)/etc/httpd/conf.perl
	mkdir -p $(PREFIX)/var/www/html
	mkdir -p $(PREFIX)/usr/share/blueonyx/crypto
	#install -o root -g root -m 644 httpd/ssl_perl.conf $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 644 httpd/security.conf $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 644 httpd/ssl_bx.conf $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 644 httpd/admserv.conf $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 644 httpd/php.conf.bx $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 755 httpd/00-default-vsite.pl $(PREFIX)/etc/httpd/conf.perl/00-default-vsite.pl
	install -o root -g root -m 644 httpd/nginx-ssl-proxy.conf $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 644 httpd/email-autoconfigure.conf $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 644 httpd/zz-modperl-no-request-phase.conf $(PREFIX)/etc/httpd/conf.d
	install -o root -g root -m 644 usr/share/blueonyx/crypto/bx-httpd-tls-modern.conf \
		$(PREFIX)/usr/share/blueonyx/crypto/bx-httpd-tls-modern.conf

	# Install robots.txt's:
	install -o root -g root -m 644 httpd/robots.txt $(PREFIX)/var/www/html/robots.txt
	install -o root -g root -m 644 httpd/robots_deny_all.txt $(PREFIX)/var/www/html/robots_deny_all.txt

install_sbin:
	$(INSTALL) -d -o root -m 0755 $(PREFIX)/usr/sausalito/sbin; \
	$(INSTALL) -o root -m 0755 $(SCRIPTS) $(PREFIX)/usr/sausalito/sbin/; \

install_fpm:
	mkdir -p $(PREFIX)/usr/lib/systemd/system/
	mkdir -p $(PREFIX)/usr/sausalito/configs/systemd/
	install -o root -g root -m 644 php-fpm/php-fpm.service $(PREFIX)/usr/sausalito/configs/systemd/
	install -o root -g root -m 644 php-fpm/php-fpm-5.6.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-7.0.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-7.1.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-7.2.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-7.3.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-7.4.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-8.0.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-8.1.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-8.2.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-8.3.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-8.4.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-8.5.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-8.6.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-9.0.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-9.1.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-9.2.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-9.3.service $(PREFIX)/usr/lib/systemd/system/
	install -o root -g root -m 644 php-fpm/php-fpm-9.4.service $(PREFIX)/usr/lib/systemd/system/
	mkdir -p $(PREFIX)/etc/php-fpm-5.6.d
	mkdir -p $(PREFIX)/etc/php-fpm-7.0.d
	mkdir -p $(PREFIX)/etc/php-fpm-7.1.d
	mkdir -p $(PREFIX)/etc/php-fpm-7.2.d
	mkdir -p $(PREFIX)/etc/php-fpm-7.3.d
	mkdir -p $(PREFIX)/etc/php-fpm-7.4.d
	mkdir -p $(PREFIX)/etc/php-fpm-8.0.d
	mkdir -p $(PREFIX)/etc/php-fpm-8.1.d
	mkdir -p $(PREFIX)/etc/php-fpm-8.2.d
	mkdir -p $(PREFIX)/etc/php-fpm-8.3.d
	mkdir -p $(PREFIX)/etc/php-fpm-8.4.d
	mkdir -p $(PREFIX)/etc/php-fpm-8.5.d
	mkdir -p $(PREFIX)/etc/php-fpm-8.6.d
	mkdir -p $(PREFIX)/etc/php-fpm-9.0.d
	mkdir -p $(PREFIX)/etc/php-fpm-9.1.d
	mkdir -p $(PREFIX)/etc/php-fpm-9.2.d
	mkdir -p $(PREFIX)/etc/php-fpm-9.3.d
	mkdir -p $(PREFIX)/etc/php-fpm-9.4.d
	install -o root -g root -m 644 php-fpm/etc/php-fpm-5.6.d/www.conf $(PREFIX)/etc/php-fpm-5.6.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-7.0.d/www.conf $(PREFIX)/etc/php-fpm-7.0.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-7.1.d/www.conf $(PREFIX)/etc/php-fpm-7.1.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-7.2.d/www.conf $(PREFIX)/etc/php-fpm-7.2.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-7.3.d/www.conf $(PREFIX)/etc/php-fpm-7.3.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-7.4.d/www.conf $(PREFIX)/etc/php-fpm-7.4.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-8.0.d/www.conf $(PREFIX)/etc/php-fpm-8.0.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-8.1.d/www.conf $(PREFIX)/etc/php-fpm-8.1.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-8.2.d/www.conf $(PREFIX)/etc/php-fpm-8.2.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-8.3.d/www.conf $(PREFIX)/etc/php-fpm-8.3.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-8.4.d/www.conf $(PREFIX)/etc/php-fpm-8.4.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-8.5.d/www.conf $(PREFIX)/etc/php-fpm-8.5.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-8.6.d/www.conf $(PREFIX)/etc/php-fpm-8.6.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-9.0.d/www.conf $(PREFIX)/etc/php-fpm-9.0.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-9.1.d/www.conf $(PREFIX)/etc/php-fpm-9.1.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-9.2.d/www.conf $(PREFIX)/etc/php-fpm-9.2.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-9.3.d/www.conf $(PREFIX)/etc/php-fpm-9.3.d/www.conf
	install -o root -g root -m 644 php-fpm/etc/php-fpm-9.4.d/www.conf $(PREFIX)/etc/php-fpm-9.4.d/www.conf
