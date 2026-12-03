DISKBACK_FSARCHIVER_VERSION = 0.8.9
DISKBACK_FSARCHIVER_SITE = $(DISKBACK_SOURCES)/fsarchiver
DISKBACK_FSARCHIVER_SITE_METHOD = local
DISKBACK_FSARCHIVER_LICENSE = GPL-2.0
DISKBACK_FSARCHIVER_LICENSE_FILES = COPYING
DISKBACK_FSARCHIVER_AUTORECONF = YES
DISKBACK_FSARCHIVER_DEPENDENCIES = host-pkgconf bzip2 e2fsprogs libgcrypt lz4 \
	lzo util-linux xz zlib zstd

# Restore the patched files from the locked source on each local package rebuild.
define DISKBACK_FSARCHIVER_REPORT_COMPRESSION
	cp "$(DISKBACK_FSARCHIVER_SITE)/src/archwriter.c" "$(DISKBACK_FSARCHIVER_SITE)/src/archwriter.h" "$(@D)/src/"
	patch --batch -d "$(@D)" -p1 < "$(DISKBACK_FSARCHIVER_PKGDIR)/0001-report-compression-ratio.patch"
endef
DISKBACK_FSARCHIVER_POST_RSYNC_HOOKS += DISKBACK_FSARCHIVER_REPORT_COMPRESSION

$(eval $(autotools-package))
