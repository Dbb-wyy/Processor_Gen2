# M02.8 地址与中断表

由 config/soc.yaml 生成。32 位字节地址，末地址包含在内。复位 PC 为 0。仅 Boot ROM 和主 RAM 可取指。未映射地址返回访问错误。Flash、SD 卡无直接映射，0x20000000 未映射。

| 区域 | 起始 | 末尾 | 用途 |
|---|---|---|---|
| BOOT_ROM | 0x00000000 | 0x00003FFF | 启动 ROM，读与执行 |
| BOOT_RAM | 0x00004000 | 0x00004FFF | 启动 RAM，读写 |
| MAIN_RAM | 0x10000000 | 0x1001FFFF | 统一主 RAM，读写及执行，DMA 唯一内存目标 |
| APB | 0x30000000 | 0x3000BFFF | APB4 普通设备，每个窗口 4 KiB |
| PLIC | 0x31000000 | 0x31FFFFFF | APB4 独立窗口，单 M 上下文，低 24 位偏移 |
| CUSTOM | 0x40000000 | 0x4FFFFFFF | 自定义加速器预留，未实现时返回访问错误 |

| 设备 | 基址 | PLIC ID | 功能 |
|---|---|---|---|
| UART0 | 0x30000000 | 1 | USB 串口 |
| GPIO | 0x30001000 | 6 | 含按键及 SD 插拔 |
| SPI0 | 0x30002000 | 2 | SD 卡 |
| I2C0 | 0x30003000 | 3 | EEPROM |
| TIMER0 | 0x30004000 | 4 | PWM |
| TIMER1 | 0x30005000 | 5 | PWM |
| MTIMER | 0x30006000 | — | 直连 MTIP |
| DMA | 0x30007000 | 7, 8, 9, 10, 11, 12, 13, 14 | CH0 至 CH7 |
| QSPI | 0x30008000 | 15 | Flash，ID 15 预留 |
| WDT | 0x30009000 | — | 超时复位 |
| SYSCTRL | 0x3000A000 | — | 复位原因、调试冻结等 |
| MSIP | 0x3000B000 | — | 机器软件中断 |

ID 0 表示无请求，16–32 留作扩展。以下为当前已定义的寄存器，均按 32 位字对齐。其余寄存器待模块评审。

| 寄存器 | 地址 | 访问 | 说明 |
|---|---|---|---|
| UART0_TXDATA | 0x30000000 | WO | 写低 8 位，兼容第一代 |
| UART0_STATUS | 0x30000004 | RO | bit0 TXE、1 TC、2 RXNE、3 帧错误、4 溢出，RX 需开启接收模块 |
| UART0_RXDATA | 0x30000008 | RO | 低 8 位，读取弹出，空读报错 |
| UART0_RXCTRL | 0x3000000C | RW | bit0 接收中断使能，bit1 写 1 清错误 |
| MTIMER_TIME_LO | 0x30006000 | RW | mtime 低 32 位，1 MHz |
| MTIMER_TIME_HI | 0x30006004 | RW | mtime 高 32 位 |
| MTIMER_CMP_LO | 0x30006008 | RW | mtimecmp 低 32 位，复位全 1 |
| MTIMER_CMP_HI | 0x3000600C | RW | mtimecmp 高 32 位，复位全 1 |
| MSIP_VALUE | 0x3000B000 | RW | bit0 置位请求软件中断，写零清除 |
| PLIC_PRIO1 | 0x31000004 | RW | 优先级首项，源 n 偏移 4n |
| PLIC_PENDING0 | 0x31001000 | RO | ID 1–31，位 0 无效 |
| PLIC_PENDING1 | 0x31001004 | RO | 位 0 对应 ID 32 |
| PLIC_ENABLE0 | 0x31002000 | RW | ID 1–31，位 0 无效 |
| PLIC_ENABLE1 | 0x31002004 | RW | 位 0 对应 ID 32 |
| PLIC_THRESHOLD | 0x31200000 | RW | 上下文 0 |
| PLIC_CLAIM_COMPLETE | 0x31200004 | RW | 读领取，写完成，禁止调试器自动轮询 |
| GPIO_IN | 0x30001000 | RO | 双级同步输入 |
| GPIO_OUT | 0x30001004 | RW | 输出锁存 |
| GPIO_OE | 0x30001008 | RW | 1 输出使能 |
| GPIO_SET | 0x3000100C | WO | 写 1 置位输出 |
| GPIO_CLR | 0x30001010 | WO | 写 1 清除输出 |
| GPIO_RISE | 0x30001014 | RW | 上升沿使能 |
| GPIO_FALL | 0x30001018 | RW | 下降沿使能 |
| GPIO_PENDING | 0x3000101C | RW | 边沿挂起，写 1 清除 |
| TIMER0_CTRL | 0x30004000 | RW | bit0 启动、1 IRQ、2/3 PWM A/B、4 单次。写入重启计数 |
| TIMER0_PSC | 0x30004004 | RW | 16 位，分频系数减一 |
| TIMER0_TOP | 0x30004008 | RW | 计数终值，含端点 |
| TIMER0_CMPA | 0x3000400C | RW | 计数小于该值输出高 |
| TIMER0_CMPB | 0x30004010 | RW | 计数小于该值输出高 |
| TIMER0_COUNT | 0x30004014 | RO | 当前计数 |
| TIMER0_FLAG | 0x30004018 | RW | 周期结束，写 1 清除 |
| TIMER1_CTRL | 0x30005000 | RW | bit0 启动、1 IRQ、2/3 PWM A/B、4 单次。写入重启计数 |
| TIMER1_PSC | 0x30005004 | RW | 16 位，分频系数减一 |
| TIMER1_TOP | 0x30005008 | RW | 计数终值，含端点 |
| TIMER1_CMPA | 0x3000500C | RW | 计数小于该值输出高 |
| TIMER1_CMPB | 0x30005010 | RW | 计数小于该值输出高 |
| TIMER1_COUNT | 0x30005014 | RO | 当前计数 |
| TIMER1_FLAG | 0x30005018 | RW | 周期结束，写 1 清除 |
| WDT_LOAD | 0x30009000 | RW | 超时周期数，运行时锁定 |
| WDT_KEY | 0x30009004 | WO | 写 0xA55A 启动或喂狗 |
| WDT_COUNT | 0x30009008 | RO | 剩余周期 |
| SYSCTRL_CAUSE | 0x3000A000 | RO | 1 外部复位、2 软件、4 WDT |
| SYSCTRL_FREEZE | 0x3000A004 | RW | 调试暂停时 bit0/1 冻结两路定时器、2 冻结 WDT，默认 7 |
| SYSCTRL_RESET | 0x3000A008 | WO | 写 0x52535421 请求系统复位 |
| SYSCTRL_BOOTSEL | 0x3000A00C | RW | 软件复位保留，0 BOOT.BIN、1 APP.BIN，外部或 WDT 复位清零 |
| SYSCTRL_BOOTMODE | 0x3000A010 | RO | 读取消费 JTAG 一次性启动覆盖，0 自动、1 Shell、2 App、3 Flash、4 UART |
| SPI0_CTRL | 0x30002000 | RW | bit0 片选有效、1 RX 中断、2 丢弃 RX、3 DMA RX 自动发送 FF，模式 0 |
| SPI0_DIV | 0x30002004 | RW | 半周期时钟数减一，16 位 |
| SPI0_TX | 0x30002008 | WO | 低 8 位，MSB 先行 |
| SPI0_RX | 0x3000200C | RO | 读弹出 |
| SPI0_STATUS | 0x30002010 | RO | bit0 可写、1 RX 有效、2 忙 |
| I2C0_DIV | 0x30003000 | RW | 四分之一周期时钟数减一，最小 2 |
| I2C0_TX | 0x30003004 | RW | 发送字节，含手工构造的地址字节 |
| I2C0_CMD | 0x30003008 | WO | bit0 START、1 STOP、2 读、3 读后 NACK、4 仅 STOP |
| I2C0_RX | 0x3000300C | RO | 接收字节 |
| I2C0_STATUS | 0x30003010 | RW | bit0 忙、1 完成、2 NACK、3 总线占用、4 超时，写 1 清完成与错误 |
| I2C0_IE | 0x30003014 | RW | bit0 完成中断 |
| DMA_CH0_CTRL | 0x30007000 | RW | 每通道步长 32。bit0 EN、1 循环、2 递增、4:3 宽度 0/1/2 对应 1/2/4 字节、6:5 优先级、10:8 半程/完成/错误中断使能 |
| DMA_CH0_BASE | 0x30007004 | RW | 主 RAM 首地址，运行时锁定 |
| DMA_CH0_LEN | 0x30007008 | RW | 16 位传输次数，运行时锁定 |
| DMA_CH0_LEFT | 0x3000700C | RO | 本轮剩余次数 |
| DMA_CH0_FLAGS | 0x30007010 | RW | 位 0/1/2 半程/完成/错误，写 1 清除 |
| QSPI_READ | 0x30008000 | WO | 位 23:0 起始字节地址，位 24 选择 0x6B 四线读，默认 0x03 单线读 |
| QSPI_STATUS | 0x30008004 | RO | 位 0 忙、1 数据有效 |
| QSPI_DATA | 0x30008008 | RO | 取出小端 32 位结果 |
