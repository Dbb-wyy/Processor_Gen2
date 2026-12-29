# M04.3 · 双链传输与跨域验收

2026-12-19，XC7A35T-2，板载系统时钟 V4 50 MHz，TCK 实测 1 MHz、约束 10 MHz。独立测试工程，未加入主 XPR。依据达芬奇 Lite 指南第 37、153 页设置 CFGBVS=VCCO 与 CONFIG_VOLTAGE=3.3。无启动模式修改。两版重建后 DRC 均为 0。

## 从根目录复现

先运行 [M04.1](m04-bscan.md) 的离线构建以备回切。只连接一台目标下载器。确认当前 SRAM 设计可被覆盖，关闭其他硬件客户端。以下前四步离线，后三步操作实板。每步成功后再继续。

```sh
python3 tools/check_jtag.py
make sim-dtm
make build-dtm
make test-dtm-cfg
(cd build/fpga/legacy/dtm && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl -tclargs dtm)
openocd -f tools/dtm/scan.cfg
(cd build/fpga/legacy/bscan && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl -tclargs program)
```

## 范围及记录

- USER2 读取 DTMCS 初始值 0x3071。USER3 每帧 41 位。模拟目标的 0x04 为读写数据、0x11 为固定状态、0x40 为成功写计数、0x41 为 10 ms 慢读、写 0x42 清空模拟目标状态。其余地址返回失败。模拟地址不可作为正式 DM 寄存器表。
- 每端两级采样数据、三级同步事件，发起方在收到确认前不更改负载。跨域路径限定 15 ns。TAP 复位作废未决结果并保持握手相位，已经进入目标的写允许完成。恢复 TCK 后先给足 3 个空闲周期。目标清状态不复位握手端，两个端点随 FPGA 配置同时初始化。
- XSim 与 OpenOCD 原始 IR/DR 扫描均通过寄存器写读、非法访问、sticky busy/failed、dmireset、写计数防重发、停 TCK、未决时 TAP 复位和目标清状态。两轮分别完成 Vivado 下载、OpenOCD 退出、Vivado 切回 M04.1，均 DONE=1。首轮回切后复测固定 ID 和 64 次交替写读通过。未写 Flash。
- 实现 209 LUT、367 FF、2 个 BSCANE2。首版 CDC-1 严重项 197 条，修正后为 0。保留两条 CDC-6 多位同步警告，依赖上述负载保持和握手约束，集成后复查。见本地 build/fpga/legacy/dtm 下 cdc.rpt、timing.rpt、drc.rpt。
- 本阶段验证 DTM 和模拟 DMI。OpenOCD 原生 RISC-V target 的 hart 枚举、完整 DM、独立域掉电、系统复位隔离和 GDB 尚未验收。调试目标不可访问 FPGA 配置控制器。
