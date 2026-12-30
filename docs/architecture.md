# Processor_gen2 设计决策记录

当前阶段见[工程路线与验收](roadmap.md)。以 AI 协作完成可复现、可验证、可上板的处理器为主。用户决定关键架构和范围，AI 提出方案、实施和验证，原理按需展开。

以下保留各轮设计决策。V1.0 已在达芬奇 Lite 上验收 100 MHz 标准版（`DEBUG=1`）。[M09 UART 引导](bringup/m09-loader.md)、[M12.9 FreeRTOS](bringup/m12-system.md#m129-freertos) 和 [M12.10 配置 Flash 冷启动](bringup/m12-system.md#m1210-配置-flash-与独立启动) 均已通过实板验证。现行启动顺序和一次性复位接口见 [M13.1.5](bringup/m13-1-5-reset.md)。

## 第一轮 · 已确认

- 面向正点原子达芬奇 Lite XC7A35T，当前 Vivado 工程选择 xc7a35tfgg484-2。用 SystemVerilog 实现五级流水线 RV32 SoC，运行 GCC 编译的裸机 C 程序，最终上板运行 FreeRTOS。
- 板载 50 MHz 输入，单系统时钟域。先在 50 MHz 验证，设计目标 100 MHz，挑战 125 MHz。手写 7 系列时钟原语封装和复位控制，按布局布线后的时序报告验收。
- 自主设计核心 RTL，避免预制功能 IP。优先推断 DSP、BRAM、进位链等专用资源，必要时显式例化并隔离器件相关实现。以降低 LUT 开销、提升实际性能为目标。
- 重要决策保留依据与可复查结果，兼顾工程化、SoC 应用与性能优化。

## M03 · 核心微架构

采用 [RV32IMC_Zicsr_Zifencei、ILP32 与机器模式](design/m03-isa.md)。[M03.2 核心接口](design/m03-interfaces.md)已确认。[M03.3 五级时序](design/m03-pipeline.md)和 [M03.4 取指与分支策略](design/m03-frontend.md)已确认，当前 RTL 顺序取指，由 EX 处理分支和跳转重定向。[M03.5 译码与寄存器堆](design/m03-decode.md)已确认。M03.6–9 的执行、冒险、机器态和调试决策见 [M03.10 冻结清单](design/m03-freeze.md)。

### 本机试编译记录

GCC 13.2.0，使用第一代 Test/test_C 下的 start.S、linker.ld 和原有裸机选项，将 -O0 改为 -Os。下表为 riscv64-unknown-elf-size 的 text 列，单位为字节，含只读数据。仅编译链接，未运行。

| 程序 | rv32i | rv32im_zicsr | rv32imc_zicsr |
|---|---:|---:|---:|
| test_board-bringup | 191 | 191 | 149 |
| test_narc_v1 | 616 | 244 | 196 |

test_bubble_uart 在上述三种配置下均缺少 memcpy。第二代裸机运行库需补齐编译器可能调用的基础内存函数。

## 第三轮 · 存储架构已选定

- 采用方案 C。CPU 分离取指和数据端口，共享 128 KiB 可执行片上主 RAM。同步双端口 BRAM 的 A 口只取指，B 口读写数据，支持四路字节写使能。第一版不实现 Cache，不接外部 DDR。
- 采用独立 Boot ROM 和 MMIO 外设通路，目标支持 UART 下载后执行。接口按本地获准后固定延迟、仲裁和外设可等待的混合方案起草，握手和暂停规则见 M03.2 和 M03.7。
- 容量与地址规划见 M02.7 和 M02.8。
- 方案选型时的探索性独立综合使用 32/50 块 RAMB36E1。后续 [M05 正式存储和互连 RTL](core/m05-fabric.md) 验证了字节写与同址冲突。整机时序与实板结果见 [V1.0 验收](bringup/m13-1-5-reset.md)。

## M02.3–M02.4 · 已选方案二

- CPU 使用自定义轻量级取指、数据接口。本地 Boot ROM 与主 BRAM 直接访问。数据端口经地址译码将外设访问送入自研 32 位 AXI4-Lite 主接口，再经自研 AXI4-Lite 到 APB4 桥接入外设。预留 AXI4-Lite 扩展位置。
- 正常构建经过两级协议，AXI4-Lite 层模块化并支持构建时旁路，以便对比资源与时延。握手时序、并发上限及错误映射待详细设计。
- 验证需覆盖写地址与数据先后到达、响应阻塞、APB 等待、错误返回，以及每笔有效写操作仅触发一次外设副作用。

## M02.5 · 已选 B 标准 MCU 型

- 基础集包含 UART0 TX/RX、GPIO、机器定时器、中断控制器、SysCtrl。完整交付另含两个通用定时器、共四路 PWM、SPI0、I²C0、看门狗。外设寄存器使用 APB4。
- 达芬奇 Lite 开发指南表 2.1.1 对应 UART RX/TX 为 T20/W21，LED0/1 为 AB21/AB22，KEY0/1 为 W9/Y9。I²C 可接板载 EEPROM，SPI 可接 SD 卡。
- 正式交付包含八通道 DMA，先独立验证 CPU 与外设，再接入 DMA。APB4 配置，数据经外设 FIFO 专用握手传输。CH0/1、2/3、4/5、6/7 分别对应 UART0、SPI0、I²C0、自定义扩展的 RX/TX。扩展通道未接时禁用。
- 主 RAM A 口专供 CPU 取指，B 口在 CPU 数据请求与 DMA 之间轮询仲裁。DMA 限于主 RAM，支持 8/16/32 位、普通及循环模式、地址递增、半程/完成/错误中断。通道四级优先级，同级轮询。暂缓内存间搬运。明确 FIFO 在 CPU 和 DMA 间的所有权切换。

## M02.6 · 自研标准 RISC-V PLIC

32 个外部中断源，单核 M 模式一个目标上下文，APB4 寄存器接口，输出接 MEIP。实现可编程优先级、挂起、使能、阈值与 Claim/Complete。ID 0 表示无请求。DMA 每通道独立中断。机器定时器直连 MTIP。看门狗超时直接复位。

## M02.7 · 已选 E3

- 16 KiB Boot ROM、4 KiB Boot RAM、128 KiB 统一主 RAM。预计占 37/50 块 BRAM36，启动代码需用链接结果复核。先通过预装程序验证，再实现 UART 下载与恢复、QSPI 固化、SD 卡 FAT32 只读启动。写配置 Flash 前核实芯片、配置镜像范围和擦除边界。
- 应用阶段由 FreeRTOS 文件服务任务管理 FatFs 读写、Shell、配置、日志、插拔检测和重新挂载。切换应用通过 Bootloader 重新加载。暂缓 exFAT、长文件名、动态链接和 SDIO。
- SPI0 读卡时 TX 提供 0xFF 时钟填充，CH2 接收数据。写卡时 CH3 发送数据并排空 RX，驱动检查写响应、等待卡解除忙状态。命令和数据阶段保持片选连续。启动路径支持轮询，不依赖 DMA 初始化。

## M02.8 · 已选 A，应用在主 RAM 中运行

- Bootloader 从 UART、QSPI Flash 或 SD 卡加载应用，校验后跳转到主 RAM。只允许从 Boot ROM 和主 RAM 取指。不实现 Cache 或 XIP，不预留专用 XIP 接口或地址窗口。
- 应用代码、只读数据、已初始化数据、BSS、堆栈及运行缓冲合计不得超过 128 KiB。链接阶段核对占用和栈堆预算，避免重复统计从堆分配的任务栈。Bootloader 检查镜像加载范围和入口，拒绝越界或地址回绕。

地址与 IRQ 分配已确认。[系统映射表](memory-map.md)由 [config/soc.yaml](../config/soc.yaml) 生成，当前覆盖区域、外设基址、中断号、UART 兼容寄存器和 PLIC 关键偏移。具体模块位域后续补入。

## M02.9 · 时钟、复位与 C2 调试已确认

- 系统同源时钟，单独隔离 JTAG TCK。手写 MMCM、BUFG、BSCANE2 封装。复位异步断言、分域同步释放。保留按键、上电、失锁、软件、看门狗和调试复位来源。CPU、SoC、调试复位分离。
- 板载 FT232HL → FPGA USER 链 → DTM → DMI 跨域握手 → 单核 DM。保留独立 GPIO JTAG 后端的替换边界，DEBUG_EN 可裁剪。Vivado 与 OpenOCD 分时使用下载器。CPU 侧提供提交追踪、性能计数和 ILA 信号预留。
- C2 验收包括 OpenOCD、GDB、VS Code、暂停恢复、寄存器与 PC 读写、主 RAM 访问及 ELF 加载、单步、软件断点、4 个硬件指令断点、外设冻结。C3 的数据监视点、后台访存及 FreeRTOS 任务感知留作扩展。
- 在 CPU 功能 RTL 开发前完成板载 BSCAN 和 OpenOCD 实物链路验证。板卡未连接时只记录离线验证结果。

## M02.10 · 系统规格评审

[评审记录与验收矩阵](design/m02-review.md)给出跨模块约束、待验证风险和 M03 输入。M03 已完成架构冻结，进度以工程路线为准。

## 唯一 JTAG 口的原生配置能力（硬性验收条件）

- 所有版本必须保留 Vivado 经板载下载器识别 XC7A35T、重新下载普通位流的能力，包括 CPU 卡死、系统时钟未启动和 DEBUG_EN=0。不得依赖 CPU 软件或自研调试器才能恢复下载。
- 仅使用 BSCANE2 的 USER2/USER3 接入自研逻辑，调试器不得发出 FPGA 配置、擦除或熔丝编程指令。禁止禁用 JTAG、写 eFUSE、改写下载器 EEPROM、启用限制重配置的安全选项。`make program` 只下载到 SRAM。配置 Flash 写入须另行评审并取得明确授权，首次写入和独立启动记录见 [M12.10](bringup/m12-system.md#m1210-配置-flash-与独立启动)。
- OpenOCD 和 Vivado 分时独占。每次更改 JTAG、调试复位、配置相关约束或位流选项，先审查脚本和配置，再做 Vivado 下载 → 调试访问 → 释放 → Vivado 重新识别和复下载，核对器件及 DONE=1。调试裁剪版用原生识别替代 USER 访问。复下载失败即停止后续编程，优先排查工具占用和连接，不尝试改安全设置或写 Flash。
- [M04.1–2](bringup/m04-bscan.md) 已实测单 USER2 路径，[M04.3](bringup/m04-dtm.md) 已实测 USER2/USER3 双链与模拟 DMI。[M12.8](bringup/m12-system.md#m128-openocd-和-gdb) 已在 100 MHz 整机上完成 GDB 调试和原生 JTAG 复下载。原语参考 [AMD UG953 BSCANE2](https://docs.amd.com/r/2025.1-English/ug953-vivado-7series-libraries/BSCANE2)。
