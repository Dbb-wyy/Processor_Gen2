# M02.10 系统架构评审 · Processor_gen2

**结论：系统边界通过，允许开展 M03 规格设计。** 功能 RTL、调试实物链路和整机时序均未验收。已确认范围见[架构规格](architecture.md)，实现顺序见[路线](roadmap.md)。以下跨模块处理规则为本次评审建议，M03 通过逐拍设计确认。

## 系统边界

```text
CPU IF  ── I 译码 ── Boot ROM 取指口 / 主 RAM A
CPU MEM ── D 译码 ┬─ Boot ROM 数据读口 / Boot RAM
                  ├─ B 口仲裁 ← DMA、暂停态调试访存
                  └─ AXI4-Lite → APB4 桥 → 普通外设及 PLIC
DMA ↔ 外设 FIFO 独立握手      PLIC → MEIP，MTIMER → MTIP，MSIP → MSIP
FT232HL → FPGA USER → DTM ↔ DMI CDC ↔ DM → 核控制、寄存器、B 口仲裁
```

## 关键冲突与可执行验收条件

| 边界 | 推荐处理与通过条件 | 验证阶段 |
|---|---|---|
| 复位 PC 为零，预载应用位于 0x10000000 | M06/M07 在 Boot ROM 放最小跳板。检查复位首取 0，第二阶段进入主 RAM 的启动代码。JTAG 直接加载时暂停后设置 PC，恢复时不能再次复位 | M06–07 |
| Boot ROM 同时取指和读常量 | 提供两个同步读口。D 侧同时可读写 4 KiB Boot RAM，禁止从此处取指。测试同拍读取不同 ROM 字及边界 | M05 |
| 同步取指返回时发生重定向 | 第 n 拍接收 A，第 n+1 拍返回 A 时若跳转则丢弃旧响应；新目标请求与返回分开计数。暂停保持待用数据，禁止重复提交 | M03、M06 |
| 主 RAM 取指与写同字 | 同字写获准时延后或重取冲突的 IF 请求，禁止消费碰撞值。DMA 缓冲由软件独占管理，禁止与执行代码重叠。装载后排空写入并刷新取指状态，M03 定 Zifencei | M05–09 |
| DMA、CPU、调试争用 B 口 | 运行时 CPU 与 DMA 轮询，记录读响应所属方。停核调试先等待在途操作结束，暂停 DMA 后再授予调试口。测试连续争用、错误地址及暂停恢复。禁止全局关钟 | M05、M08 |
| UART 写等待期间遇到中断或暂停 | 禁止推测性 MMIO。AXI 地址与数据可先后到达，APB 等待期间保持请求，成功完成仅入队一次，写响应被阻塞时不重发。外设不得依赖被冻结的单元才能解除等待，满 FIFO 采用明确错误或有界等待。退休后再接收中断 | M05–08 |
| PLIC 32 源与 4 KiB 外设窗口 | 独立解码 0x31xxxxxx，桥保留完整偏移。ID 0 保留，ID 32 使用第二个 pending 和 enable 字的 bit0。校验 31、32 同挂起与领取、完成。Claim 读取有副作用，禁止监视窗口轮询 | M05、M08 |
| JTAG 暂停与外设冻结 | 保留系统时钟。计时器、看门狗按策略冻结。SPI 完成安全边界再暂停，UART 可继续接收并报告溢出。SD 事务超时后重试或重新初始化。单步 Store 只写一次，断点命中不提交目标指令 | M06–10 |
| 复位域交叉 | SoC 调试复位保留 DM 通信，纯 CPU 复位前处理未决总线事务和 DMA，系统重启清空旧响应。复位原因跨软复位保留。验证 TCK 停止、单侧复位及失锁恢复无虚假请求 | M04–08 |
| 串口、Flash、SD、Shell 切换应用 | Bootloader 使用独立启动栈及轮询驱动。切换前关闭文件并停止 DMA，启动目标须跨重启保留。校验镜像长度、回绕、入口和 CRC，失败进入 UART 恢复。Flash 写前确认器件、擦除边界和配置区保护 | M09–10 |

## 资源和可靠性风险

- 目标器件 xc7a35tfgg484-2。主 RAM 原型独立综合 32 块，Boot ROM 与 Boot RAM 预算 4+1，合计 37/50。若调试使用一块则剩 12 块，尚未扣 FIFO 和 ILA。按 85% 规划上限最多 42 块。先核对正式双读 ROM、字节使能 RAM、实际调试采样深度。
- LUT 粗估高端 18100 超出 70% 规划值 14560，32 源 PLIC 与最终 ISA 也可能改变预算。M05/06/08 分层综合，比较 DEBUG_EN 两版及总线旁路，优先查仲裁、译码扇出、长组合路径和触发器比较器。100 MHz 以实现后约束覆盖、建立保持时序和实板回归为准。
- 16 KiB 启动代码和 4 KiB 工作区并未完成链接验证。M03 确定 ABI、启动段和栈约束。M04 补齐 memcpy 等运行库，链接脚本分别断言启动区与主 RAM 上限。独立测量任务栈、堆及 DMA 缓冲，FreeRTOS 堆内分配的栈不得重复计入。
- 引脚表已覆盖 UART、LED、按键和 SD。M05 前复查板卡版本、I/O 电压、PWM/扩展接口管脚复用、QSPI 配置时钟原语及复位期间片选。冻结 DMA 后外部设备仍在运行，板测需覆盖串口溢出及拔卡恢复。

## M04 前置调试验证计划

1. M04.1 在独立小工程中用 BSCANE2 实现固定识别值和可读写测试寄存器，选择与 Debug Hub 不冲突的 USER 链。记录实际 VID/PID、链路和 TCK。保留原生配置功能。
2. M04.2 Vivado 释放硬件目标，OpenOCD 读回 0x12345678，交替写入并回读 0x55555555、0xAAAAAAAA，退出后用 Vivado 再下载。失败时分别检查 USB 权限、链号和时钟。独立 GPIO 后端作为备选。
3. M04.3 用最小 DTM 与模拟 DMI 目标验证 OpenOCD 访问、异步握手、busy、复位。原始扫描测试只证明传输链路。完整 GDB 验收在集成 CPU 后进行。

## 复查与证据

- 运行 `python3 tools/gen_soc.py` 更新三份输出，运行 `sh tools/check_soc.sh` 检查同步、地址/IRQ 冲突、Verilator 包导入和 RV32I 头文件编译。依赖 Python 3、PyYAML、Verilator、RISC-V GCC。检查未覆盖 RTL 行为。
- PLIC 偏移依据 [RISC-V PLIC Memory Map](https://docs.riscv.org/reference/plic/plic-memory-map.html)。调试传输参考 [OpenOCD RISC-V commands](https://openocd.org/doc-release/html/Architecture-and-Core-Commands.html)。调试规范版本和命令支持集留给 M03 核定。
