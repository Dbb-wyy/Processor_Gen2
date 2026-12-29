# M07 · 达芬奇 Lite 最小 SoC

[板级顶层](../../rtl/platform/davinci_lite.sv) 使用板载 50 MHz 时钟 V4、低有效按键 U7 和串口 TX W21，复位异步置位并同步释放。仅用 BRAM 预装镜像。复位 PC 0，ROM 跳板转入 0x10000000，启动代码设置 sp、gp 和 BSS。[C 示例](../../software/examples/hello.c) 计算已初始化全局变量、零初始化全局变量与局部数组之和 43，经完整 AXI4-Lite/APB 路径循环输出 `GEN2 RV32I C PASS 43` 和 CRLF。

UART 采用 115200 8N1，每位 434 个系统周期。TXDATA 为 0x30000000，STATUS 为 0x30000004，均为整字。当前仅实现发送，TXE/TC 同时表示空闲。忙时写返回错误且不覆盖原帧。接收、FIFO、DMA、IRQ 和真实调试模块尚未接入。

## 离线复现

在已加载 Vivado 环境的工程根目录运行。使用独立非工程模式，主 XPR 不变。

```sh
make test-uart
make sim-soc
make test-legacy
make build-soc
```

第三项为可选对照，需要相邻目录中的第一代 test_bubble_uart.c，也可以传入源文件路径。它使用独立的 build/sim/verilator/legacy-uart 输出，不覆盖板测镜像。仿真按接收端的位时间从 TX 信号逐位解码。默认程序验证冷启动与按键复位，第一代程序验证排序前后两行数字和 PASS 文本。构建脚本先检查 JTAG 命令和仿真，再生成 build/fpga/legacy/soc/hello.bit。

## 实板验收

仅在允许替换当前易失配置时执行。关闭其他硬件客户端，只接一台目标下载器。下载到 FPGA SRAM，不写 Flash。保留原生 JTAG，调试读回只使用 USER2。首先检查 DRC、CDC、时序及引脚报告。

```sh
(cd build/fpga/legacy/soc && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl -tclargs hello)
openocd -f tools/soc/read_tx.cfg
(cd build/fpga/legacy/soc && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl -tclargs hello)
python3 tools/soc/read_serial.py
```

每次下载需看到 DONE=1。OpenOCD 与 Vivado 分时使用。监测器只采样内部 TX 网络，从每个起始位开始按位核对完整帧。USER2 低三位分别表示已收一行、至少两行和曾有错误，预期 0x07060003。三个标志单独两级同步，读数在稳定后使用。该测试不能验证外部 W21 连线、USB 串口桥或电脑接收。最后一步需安装 pyserial 并用独立数据线连接 CH340E，连续收到两行才算通过。

## 2026-12-20 验收记录

修正复位路径。按键先接异步置位同步器，再经过一个无异步控制的系统时钟寄存器驱动 SoC，防止异步信号直接改变 BRAM 控制。最终 DRC 为 0，CDC 仅有同步器信息。50 MHz 上板顶层 WNS +0.857 ns，WHS +0.089 ns，1459 LUT、737 FF、33.5 块 BRAM36 等效容量。ROM 内容和裁剪选项与 M06 测量壳不同。

上电及热复位仿真核对三行输出，第一代冒泡程序单独仿真核对所有串口字节。Vivado 实物下载 DONE=1，USER2 实物读到 0x07060003。接收链单独记录。

M07 下载后，CH340E 恢复枚举为 1a86:7523。第一次打开串口，首行前有一个 0xA0 字节，随后连续两行匹配。USER2 访问后再次用 Vivado 下载同一 SRAM 位流，DONE=1。运行 `python3 tools/soc/read_serial.py --lines 100`，先按 LF 同步，再连续逐字节比较 100 行（含 CRLF），6.222 秒内全部匹配，端口关闭。确认了本次传输和原生复下载能力。无法据此确定此前 USB 设备消失的原因，也未进行长期压力测试。Flash 未改写。

同一接线再执行 `python3 tools/soc/read_serial.py --lines 1000`，/dev/ttyUSB0 在 115200 8N1 下同步后连续 1,000 行完全匹配，共 61.842 秒。测试覆盖板端发送到主机接收，未验证反向接收和长时间运行。

M08.2 离线验证期间，主机再次独占打开同一串口，100 行耗时 6.204 秒，逐字节匹配。三次严格检查合计 1,200 行，分别计时。受限环境中 /dev 下的设备可见性与宿主机不同，判断掉线需核对宿主机的枚举和读取结果。
