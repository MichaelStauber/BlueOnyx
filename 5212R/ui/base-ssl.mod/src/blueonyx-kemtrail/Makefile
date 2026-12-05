# Nested RPM: blueonyx-kemtrail (KEMtrail upstream musl binary)
# Cache: /tmp/kemtrail-src (not SVN). Usage: make rpm

ifndef CCETOPDIR
CCETOPDIR = /usr/sausalito
endif
include $(CCETOPDIR)/devel/defines.mk

NAME     = blueonyx-kemtrail
VERSION  = 0.3.0
ASSET    = kemtrail-v$(VERSION)-x86_64-unknown-linux-musl.tar.gz
ASSET_SHA256 = 07b097fa7bb10f125e614895ead4e4dc8b821a94dbfeee1f728fb11d4c3d45a2
UPSTREAM = https://github.com/Nextron-Labs/KEMtrail/releases/download/v$(VERSION)/$(ASSET)

CACHE    = /tmp/kemtrail-src
STAGE    = $(CACHE)/$(NAME)-$(VERSION)
TARBALL  = $(CACHE)/$(NAME)-$(VERSION).tar.gz

.PHONY: all install rpm clean fetch

all: rpm

install: rpm

rpm: fetch
	rm -rf $(STAGE)
	mkdir -p $(STAGE)
	# Unpack upstream release asset
	tar -xzf $(CACHE)/$(ASSET) -C $(STAGE)
	# If upstream wrapped in a subdir, flatten
	if [ ! -x "$(STAGE)/kemtrail" ]; then \
	  top=$$(find $(STAGE) -mindepth 1 -maxdepth 1 -type d | head -1); \
	  if [ -n "$$top" ] && [ -x "$$top/kemtrail" ]; then \
	    mv "$$top"/* $(STAGE)/; \
	    rmdir "$$top" 2>/dev/null || rm -rf "$$top"; \
	  fi; \
	fi
	test -x $(STAGE)/kemtrail
	cp -a blueonyx-kemtrail.spec $(STAGE)/
	# rpmbuild -ta wants NAME-VERSION.tgz with .spec inside
	rm -f $(TARBALL)
	tar -C $(CACHE) --exclude='.svn' -czf $(TARBALL) $(NAME)-$(VERSION)
	$(RPMBUILD) -ta $(TARBALL)
	@echo "OK: $(NAME) $(VERSION) - RPMs under $$(rpm --eval '%{_rpmdir}')"

fetch:
	@mkdir -p $(CACHE)
	@if [ ! -f $(CACHE)/$(ASSET) ]; then \
	  echo "Downloading $(UPSTREAM)"; \
	  curl -fsSL -o $(CACHE)/$(ASSET).part $(UPSTREAM); \
	  mv $(CACHE)/$(ASSET).part $(CACHE)/$(ASSET); \
	fi
	@echo "$(ASSET_SHA256)  $(CACHE)/$(ASSET)" | sha256sum -c -

clean:
	rm -rf $(STAGE) $(TARBALL)
