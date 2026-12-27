# M13 · 电脑端与开发板的命令边界

需要连接串口、查命令或启动程序时，请参阅 [RV Shell 使用指南](rv-shell.md)。

先看当前提示符。电脑端在仓库根目录执行 Make，板上命令通过串口发送。终端中的 `$`、`rv:/>`、`app>` 都不用输入。

| 位置 | 输入举例 | 作用范围 |
| --- | --- | --- |
| 电脑 `$` | `make help`、`make build APP=interactive` | 电脑上的工程、工具和编译产物 |
| 电脑 `$` | `make monitor` | 只连接串口，当前程序继续运行 |
| 电脑 `$` | `make reset MODE=shell` | 支持 G2R1 时经 USB JTAG 复位，并从卡上读取 BOOT.BIN |
| 电脑 `$` | `make test-board` | 实板检查，默认复位至 UART 加载器并验证握手 |
| SD Shell `rv:/>` | `help`、`pwd`、`ls`、`tree`、`cd`、`mkdir`、`clear` | FreeRTOS Shell、板上 FAT32 目录和终端显示 |
| SD Shell `rv:/>` | `put hello`、`get` | 覆盖或读取当前目录的 NOTE.TXT |
| SD Shell `rv:/>` | `boot` | 软件复位后由 ROM 加载卡根目录的 APP.BIN |
| 演示应用 `app>` | `upper rv32`、`len demo` | 只由 interactive 示例解释 |

## 为什么打开串口后看不到 Shell

`make monitor` 只收发串口字节。连接前的启动横幅可能已经发完。按回车可查看交互程序的提示符。按 Ctrl+] 退出电脑端终端，板上程序继续运行。Ctrl+C 经终端发送给当前程序，只有实现退出处理的应用才会返回 Shell。不要同时用两个终端打开同一个串口。

Shell 和应用轮流占用同一块 128 KiB 主 RAM。启动 interactive 后，原 Shell 已被覆盖。示例收到 Ctrl+C 时触发软复位，ROM 从 SD 卡根目录重新加载 BOOT.BIN，工作目录回到根目录。卡上需要有有效的 Shell 镜像。普通裸机程序可以没有串口交互。当前 Shell 没有后台进程管理或按任意路径运行应用的能力。

## 哪些操作可以互相独立

- 板上 Shell 不需要电脑安装 GCC、Vivado 或 OpenOCD，任意支持 115200 8N1 的串口终端都可以使用。关闭本地回显，保留 ANSI 转义。
- 编译、仿真和位流生成不连接开发板。调试版的 JTAG 加载独立于 Shell。JTAG 会中止原有应用，先让外设和文件写入停稳。
- 电脑上的工作目录、应用选择与 SD Shell 的 `cd` 相互独立。切换主机应用不会更换卡上的 APP.BIN。
- 原生 JTAG 配置由电脑端管理，Shell 不提供 FPGA 配置命令。更新 SD 应用、更新 SD Shell、临时加载 FPGA 位流是三个独立操作，不隐式写板载配置 Flash。

## 在保留 SD 卡的情况下返回 Shell

先确认应用没有正在写入的文件，且卡中的 `BOOT.BIN` 可信。如果交互应用支持 Ctrl+C，可以在串口终端直接返回 Shell。如果应用没有退出处理，使用 Ctrl+] 释放串口，在电脑上依次执行 `make reset MODE=shell` 和 `make monitor`。连接后按回车查看提示符。

第二种方法要求当前位流支持 G2R1，且主机可独占使用 JTAG 和 UART。旧版位流即使支持 CPU 调试，也可能缺少这个功能。详见[启动模式与验收说明](../bringup/m13-1-5-reset.md)。
