# M03.10 · Processor_gen2 v1.0 架构冻结与开工清单

2026-12-17 · 冻结对象为 CPU 微架构、软件入口和 SoC 边界。M03.5 由用户确认，M03.6–9 按授权采用工程推荐值。通过后转 M04.1。冻结不代表功能、时序或实板验收通过。

| 基线 | 具体验收入口 |
|---|---|
| [ISA 与 ABI](m03-isa.md)、[接口](m03-interfaces.md) | GCC 生成 ELF 与反汇编，valid/ready 正负例 |
| [流水](m03-pipeline.md)、[取指](m03-frontend.md)、[译码](m03-decode.md) | 同步读、双字槽、RVC、双读单写、WB 旁路 |
| [执行](m03-execution.md)、[控制](m03-control.md) | DSP 推断、逐位除法、暂停、重定向与副作用 |
| [机器态](m03-machine.md)、[调试](m03-debug.md) | CSR、精确陷阱、C2、退休追踪、调试链 |
| [SoC 映射](memory-map.md)、[系统风险](m02-review.md) | 唯一地址源 config/soc.yaml，运行中不执行 DMA 所有的缓冲区 |

## 软件入口与内存

- 复位从 0 开始，Boot ROM 16 KiB 放启动、代码、常量和初始化数据的装载副本，Boot RAM 4 KiB 放运行数据、BSS、栈。M06–07 预装应用，ROM 跳板到 0x10000000。最终 Bootloader 校验入口半字对齐且位于已装入的可执行段，检查长度和加法溢出，等待写完成后 FENCE.I 再跳转。调试加载先停核，设 dpc 后恢复。
- 应用从 0x10000000 链接，主 RAM 顶端 0x10020000。小端 ILP32，栈向下、16 字节对齐。两个入口独立关中断、设 sp、禁止松弛地初始化 gp、安装 mtvec、按需复制 data、清零 bss、初始化运行库后调用 main。返回进入受控停机循环。无宿主系统调用。M04 提供 memcpy、memset、memmove、memcmp 和所需 libgcc 支持。
- 链接时核对所有加载段、运行段和保留空间。首轮探针预留 Boot 栈 1 KiB、应用栈 2 KiB，仅用于检查边界。最终按栈高水位、堆和 DMA 区复核。FreeRTOS 任务栈按实际分配位置计一次。镜像和文件系统格式在 M09 冻结。

## 可复查证据与边界

运行 `sh tools/check_m03.sh`。七项离线检查包括映射生成、ISA 工具链、总线协议模型、同步 BRAM 行为模型、乘法样例、链接探针、OpenOCD 虚拟适配器配置。链接探针对 boot/app 各验证一个正常和一个栈冲突样本，不执行镜像。另运行 `sh tools/check_mul_ooc.sh`，资源见 M03.6。没有真实 CPU 指令提交、整机综合或上板结果。

实现时允许调整物理资源映射、内部寄存位置与等待拍数，变更后更新逐拍案例并回归。涉及软件可见语义、五级结构、地址、调试能力、外设范围或时钟目标的变更重新评审。APB 位域、管脚约束及下载协议分别随模块实施，不在本次冻结中声称已验证。

## 下一项 M04.1

1. 独立构建 BSCANE2 USER2 小工程，仿真验证 Capture、Shift、Update、复位和链未选中时不写入。用批处理重建，保留主工程。
2. 按 [M02 调试计划](m02-review.md) 实测板载 FT232HL，记录 VID/PID、IR/DR、TCK 和重复读写。先验证原生下载，再释放 Vivado 目标，由 OpenOCD 扫描，最后交还 Vivado 复下载。
3. M04.3 替换为双 USER 寄存器与模拟 DMI，测 busy、复位和跨域。2026-12-19 已完成 [M04.1–2 实板验证](m04-bscan.md)。正式 CPU 功能 RTL 仍须先通过 M04.1–3 实物门槛。
