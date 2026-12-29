# M13.1.5 · JTAG 一次性启动与实板检查

达芬奇 Lite 标准版运行在 100 MHz。现有 USB JTAG 链同时提供原生 FPGA 配置和 CPU 调试。需要已加载支持 G2R1 的标准位流、OpenOCD 0.12、Python pyserial 和独占的 USB UART。开始前等板上的存储操作结束，释放 Vivado Hardware Manager 和串口终端。

## 一次性复位

| 命令 | 本次复位后的启动来源 |
| --- | --- |
| `make reset` 或 `make reset MODE=auto` | 原启动顺序，SD `BOOT.BIN` → Flash `0x400000` → UART |
| `make reset MODE=shell` | 仅校验并启动 SD `BOOT.BIN` |
| `make reset MODE=app` | 仅校验并启动 SD `APP.BIN` |
| `make reset MODE=flash` | 仅校验并启动 Flash `0x400000` 应用 |
| `make reset MODE=uart` | 直接进入 G2U1 UART 引导程序 |

仅选择已确认可信的启动镜像。主机先打开 UART，再核验 FPGA TAP 和 G2R1 能力，最后拉起并释放 DMI `ndmreset`。显式模式以本次 ROM 发出的 `G2R1 <mode> OK` 为成功证据。SD 或 Flash 的目标镜像缺失或校验失败时，ROM 输出 `G2R1 <mode> FALLBACK UART` 并进入 UART 引导，命令返回失败。`auto` 的成功状态表示 SoC 复位已释放。可用 `make monitor` 连接并检查实际运行的应用。

普通上电、按键复位和软件复位沿用原启动策略。Shell 的 `boot` 仍用软件复位启动 APP.BIN，interactive 的 Ctrl+C 仍通过软件复位返回 Shell。

## 实板检查

```sh
make test-board
make test-board BOARD_TRUST=shell,app,flash,ram
```

默认运行 DMI 能力检查、一次 UART 直启和 G2U1 的 `H`、`E` 握手。握手使用会在加载前被拒绝的零长头。可逐项启用实板已有的可信测试固件，或用逗号分隔组合。

| 选项 | 装载与核验 |
| --- | --- |
| `shell` | 现有项目 Shell 的 `BOOT.BIN`，检查根目录提示符和只读 `pwd` |
| `app` | 已确认的 interactive `APP.BIN`，检查启动横幅和 `upper gen2` 响应 |
| `flash` | 已确认的只读槽 `flash_probe`，检查 `GEN2 FLASH BOOT PASS` |
| `ram` | 本地构建固定的 `hello.c`，JTAG 加载并读回主 RAM，检查 `GEN2 RV32I C PASS 43` |

实板目标的写入范围限于复位控制和明确启用的易失 RAM 检查。未授权运行的镜像和必须现场操作的项目标为 `MANUAL`。目标身份失败时，依赖该身份的项目标为 `BLOCKED`。首个板上检查失败后至多尝试一次强制 UART 恢复，保留原始失败并继续独立项目。任一失败使最终命令返回非零。

验证时只接受本轮交互产生的响应。每次发送探测请求前，工具把已收到的数据保留在日志中，后续匹配会跳过这些字节。引导握手分别核对单字节 `H` 和 `E`，Shell 与 interactive 核对命令回显和执行结果。`hello.c` 会循环打印标识，因此 RAM 测试在 OpenOCD 读回并恢复运行后，等待下一条完整标识，避免把旧程序的输出算作本轮成功。

检查结束后，开发板继续运行最后启动的程序。默认检查成功后停在 UART 引导程序，全选成功后停在 RAM 中的 `hello.c`。工具不会自动重启到其他介质。恢复 Shell 前，先确认卡内镜像可信且当前允许复位，再执行 `make reset MODE=shell`。

`PORT` 默认自动选择唯一 CH340，`BAUD` 默认 115200，`JTAG_KHZ` 默认 1000。`BOARD_TIMEOUT` 控制单次 OpenOCD 操作和每项串口等待的秒数，默认 8，范围 1–60。每次命令的报告和原始日志见 `artifacts/acceptance/{reset,test-board}/run-*/report.json` 同目录下的 `*.uart.bin` 和 `*.openocd.log`。`make test` 仍是离线测试。

读取报告时，先看顶层 `status`。工具在每个步骤前后原子替换报告。`RUNNING` 表示尚未正常收尾，进程中断时可从 `active` 了解当时在执行哪一步。只有 `PASS` 才表示本轮已启用的检查全部通过。`results` 中的 `MANUAL` 不计入通过项，`FAIL` 和 `BLOCKED` 会使整轮失败。自动恢复成功也会保留最初的失败结论。

## 从旧版升级时的验收顺序

以下步骤留给允许重配、复位并能现场恢复的时段。纯离线开发只运行 `make test` 或其中的专项。即使只读存储介质，实板检查也会中断当前程序。

1. 对照[上一版记录](m13-standard.md)确认目标。M13 的调试位流可以连接 OpenOCD，但缺少 G2R1。遇到能力检查失败，先确认位流版本，不要反复发复位命令。
2. 确认 SRAM 中的程序可以丢弃，且上电默认路径可能运行的应用均可信。用 `make program DEBUG=1` 临时加载已通过时序检查的位流。保留原配置 Flash，不自动升级持久镜像。
3. 用默认 `make test-board` 确认 G2R1 身份和 UART 直启。保持原卡在槽内，全程无需切换介质。再按已核实的镜像选择 `BOARD_TRUST`，检查每一项的输出和报告。
4. 确认默认启动路径上的镜像可信后，用 `make reset` 选择默认启动顺序。用 `make monitor` 连接并输入 `pwd`，验证实际回到 SD Shell。终端可能错过开机提示符，首次响应如为 `ERR`，保留现场记录，不用后续成功覆盖第一次错误。
5. 实体按键、卡槽触点和真实掉电重启单独验收。临时位流的掉电会重新装载原 Flash 配置，不能据此宣称新版已经持久化。

## 接口与实现

| 地址 | 含义 |
| --- | --- |
| DMI `0x70` | G2R1 能力签名 `0x47325231`，只读 |
| DMI `0x71` | 待用启动模式，0/1/2/3/4 对应 auto/shell/app/flash/uart |
| SYSCTRL `0x3000A010` | ROM 对已锁存模式的一次性读取消费 |

DMI `ndmreset` 上升沿复制并清除待用模式。连续两次复位使用各自的模式，未被消费的旧选择随下次复位替换。系统外部复位清除两个值。原 `SYSCTRL.BOOTSEL` 仍在软件复位时保留，由 WDT 或外部复位清零。DMI `ndmreset` 继续沿用原外部复位语义。

OpenOCD 暂停后台轮询后写入并读回模式，再确认复位的拉起与释放。失败路径会尝试清除待用模式，恢复轮询并报告遇到的错误。

## 离线验证范围

| 目标 | 重点检查 |
| --- | --- |
| `make test-debug` | G2R1 签名、无效模式、连续复位和外部复位清空选择 |
| `make test-tap` | 用本机模拟 TAP 运行实际 OpenOCD 脚本，验证复位、RAM 读回和非零入口 |
| `make test-tools` | 用内存桩和 Tcl 桩注入错误，检查旧串口数据、误识别、清理失败、超时及中断报告 |
| `make test-fs` | 模拟 FAT32 卡。从 Shell 强制转到损坏的 Flash 镜像，确认进入 UART，然后不重写 DMI 模式直接复位，检查回到 Shell |
| `make test-flash` | 单线与四线分别覆盖默认和强制启动。损坏镜像必须返回 G2U1 的 H/E 响应，且不能跳入 RAM |
| `make sim` | XSim 检查 100 MHz、重锁、默认回退路径，以及标准版指定 UART 时不访问 SD 和 Flash |

连续复位用例特意跳过第二次模式写入。单独执行 `make reset` 会显式写入 0，仅凭该命令成功无法验证上一次模式已被硬件消费。

### 两种启动介质同时存在时

`make test-fs` 还会在 100 MHz、`DEBUG=1` 的 SoC 仿真中同时连接 SDHC 和 SPI Flash 模型。三个测试应用分别输出 `MIXED SD`、`MIXED FLASH` 和 `MIXED UART`。测试既检查最终运行的程序，也统计两个接口的实际访问。日志位于 `build/sim/verilator/fs-mixed/`。

| 场景 | 预期运行来源 | 必须满足的条件 | 日志 |
| --- | --- | --- | --- |
| SD 和 Flash 均有效，默认启动 | SD | 读取卡上镜像，Flash 片选始终无效 | `sd-first.log` |
| SD 和 Flash 均有效，指定 Flash | Flash | SD 无片选、无时钟、无读取 | `force-flash.log` |
| SD 镜像 CRC 错误，默认启动 | Flash | 先读取 SD 镜像，再读取 Flash 有效槽 | `sd-to-flash.log` |
| SD 镜像 CRC 错误，指定 Shell | UART | 保持 Flash 未选中，收到回退标记，完成 H/D/K 握手并执行 UART 送入的应用 | `strict-sd.log` |

四种场景均禁止写卡。指定 Shell 时即使 UART 恢复成功，主机仍会把原 Shell 启动请求记为失败。

### 标准位流

混合仿真重新生成的 `build/sim/verilator/fs-mixed/boot.mem` 与标准实现的 `build/fpga/standard/boot.mem` 逐字节一致。可在仓库根目录用 `cmp build/sim/verilator/fs-mixed/boot.mem build/fpga/standard/boot.mem` 复核。

Vivado 2025.2.1 的标准位流在 100 MHz 下完成实现，WNS +0.033 ns，WHS +0.081 ns，WPWS +3.870 ns。V1.0 报告位于 `artifacts/releases/V1.0/reports`。位流 SHA-256 为 `da22930950b1efd5cbb7b9280874af44ec7960b4c52a656ec4c09167604a04e1`。

## 2026-12-27 实板验收

达芬奇 Lite 的原 GEN2 卡全程保持插入。通过原生 JTAG 将上述标准位流加载到 XC7A35T SRAM，Vivado 报告 `DONE=1`。这一阶段仅试运行 SRAM 位流，随后单独完成配置 Flash 更新。

| 检查 | 实测结果 |
| --- | --- |
| `make test-board BOARD_TRUST=shell,app,flash,ram` | 身份、UART、Shell、交互 APP、Flash、RAM 六项通过。收到 H/E、根目录、upper 命令的 GEN2 响应、Flash 标识和 RAM 的 PASS 43 |
| 一次性启动 | 在同一 OpenOCD 会话中指定 Flash，确认 Flash 应用输出后读取 DMI 0x71 为 0。不再写入模式，直接触发第二次 ndmreset，回到 SD Shell，pwd 返回 / |
| 显式 auto | 原卡在槽内，默认顺序进入 Shell，pwd 返回 / |
| 超时和单次恢复 | 向 UART 加载器发送 G2U1，收到 H 后只发一个头字节。ROM 超时返回 E，测试桩据此注入一次失败。验收工具保留 FAIL，只执行一次恢复并通过 H/E 握手。后续 Shell 和 pwd 通过 |

本机证据分别在 `artifacts/acceptance/V1.0/build/test-board/run-1g4e2rxz/`、`artifacts/acceptance/V1.0/build/m1315-board/run-r5x_ky7a/` 和 `artifacts/acceptance/V1.0/build/test-board/run-vl67rjlg/`。最后一份报告的 FAIL 是故障注入所要求的结果。自动恢复的验证范围仅为上述通信故障。本阶段未做物理断电、按键或热插拔验证。

### 配置 Flash 固化

2026-12-27 在同一块板上完整读取 N25Q128 两次。两份 16 MiB 备份均与 M13 写后镜像一致，原应用槽 CRC 校验通过。核对 SPIx1 MCS 与已验收的位流后，Vivado 仅按文件范围写入配置区 `0x000000–0x21728B`，Program/Verify 成功。

整片读回与预期镜像逐字节一致，配置区之后的全部内容未变，包括 `0x400000` 的应用槽。写后整片 SHA-256 为 `0c3a604d8d06f256afe52bdbc6f9df5dcd3bf546ea8386becf9350f7f7ac38dd`。

通过 `boot_hw_device` 从 Flash 重载，DONE=1，串口出现 `rv:/>`。未重新下载位流，直接执行 `make test-board BOARD_TRUST=shell`，G2R1 身份、UART 握手和 Shell 的 pwd 均通过。物理冷启动见下节。备份和日志位于本机 `artifacts/acceptance/V1.0/build/m1315/flash/`，重载后验收见 `artifacts/acceptance/V1.0/build/test-board/run-_h57z145/`。

### V1.0 物理冷启动与调试复测

2026-12-27，保持 GEN2 卡在槽内，拔下供电的两根 USB-C 线，确认电源灯熄灭，至少 3 秒后先接串口，再接 JTAG。主机记录到 CH340 离线和重新枚举。未执行 RESET、下载位流或加载 RAM 程序，串口在主机发送命令前输出了 `rv:/>`。

临时主机脚本首次发送了字面量反斜杠和 r。退格清除未提交的输入、改用回车后，首条实际执行的 `pwd` 返回根目录。OpenOCD 0.12 识别到 G2R1 和 4 个触发器。暂停处理器并执行单步，PC 从 `0x10000BAA` 前进到 `0x10000BAC`。恢复运行后再次执行 `pwd`，仍返回 `/`。记录见本机 `artifacts/acceptance/V1.0/build/v1.0/cold.log` 和 `artifacts/acceptance/V1.0/build/v1.0/pc-step.log`。

### V1.0 全量回归

2026-12-27，依赖检查 `make doctor` 通过，单次 `make test` 按计划顺序完成全部 37 项，均为 PASS。包括混合启动、模拟 TAP、Verilator 与 XSim 交叉验证、两种调试配置的板级仿真和扫描链仿真。验收时保留的日志与报告位于本机 `artifacts/acceptance/V1.0/build/v1.0/test.log` 和 `artifacts/acceptance/V1.0/build/v1.0/test.json`。
