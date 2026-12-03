DISKBACK_TOOLS_VERSION = 1
DISKBACK_TOOLS_SITE = $(BR2_EXTERNAL_DBAK_PATH)/package/diskback-tools/src
DISKBACK_TOOLS_SITE_METHOD = local
DISKBACK_TOOLS_LICENSE = GPL-2.0, GPL-3.0+
DISKBACK_TOOLS_LICENSE_FILES = LICENSE

define DISKBACK_TOOLS_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -o $(@D)/jetcat-mod $(@D)/jetcat-mod.c
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -DJETCAT_BUFFER=1048576 -o $(@D)/jetcat-mod-1M $(@D)/jetcat-mod.c
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -o $(@D)/lblank7 $(@D)/lblank7.c
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -o $(@D)/dbak-benchmark-sample $(@D)/dbak-benchmark-sample.c
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -o $(@D)/ntfsreloc $(@D)/ntfsreloc.c
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -o $(@D)/f3read $(@D)/f3read.c $(@D)/utils.c -lm
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -o $(@D)/f3write $(@D)/f3write.c $(@D)/utils.c -lm
	tar -xzf $(@D)/ms-sys-2.6.0.tar.gz -C $(@D)
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D)/ms-sys-2.6.0 CC="$(TARGET_CC)" \
		EXTRA_CFLAGS="$(TARGET_CFLAGS) -D_FILE_OFFSET_BITS=64 -idirafter include-fallback" \
		EXTRA_LDFLAGS="$(TARGET_LDFLAGS)" bin/ms-sys
	tar -xzf $(@D)/ntpclient_2024_132.tar.gz -C $(@D)
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D)/ntpclient-2024 CC="$(TARGET_CC)" ntpclient
endef

define DISKBACK_TOOLS_INSTALL_TARGET_CMDS
	$(INSTALL) -m 0755 $(@D)/jetcat-mod $(@D)/jetcat-mod-1M $(@D)/lblank7 $(TARGET_DIR)/bin/
	$(INSTALL) -D -m 0755 $(@D)/dbak-benchmark-sample $(TARGET_DIR)/usr/bin/dbak-benchmark-sample
	$(INSTALL) -m 0755 $(@D)/ntfsreloc $(@D)/f3read $(@D)/f3write $(TARGET_DIR)/usr/sbin/
	$(INSTALL) -m 0755 $(@D)/ms-sys-2.6.0/bin/ms-sys $(@D)/ntpclient-2024/ntpclient $(TARGET_DIR)/usr/sbin/
endef

$(eval $(generic-package))
