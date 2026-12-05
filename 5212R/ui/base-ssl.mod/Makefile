# specify the following variables:
VENDOR=base

# if the VENDOR field is an alias, this should be the real name.
# otherwise, set it to VENDOR.
VENDORNAME='Project BlueOnyx'
SERVICE=ssl

VERSION=1.6.2
RELEASE=7

# add a buildarch if desired
BUILDARCH=noarch

# locale exclude pattern
#XLOCALEPAT=

BUILDUI=new
BUILDGLUE=yes
BUILDLOCALE=yes
BUILDSRC=yes
# blueonyx-kemtrail is ExclusiveArch x86_64 (nested src RPM); listed so capstone pulls it on x86_64
REQUIRES=blueonyx-le-acme blueonyx-kemtrail perl-Net-SSL-ExpireDate perl-MIME-Lite socat

#########
# some useful defines
INSTALL=install
INSTALL_BIN=$(INSTALL) -m 755
INSTALL_OTH=$(INSTALL) -m 644
TMPDIR=/tmp

include /usr/sausalito/devel/module.mk
