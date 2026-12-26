# Processor_gen2

[English](README.md) · **简体中文**

面向 Xilinx Artix-7 XC7A35T 的五级流水线 RISC-V SoC，使用 SystemVerilog 实现。处理器可以运行 GCC 编译的裸机 C 程序，项目还提供了 FreeRTOS 移植、SD 卡引导程序和串口 Shell。

我想通过这个项目探索 AI 能在多大程度上加快复杂 RTL 系统的设计、集成与验证，并在把整套系统做出来的过程中逐步学习处理器设计。

**当前状态** · 标准版已通过 Vivado **100 MHz** 布线后时序检查。[达芬奇 Lite 实板验收](docs/bringup/m13-standard.md)覆盖 Flash 启动、JTAG 加载 RAM、GDB 硬件断点与串口交互。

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

已配置标准版时，在仓库根目录运行 `make select APP=interactive`，然后用 `make dev` 下载到 RAM 并连接串口。Ctrl+] 退出终端。`make monitor` 只连接串口，`make flash-sd` 才会更新卡上应用。详见[命令边界](docs/guides/host-shell.md)和[工具指南](tools/README.md)。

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

[RV Shell 使用指南](docs/guides/rv-shell.md)涵盖串口连接、目录操作、应用启动、备份文件与常见问题。

标准版默认保留 CPU 调试接口，DEBUG=0 仅用于实验。复位后，[Boot ROM](software/boot/sd_boot.c) 在 FAT32 格式的 SD 卡中寻找 `BOOT.BIN`，校验通过后跳转到 RAM 执行。SD 启动失败时，标准版先尝试 Flash 上 0x400000 的应用，再回退到 [UART 引导程序](software/boot/uart.c)。

在仿真中，可以通过 [FreeRTOS Shell](software/rtos/shell.c) 输入 `put hello` 写入文件，用 `get` 读回内容，再用 `boot` 触发软件复位，切换到 `APP.BIN`。[文件系统测试](tools/flow/soc.py) 使用 SD 卡模型验证了这一过程。

## 验证结果

| 验证范围 | 已通过的项目 |
| --- | --- |
| [开发板实测](docs/bringup/m12-cpu.md) | 50 MHz 按键复位与串口恢复，100 MHz CPU 自检、三类中断、UART 连续 1000 行比对和原生 JTAG 复下载 |
| [SoC 仿真](docs/verification/m10-offline.md) | UART 与 SPI DMA 并发、SDHC 和 Flash 模型、FAT32、FreeRTOS 调度，以及通过仿真 TAP 进行 OpenOCD/GDB 联调 |
| [整机验证](docs/verification/m11-simulation.md) | Verilator 和 XSim 交叉验证前递与外设并发。板级 XSim 覆盖 MMCM 重锁及 UART 回退。调试开关两种配置均通过布线后时序检查 |

### 100 MHz 下的 FPGA 资源占用

下表为 Vivado 2025.2.1 的整机布线结果。WNS 和 WHS 分别表示最差建立时间余量和最差保持时间余量。

| 调试功能 | LUT | FF | BRAM36 | DSP48E1 | WNS | WHS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 开启 | 7,040 | 4,357 | 37 | 4 | +0.034 ns | +0.035 ns |
| 关闭 | 6,067 | 3,722 | 37 | 4 | +0.209 ns | +0.035 ns |

调试版的建立时间余量只有 34 ps。修改 RTL、约束或更换 Vivado 版本后，需要重新验证时序。

## 复现完整构建

在仓库根目录运行 GNU Make。用 `make help` 查看常用命令，用 `make list` 查看所有目标。仓库根目录的 Vivado 工程仍为初始工程，生成文件位于 `build/`。

完整回归还需要支持 `remote_bitbang` 的 OpenOCD、`gdb-multiarch` 和 `mkfs.fat`。运行 XSim 和 FPGA 实现前，请加载 Vivado 环境。以下两份外部源码未随仓库分发，请根据本机安装位置设置路径。

```sh
export FREERTOS_KERNEL=/path/to/FreeRTOS/Source  # Kernel V10.3.1
export XILFFS_SRC=/path/to/xilffs_v5_5/src       # FatFs R0.15a

make doctor             # 检查完整回归所需的工具和外部源码
make test               # 运行全部自带功能回归，包含双仿真器和仿真 GDB
make impl DEBUG=both    # 两种调试配置的综合、布局布线及报告检查
```

以上命令均无需开发板，不会向 FPGA 下载位流或写入 Flash。详细说明见[依赖与复现步骤](docs/verification/m10-offline.md)和[时序与 CDC 检查](docs/verification/m11-simulation.md)。

只测某个模块时，可以运行 `make test-dma`、`make test-dual` 或 `make test-soc`。只构建普通版位流时，运行 `make bit DEBUG=0`。每个目标的结果保存在 `build/reports/`，详见[工具指南和旧命令对照表](tools/README.md)。

## 阅读与修改源码

[文档导航](docs/README.md) · [构建与验证工具](tools/README.md)

- 从 [io_soc.sv](rtl/soc/io_soc.sv) 入手，了解 CPU、外设、存储器和调试模块之间的连接。
- 查看 [C 程序示例](software/examples/)、[板级支持包](software/bsp/)和[测试平台](verification/)。
- 修改地址映射时，编辑 [config/soc.yaml](config/soc.yaml)，运行 `python3 tools/gen_soc.py`，将生成的 SystemVerilog 包、C 头文件和地址表一并提交。
- [架构设计记录](docs/architecture.md)和[工程路线](docs/roadmap.md)收录了设计决策与待完成的实板验证项目。
