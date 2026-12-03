## diskBack 源码构建

在 Ubuntu 24.04 上使用 `sudo` 安装宿主依赖：

```bash
sudo apt-get update
sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    autoconf automake autopoint bc binutils bison build-essential ca-certificates cpio curl \
    diffutils dosfstools fakeroot faketime file flex g++-multilib gawk gcc-multilib genisoimage \
    gettext git gzip libelf-dev liblzma-dev libncurses-dev libssl-dev libtool mtools nasm \
    ntfs-3g ovmf patch perl pkgconf python3 qemu-system-x86 rsync sed tar tesseract-ocr \
    tesseract-ocr-eng texinfo unzip util-linux wget xorriso xz-utils zlib1g-dev zstd
```

安装完成后，下载源码、构建和测试。

```bash
make download
make OFFLINE=1 iso
make check
```

源码默认缓存到 `dl/`。产物位于 `out/release/`，包括 `diskBack.iso`、`SHA256SUMS`、构建清单和实际生效的配置。需要并行维护多个构建时，各次调用使用独立的 `OUT`。

默认源码内核使用 XZ 压缩，内建 AHCI、ATA PIIX、NVMe、Intel VMD、USB 大容量存储与 UAS、VirtIO、常见有线网卡，以及本地和网络文件系统驱动。精简配置裁剪了其他旧式 PATA 控制器和专用存储控制器，也移除了 FC/FCoE、iSCSI 卸载、NVMe target、USB 转串口和旧显卡专用 framebuffer 驱动。

临时使用已有的 `tmp/bz7x2.5` 时，设置 `KERNEL_IMAGE`。工具链的 UAPI 头文件来自 `dl/linux/` 中已缓存并经过校验的 Linux 7.2.5 归档。ISO 打包时直接使用指定的内核文件。此模式使用 `out/buildroot-prebuilt/`，默认生成 `out/release/diskBack-prebuilt-kernel.iso`。

```bash
make KERNEL_IMAGE=tmp/bz7x2.5 download
make KERNEL_IMAGE=tmp/bz7x2.5 OFFLINE=1 iso
```

源码构建的内核支持 XZ initramfs 和 x86 过滤器时，ISO 自动使用 XZ。预编译内核默认使用 LZMA。已确认预编译内核支持这两个选项时，可以设置 `INITRAMFS_COMPRESSION=xz`。需要强制使用 LZMA 时，可以设置 `INITRAMFS_COMPRESSION=lzma`。

| 入口 | 用途 |
| --- | --- |
| `make download` | 获取 `sources.lock` 中的外部输入和 Buildroot 所选包的源码。 |
| `make defconfig`、`make menuconfig` | 加载仓库配置或交互修改当前输出目录中的配置。源码锁、工具链、架构或全局包选择变更时使用新的 `OUT`。 |
| `make build` | 编译内核及用户态，检查 newc 归档、命令入口和 ELF 链接依赖。 |
| `make iso` | 编译并组装双启动 ISO。可用 `BIOS_ONLY=1` 生成显式标记的 BIOS 调试镜像。 |
| `make check` | 检查 El Torito 和 EFI 内容，通过 QEMU 验证启动菜单、实际备份恢复以及 DHCP 和静态联网。 |
| `make check KERNEL_HARDWARE=1` | 额外验证 AHCI、NVMe、VirtIO-SCSI、USB 大容量存储和 UAS 的驱动绑定及虚拟磁盘读写。需要待测 ISO 的内核启用这些驱动。 |
| `make check-storage LEGACY_ISO=/绝对路径/legacy.iso` | 在旧环境生成备份样本，再由 diskBack 恢复。 |
| `make legal-info` | 收集 Buildroot 和额外锁定源码的发布材料。 |

使用 `make iso LEGACY=/绝对路径/legacy/bootcd/isolinux` 可在迁移联调时使用经过哈希校验的旧 EFI 程序和 Memtest，输出名带 `-migration`。默认的 ISOLINUX 与用户态仍由源码构建。原生调试环境可显式指定 `ISO_TOOL=genisoimage`。CI 的可复现构建使用 xorriso、固定 FAT 生成时间和两个干净的离线工作区。

Git 输入固定到完整提交。下载后用 Git 验证对象并导出源码 tar，导出 tar 的 SHA-256 写入构建清单。Linux 归档按 kernel.org 的 SHA-256 校验。普通程序和库由同一套 Buildroot 工具链生成。`diskback-main` 包安装 dbak 启动、菜单和备份恢复脚本，板级 overlay 提供系统配置。控制台默认使用 Linux 内核内置的美式键盘布局。BNX2、BNX2X 固件由 Buildroot 的 linux-firmware 配方安装。

磁盘镜像的备份和恢复支持 Zstd、XZ（LZMA2）和未压缩数据，默认使用 Zstd 第 3 级。选择 XZ 时，默认使用第 3 级，可在压缩选项中选择 0–9 级，压缩线程数由 XZ 自动选择。恢复 RAW 或 NTFS 镜像时请选择对应的压缩格式。Btrfs 恢复自动识别镜像格式。GZip 和 LZO 磁盘镜像需要先转换为支持的格式。分区表备份使用 `.tar.gz`。

压缩备份显示实时压缩率，按压缩输出字节数除以原始输入字节数计算。压缩器的缓冲会使实时值波动，完成后显示最终值。FSArchiver 按归档中的文件数据块计算。

## 网络共享联调

QEMU 回归使用一次性虚拟磁盘，包含 RAW、NTFS、Partclone、FSArchiver、DHCP 和静态地址测试。共享服务联调可在隔离测试机运行 `scripts/check-shares.sh`。

在 FTP、SMB、SSHFS 和 NFS 的测试路径准备内容为 `diskBack network fixture` 加换行符的 `diskback-net-test.txt`。在 diskBack 测试机设置 `FTP_HOST`、`FTP_FILE`、`CIFS_SHARE`、`SSHFS_SHARE`、`NFS_SHARE`，然后执行 `check-shares.sh shares`。SSHFS 使用测试机已配置的 SSH 密钥和已知主机记录。FTP 可指定 `FTP_USER`、`FTP_PASSWORD`，SMB 和 NFS 可分别通过 `CIFS_OPTIONS`、`NFS_OPTIONS` 指定挂载选项。

UDPcast 在同一隔离网段的两台 diskBack 测试机运行。在接收机执行 `check-shares.sh udp-receive eth0`，在发送机执行 `check-shares.sh udp-send eth0`。按实际测试网卡调整接口名。
