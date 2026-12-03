DISKBACK_PARTCLONE_VERSION = 0.3.48
DISKBACK_PARTCLONE_SITE = $(DISKBACK_SOURCES)/partclone
DISKBACK_PARTCLONE_SITE_METHOD = local
DISKBACK_PARTCLONE_LICENSE = GPL-2.0
DISKBACK_PARTCLONE_LICENSE_FILES = COPYING
DISKBACK_PARTCLONE_AUTORECONF = YES
DISKBACK_PARTCLONE_AUTOPOINT = YES
DISKBACK_PARTCLONE_DEPENDENCIES = host-pkgconf e2fsprogs ncurses ntfs-3g openssl util-linux xxhash zlib zstd
DISKBACK_PARTCLONE_CONF_OPTS = --enable-extfs --enable-btrfs --enable-fat --enable-exfat \
	--enable-ntfs --enable-ncursesw --disable-fs-test
# The live image does not ship the DocBook man pages.
DISKBACK_PARTCLONE_INSTALL_TARGET_OPTS = DESTDIR=$(TARGET_DIR) SUBDIRS="po src tests" install

# Use the ncurses headers already found in the target sysroot by configure.
define DISKBACK_PARTCLONE_USE_SYSROOT_CURSES
	$(SED) '/^if ENABLE_NCURSESW$$/,/^endif$$/d' $(@D)/src/Makefile.am
endef
DISKBACK_PARTCLONE_PRE_CONFIGURE_HOOKS += DISKBACK_PARTCLONE_USE_SYSROOT_CURSES

$(eval $(autotools-package))
