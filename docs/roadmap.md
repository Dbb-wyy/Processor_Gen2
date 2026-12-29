# Processor_gen2 工程路线与验收

V1.0 的冻结基线采用达芬奇 Lite 上的 M13.1.5 标准版（`DEBUG=1`，100 MHz）。已通过布线后时序、SRAM 位流实板验收、配置 Flash 固化和 Flash 重载。物理掉电冷启动、冷启动后 JTAG 单步和完整离线回归（37/37）均已通过。2026-12-27 冻结为 `V1.0`。[M13.1.5 验收记录](bringup/m13-1-5-reset.md)

| 里程碑 | 工作范围 | 通过条件 |
|---|---|---|
| 01 已确认 | 目标与平台 | 器件、时钟目标、自研边界、裸机和 FreeRTOS 目标明确 |
| 02 规格评审通过 | 系统架构 | 确定 CPU、存储和外设边界，启动流程、地址表、时钟复位和中断连接一致 |
| 03 规格已冻结 | ISA、微架构与软件约定 | 确定指令、ABI、CSR、陷阱、各流水级职责、暂停与冲刷优先级，列出逐拍接口示例 |
| 04 基础验证通过 | 工程和验证基础 | 可重建工程、运行仿真、[生成裸机镜像](bringup/m04-firmware.md)，失败返回非零。实板调试传输见 [M04.1–2](bringup/m04-bscan.md) 和 [M04.3](bringup/m04-dtm.md) |
| 05 [独立验证通过](core/m05-fabric.md) | 存储和互连 | 独立验证双口并行、字节写、同址冲突策略、非法地址、慢外设等待及写一次语义，复核 BRAM 推断 |
| 06 [基线通过](core/m06-core.md) | RV32I 五级核 | 预装镜像取指，定向测试覆盖前递、停顿、分支冲刷、访存，比较指令提交结果与参考模型 |
| 07 [50 MHz 实板通过](bringup/m07-bringup.md) | SoC 最小可运行版本 | 接入 UART 和板级时钟复位，GCC 裸机启动、全局变量、栈、串口输出通过仿真并在 50 MHz 上板复现 |
| 08 [中断与 C 仿真通过](core/m08-irqs.md) | 扩展与中断 | 通过所选扩展、精确异常、机器定时器、外部中断及异常返回测试，验证错误路径无写入副作用 |
| 09 [UART 引导实板通过](bringup/m09-loader.md) | 独立引导与软件工具 | 串口下载两份不同镜像，无需重新生成位流。损坏镜像拒绝执行，复位可重新下载 |
| 10 [离线联调](verification/m10-offline.md) | FreeRTOS | 板上可观察抢占、延时唤醒、队列通信、中断与任务协作，记录压力测试时长和栈余量 |
| 11 [整机离线通过](verification/m11-simulation.md) | 收敛与发布 | 全量回归通过，检查约束覆盖和布线后建立、保持时序，100 MHz 上板复测，交付源码、脚本、报告和操作说明。125 MHz 单列为挑战 |
| 11.5 [工具链重构](verification/m11-5-toolchain.md) | 统一构建入口 | Make 调度、测试组合与结果报告、迁移核对、双配置位流生成 |
| 12 [整机实板通过](bringup/m12-system.md) | 实板集成验收 | 100 MHz CPU 与基础外设、SD/FAT32、UART 和 SPI DMA、板载 GDB、FreeRTOS、Flash 冷启动与原生 JTAG 复下载 |
| 13 [标准位流与主机命令通过](bringup/m13-standard.md) | 100 MHz 调试版成为默认配置 | 原生 FPGA 下载、CPU 调试与 GDB、配置 Flash 固化、SD Shell 和串口应用切换 |
| 13.1 Make 与 RV Shell 工作流完成 | 统一日常构建、部署和交互 | 使用 `select`、`dev`、`run`、`debug` 和 `monitor` 管理主机侧操作，经 JTAG 更新 SD 镜像，Shell 提供 FAT32 目录操作和 `boot`。[命令边界](guides/host-shell.md)与 [RV Shell 指南](guides/rv-shell.md) |
| 13.1.5 [一次性启动与实板检查](bringup/m13-1-5-reset.md) | G2R1 复位接口、板级报告、V1.0 标准位流 | SRAM 临时位流通过身份、UART、SD Shell、SD 应用、Flash 应用和 RAM 六项实测。配置 Flash 编程、整片读回和重载通过 |
| 13.2 [构建目录与归档完成](verification/m13-2-build.md) | 按功能整理构建产物，分开保存发布包、验收记录和硬件备份 | 离线回归 37/37 通过，100 MHz 标准位流的配置数据与 V1.0 一致。归档校验、防覆盖与清理保护通过，本轮未重新上板 |

M08–M10 的新增验收项包括 DMA 与 CPU 同时访存、UART 循环接收与 SPI0 读写并发、SD 扇区回读比对、Flash 与 SD 启动、文件写入后重新挂载校验、拔卡恢复和 Shell 切换应用。

每次交付记录命令、预期值、实际值和未测项，分别标记仿真、综合、布局布线及板测结果。

## V1.0 冻结范围

- CPU 与软件接口沿用 [M03 架构基线](design/m03-freeze.md)。单核、顺序执行的 RV32IMC_Zicsr_Zifencei 五级流水线运行机器模式，软件使用 ILP32，片上主 RAM 为 128 KiB。[SoC 地址与寄存器](memory-map.md)
- 标准位流通过 BSCANE2 USER2/USER3 接入 CPU 调试，原生 FPGA 配置继续可用。`make program` 临时配置 FPGA SRAM，`make run` 和 `make dev` 将应用装入易失 RAM。`DEBUG=0` 用于对照实验。
- 标准版正常上电依次尝试 SD `BOOT.BIN`、Flash `0x400000` 只读应用槽和 UART 引导。G2R1 可为一次 DMI 复位选择 `auto`、`shell`、`app`、`flash` 或 `uart`。显式选择的 SD 或 Flash 镜像失效时直接回退到 UART，同时向主机报告启动请求失败。Shell 的 `boot` 和 interactive 的 Ctrl+C 继续使用软件复位切换程序。
- Shell 与应用共用主 RAM。Shell 支持 FAT32 目录和 `NOTE.TXT` 读写，`boot` 加载卡根目录的 `APP.BIN`。`make flash-sd` 和 `make flash-shell` 分别更新卡上的 `APP.BIN` 和 `BOOT.BIN`。配置 Flash 是独立的固化流程。[主机和 Shell 命令边界](guides/host-shell.md)
- `make test` 为离线回归。`make test-board` 会复位处理器，默认检查 G2R1 身份和 UART 引导握手。SD、Flash 和 RAM 应用检查由 `BOARD_TRUST` 显式启用。[实板检查和报告](bringup/m13-1-5-reset.md)

M13.1.5 混合启动仿真覆盖双介质均有效时的 SD 优先和强制 Flash、SD 镜像损坏时的自动 Flash 回退，以及强制 Shell 失败时直接回到 UART。实板还验证了一次性模式被消费及 UART 超时后的单次恢复。配置 Flash 重载后通过 G2R1、UART 握手和 SD Shell `pwd` 检查。[启动与验收记录](bringup/m13-1-5-reset.md)

## M12.7–M12.11 系统实板验收

[系统验收记录](bringup/m12-system.md) 汇总了 SD 启动、FAT32、板载 GDB、FreeRTOS 和 Shell 压力测试。

## M12.6 DMA 与 EEPROM 补测

- CPU 读写主 RAM 时，UART RX 和 TX 两个 DMA 通道同时运行。检查字节序列、各通道进度和完成状态，以及 CPU 测试区的数据一致性。
- SPI 分别用 DMA 发送和接收 512 字节。用指定 GEN2 卡分区前的空白扇区完成写入、读回和恢复，验证恢复后的扇区内容。
- [M12.6 实板记录](bringup/m12-dma.md) 中的 UART 双通道与 CPU 并发检查、SPI 写入回读及原扇区恢复均已通过。
- DMA 补测通过 CH4/CH5 的 I²C 搬运、CH0 的 UART 循环接收以及越界错误中断和恢复。板级六个已连接通道均已跑通。
- AT24C64 单字节写入、读回、恢复原值和再次读回已通过。[系统验收记录](bringup/m12-system.md)

## 2026-12-26 SPI 和 I²C 实板验收

[M12.5](bringup/m12-storage.md) 已通过 AT24C64 读取、SDXC 的 SPI 初始化和重复扇区读取。

## 2026-12-26 基础外设实板验收

[M12.4](bringup/m12-io.md) 已通过 GPIO、SysCtrl、双定时器、四路 PWM 和 WDT 实测。SD 卡仅验证插拔检测。

## 2026-12-25 实板验收

[M12.1–M12.3](bringup/m12-cpu.md) 已通过 50 MHz 按键复位重载、100 MHz 普通版启动、原生 JTAG 复下载、CPU 自检与三类中断。

## 2026-12-23 整机离线验收（历史）

扩展顶层 io_soc 已接入 GPIO、SysCtrl、两组定时器、PWM、WDT、SPI、I²C、DMA、Flash 只读控制器和可选调试模块。已验证从 SD 启动 FreeRTOS Shell、读写文件、软件复位切换应用、Flash 模型引导和 GDB 仿真调试。[复现步骤、验收范围和时序记录](verification/m10-offline.md)。

[M11](verification/m11-simulation.md) 已完成双仿真器专项回归、MMCM 板级启动仿真、两版 100 MHz 布线、时序及 CDC 复核。后续处理实板、真实介质和调试联调。M09 的 UART 中断应用已经准备好，等待板测。没有修改开发板、配置 Flash 或原生 JTAG 设置。

## 2026-12-20 暂停点（历史）

| 项目 | 已验证的范围 | 后续工作 |
|---|---|---|
| 五级 CPU | RV32IMC_Zicsr_Zifencei、前递与停顿、精确异常、MRET、独立参考模型。完整机器模式核与互连 100 MHz 独立时序通过 | 补充整机压力和性能测试、静态分支优化对照 |
| 片上存储和互连 | 16 KiB ROM、4 KiB 启动 RAM、128 KiB 主 RAM，AXI4-Lite 到 APB4，DMA 和调试端口仲裁仿真 | 连接实际八通道 DMA，验证并发、循环传输和错误恢复 |
| 中断 | MSIP、MTIMER、32 源 PLIC，50/100 MHz 两种 C 程序仿真，三次 MRET 及 UART 输出 | 首先用 M09 串口上传新程序，让 UART RX 触发 PLIC ID 1，实测三类中断。现有 irq_smoke.c 依赖仿真源 ID 32，不能直接用于实板 |
| 串口引导 | [M09 记录与恢复命令](bringup/m09-loader.md)，实测两份 GCC 裸机程序、错误恢复与原生 JTAG 复下载 | 补实板按键复位重载。断电后先恢复 M09 SRAM 位流 |
| 其他外设和启动 | 地址窗口、IRQ 号已定义 | GPIO、SysCtrl、通用定时器与 PWM、SPI、I²C、看门狗、QSPI、SD 卡、FAT32 和断电启动。配置 Flash 写入须另行授权 |
| 调试与软件 | 独立 BSCAN、DTM 传输已实测，GCC 和裸机运行库可用 | CPU 调试模块、停核、单步、断点、寄存器和内存访问、OpenOCD/GDB 联调、FreeRTOS、Shell 与文件服务 |
| 交付 | 50 MHz 上板，100 MHz 为内部独立实现 | MMCM、完整系统 100 MHz 板级时序与上板、调试裁剪对比、长时间测试、整合工程与发布 |

仓库保留独立批处理脚本。主 XPR 仍是初始工程。build 目录按 Git 忽略规则存放本地生成物，换机可按各阶段脚本重建。

## 初期实现约束（历史）

M03 已确定接口与指令语义。M04 验证 BSCAN 链路。C2 的 CPU 侧集成已通过仿真，M11 已对比 DEBUG_EN 开关两种构建。

1. 单核、单发射、顺序五级。取指与数据各一路，先以每端口最多一笔待响应请求设计，允许当前响应与下笔接收同拍发生。
2. 本地同步 BRAM 连续访问。明确读请求采样沿、结果有效周期、跳转丢弃旧响应、数据等待期间 PC 和各级寄存器如何保持。外设写只在一次有效握手时产生副作用。
3. 按 M02.5 的外设集核对引脚和中断源，明确寄存器偏移、访问宽度、复位值和未映射地址行为。验证禁用 DMA 时 CPU 数据通路可独立工作。
4. 初期程序直接预装 BRAM 验证处理器。最终从 Boot ROM 启动，接收镜像、检查范围与完整性、同步取指并转交应用。验证 Flash 断电重启与 UART 恢复。
5. 定义可执行范围、只读区域和同址读写策略。评审取指与读常量并行、跳转遇到旧取指响应、UART 写等待遇到中断三个时序案例。
