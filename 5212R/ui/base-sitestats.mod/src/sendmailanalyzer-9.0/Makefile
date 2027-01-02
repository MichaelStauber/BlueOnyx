# SendmailAnalyzer build (nested RPM/DEB from the tree).
# Upstream tarball content lives in sendmailanalyzer-9.0/.
# Cached tarball goes to /tmp (never into SVN).

ifndef CCETOPDIR
CCETOPDIR = /usr/sausalito
endif
include $(CCETOPDIR)/devel/defines.mk

NAME    = sendmailanalyzer
VERSION = 9.0
SRCDIR  = .
TARNAME = $(NAME)-$(VERSION)
CACHE   = /tmp/sendmailanalyzer-src
TARBALL = $(CACHE)/$(NAME)-$(VERSION).tar.gz

.PHONY: all install rpm clean

all: rpm

install: rpm

rpm:
	@mkdir -p $(CACHE)
	rm -rf $(CACHE)/$(TARNAME)
	mkdir -p $(CACHE)/$(TARNAME)
	cp -a $(SRCDIR)/. $(CACHE)/$(TARNAME)/
	find $(CACHE)/$(TARNAME) -type d -name .svn -prune -exec rm -rf {} +
	rm -f $(TARBALL)
	tar -C $(CACHE) -czf $(TARBALL) $(TARNAME)
	$(RPMBUILD) -ta $(TARBALL)
	@echo "OK: $(NAME) $(VERSION) - RPMs under $$(rpm --eval '%{_rpmdir}')"

clean:
	rm -rf $(CACHE)/$(TARNAME) $(TARBALL)
