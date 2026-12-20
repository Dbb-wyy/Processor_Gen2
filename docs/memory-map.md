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
