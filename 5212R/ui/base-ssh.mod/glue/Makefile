#ifndef CCETOPDIR
CCETOPDIR = /usr/sausalito
endif

include $(CCETOPDIR)/devel/defines.mk

ifdef PREFIX
CCETOPDIR = $(PREFIX)/usr/sausalito
endif

all:

install:
	mkdir -p $(PREFIX)/etc/ssh/sshd_config.d
	install -o root -g root -m 600 \
		etc/ssh/sshd_config.d/00-blueonyx-crypto.conf \
		$(PREFIX)/etc/ssh/sshd_config.d/00-blueonyx-crypto.conf
