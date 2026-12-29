# M09 · UART 独立引导

达芬奇 Lite 顶层 davinci_loader 采用 50 MHz 晶振、U7 低有效复位、T20 RX、W21 TX。板上 CH340E 连接 115200 8N1。不实例化 USER 扫描链，原生 JTAG 配置独立。上电配置只包含 Boot ROM，应用在 128 KiB 主 RAM 中执行。板级默认构建 M07 仍可单独生成。

## 从复位到应用

ROM 使用独立 4 KiB Boot RAM 作栈和数据区。UART RX 用两级同步器、起始位中点确认、数据位中点采样与停止位检查，16 字节接收 FIFO 采用分布式存储。RXDATA 空读返回错误，RXCTRL 控制接收中断和错误清除。接收中断接 PLIC ID 1，引导程序默认轮询。

串口加载协议 G2U1 供可信主机传输裸二进制。CRC32 检查传输损坏，无法认证发送者。不要连接不受信任的发送端。只发送已按本项目链接脚本构建并核对过内存占用的镜像。

| 阶段 | 主机发送 | ROM 答复 |
|---|---|---|
| 同步 | ASCII G2U1 | H |
| 头 | 3 个小端 uint32，依次是长度、入口偏移和 CRC32 | D 或 E |
| 内容 | 原始二进制，按字节写主 RAM | K 或 E |

CRC 输入是长度和入口偏移组成的 8 字节前缀再接内容，算法与 Python zlib.crc32 相同。加载基址固定 0x10000000，长度 2 至 131072 字节。入口须半字对齐，起始指令须完全位于镜像中。该约束使用减法比较，防止地址加法回绕。同步后相邻字节等待超过约 500 毫秒、帧错误、溢出、越界或校验错误时回 E 并重新等待同步。CRC 失败可能已经覆盖主 RAM，ROM 不执行该镜像，下一次须完整重传。成功后等待 K 发完，执行 FENCE.I 再跳转。K 只表示引导校验通过，应用启动需查看自身输出。

## 复现

在仓库根目录运行。需要 Vivado、Verilator、RISC-V 裸机 GCC、PyYAML 和 pyserial。

```sh
make test-rx
make sim-boot
make build-boot
```

- RX 单元覆盖短毛刺、位周期偏差、16 字节满、溢出、帧错误、空读、清错与 IRQ。
- 顶层逐位仿真检查错误帧不进入主 RAM 执行，A 打印单字节后软件跳回 ROM，B 打印串口循环，最后按键复位后再次加载 A。软件回跳只适用于该示例，不提供通用的外设或中断状态清理。
- 位流生成保留默认 DRC 规则。三拍乘法器使用 4 个 DSP48E1，MREG 和 PREG 没有全部启用。只接受已复核的 DPOP-1、DPOP-2 性能建议，其余 DRC 或负时序余量均中止生成。检查 build/fpga/legacy/boot 下的 pins、timing、drc、cdc 报告后，确认允许替换当前 SRAM 配置再执行以下命令。

```sh
(cd build/fpga/legacy/boot && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl -tclargs loader)
python3 tools/boot/board_check.py
```

board_check.py 检查越界、错误入口、损坏和超时，再连续发送两份应用，结束时 B 在运行。复下载验收使用同一个 loader.bit，重新识别 XC7A35T 并检查 DONE。独立使用时，按键复位回到 ROM，运行以下命令。A 结束后自动回到 ROM，可以直接发送 B。

```sh
python3 tools/boot/upload.py build/firmware/boot/uart-loader/return_rom.bin --expect A
python3 tools/boot/upload.py build/firmware/boot/uart-loader/hello.bin --expect 'GEN2 RV32I C PASS 43'
```

输出文本沿用兼容示例，M09 的两份应用实际都采用 rv32imc_zicsr_zifencei 和 ILP32。默认发现唯一 CH340，也可指定 --port。常规应用运行期间并没有后台下载服务，重新下载需先复位或由应用主动返回。

## 2026-12-20 实板记录

- Vivado 2025.2.1，XC7A35T-FGG484-2，50 MHz 直连。布线后 WNS +0.976 ns，WHS +0.036 ns。3,058 LUT、1,831 FF、37 BRAM36 等效、4 DSP48E1。CDC 报告仅有按键复位与 RX 两项同步器信息。DRC 保留 2 条 DPOP-1、4 条 DPOP-2 警告，无其他项。此次结果不代表 100 MHz 板级验收。
- Vivado 经原生 JTAG 下载 build/fpga/legacy/boot/loader.bit，两次均识别到唯一 xc7a35t_0，TCK 1 MHz，DONE=1。未写配置 Flash。此次位流 SHA-256 为 `96431318acf14c35f56e2c8f75f2701ec9b576e5f875907da692dfb0ba8f6848`。
- 第一次下载后，/dev/ttyUSB0 上的长度越界、非法入口、错误 CRC 和半包超时均返回 E。连续加载 A（276 字节）与 B（416 字节），A 返回单字符，B 三行逐字节匹配。期间没有重生成或更换位流。
- 第二次下载同一位流后，独立工具再次上传 A，收到 K 与 A。暂停时应用已经跳回 ROM，串口与 Vivado 均已释放。按键热复位后重载仅做了仿真，实板验证的是 JTAG 复下载后重载。断电后需重新配置 FPGA，不能假定 Flash 中有本项目的位流。
