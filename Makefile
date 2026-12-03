.DEFAULT_GOAL := iso
SHELL := /bin/bash

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
OUT ?= $(ROOT)/out
DL ?= $(ROOT)/dl
KERNEL_IMAGE ?=
OFFLINE ?= 0
BIOS_ONLY ?= 0
NO_NETWORK ?= 0
KERNEL_HARDWARE ?= 0
JOBS ?= $(shell getconf _NPROCESSORS_ONLN)
SOURCE_DATE_EPOCH ?= 1795737600
LEGACY ?=
ISO ?= $(abspath $(OUT))/release/diskBack$(if $(KERNEL_IMAGE),-prebuilt-kernel)$(if $(filter 1,$(BIOS_ONLY)),-bios).iso
ISO_TOOL ?= xorriso
INITRAMFS_COMPRESSION ?= auto

OUTPUT := $(abspath $(OUT))
CACHE := $(abspath $(DL))
LOCK := $(ROOT)/sources.lock
SCRIPTS := $(ROOT)/scripts
DISKBACK_SOURCES := $(OUTPUT)/sources
BR := $(OUTPUT)/buildroot$(if $(KERNEL_IMAGE),-prebuilt)
BR_TREE := $(DISKBACK_SOURCES)/buildroot
TARGET := $(ROOT)/target/x86_64
BOOT := $(OUTPUT)/boot
ISO_STAGE := $(OUTPUT)/iso
ISO_FILE := $(if $(LEGACY),$(basename $(abspath $(ISO)))-migration.iso,$(abspath $(ISO)))

export LC_ALL := C
export TZ := UTC
export SOURCE_DATE_EPOCH DISKBACK_SOURCES
ifeq ($(OFFLINE),1)
DOWNLOADER_FLAGS := $(foreach tool,CURL WGET GIT HG SCP SFTP SVN CVS BZR,BR2_$(tool)=/bin/false)
endif
BR_MAKE = $(MAKE) -C "$(BR_TREE)" O="$(BR)" BR2_EXTERNAL="$(ROOT)" BR2_DL_DIR="$(CACHE)" BR2_JLEVEL=$(JOBS) $(DOWNLOADER_FLAGS)

ifdef KERNEL_IMAGE
export DISKBACK_KERNEL_IMAGE := $(abspath $(KERNEL_IMAGE))
# The toolchain still needs UAPI headers for the kernel version in the defconfig.
define LOAD_DEFCONFIG
	mkdir -p "$(BR)"
	sed -e 's/^BR2_LINUX_KERNEL_CUSTOM_VERSION=/BR2_KERNEL_HEADERS_VERSION=/' \
		-e 's/^BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE=/BR2_DEFAULT_KERNEL_VERSION=/' \
		-e '/^BR2_LINUX_KERNEL[=_]/d' "$(ROOT)/configs/dbak_x86_64_defconfig" > "$(BR)/prebuilt.defconfig"
	$(BR_MAKE) defconfig DEFCONFIG="$(BR)/prebuilt.defconfig"
endef
else
LOAD_DEFCONFIG = $(BR_MAKE) dbak_x86_64_defconfig
endif

.PHONY: all prepare download defconfig menuconfig build boot iso check check-static check-storage check-tools check-backup legal-info check-overlay
all: iso

ifdef KERNEL_IMAGE
.PHONY: check-prebuilt-config
download build legal-info: check-prebuilt-config

check-prebuilt-config: $(BR)/.config
	@grep -Fxq '# BR2_LINUX_KERNEL is not set' "$(BR)/.config" || { \
		printf '%s\n' 'KERNEL_IMAGE requires BR2_LINUX_KERNEL to be disabled. Reload the defconfig for this mode.' >&2; \
		exit 1; \
	}
endif

prepare:
	$(if $(KERNEL_IMAGE),test -r "$(KERNEL_IMAGE)")
	python3 "$(SCRIPTS)/sources.py" "$(LOCK)" "$(CACHE)" "$(DISKBACK_SOURCES)" \
		$(if $(filter 1,$(OFFLINE)),--offline) $(if $(KERNEL_IMAGE),--cached-linux)

defconfig: prepare
	$(LOAD_DEFCONFIG)

$(BR)/.config: | prepare
	$(LOAD_DEFCONFIG)

menuconfig: $(BR)/.config
	$(BR_MAKE) menuconfig

download: $(BR)/.config
	+$(BR_MAKE) source

build: $(BR)/.config check-overlay
	$(BR_MAKE) all
	python3 "$(SCRIPTS)/verify-rootfs.py" "$(BR)/images/rootfs.cpio" "$(TARGET)/required-commands.txt" --manifest "$(BR)/diskback-rootfs.json"
	$(BR_MAKE) -s show-info > "$(BR)/diskback-packages.json"

boot: prepare
	+ "$(SCRIPTS)/build-boot.sh" "$(DISKBACK_SOURCES)" "$(BOOT)" "$(if $(LEGACY),$(abspath $(LEGACY)))" "$(BIOS_ONLY)"

iso: build boot
	python3 "$(SCRIPTS)/iso.py" pack --board "$(TARGET)" --images "$(BR)/images" --boot "$(BOOT)" \
		--stage "$(ISO_STAGE)" --output "$(ISO_FILE)" --tool "$(ISO_TOOL)" \
		--lock "$(LOCK)" --sources "$(DISKBACK_SOURCES)" --buildroot "$(BR)" \
		--initramfs-compression "$(INITRAMFS_COMPRESSION)" \
		$(if $(KERNEL_IMAGE),--kernel-image "$(KERNEL_IMAGE)") \
		$(if $(filter 1,$(BIOS_ONLY)),--bios-only) $(if $(LEGACY),--migration)

check-overlay:
	python3 "$(SCRIPTS)/verify-rootfs.py" --overlay "$(TARGET)/overlay"
	python3 "$(SCRIPTS)/verify-rootfs.py" --overlay "$(ROOT)/package/diskback-main/rootfs"

check-tools:
	"$(SCRIPTS)/check-tools.sh" "$(ROOT)/package/diskback-tools/src"

check-backup:
	bash "$(SCRIPTS)/check-dbak-backup.sh" "$(ROOT)/package/diskback-main/rootfs/usr/lib/diskback/backup" \
		"$(ROOT)/package/diskback-tools/src"

check-static:
	python3 "$(SCRIPTS)/iso.py" check "$(ISO_FILE)" $(if $(filter 1,$(BIOS_ONLY)),--bios-only)

check: check-static check-tools check-backup
	python3 "$(SCRIPTS)/check-qemu.py" "$(ISO_FILE)" "$(OUTPUT)/test" $(if $(filter 1,$(BIOS_ONLY)),--bios-only)
	$(MAKE) -f "$(ROOT)/Makefile" check-storage
	python3 "$(SCRIPTS)/iso.py" record-tests "$(ISO_FILE)" "$(OUTPUT)/test"

check-storage:
	python3 "$(SCRIPTS)/check-storage.py" "$(ISO_FILE)" "$(OUTPUT)/test" \
		$(if $(LEGACY_ISO),--legacy-iso "$(abspath $(LEGACY_ISO))") $(if $(filter 1,$(NO_NETWORK)),--no-network) \
		$(if $(filter 1,$(KERNEL_HARDWARE)),--kernel-hardware)

legal-info: $(BR)/.config
	$(BR_MAKE) legal-info
	"$(SCRIPTS)/collect-sources.sh" "$(ROOT)" "$(DISKBACK_SOURCES)" "$(BR)/legal-info"
