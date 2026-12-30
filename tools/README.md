# Build and verification · 构建与验证

[Quick start](../README.md#quick-start) · [快速开始](../README.zh-CN.md#快速开始) · [依赖版本](../docs/verification/m10-offline.md) · [整机验收](../docs/verification/m11-simulation.md)

Run GNU Make from the repository root. The default goal prints help. `make test` runs offline. `make test-board` resets a connected processor and leaves it in the UART loader by default.

在仓库根目录运行 `make` 查看帮助，`make list` 列出全部目标。首次体验只需 Python 3.9+、PyYAML、Verilator、Make、C++ 和支持 RV32 的 GCC/Binutils。完整回归还需要 C 编译器、支持 remote_bitbang 的 OpenOCD、gdb-multiarch、mkfs.fat、XSim 和两份外部源码。为覆盖全部工具测试，还要为 Make 使用的 Python 安装 pyserial，并在 PATH 中提供 `tclsh`。请先加载 Vivado 环境，在命令行指定 FREERTOS_KERNEL 和 XILFFS_SRC，示例见[中文首页](../README.zh-CN.md#复现完整构建)。

## Host and board · 日常开发

```sh
make apps
make select APP=interactive
make build
make status
make dev
```

前三条只用本地工程。`make status` 还会枚举 USB 设备。最后一条需要带调试接口的 FPGA，会停止当前应用、覆盖主 RAM 并接入串口。只运行可信程序，先停止正在进行的设备写入。详见 [Make 与 RV Shell 的边界](../docs/guides/host-shell.md)。

| 命令 | 效果 |
| --- | --- |
| `make` / `make help` / `make list` | 日常入口、分组帮助、全部任务 |
| `make select APP=name` | 将 software/examples/name.c 选为当前应用。每次显式选择，保存到 Git 忽略的 .gen2.local |
| `make apps` / `make status` | 星号为保存的选择。只查看本地配置与 USB 枚举，无法据此确定 FPGA 配置、Shell 或 SD 状态 |
| `make build` | 生成当前应用的 image.elf、image.bin 和 APP.BIN，按 ISA 与应用隔离 |
| `make run` | JTAG 覆盖主 RAM、读回比对并从入口执行。只加载应用，不复位所有外设 |
| `make monitor` | 只连接 UART。Ctrl+] 退出终端，Ctrl+C 传给应用，保留 ANSI |
| `make dev` | 编译，先打开串口，再执行 RAM 下载，显示启动输出。串口打开失败就不下载 |
| `make debug` | 加载带符号 ELF 到 RAM，停在入口并进入 gdb-multiarch。可执行 `hbreak main`、`continue`、`stepi`、`detach`、`quit` |
| `make reset [MODE=auto\|shell\|app\|flash\|uart]` | 支持 G2R1 时通过 JTAG 复位 SoC，指定本次启动来源 |
| `make test-board` | 实板 DMI 身份、UART 引导和可选可信镜像检查，生成 JSON 与原始日志 |
| `make flash-sd` | 备份并更新 SD 的 APP.BIN。默认返回 Shell，加 RUN=1 启动应用 |
| `make flash-shell` | 构建并只更新 SD 的 BOOT.BIN，保留 APP.BIN |
| `make program` | 通过原生 JTAG 替换 FPGA SRAM 配置。不会自动写入配置 Flash |

未选择应用时用 `APP=name` 指定本次应用。该参数不会改变保存的选择。`run`、`dev`、`debug`、`flash-sd` 也接受已有的 `IMAGE=路径`，此时不编译应用且忽略保存的选择。不要同时指定 APP 和 IMAGE。debug 要求 ELF。RAM 下载本身不写 SD，应用执行后的行为由应用决定。

在 .gen2.local 可另写 PORT、BAUD、JTAG_KHZ、V，每行一个 KEY=value，不做 shell 展开。命令行临时覆盖优先。默认 PORT=auto（唯一 CH340）、BAUD=115200、JTAG_KHZ=1000。V=1 显示应用构建与 OpenOCD 下载明细。旧的 firmware、images-shell 和 bitstream 入口分别改为 build、build-shell 和 bit。

复位模式、可信镜像选项和失败恢复规则见 [M13.1.5 实板操作](../docs/bringup/m13-1-5-reset.md)。

## Common targets · 常用入口

| Command | Scope · 覆盖范围 |
| --- | --- |
| `make doctor` | 检查工具路径和 FreeRTOS、FatFs 必要文件。不检查 pyserial、tclsh 或工具版本 |
| `make test-tools` | 工具链自测，检查任务覆盖、失败传播、日志、清理范围及上板前的参数检查。板级命令使用软件桩，缺少 pyserial 会跳过伪终端测试，缺少 tclsh 会跳过 Tcl 复位脚本测试。检查 unittest 输出中的 skipped 计数 |
| `make test-core` | 默认 machine。ISA 可选 rv32i、rv32im、rv32imc、rv32imc_queue、machine |
| `make test-cores` | 上述五种配置分别与参考模型比对 |
| `make test-soc` | 存储、总线、引导、中断、外设、DMA、SD、Flash、FatFs、FreeRTOS、调试模块 |
| `make test-offline` | 工具链自测、基础规格、固件检查和 test-soc，使用 OpenOCD dummy，无需 XSim |
| `make test-dma` | DMA 单元测试。要验证 UART 和 SPI 并发，再跑 `make test-io-soc` |
| `make test-dual` | Verilator 和 XSim 共用前递与 GCC 外设并发测试 |
| `make test-tap` | 通过本机 Unix socket 运行 OpenOCD 和 GDB 仿真 |
| `make sim` | 板级 XSim，覆盖 MMCM、复位、UART 回退。可用 DEBUG 选择单版 |
| `make test` | 全部 37 项自带功能回归，含 test-offline、乘除法、五种核、TAP、双仿真器、板级及两项扫描链仿真 |
| `make test-legacy SOURCE=/path/to/app.c` | 可选的上代冒泡排序串口示例，外部输入不随仓库分发 |
| `make build-shell` | 构建 100 MHz 板用 G2U1 镜像，输出 build/firmware/shell/BOOT.BIN 和 APP.BIN |
| `make images-m12` | 离线构建 10 份实板应用。串口操作见 [M12 验收步骤](../docs/bringup/m12-cpu.md) |
| `make build APP=hello` | 构建 software/examples/hello.c，输出 build/firmware/apps/hello/image.bin 等文件。默认 rv32imc_zicsr_zifencei |
| `make build APP=interactive` | 生成串口交互示例 build/firmware/apps/interactive/APP.BIN。输入文本、upper TEXT、len TEXT 或 help，每行最多 79 个可打印 ASCII 字符，Ctrl+C 触发软复位，卡上有有效的 Shell 镜像时返回 Shell |
| `make test-map` / `make generate` | 分别检查或重新生成地址表、C 头文件和 SV 包 |
| `make size` | 查看构建分类、可清缓存、归档和备份的磁盘占用 |
| `make clean` | 清理模拟器编译缓存及 build/tmp，保留位流、固件、报告和 Vivado 检查点 |
| `make distclean` | 删除整个 build，保留 artifacts 和 backups |
| `make archive APP=interactive VERSION=trial-01` | 校验并打包本地发布文件，拒绝覆盖同名目录。见[构建目录与归档](../docs/verification/m13-2-build.md) |

[config/flow.yaml](../config/flow.yaml) 定义测试组合和默认路径，环境变量与 Make 命令行参数可以覆盖路径。`CROSS_COMPILE` 默认 riscv64-unknown-elf-，`JOBS` 默认 3，控制共享 Verilator 编译器的并行度。多个目标会写入同一组固件，请在一个 make 调用中依次指定，避免在同一工作区并发启动多个构建。

测试出错立即返回非零状态。查看 `build/reports/regression/<target>.json` 的 plan 及 results，后者记录已执行项目的状态和耗时。只有所有预期项目均为 PASS 才算通过。XSim 目标会额外核对通过标记和错误输出。`COMPILE_ONLY=1` 仅跳过 XSim 执行，对应结果标记为 COMPILED。完整 test 拒绝只编译或仅测单个 DEBUG 配置。

## FPGA builds · FPGA 构建

- `make synth` 生成综合检查点。`make impl` 从固件开始重建并检查布线、约束、CDC、DRC、建立、保持和脉宽。`make bit` 完成同样检查后才从 routed.dcp 生成 davinci_soc.bit。三个目标可以独立调用，无需逐个运行。
- synth、impl、bit、program 默认 DEBUG=1（标准版，有 CPU 调试，SD → Flash 0x400000 → UART）。DEBUG=0 只用于无调试实验（SD → UART）。构建两版时显式传 DEBUG=both，program 一次只接受一版。`make test` 始终仿真两版，不执行综合或布线。单独执行 `make sim` 时可用 DEBUG=1 或 DEBUG=0 选择一版。输出目录分别为 build/fpga/standard 与 build/fpga/experimental。
- `make ooc-system ISA=debug_soc` 用于独立实现。除五种 CPU 配置外还接受 irq_soc、io_soc、debug_soc。默认 rv32i。OOC 不计入完整板级时序验收。
- `make build-boot` 等早期工程使用原有 Vivado Tcl，可能覆盖同名构建产物。需保留 M09 恢复位流时请先备份。

**Hardware only · 仅实板使用**。以下操作不会被测试、综合或位流生成自动调用。

- `make program DEBUG=0` 或 `make program DEBUG=1` 会通过原生 JTAG 替换 FPGA 当前 SRAM 配置。要求已有相应的最新位流、通过报告检查且只连接一条预期的 Digilent / XC7A35T 链路。不会写配置 Flash。下载前会检查本地 RTL、约束和 Boot ROM 输入的修改时间。修改独立 APP 或 Shell 不要求重建位流。外部 FatFs 源码或工具链变化后，请主动重新生成位流。
- `make upload APP=hello PORT=/dev/ttyUSB0` 编译后向已处于 UART 引导状态的板子发送应用，需要 pyserial。省略 PORT 时仅自动选择唯一的 CH340。只运行可信固件。

## SD Shell · 串口目录操作

[RV Shell 使用指南](../docs/guides/rv-shell.md)提供从连接到运行应用的完整示例、备份文件说明和故障排查。

Use `make build-shell` to build offline or `make flash-shell` to build and install BOOT.BIN. The prompt shows the current FAT32 directory. Use
`help` or `--help` to discover commands. The interactive demo has a separate
`app>` prompt. Ctrl+C in that demo reboots into the root directory.

使用 115200 8N1，关闭终端本地回显。路径采用 FAT 8.3 短文件名，输入行和当前路径各限 127 个 ASCII 字符。

| 命令 | 行为 |
| --- | --- |
| `help`、`-h`、`--help` | 显示全部命令。用 `help ls`、`ls -h` 或 `ls --help` 查看单条用法 |
| `pwd`、`cd [目录]` | 查看或切换目录，支持绝对路径、相对路径、`.` 和 `..`。单独输入 `cd` 返回根目录 |
| `ls [目录]`、`tree [目录]` | 列出当前或指定目录，目录名后带 /。树形显示最多 8 层，超限标记为 [...] |
| `mkdir 目录` | 新建一级目录 |
| `clear` | 清屏并将光标移到左上角，需终端支持 ANSI |
| `put 文本`、`get` | 覆盖或读取当前目录的 NOTE.TXT。单独的 -h 和 --help 为帮助选项 |
| `boot` | 从任意目录启动根目录的 APP.BIN |

## OpenOCD + JTAG 写入板上 SD 卡

Keep the FAT32 card in the FPGA board. With the debug bitstream active, run
`make flash-sd IMAGE=path/to/app.elf RUN=1` to replace APP.BIN and start it.
UART is optional. Omit RUN=1 to return to the SD Shell.

1. 保持 GEN2 FAT32 卡插在开发板上，连接单个 Digilent USB JTAG，关闭 Vivado Hardware Manager。使用 OpenOCD 0.12、RV32 GCC/Binutils、PyYAML 和 XILFFS_SRC 指向的 FatFs。
2. 标准版可直接连接。若板上仍为无调试实验版，确认可替换当前配置后执行 `make program`。若缺少有效位流，先执行 `make bit DEBUG=1`。临时位流断电失效，写入卡的文件保留。
3. 等 Shell 空闲，确保没有 SD 写入或 DMA 传输。写卡将暂停 CPU 并覆盖当前 RAM 程序。保持供电，直到命令结束。

```sh
make build-shell
make flash-sd IMAGE=build/firmware/shell/APP.BIN RUN=1
```

也可传入链接到 0x10000000 的 RV32 ELF、Intel HEX、裸 BIN 或带 G2U1 头的 BIN。裸 BIN 从首字节执行，Intel HEX 缺省入口为 RAM 起点。仅加载可信程序。普通应用需自行实现 Ctrl+C 返回。更新 Shell 本身需明确执行 `make flash-shell`。

OpenOCD 通过 JTAG 将临时写卡程序和最多 16 KiB 一块的数据写入 RAM 并逐字读回。CPU 通过 SPI 和 FatFs 创建临时文件，读回校验 CRC32，备份旧文件后更名，再次读回校验并软复位。日志中的 `Hart 0 unexpectedly reset!` 在 CRC 校验成功后属于预期复位。以 `PASS SD` 和命令退出状态判断写卡结果，另用 115200 8N1 验证程序行为。

备份使用 APP.B00 至 APP.B99 或 BOOT.B00 至 BOOT.B99 的首个空名，临时文件使用 T00 至 T99。保留旧备份，满 100 份需手动归档。FAT32 更名过程不保证掉电原子性。中断后若缺少目标文件，用读卡器检查文件系统并从对应备份恢复。不要在写入中拔卡或按 RESET。

## Migration · 旧入口对照

旧路径相对 tools/。原先脚本的位置参数改用 ISA、DEBUG 或 SOURCE。两个兼容入口 check_offline.sh 和 check_dual.sh 已移除。旧版 check_core.sh 不带参数时测试 RV32I，当前 make test-core 默认测试完整机器模式。

| Previous script | Make target |
| --- | --- |
| `board/impl.sh` | `make impl` |
| `board/sim.sh` | `make sim` |
| `boot/build.sh` | `make build-boot` |
| `boot/check_rx.sh` | `make test-rx` |
| `boot/images.sh` | `make images-boot` |
| `boot/sim.sh` | `make sim-boot` |
| `bscan/build.sh` | `make build-bscan` |
| `bscan/sim.sh` | `make sim-bscan` |
| `check_dual.sh` | `make test-dual` |
| `check_m03.sh` | `make test-base` |
| `check_offline.sh` | `make test-offline` |
| `checks/check_bram_timing.sh` | `make test-bram` |
| `checks/check_core_contract.sh` | `make test-contract` |
| `checks/check_dtm_cfg.sh` | `make test-dtm-cfg` |
| `checks/check_isa.sh` | `make test-isa` |
| `checks/check_layout.sh` | `make test-layout` |
| `checks/check_mul.sh` | `make test-mul` |
| `checks/check_soc.sh` | `make test-map` |
| `core/check_core.sh` | `make test-core ISA=rv32i` |
| `core/check_forward.sh` | `make test-forward` |
| `core/check_muldiv.sh` | `make test-muldiv` |
| `core/check_rvc.sh` | `make test-rvc` |
| `debug/check_debug.sh` | `make test-debug` |
| `debug/check_tap.sh` | `make test-tap` |
| `dtm/build.sh` | `make build-dtm` |
| `dtm/sim.sh` | `make sim-dtm` |
| `fabric/check_bus.sh` | `make test-bus` |
| `fabric/check_fabric.sh` | `make test-fabric` |
| `fabric/check_memory.sh` | `make test-memory` |
| `ooc/check_fabric_ooc.sh` | `make ooc-fabric` |
| `ooc/check_memory_ooc.sh` | `make ooc-memory` |
| `ooc/check_mul_ooc.sh` | `make ooc-mul` |
| `ooc/check_system_ooc.sh` | `make ooc-system ISA=rv32i` |
| `peripherals/check_flash.sh` | `make test-flash` |
| `peripherals/check_io.sh` | `make test-io` |
| `peripherals/check_io_soc.sh` | `make test-io-soc` |
| `peripherals/check_irq_soc.sh` | `make test-irq` |
| `peripherals/check_irq_units.sh` | `make test-irq-units` |
| `peripherals/check_sd.sh` | `make test-sd` |
| `soc/build.sh` | `make build-soc` |
| `soc/check_legacy.sh` | `make test-legacy` |
| `soc/check_uart.sh` | `make test-uart` |
| `soc/images.sh` | `make images-soc` |
| `soc/sim.sh` | `make sim-soc` |
| `software/check_firmware.sh` | `make test-firmware` |
| `software/check_fs.sh` | `make test-fs` |
| `software/check_rtos.sh` | `make test-rtos` |
| `software/fs_build.sh` | `make fs-images` |
