# M10 离线联调记录

2026-12-23，目标 XC7A35T-FGG484-2。扩展顶层为 [io_soc](../../rtl/soc/io_soc.sv)，文件表为 [tools/filelists/io_soc.f](../../tools/filelists/io_soc.f)。沿用五级直通 RV32IMC_Zicsr_Zifencei、AXI4-Lite/APB4 和双口 BRAM。原 M09 下载顶层仍实例化 mini_soc。用 M09 顶层生成的位流不能运行依赖新增寄存器的应用。

## 重建与验收

从仓库根目录执行。沿用 M04–09 工具链，另需 mkfs.fat。当前 `make test-offline` 包含工具自测，请安装 pyserial 与 tclsh，避免跳过伪终端与 Tcl 检查。FreeRTOS 和 FatFs 使用本机已有 C 源文件，未复制进仓库。可用环境变量覆盖脚本中的本机默认路径。

| 变量 | 验证版本与目录要求 |
|---|---|
| FREERTOS_KERNEL | FreeRTOS Kernel V10.3.1 的 Source 目录，包含 tasks.c、queue.c、list.c、include。只取通用内核，RV32 端口由本项目实现 |
| XILFFS_SRC | Vivado 2025.2.1 下 data/embeddedsw/lib/sw_services/xilffs_v5_5/src，FatFs R0.15a。取 ff.c 和 include，生成无缓存平台头文件，块设备使用本项目 SPI 驱动 |

```sh
make test-offline
make test-core ISA=machine
make test-tap
make ooc-system ISA=io_soc
make ooc-system ISA=debug_soc
```

第一条聚合离线回归，不含后四条。第二条对比独立指令模型。第三条需要 gdb-multiarch、OpenOCD remote_bitbang 和本机 Unix socket 权限。后两条分别对关闭、启用调试的 io_soc 做 Vivado 独立实现。均不连接 USB，不修改配置 Flash。

| Make 命令 | 验收内容 |
|---|---|
| make test-irq | 50/100 MHz 两档，软件中断、定时器中断，再由 ID 32 或 UART RX ID 1 触发 PLIC。核对 Claim/Complete、三次 MRET、UART 帧 |
| make test-io | GPIO、两路定时器与四路 PWM、WDT、SysCtrl、SPI、I²C 和八通道 DMA 的单元测试。包含非法访问、清标志竞争、超时、优先级、同级轮询、越界、暂停和在途停止 |
| make test-io-soc | GCC 程序，50/100 MHz。连续片选的 512 字节 SPI 收发，UART RX 循环缓冲覆盖两轮，TX 回传 EFGH。另在 50 MHz 开启调试，中途停核 10000 拍，检查 DMA 排空、MTIMER 冻结、UART 缓冲及恢复 |
| make test-sd | SPI 线级 SDHC 模型，轮询及 DMA 各一次 CMD24 和两次 CMD17，校验 512 字节、移卡后报错及重新初始化。DMA 接收 1024 字节、发送 512 字节 |
| make test-fs | 在 64 MiB FAT32 测试镜像上创建 777 字节 LOG.BIN，卸载重挂后比对。ROM 轮询读 BOOT.BIN，验证 GCC 串口输出。破坏 CRC 后不得跳入 RAM，UART 回复 H。最后启动 FreeRTOS Shell，读写文件并重启切换应用 |
| make test-flash | 独立 Flash 启动构建，0x03 单线和 0x6B 四线读各覆盖正确和错误 CRC。M10 在引脚模型中使用偏移 0x400000。后续标准位流在相同地址使用单线读取，见[实板记录](../bringup/m12-system.md) |
| make test-rtos | 50/100 MHz 各 32 次 MTIP、32 次 ECALL、16 次 UART IRQ 送队列及串口回显。忙循环低优先级任务被抢占，高优先级任务延时两 tick 后恢复 |
| make test-debug | 核级停核、CSR/GPR、断点、单步、错误处理和 DMI 访问主 RAM。检查只写一次、重新取指、错误清除和 ndmreset |
| make test-tap | GDB 经管道连接 OpenOCD，再经临时 Unix socket 驱动仿真 TAP，穿过 scan_dtm、DM 和 CPU。加载 16 字节 ELF，单步检查 a0 为 17，硬件断点处为 22，再单步为 23，软件断点命中同一 PC |

## 使用约定

- [地址表](../memory-map.md)及 C、SV 常量由 config/soc.yaml 生成。APB 寄存器按 32 位对齐访问。GPIO 双级同步，未做按键消抖。两个通用定时器的周期为 (PSC+1) × (TOP+1) 个系统时钟。覆盖标志与新事件同拍时保留新事件。
- DMA 从 CH0 起每通道步长 32 字节。偶数接收，奇数发送，按 UART、SPI、I²C、扩展排列。单测启用全部八通道，当前 SoC 未接扩展，CH6/7 禁止启动。先写 BASE、LEN 再写 CTRL。长度单位为传输次数。外设只取低字节，宽访问接收补零，发送截低位。完成以 RAM 响应或外设接收为准，TX 物理发送结束要另看外设状态。活动时禁止 CPU 读写对应数据口，停止写等待当前事务排空。软件独占缓冲并禁止覆盖正在执行的代码。
- SPI 为主机模式 0，片选独立于字节传输，读卡时自动填充 FF，写卡时丢弃数据阶段的 RX。I²C 为单主机，输出 1 表示拉低，需外接开漏缓冲和上拉。按字节发 CMD，支持重复 START、应答、时钟拉伸和超时释放。I²C 的 DMA 只搬运数据，命令仍由 CPU 发起。单测验证了 I²C 引脚协议，尚未验证真实 EEPROM。
- M09 实板后续可上传 build/sim/verilator/uart-irq/rv32imc_zicsr_zifencei/app/image.bin，等 READY 后只发一个 ASCII U，预期 IRQ PASS。旧 ID 32 版本仍用于回归。
- SDHC 模型使用 512 字节块、块寻址、短文件名。FAT32 测试镜像仅在 build/sim/verilator/fs 下创建，模型加载前 4 MiB 并检查地址。verification/software/sd_smoke.c 会写 LBA 123，仅限仿真。未覆盖真实掉电、卡片兼容性、数据 CRC16 和写入中途拔卡。
- SD 和 Flash 复用 G2U1 镜像格式，包含魔数、长度、入口偏移、CRC32 和二进制正文。CRC32 检查传输完整性，只运行可信镜像。SD ROM 约 5.7 KiB，启动 RAM 静态数据约 1.1 KiB，预留 1 KiB 栈。Shell 固件约 18 KiB 代码、11 KiB 静态数据及 BSS。不同构建以脚本 size 输出和链接断言为准。
- Shell 通过 UART 接收 LF 或 CRLF 结尾命令。put hello 覆盖 NOTE.TXT，get 读回，boot 检查 APP.BIN 存在后关闭文件并请求软件复位。ROM 消费一次 BOOTSEL 后清零，完整校验失败转 UART。文件服务任务独占 FatFs，每次操作重挂载。当前没有长文件名、实时时钟或自动日志管理。
- FreeRTOS 只用静态分配，1 kHz tick，非嵌套中断。同步 ECALL 才推进 mepc 四字节，异步中断原址恢复。测试中 RX 和 worker 两个 2048 字节任务栈的最小剩余分别为 1784 和 1912 字节。中断栈使用链接器保留的系统栈。以上为约 32 ms 的短测，不能推及长时间压力、Shell 或中断栈余量。
- DEBUG_EN 默认关闭。开启时 SBA 仅允许停核访问主 RAM。GDB 测试将入口放在 0x10000040，避免反汇编向前探测到无映射区。OpenOCD 提示无程序缓冲，无法注入 fence。CPU 恢复时重定向并丢弃预取，另用 DMI 直接写 RAM 并执行验证。仿真 TAP 仅实现 IDCODE、BYPASS 和 USER 扫描，实板仍需验证 BSCANE2、跨时钟约束、调试与原生重新下载的切换。

## 100 MHz 独立实现与暂停点

两版均采用五级直通。调试版初次布线 WNS −0.294 ns，关键路径经 CPU 访存请求、仲裁、同址冲突检查到 BRAM 使能。io_soc 改用 EARLY_GRANT，将 CPU.valid 移出地址选择路径。DMA 未获预留且 CPU 空闲时可能多等待一拍，持续争用仍轮询。旧 mini_soc 保留原仲裁。聚合回归通过，仲裁调整后又复跑两种仲裁的内存测试、外设单测和两档 SoC 并发测试，含调试停核。

| 构建 | WNS | WHS | 报告目录 |
|---|---:|---:|---|
| io_soc | +0.099 ns | +0.070 ns | build/fpga/ooc/system/io_soc |
| debug_soc | +0.002 ns | +0.070 ns | build/fpga/ooc/system/debug_soc |

两份 system_timing.rpt 均为 10 ns 时钟下的 OOC 结果。调试版包含 DMI 端口和 DM，未含板级 TAP、MMCM、引脚延迟和 CDC 约束。2 ps 余量很小，完整板级实现需重新检查。下一轮先复跑最终 RTL 的全套回归和仿真 GDB，再处理板级时序。当前未进行上板操作。
