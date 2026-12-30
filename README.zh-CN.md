# Processor_gen2

[English](README.md) · **简体中文**

面向 Xilinx Artix-7 XC7A35T 的五级流水线 RISC-V SoC，使用 SystemVerilog 实现。处理器可以运行 GCC 编译的裸机 C 程序，项目还提供了 FreeRTOS 移植、SD 卡引导程序和串口 Shell。

我想通过这个项目探索 AI 能在多大程度上加快复杂 RTL 系统的设计、集成与验证，并在把整套系统做出来的过程中逐步学习处理器设计。

**V1.0 基线** · M13.1.5 标准版（`DEBUG=1`）已通过达芬奇 Lite 的 **100 MHz** 布线后时序检查。一次性启动选择、UART 引导、SD Shell 和应用、Flash 应用槽及 JTAG 加载 RAM 已通过实板检查。配置 Flash 固化和从 Flash 重载均已通过。断电重启后，未重新下载位流即可通过 JTAG 单步调试。一次完整的 `make test` 通过全部 37 项。[实板验收与证据](docs/bringup/m13-1-5-reset.md)

[快速开始](#快速开始) · [系统设计](#系统设计) · [验证结果](#验证结果) · [地址映射](docs/memory-map.md)

## 快速开始

在 Linux 下进入仓库根目录，即可运行 CPU 回归测试。需要 Python 3.9+、PyYAML、Verilator、Make、C++ 编译器，以及支持 RV32 的 RISC-V 裸机 GCC 工具链和 Binutils。此步骤无需开发板或 Vivado。

```sh
# 如果工具链前缀不同，请修改 CROSS_COMPILE
export CROSS_COMPILE=riscv64-unknown-elf-
make test-core ISA=machine
```

脚本会编译固件、仿真五级流水线核，并将执行记录与 [Python 指令参考模型](verification/core/reference.py) 逐条比对。通过时会在 Make 汇总前看到以下结果。

```text
PASS: 152 runs, 14644 trace events compared
```

## 开发板快速操作

标准版在同一条 JTAG 链上提供 CPU 调试和原生 FPGA 配置。`DEBUG=0` 用于对照实验。使用串口终端前，请为 Make 所用的 Python 安装 pyserial。运行标准版时，在仓库根目录执行 `make select APP=interactive`，然后用 `make dev` 下载到易失 RAM 并连接串口。Ctrl+] 退出终端，`make monitor` 可重新连接。`make flash-sd` 更新卡上的 `APP.BIN`，`make flash-shell` 更新 `BOOT.BIN`。`make program` 将 FPGA 位流临时加载到 SRAM。[RV Shell 使用指南](docs/guides/rv-shell.md) · [电脑与板卡的命令边界](docs/guides/host-shell.md)

位流支持 G2R1 时，`make reset MODE=shell` 可一次性启动 SD Shell。显式指定 SD 或 Flash 启动失败时，板上进入 UART 引导程序，命令返回失败。`make test` 运行离线回归。**`make test-board` 会复位实板处理器**，默认检查成功后停在 UART 引导程序。SD、Flash 和 RAM 应用检查需显式启用。[启动模式与实板检查](docs/bringup/m13-1-5-reset.md)

## 系统设计

CPU 直接从片上存储器执行程序，取指和数据访问各用一个端口。访问外设时，请求经 AXI4-Lite 到 APB4 的桥接模块送达外设。DMA 和调试模块通过仲裁器共享主 RAM 的访问通路。

| 子系统 | 实现 |
| --- | --- |
| [CPU](rtl/core/core32.sv) | 单发射、顺序执行的 RV32IMC_Zicsr_Zifencei 五级核，支持数据前递、冒险检测和机器模式陷阱处理 |
| [存储与互连](rtl/bus/fabric.sv) | 16 KiB 启动 ROM、4 KiB 启动 RAM、128 KiB 主 RAM，无缓存 |
| [外设](rtl/peripherals/) | UART、SPI、I²C、GPIO、两路通用定时器、四路 PWM、看门狗、机器定时器和 32 源 PLIC |
| [DMA](rtl/peripherals/dma8.sv) | 共八个通道，六个用于 UART、SPI 和 I²C 的收发，另两个预留扩展 |
| [调试](rtl/debug/) | 可选 JTAG 调试，通过 BSCANE2 USER2/USER3 接入，支持停核、单步、断点和内存访问 |
| [FPGA 顶层](rtl/platform/davinci_soc.sv) | 正点原子达芬奇 Lite，XC7A35T-FGG484-2，50 MHz 晶振经 MMCM 倍频至 100 MHz |

### 从复位到 Shell

正常上电后，[Boot ROM](software/boot/sd_boot.c) 在 FAT32 格式的 SD 卡中寻找 `BOOT.BIN`，校验通过后跳转到 RAM 执行。SD 启动失败时，标准版先尝试 Flash 地址 `0x400000` 的只读应用槽，再回退到 [UART 引导程序](software/boot/uart.c)。

在 [FreeRTOS Shell](software/rtos/shell.c) 中输入 `put hello` 可写入 `NOTE.TXT`，用 `get` 读回内容，用 `boot` 触发软件复位并启动卡根目录的 `APP.BIN`。interactive 示例响应 Ctrl+C，通过软件复位返回 Shell。Shell 和应用轮流使用同一块 RAM。[系统实板验收](docs/bringup/m12-system.md) · [文件系统测试](tools/flow/soc.py)

## 验证结果

| 验证范围 | 已通过的项目 |
| --- | --- |
| [开发板实测](docs/bringup/m12-cpu.md) | 50 MHz 按键复位与串口恢复，100 MHz CPU 自检、三类中断、UART 连续 1000 行比对和原生 JTAG 复下载 |
| [标准版与主机工具](docs/bringup/m13-standard.md) | GDB 硬件断点、JTAG 加载 RAM 和串口终端交互 |
| [一次性启动与配置 Flash](docs/bringup/m13-1-5-reset.md) | SRAM 临时位流通过六项实板检查，配置 Flash 写入、整片读回校验和重载至 SD Shell 通过 |
| [SoC 仿真](docs/verification/m10-offline.md) | UART 与 SPI DMA 并发、SDHC 和 Flash 模型、FAT32、FreeRTOS 调度，以及通过仿真 TAP 进行 OpenOCD/GDB 联调 |
| [整机验证](docs/verification/m11-simulation.md) | Verilator 和 XSim 交叉验证前递与外设并发。板级 XSim 覆盖 MMCM 重锁及 UART 回退。调试开关两种配置均通过布线后时序检查 |

### 100 MHz 下的 FPGA 资源占用

下表为 Vivado 2025.2.1 的整机布线结果。WNS 和 WHS 分别表示最差建立时间余量和最差保持时间余量。

| 调试功能 | LUT | FF | BRAM36 | DSP48E1 | WNS | WHS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 开启（M13.1.5） | 7,147 | 4,363 | 37 | 4 | +0.033 ns | +0.081 ns |
| 关闭（M13） | 6,067 | 3,722 | 37 | 4 | +0.209 ns | +0.035 ns |

调试版的建立时间余量为 33 ps。修改 RTL、约束或更换 Vivado 版本后，需要重新验证时序。

## 复现完整构建

在仓库根目录运行 GNU Make。用 `make help` 查看常用命令，用 `make list` 查看所有目标。仓库根目录的 Vivado 工程仍为初始工程，可重建产物位于 `build/`。发布包和验收记录放在 `artifacts/`，硬件备份放在 `backups/`。详见[构建目录与归档](docs/verification/m13-2-build.md)。

完整回归还需要 C 编译器、支持 `remote_bitbang` 的 OpenOCD、`gdb-multiarch` 和 `mkfs.fat`。请同时安装 pyserial 和 `tclsh`。缺少其中一项时，对应的伪终端测试或 Tcl 复位检查会跳过，`make doctor` 和 `make test` 仍可能通过。运行 XSim 和 FPGA 实现前，请加载 Vivado 环境。以下两份外部源码未随仓库分发，请根据本机安装位置设置路径。

```sh
export FREERTOS_KERNEL=/path/to/FreeRTOS/Source  # Kernel V10.3.1
export XILFFS_SRC=/path/to/xilffs_v5_5/src       # FatFs R0.15a

make doctor             # 检查主要工具和外部源码
make test               # 运行全部自带功能回归，包含双仿真器和仿真 GDB
make impl DEBUG=both    # 两种调试配置的综合、布局布线及报告检查
```

以上命令均无需开发板，不会向 FPGA 下载位流或写入 Flash。详细说明见[依赖与复现步骤](docs/verification/m10-offline.md)和[时序与 CDC 检查](docs/verification/m11-simulation.md)。

只测某个模块时，可以运行 `make test-dma`、`make test-dual` 或 `make test-soc`。只构建普通版位流时，运行 `make bit DEBUG=0`。构建和测试目标的 JSON 报告保存在 `build/reports/regression/`，详见[工具指南和旧命令对照表](tools/README.md)。

## 阅读与修改源码

[文档导航](docs/README.md) · [构建与验证工具](tools/README.md)

- 从 [io_soc.sv](rtl/soc/io_soc.sv) 入手，了解 CPU、外设、存储器和调试模块之间的连接。
- 查看 [C 程序示例](software/examples/)、[板级支持包](software/bsp/)和[测试平台](verification/)。
- 修改地址映射时，编辑 [config/soc.yaml](config/soc.yaml)，运行 `python3 tools/gen_soc.py`，将生成的 SystemVerilog 包、C 头文件和地址表一并提交。
- [架构设计记录](docs/architecture.md)和[工程路线](docs/roadmap.md)收录了设计决策及 V1.0 基线。
