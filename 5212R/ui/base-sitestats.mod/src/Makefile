ifdef CCETOPDIR
include $(CCETOPDIR)/devel/defines.mk
else
include /usr/sausalito/devel/defines.mk
endif
 
SCRIPTSDIR=sitestats-scripts

all:

install:
	make -C $(SCRIPTSDIR) install
	if [ -n "$(AMDIR)" ]; then make -C $(AMDIR) install; fi

rpm:
	cp $(SCRIPTSDIR).spec  $(PACKAGE_DIR)/SPECS/
	tar --exclude '.svn' -czf $(PACKAGE_DIR)/SOURCES/$(SCRIPTSDIR).tar.gz $(SCRIPTSDIR)
	$(RPMBUILD) -ba $(PACKAGE_DIR)/SPECS/$(SCRIPTSDIR).spec
	$(MAKE) -C sendmailanalyzer-9.0 rpm

clean:
	$(MAKE) -C sendmailanalyzer-9.0 clean
