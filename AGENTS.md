# AGNETS.md - diskBack

diskBack 是一个基于 g4l 的备份系统磁盘的小型 Linux 系统。

## 仓库布局

```
Makefile                构建入口
sources.lock            锁定外部源码的提交或归档校验值
configs/                产品配置 dbak_x86_64_defconfig
package/                diskBack 维护的包（各含 Config.in 与 *.mk）
  diskback-main/        dbak 菜单、备份恢复流程与 BusyBox init
  diskback-tools/       自有 C 工具及随包 ms-sys、ntpclient
  diskback-partclone/   ext/Btrfs/FAT/exFAT/NTFS 的 Partclone 构建
  diskback-fsarchiver/  FSArchiver 归档构建及压缩率补丁
  diskback-testdisk/    恢复菜单使用的 TestDisk/PhotoRec 构建
target/x86_64/          内核与 BusyBox 配置、rootfs overlay、裁剪脚本、ISO 素材
patches/                上游补丁与内核、头文件归档校验值
scripts/                下载校验、引导器构建、ISO 打包与回归测试
doc/                    文档目录
```

## 命令

宿主依赖安装见 README.md。在 Ubuntu 24.04 上以普通用户运行；产物默认在 `out/release/`，源码缓存在 `dl/`。

```sh
make download                 # 下载锁定源码与 Buildroot 包源码
make OFFLINE=1 iso            # 离线构建 BIOS/UEFI 双启动 ISO
make check                    # 静态检查 + QEMU 启动、备份恢复、联网回归
make defconfig                # 加载 configs/dbak_x86_64_defconfig
make menuconfig               # 交互修改当前 OUT 的配置
make build                    # 编译内核与用户态并校验 rootfs
make iso                      # 编译并组装双启动 ISO
make check KERNEL_HARDWARE=1  # 追加 AHCI/NVMe/VirtIO-SCSI/USB/UAS 验证
make check-storage LEGACY_ISO=legacy.iso  # 用旧环境样本验证恢复
make legal-info               # 收集发布材料
```

单项自检可用 `make check-static`、`make check-tools`、`make check-backup`。常用变量：

```sh
OUT=/path/out           # 构建输出目录，默认 out/；并行构建各自指定
DL=/path/dl             # 源码缓存目录，默认 dl/
OFFLINE=1               # 只用缓存，禁止下载
KERNEL_IMAGE=...        # 使用预编译内核，产物名带 -prebuilt-kernel
BIOS_ONLY=1             # 只生成 BIOS 调试镜像
ISO_TOOL=genisoimage    # 指定 ISO 工具，默认 xorriso
LEGACY=...              # 使用旧版 EFI/Memtest 进行迁移联调
```

## 仓库约定
- git提交使用Conventional Commits（约定式提交）：
```
<type>(<scope>): <description>

feat(auth): add user login API
fix(ui): resolve button alignment issue
chore(build): update webpack config
docs(readme): add installation instructions
```