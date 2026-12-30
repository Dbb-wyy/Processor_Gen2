# RV Shell 使用指南

RV Shell 是运行在 Processor_gen2 上的串口命令行。用它可以浏览 SD 卡、读写一行文本，以及启动卡上的应用。

[连接开发板](#连接开发板) · [命令速查](#命令速查) · [读写文本](#读写文本) · [启动与返回](#启动与返回) · [卡上的文件](#卡上的文件) · [常见问题](#常见问题)

## 连接开发板

1. 将 FAT32 格式的 GEN2 卡插入**开发板**。卡根目录需要有包含 RV Shell 的 `BOOT.BIN`。
2. 接好 USB UART，打开电源。使用已固化标准位流的板子时，日常使用 Shell 只需要串口。
3. 在电脑的仓库根目录运行下面的命令。使用项目终端需要 Python 和 pyserial。

```sh
make monitor
```

按一次回车。看到 `rv:/>` 就可以直接输入命令，无需用户名或密码。先试三条只读命令。以下示例中只输入提示符后面的文字，每行按一次回车。

```text
rv:/> pwd
/
rv:/> ls --help
ls [DIR]     List files and directories
rv:/> ls
BOOT.BIN
APP.BIN
NOTE.TXT
rv:/>
```

实际文件列表取决于卡的内容。提示符中 `rv:` 和 `>` 之间是当前目录，`/` 表示根目录，`rv:/DATA>` 表示正在浏览 `/DATA`。

| 看到什么 | 接下来做什么 |
| --- | --- |
| 电脑终端的 `$` 或 `❯` | 在这里执行 `make monitor` 等 Make 命令 |
| `rv:/>` 或 `rv:/DATA>` | 输入 `help` 查看板上 Shell 命令 |
| `app>` | 正在运行 interactive 示例，按 **Ctrl+C** 返回 Shell |
| 想回到电脑终端 | 按 **Ctrl+]**，即按住 Ctrl 再按右方括号。板上程序继续运行 |

### 指定串口

`make monitor` 默认选择唯一的 CH340。未找到或存在多个候选时，先退出占用串口的其他终端，再在电脑上执行：

```sh
make status
make monitor PORT=/dev/ttyUSB1
```

将设备名换成实际的 CH340 端口。USB 重新连接后编号可能变化。不要选择 Digilent JTAG 接口。

也可使用其他串口终端，设置为 **115200 波特、8 数据位、无校验、1 停止位、无流控**，关闭本地回显并允许 ANSI 转义。例如直接使用 pyserial：

```sh
python3 -m serial.tools.miniterm /dev/ttyUSB1 115200 -f direct
```

## 命令速查

命令名使用小写。方括号表示可省略的参数，输入时不用带方括号。

| 命令 | 示例 | 行为 |
| --- | --- | --- |
| `help [命令]` | `help ls` | 显示全部命令或单条用法。也可用 `-h`、`--help`、`ls -h` 或 `ls --help` |
| `pwd` | `pwd` | 打印当前目录的完整路径 |
| `ls [目录]` | `ls /` | 列出目录内容。目录名以 `/` 结尾 |
| `tree [目录]` | `tree /DATA` | 展开目录树，最多显示 8 层。遇到深度或路径长度限制时显示 `[...]` |
| `cd [目录]` | `cd ..` | 改变当前目录。单独输入 `cd` 或输入 `cd /` 回到根目录 |
| `mkdir 目录` | `mkdir DATA` | 创建一级目录，父目录须已存在 |
| `put 文本` | `put hello world` | 创建或**覆盖**当前目录的 `NOTE.TXT` |
| `get` | `get` | 读取并显示当前目录的 `NOTE.TXT` |
| `clear` | `clear` | 清空终端可见区域，光标移到左上角，当前目录不变 |
| `boot` | `boot` | 从任意目录启动卡根目录的 `APP.BIN` |

- 路径以 `/` 开头时从根目录查找，其他路径从当前目录查找。`.` 代表当前目录，`..` 代表上一级。`ls` 和 `tree` 省略参数时显示当前目录，指定路径也不会改变工作目录。
- 使用 FAT 8.3 短文件名，例如 `DATA`、`NOTE.TXT`。文件主名最多 8 个字符，扩展名最多 3 个字符。
- 每行最多 **127 个可打印 ASCII 字符**，包含命令名和空格。支持退格和 CR、LF、CRLF 回车方式。没有方向键历史、Tab 补全或引号解析。遇到不支持的控制字符，先按回车结束该行，再重新输入。

## 读写文本

`put hello` 中的 `hello` 就是你在串口键入的内容，不需要在电脑上准备文件。UART 将命令送到板上，Shell 把文字写入 SD 卡。`get` 反向读出文字并通过 UART 显示，电脑不会自动保存文件。

**第一次练习请用新目录**，以免覆盖根目录原有的 `NOTE.TXT`。先用 `ls /` 确认 `TRY01` 尚不存在。若 `mkdir` 返回 `ERR`，换一个未使用的名字。看到提示符切换到新目录后再执行 `put`。

```text
rv:/> mkdir TRY01
OK
rv:/> cd TRY01
rv:/TRY01> put Hello RISC-V
OK
rv:/TRY01> get
Hello RISC-V
rv:/TRY01> cd ..
rv:/> tree TRY01
/TRY01
|-- NOTE.TXT
rv:/>
```

这个练习会在卡上保留 `/TRY01/NOTE.TXT`。再次 `put` 会替换该文件内容，不会追加。标准写法 `put ` 后最多可输入 123 个字符。`put -h` 和 `put --help` 显示帮助，不会写入。用电脑编辑过的 `NOTE.TXT` 须小于 128 字节才能用 `get` 读出，建议使用单行 ASCII 文本。

## 启动与返回

输入 `boot` 前请确认卡上的应用可信。下例假设 `/APP.BIN` 是项目的 [interactive 示例](../../software/examples/interactive.c)。其他应用的输出和按键行为由各自的程序决定。

```text
rv:/> boot
OK
GEN2 UART | help | Ctrl+C: shell
app> upper hello
HELLO
app> len hello world
11
app> Hello FPGA!
You typed: Hello FPGA!
app> ^C
rv:/>
```

示例中的 `^C` 表示按 **Ctrl+C**。在 `app>` 下可以输入 `help` 查看应用自己的命令，每行最多 79 个可打印 ASCII 字符。

`boot` 会触发软件复位，由启动 ROM 校验并加载 `/APP.BIN`。Shell 和应用共用 128 KiB 主 RAM，运行应用时 Shell 已被覆盖。interactive 收到 Ctrl+C 后再次触发软件复位，从卡上重载 `/BOOT.BIN`，因此返回时工作目录总是根目录。

`make build-shell` 配套的 `APP.BIN` 是 hello 验收程序，持续输出 `GEN2 RV32I C PASS 43`，也可按 Ctrl+C 返回 Shell。若要看到上例的 `app>`，请安装 `interactive`。配套 hello 的测试卡要求见 [M12 SD Shell 测试准备](../bringup/m12-system.md#sd-shell-测试准备)。

若自己的应用没有处理 Ctrl+C，请等写卡等操作完成后，保持卡已插好，短按系统 **RESET** 键。不要按 PROGRAM_B。

## 卡上的文件

在根目录执行 `ls` 时，可能看到以下文件。

| 文件名 | 用途 |
| --- | --- |
| `BOOT.BIN` | 上电或系统复位时优先加载的固件。项目默认放置 FreeRTOS Shell |
| `APP.BIN` | 执行 `boot` 时加载的应用。切换电脑上的 `APP` 选择不会改变此文件 |
| `NOTE.TXT` | 所在目录的文本记录。每个目录可以有自己的一份 |
| `APP.B00`、`APP.B01`、`APP.B02` 等 | 写卡工具替换 `APP.BIN` 时保留的旧应用 |
| `BOOT.B00`、`BOOT.B01` 等 | 写卡工具替换 `BOOT.BIN` 时保留的旧启动固件 |
| `APP.T00`、`BOOT.T00` 等 | 写卡中的临时文件。操作中断后可能残留，不能假定其内容完整 |

启动 ROM 只按固定名称寻找两个 `.BIN` 文件。备份不会自行启动。应用和启动固件各自使用 `.B00` 到 `.B99` 中**首个空闲编号**。若清理过文件，编号大小就不能可靠表示新旧。当前没有自动轮换，也没有 `rm`、`mv` 或 `restore` 命令。

如需归档或恢复，等待写入完成，关机后用读卡器在电脑上操作。先备份当前文件，再将确认过的旧版本**复制**到卡根目录并命名为 `APP.BIN` 或 `BOOT.BIN`，对应的备份类型要一致。安全弹出卡后插回开发板，再开机验证。

### 从电脑更换应用或 Shell

仅使用 Shell 时无需执行本节命令。准备更新时，等 SD 卡空闲，按 Ctrl+] 退出终端。保持 SD 卡插在开发板上，接好 USB JTAG，使用带 CPU 调试接口的标准位流。在电脑的仓库根目录按目的选择一条命令。

| 目的 | 电脑端命令 | 结果 |
| --- | --- | --- |
| 临时试用交互示例 | `make dev APP=interactive` | 打开串口并加载到 RAM，下载过程不改卡。复位后恢复原启动流程 |
| 安装交互示例到卡上 | `make flash-sd APP=interactive` | 更新 `/APP.BIN`，默认回到 Shell。随后用 `make monitor` 连接，在 Shell 输入 `boot` |
| 更新 Shell 本身 | `make flash-shell` | 更新 `/BOOT.BIN`，保留 `/APP.BIN` |

写卡过程中请勿断电、拔卡或按复位。使用读卡器手动复制时，应使用项目构建生成的 G2U1 封装镜像。直接把 ELF、HEX 或裸二进制文件改名为 `APP.BIN` 无法通过启动校验。构建依赖与写卡流程见[工具指南](../../tools/README.md)。

## 常见问题

| 现象 | 排查步骤 |
| --- | --- |
| 连接后空白 | 启动提示可能早已发出。先按一次回车，再检查端口、供电和波特率。`make monitor` 不会复位 CPU 或强制进入 Shell |
| 显示 `GEN2 FLASH BOOT PASS` | Flash 测试应用正在运行。检查 FAT32 卡和根目录的 `BOOT.BIN`。如卡已在槽内且当前位流支持 G2R1，按 Ctrl+] 释放串口，在电脑上执行 `make reset MODE=shell`，再用 `make monitor` 连接 |
| 运行 `make test-board` 后没有 Shell | 默认实板检查结束后停在 UART 加载器。确认卡上程序可信后，用 `make reset MODE=shell` 启动 Shell。若串口日志中有 `FALLBACK UART`，先排查对应启动镜像 |
| 输入的字母重复 | Shell 已有输入回显，关闭电脑终端的本地回显 |
| `clear` 打印 `␛[2J␛[H` | 改用 `make monitor` 或给 miniterm 添加 `-f direct`，确保终端支持 ANSI |
| 命令返回 `ERR` | 先重试只读的 `pwd`。检查命令拼写、参数、输入长度、目录是否存在和 SD 卡状态。写命令报错后先用 `ls` 或 `get` 核对结果 |
| `boot` 返回 `ERR` | 检查根目录是否有可读且大于 16 字节的 `APP.BIN`。`boot` 不接受文件名参数 |
| `boot` 返回 `OK` 但没看到预期输出 | `OK` 仅表示 Shell 准备启动。ROM 还会检查镜像格式、入口和 CRC32。确认应用本身会输出串口信息，必要时用已知有效的镜像重新安装 |

进一步阅读：[电脑端与板上命令的边界](host-shell.md) · [Shell 源码](../../software/rtos/shell.c) · [G2R1 一次性启动](../bringup/m13-1-5-reset.md) · [M13 实板验收记录](../bringup/m13-standard.md)
