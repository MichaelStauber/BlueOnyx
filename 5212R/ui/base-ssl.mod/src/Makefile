ifndef CCETOPDIR
CCETOPDIR = /usr/sausalito
endif
 
include $(CCETOPDIR)/devel/defines.mk

.PHONY: blueonyx-letsencrypt-rpm blueonyx-kemtrail-rpm

all: blueonyx-letsencrypt-rpm blueonyx-kemtrail-rpm

install: all

rpm: all

blueonyx-letsencrypt-rpm:
	tar --exclude='.svn' -zcvf /tmp/blueonyx-le-acme.tar.gz blueonyx-le-acme &> /dev/null
	$(RPMBUILD) -ta /tmp/blueonyx-le-acme.tar.gz &> /tmp/rpm.log
	/bin/rm -f /tmp/blueonyx-le-acme.tar.gz

blueonyx-kemtrail-rpm:
	$(MAKE) -C blueonyx-kemtrail rpm
