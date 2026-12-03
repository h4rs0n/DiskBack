# diskBack 源码构建

diskBack 是一个 x86-64 磁盘备份与恢复系统，源自[g4l](https://sourceforge.net/projects/g4l/)，感谢g4l作者。

## 构建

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

## 安装到U盘引导 
构建完成后在 `out/` 可以得到iso镜像，可以使用 [rufus](https://rufus.ie/en/) 安装到U盘启动。