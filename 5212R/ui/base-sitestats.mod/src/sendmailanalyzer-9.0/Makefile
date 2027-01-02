# SendmailAnalyzer build (nested RPM/DEB from the tree).
#
# Build happens in a copy under build/, never in the SVN tree: perl Makefile.PL
# rewrites the config paths in the sources in place, so it must only ever see
# the copy. mod_specdeb reads sendmailanalyzer.spec.in (placeholders) and uses
# build/dest as its build cwd, like phpSysInfo does.

TOP      := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
NAME     = sendmailanalyzer
VERSION  = 9.0
RELEASE ?= 10
RESOLVE := $(TOP)/scripts/resolve-sa-version.sh
BUILD_ROOT := $(TOP)/build
STAGE      := $(BUILD_ROOT)/dest
CACHE      = /tmp/sendmailanalyzer-src
TARNAME    = $(NAME)-$(VERSION)
TARBALL    = $(CACHE)/$(TARNAME).tar.gz

.PHONY: all install stage specfile rpm clean

all: rpm

install: rpm

# The build copy: the tree without .svn, plus the generated spec with the
# version and release filled in. Both live under build/, so make clean drops
# them and the SVN tree never carries a resolved spec next to the .spec.in.
stage:
	rm -rf $(STAGE) $(BUILD_ROOT)/$(TARNAME)
	mkdir -p $(BUILD_ROOT)/$(TARNAME)
	(cd $(TOP) && tar cf - --exclude=build --exclude=.svn .) | \
	    (cd $(BUILD_ROOT)/$(TARNAME) && tar xf -)
	sed -e 's/XXX_VERSION_XXX/$(VERSION)/g' \
	    -e 's/XXX_RELEASE_XXX/$(RELEASE)/g' \
	    $(TOP)/sendmailanalyzer.spec.in > $(BUILD_ROOT)/$(TARNAME)/$(NAME).spec
	mkdir -p $(STAGE)
	(cd $(BUILD_ROOT)/$(TARNAME) && tar cf - .) | (cd $(STAGE) && tar xf -)

specfile: stage

rpm: stage
	@mkdir -p $(CACHE)
	rm -rf $(CACHE)/$(TARNAME) $(TARBALL)
	mkdir -p $(CACHE)/$(TARNAME)
	cp -a $(BUILD_ROOT)/$(TARNAME)/. $(CACHE)/$(TARNAME)/
	rm -f $(CACHE)/$(TARNAME)/$(NAME).spec
	tar -C $(CACHE) -czf $(TARBALL) $(TARNAME)
	rpmbuild -ba $(BUILD_ROOT)/$(TARNAME)/$(NAME).spec \
	    --define "_sourcedir $(CACHE)" --define "_builddir $(BUILD_ROOT)/rpmbuild"
	@echo "OK: $(NAME) $(VERSION) - RPMs under $$(rpm --eval '%{_rpmdir}')"

clean:
	rm -rf $(BUILD_ROOT) $(CACHE)/$(TARNAME) $(TARBALL)
	rm -rf MYMETA.json MYMETA.yml blib pm_to_blib install_all.sh
	rm -f sendmailanalyzer.conf sendmailanalyzer.cron httpd-sendmailanalyzer.conf
	rm -f doc/sa_cache.3 doc/sendmailanalyzer.3
	rm -f Makefile.mine Makefile.r[0-9]*
