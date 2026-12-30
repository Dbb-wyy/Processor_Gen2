# M08.4 · 中断外设和裸机 C 验证

`mini_soc.MACHINE=1` 选择五级 RV32IMC_Zicsr_Zifencei 核，使用现有 AXI4-Lite 到 APB4 桥接入机器定时器、软件中断、32 源 PLIC 和 UART TX。此处的 RV32I 默认配置仅指 M07 的早期板级顶层。V1.0 标准版使用 [io_soc](../../rtl/soc/io_soc.sv)，启用机器模式和中断。新增寄存器见[地址表](../memory-map.md)，软件和 RTL 常量由 config/soc.yaml 生成。

## 约定

- MTIMER 每微秒递增，CLK_HZ 须为整数 MHz。64 位 mtime 和 mtimecmp 分成高低两个字。复位后 mtime 为 0，比较值全 1。比较结果注册一拍后成为 MTIP。高低高重读和安全的分段比较值更新见 [irq_smoke.c](../../software/examples/irq_smoke.c)。写 mtime 当拍优先于递增。MSIP 只实现 bit0。
- 外部源已经同步到系统时钟，输入 sources[n−1] 对应 ID n。1 到 32 各有 3 位优先级，0 禁止领取，同级时较小 ID 优先。网关保留 pending，领取后至完成前阻止重复请求。仍然为高的源在完成后可再次置位。实际电平外设须先清源再完成。
- 接收通知要求源使能且优先级严格高于阈值。APB setup 拍采样候选集合，access 拍成功读取 Claim 时清除一个 pending 位。禁止调试窗口自动读取该寄存器。遵循 [PLIC Claim](https://docs.riscv.org/reference/plic/v1.0.0/plic-claims.html) 和 [Completion](https://docs.riscv.org/reference/plic/v1.0.0/plic-completion.html)，轮询领取不受阈值限制，未使能的完成 ID 被忽略。
- 寄存器按字访问。未定义地址、只读寄存器写和非完整写返回错误。ID 0 固定为 0。ID 32 使用第二个 Pending 和 Enable 字的 bit0。

## 复现

1. `make test-map` 校验地址表、SV 包和 C 头文件。
2. `make test-irq-units` 验证计时频率、进位、比较值、非法访问、软件中断、32 源同级仲裁、31/32 优先级、阈值、领取、完成和重触发。
3. `make test-irq` 用同一份 GCC 固件在 50 MHz 和 100 MHz 仿真。测试台在复位释放时给 ID 32 一个时钟周期的脉冲，软件依次触发 MSIP、设置 20 微秒期限并启用外部中断。检查所有提交 PC、三个原因码、三次 MRET 的精确返回、ID 32 各一次领取和完成，以及 UART 115200 8N1 的逐位输出 `IRQ PASS` 和 CRLF。两种配置均通过。
4. `make ooc-system ISA=irq_soc` 以 100 MHz 约束实现 mini_soc，32 路来源及输出经过测试壳寄存器，使用完整随机 ROM、RAM，报告见 build/fpga/ooc/system/irq_soc。此壳包含中断外设，但 DMA 和调试端口仍关闭，资源数不能和 M08.3 直接相减。实板时钟、引脚及真实外部中断源尚未验证。

Vivado 2025.2.1 实测，布线后 WNS +0.096 ns、WHS +0.106 ns，4,014 LUT、2,434 FF、37 块 BRAM36 等效、4 DSP48E1。最慢路径从主 RAM 到取指暂存器写使能。当前余量较小，新增外设和引导时继续复测。
