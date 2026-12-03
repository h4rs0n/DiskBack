DISKBACK_MAIN_VERSION = 1
DISKBACK_MAIN_SITE = $(BR2_EXTERNAL_DBAK_PATH)/package/diskback-main
DISKBACK_MAIN_SITE_METHOD = local
DISKBACK_MAIN_LICENSE = GPL-2.0, BSD
DISKBACK_MAIN_LICENSE_FILES = COPYING
DISKBACK_MAIN_DEPENDENCIES = busybox bash dialog diskback-tools xz

# Refresh the package's rootfs snapshot because Buildroot's local rsync keeps removed files.
define DISKBACK_MAIN_CLEAR_ROOTFS_SNAPSHOT
	$(RM) -r "$(@D)/rootfs"
endef
DISKBACK_MAIN_PRE_RSYNC_HOOKS += DISKBACK_MAIN_CLEAR_ROOTFS_SNAPSHOT

# Paths installed by earlier layouts of this package in the shared target tree.
DISKBACK_MAIN_OBSOLETE_FILES = \
	AES-sshfs delpagehib.dialog delpagehib.dialogsm disclaim \
	getkey.sh help ifcheck2.sh testcd udhcpc.sh \
	bin/cleandrive8 bin/cleandrive8.dialog bin/cleandrive8b.dialog bin/cleandrive8c.dialog \
	bin/g41 bin/ntfsclone.txt bin/prepntfs.sh bin/prepntfs2.sh

define DISKBACK_MAIN_INSTALL_TARGET_CMDS
	$(RM) $(addprefix $(TARGET_DIR)/,$(DISKBACK_MAIN_OBSOLETE_FILES))
	$(RM) -r "$(TARGET_DIR)/usr/lib/diskback-dbak"
	$(call SYSTEM_RSYNC,$(@D)/rootfs,$(TARGET_DIR))
endef

$(eval $(generic-package))
