# M13 · 标准位流与主机命令验收

2026-12-26，正点原子达芬奇 Lite，XC7A35T，100 MHz。日常命令见[工具说明](../../tools/README.md)，串口命令见[电脑与板卡的边界](../guides/host-shell.md)。

后续版本的 JTAG 一次性启动和验收入口见 [M13.1.5](m13-1-5-reset.md)。

## 标准配置

- `make bit`、`make program`、`make synth`、`make impl` 默认 DEBUG=1。原生 FPGA 下载链保留，CPU 调试由 USER2 和 USER3 提供。连接失败时不会自动重配 FPGA。DEBUG=0 只用于无 CPU 调试的对照实验。
- 标准 ROM 依次尝试 SD、Flash 只读槽 0x400000、UART。Flash 槽内有有效应用时，无卡复位会启动该应用。需要通过无卡 UART 引导做实验时，使用 `make bit DEBUG=0` 和 `make program DEBUG=0` 加载实验版，断电回到持久配置。
- `make program` 只写 SRAM。常用命令不提供自动更新配置 Flash 的路径。SD 卡 APP.BIN 和 BOOT.BIN 分别由 `make flash-sd` 和 `make flash-shell` 管理。

## 本次验收记录

1. 生成的启动 ROM 与 M12.10 验收镜像逐字节相同。Vivado 2025.2.1 布线完成，WNS +0.034 ns，WHS +0.035 ns。时序、布线、CDC、DRC、脉宽检查通过。新位流的 SHA-256 为 `814e77852391a1080b3244e84bc061a26ce2679ca93367ac9c59f16d8347942a`。
2. 读取两份 16 MiB N25Q128 完整备份，内容一致。备份 SHA-256 为 `f5798c40a3627ff8c346ef7a3e0fef2c4bf968e37bf47c16c5f248e8f41156ec`。核对原配置镜像、未使用区和应用槽后，才试运行新位流。
3. SRAM 临时配置 DONE=1，无卡串口重复输出 GEN2 FLASH BOOT PASS。`make debug APP=interactive` 入口 PC=0x10000000，单步到 0x10000004，硬件断点命中 main。`make run APP=interactive`、`make monitor`、`make dev APP=interactive` 实测通过。输入 upper rv32 得到 RV32，Ctrl+C 软复位回到原 Flash 应用，Ctrl+] 退出终端。
4. SPIx1 MCS 只含 0x000000–0x21728B 的 FPGA 配置，核对其内容与 SRAM 实测位流一致。使用 Vivado 按文件范围擦写，Program/Verify 通过。
5. 重新读回整片 16 MiB，校验配置区与 MCS 一致，配置末尾之后所有字节均与原备份相同，包含 0x400000 的应用槽。写后全片 SHA-256 为 `5ecac5bd80aff4aef06a354112c306c57260fb34831f8ef8a8fa015d3778c716`。从 Flash 重载后 DONE=1，无卡串口继续输出原应用签名。
6. 工具链 23 项测试、固件检查、静态 JTAG 检查、OpenOCD 模拟 TAP 和双配置 XSim 板级仿真通过。仿真检查了标准版 SD 失败后的四个 Flash 头字读取和无有效镜像时的 UART 回退。无调试实验版仍直接回退到 UART。
7. 断电至少 3 秒并插回 GEN2 卡，开机后没有重下位流。验证目录 Shell、clear 的 ANSI 序列、ls --help、tree、boot 启动 SD 交互应用和 Ctrl+C 返回。随后通过 JTAG 直接加载 interactive 到 RAM，`make run APP=interactive` 耗时 0.39 秒，串口核对 `upper ram` 返回 RAM，Ctrl+C 再次回到 Shell。未重新写入 SD。
8. 冷启动首次 pwd 回显正确但返回 ERR，重发成功。额外 10 次开关串口、100 次 pwd 及 10 次启动 SD 应用再 Ctrl+C 返回并立即 pwd 均通过。该复测未重复物理断电，首次异常的原因尚未确定。

备份和硬件日志位于本机 artifacts/acceptance/V1.0/build/m13/flash、artifacts/acceptance/V1.0/build/m13，不随 Git 分发。应用槽内容是原有的 Flash 探针，未将 SD 卡应用复制到该槽。
