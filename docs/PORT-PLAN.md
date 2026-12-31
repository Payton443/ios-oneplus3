# OnePlus 3 (A3000) 移植计划 — 以 ios-sailfish 为模板

目标：把 iOS 16.7.16（iPhone 8 / D20AP 用户态）跑在一加 3 上。模板是
[devilAPI/ios-sailfish](https://github.com/devilAPI/ios-sailfish)（Pixel 1，MSM8996），
两者同属 MSM8996 平台，绝大多数地址和驱动可直接复用。

## 为什么模板选 sailfish 而不是 sweet

| | ios-sweet（Redmi Note 10 Pro） | ios-sailfish（Pixel 1） | 一加 3 |
|---|---|---|---|
| SoC | SM7150（Cortex-A55/A76） | MSM8996（Kryo） | **MSM8996 v3（Kryo）** |
| GPU | Adreno 618 | Adreno 530 | **Adreno 530** |
| 内存 | 6 GB | 4 GB | **6 GB** |
| 身份 | iPhone X (D22AP) | iPhone 8 (D20AP) | 沿用 iPhone 8 (D20AP) |

一加 3 与 Pixel 1 的 GIC、UFS、定时器、CPU 拓扑、MDP/DSI 控制器完全相同，
只有内存大小、面板、触摸 IC、电量计、Wi-Fi 校准数据不同。

## 板级差异对照（来自 TWRP 下 dump 的 live FDT，见 `oneplus3-port/device-dump/`）

| 项目 | Pixel 1 (sailfish) | 一加 3 (A3000) | 状态 |
|---|---|---|---|
| 高端内存 | `0x1_00000000 + 0x7e550000` | `0x1_00000000 + 0xbd8c0000` | 已写入 `mkadt.py` |
| GICD / GICR | `0x9bc0000` / `0x9c00000`，stride `0x40000` | 相同（DT `interrupt-controller@09bc0000`） | 已写入 |
| 虚拟定时器 INTID | 27 | 27（DT PPI 11 + 16） | 已写入 |
| UFS 主机 | `0x624000 + 0x2500` | `0x624000 + 0x2500`（DT `ufshc@624000`） | 已写入 |
| CPU | 2×1.5936 + 2×2.1504 GHz，MPIDR 0/1/0x100/0x101 | 相同（DT `cpus/cpu@*`） | 已写入 |
| 启动 splash 帧缓冲 | `0xc0001000 + 0x31ff000` | `0x83401000 + 0x23ff000`（`cont_splash_mem`） | 已写入 `console.h` |
| pstore 日志区 | `0x83540000` | `0xac000000`（`ramoops_mem`，2 MiB） | 已写入 `pstore.c` |
| 面板 | 三星 AMOLED 1080×1920 命令模式 | 三星 AMOLED 1080×1920 命令模式（OP3 面板 IC 不同） | **待做**：DSI 初始化序列 |
| 触摸 | Synaptics RMI4 | Synaptics **s3320**（i2c-12 @0x20） | **待做**：总线/地址/中断 GPIO |
| 按键 | PMIC/TLMM | PMIC/TLMM（`gpio-keys`、`qpnp_pon`） | 预计可直接用，待验证 |
| 电量计 | PMI8994 | TI **bq27541**（i2c-6 @0x55）+ PMI8994 充电 | **待做**：电量计读数 |
| Wi-Fi | QCA6174 | QCA6174（`bt_qca6174`） | 驱动可复用；固件从本机 vendor 分区取 |
| 指纹 | 无 | FPC1020 | 不做（全系移植都未打通） |
| 摄像头 | 无 | IMX298 | 不做 |

## 里程碑

1. **M0 CI 跑通**：GitHub Actions `macos-14` 上构建 XNU（基线补丁，未改一行内核），拿到 `kernel.development.sweet`。
2. **M1 shim 点亮**：用一加 3 的 boot.img 打包 `--oneplus3` 的 ADT 与 stub payload，`fastboot boot` 后屏幕出现 `ONEPLUS3 SHIM` 字样，pstore 有日志。
3. **M2 XNU 启动**：kernel + 最小 ADT 跑到 `sweet_early` 日志；再依次过 UFS、HFS+ 根。
4. **M3 面板与触摸**：iOS 界面出图、能触摸。
5. **M4 外设**：Wi-Fi、电量计。

## 构建与验证环境

- 内核：GitHub Actions `macos-14`（Xcode 15.x），workflow 见 `.github/workflows/xnu.yml`。
- shim：本机/CI 用 `aarch64-linux-gnu-gcc` 或 `aarch64-elf-gcc`，`shim/build-oneplus3.sh`。
- 真机：`fastboot boot shim/out/oneplus3-boot.img`（临时引导，不写分区）；日志用 TWRP + `tools/sweet-log-pull.sh` 读。
- 风险：iOS 根镜像会写 `userdata`（清空安卓数据）；boot/recovery/modem/persist 不动，关键分区已备份到 `oneplus3-port/device-dump/partitions/`。
