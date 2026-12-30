# M12.7–M12.11 系统实板验收

本文保留 M12 的板级结果。当时的普通版对应当前的 `DEBUG=0` 无调试实验版。当前默认的 `DEBUG=1` 标准版及一次性启动验收见 [M13.1.5](m13-1-5-reset.md)。

## M12.7 SD 启动与 FAT32

在达芬奇 Lite 上插入 GEN2 卡，用原生 JTAG 下载 100 MHz 普通版到 SRAM。SD Boot ROM 加载 BOOT.BIN，UART Shell 响应命令。使用测试脚本写入 NOTE.TXT，重新挂载后读回比对，再恢复原文。连续 100 次重挂载和读取通过。Shell 的 boot 命令触发软件复位并加载 APP.BIN，连续收到 8 行预期的 C 程序输出。

复跑前先准备[测试卡和串口](#sd-shell-测试准备)。如需复现当时的 SRAM 配置，从仓库根目录构建并下载无调试实验版，再运行串口验收。

```sh
make bit DEBUG=0
make program DEBUG=0
python3 tools/boot/shell_check.py --reads 100
```

## M12.8 OpenOCD 和 GDB

在 100 MHz 调试版上通过 USER2 和 USER3 连接实际 CPU。OpenOCD 识别 1 个 RV32 hart。GDB 从 0x10000040 加载测试 ELF，单步验证 a0=17，硬件断点验证 PC=0x10000048 且 a0=22，单步验证 a0=23，最后命中软件断点。GDB 通过 SBA 写 SRAM，OpenOCD 提示该目标缺少 Program Buffer。初次连接断开，启用 OpenOCD 日志后重试通过，原因未确定。测试后原生 JTAG 复下载普通版成功，DONE=1。

复现时沿用仿真测试的 GDB 命令，换用板载 FTDI 配置（1 MHz，单 TAP），在 OpenOCD 中加载 [XC7 DTM 配置](../../config/openocd/xc7-dtm.cfg)。软件断点和 GDB 只访问主 RAM。

## M12.9 FreeRTOS

SD Shell 的命令任务和文件任务通过队列协作。单独构建 [FreeRTOS 专项程序](../../software/rtos/demo.c)，启用 BOARD_RTOS 并通过 GDB 加载到 SRAM。如果 detach 后目标保持停止，显式发出 resume。主机按每轮的 R 提示发送一字节并校验回显，共通过 128 轮。每轮检查高优先级任务延时恰好两个 tick，并确认低优先级任务在此期间运行。UART 外部中断将数据送入队列。任务最小剩余栈空间分别为 1800 和 1912 字节。

## M12.11 SD Shell 压力测试

普通版经原生 JTAG 复下载并从 SD 启动。连续 180.01 秒执行了 18,790 次 FAT32 重挂载读取，每次核对原始 NOTE.TXT。开头验证文件写入与恢复，结尾通过软件复位启动 APP.BIN。Shell 报错输入也按预期返回 ERR。此轮覆盖连续文件访问及应用切换，掉电和长时间试验另行记录。

复跑使用与 M12.7 相同的[测试卡和串口](#sd-shell-测试准备)，在仓库根目录执行。

```sh
python3 tools/boot/shell_check.py --seconds 180
```

EEPROM 补测使用 [存储验收脚本](../../tools/boot/storage_check.py) 的 eeprom-write 选项。在 AT24C64 地址 0x1FFF 读出并记录原值 FF，写入 A5 再读回。将原值 FF 写回并读回核对。程序以 UART 打印备份信息并等待主机落盘后才开始写入。

## M12.10 配置 Flash 与独立启动

读出 N25Q128 的 JEDEC ID 为 20 BA 18。Vivado 2025.2.1 配置内存表将 3.3 V N25Q128 映射到 mt25ql128-spi-x1_x2_x4。通过 Vivado 的临时 SRAM 读取桥，以 15 MHz JTAG 完整读取两次，各 16,777,216 字节，cmp 比对一致。应用槽原先整块为空。原件备份保存在 backups/davinci-lite/flash/2026-12-26/M12.10/original-a.bin 和 original-b.bin，SHA-256 为 `1473cf83d23ad5cbd7223e1b3f577ec86bad62bccbe6d3e2a3914befe9aa3836`。首次 1 MHz 读取因耗时切换频率，部分文件仅供诊断。

配置镜像覆盖 0x000000–0x21728B，测试应用包使用 0x400000–0x40015B。M12.10 专用 Boot ROM 按 SD、Flash、UART 顺序尝试，应用只用单线 03 读。当时用[文件系统固件构建脚本](../../tools/software/fs_build.sh)设定 `FS_HZ=100000000`、`FS_FLASH_SLOT=0x400000u` 和独立的 `FS_OUT`，用生成的 ROM 实现普通版板级位流，再执行报告检查。测试应用由 [flash_probe.c](../../software/examples/flash_probe.c) 编译并封装为 G2U1。使用 Vivado `write_cfgmem` 生成 SPIx1、16 MiB MCS，配置数据放地址 0，G2U1 应用包放 0x400000。复现构建的 ROM 和应用与验收镜像逐字节一致。当前 Flash 应用引导在 `DEBUG=1` 标准版中启用，`DEBUG=0` 的启动顺序为 SD、UART。[M13 标准配置](m13-standard.md#标准配置)

备份及编程遵循 [AMD UG908 的配置存储器读回和校验流程](https://docs.amd.com/r/2025.1-English/ug908-vivado-programming-debugging/Configuration-and-Boot-Memory-Verify-and-Readback-for-FPGAs-or-MPSoCs)。在配置 Flash 写入前先校验两份备份和 MCS，使用 Vivado 的文件地址范围选项，校验写入内容。单独验收断电启动及原生 JTAG 复下载。

完成授权写入后，Vivado 报告 Program/Verify Operation successful。由 Vivado 触发从 Flash 配置，DONE=1，UART 持续输出 GEN2 FLASH BOOT PASS。此结果核对了应用镜像位置和配置到 CPU 启动的完整链路。断电重启为单独验收项。

用户移除 SD 卡后通过板上电源开关断电并重新上电。串口记录到输出中断，随后连续收到 Flash 探针签名，确认持久配置和应用均可独立冷启动。

冷启动后再次用原生 JTAG 将普通版下载至 FPGA SRAM，DONE=1。无卡 UART G2U1 上传通过，一亿周期用时 1.0006 秒。最后从原有 Flash 内容重新启动，DONE=1，UART 再次输出探针签名。板卡保留已验收的 Flash 镜像，电源开启且卡槽为空。

## SD Shell 测试准备

1. 在仓库根目录运行 `make build-shell`。将 `build/firmware/shell/BOOT.BIN` 和 `build/firmware/shell/APP.BIN` 配套复制到已备份的 FAT32 测试卡根目录。`APP.BIN` 是支持 Ctrl+C 返回 Shell 的 [hello 测试程序](../../software/examples/hello.c)。
2. 在卡根目录准备 `NOTE.TXT`，精确写入 ASCII 文本 `GEN2 SD READ PASS`，末尾无换行。先备份原文件。验收脚本会覆盖该文件以检查写入，然后尝试写回并校验原文。断电、串口断开或进程被终止时，恢复可能未完成。此时应先检查文件内容，必要时用备份恢复。
3. 让板子进入 SD Shell。如果当前不在根目录，先用串口终端输入 `cd /`，确认提示符为 `rv:/>`。终端使用 115200 8N1 并关闭本地回显。释放串口后再运行 [`shell_check.py`](../../tools/boot/shell_check.py)。脚本默认选择唯一的 CH340，多端口时用 `--port` 指定设备。

也可在 `rv:/>` 手工输入 `boot`，检查 `GEN2 RV32I C PASS 43` 连续输出。按 Ctrl+C 时，配套应用回显 `^C` 并触发软件复位，Boot ROM 从仍插入的测试卡重新加载 `BOOT.BIN`。当前脚本自动核对前 8 行输出、返回后的 `rv:/>` 以及 `NOTE.TXT` 的恢复结果。自定义 `APP.BIN` 需要实现自己的退出处理。兼容旧板级镜像的普通 hello 构建保留原行为。
