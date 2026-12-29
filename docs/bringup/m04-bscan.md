# M04.1–2 · USER2 实板验收

2026-12-19，正点原子达芬奇 Lite，Vivado 2025.2.1、OpenOCD 0.12.0。独立设计仅使用专用 JTAG，无板级用户引脚，无系统时钟。下载仅替换 FPGA 易失配置，未写 Flash。主工程不包含此测试顶层。

## 从根目录复现

先加载 Vivado 环境。前两步离线执行，硬件步骤要求只连接目标 Digilent 下载器并释放其他工具占用。仅在允许覆盖当前 FPGA 运行设计时执行 program。每一步成功后再继续。

```sh
make sim-bscan
make build-bscan
(cd build/fpga/legacy/bscan && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl)
(cd build/fpga/legacy/bscan && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl -tclargs program)
openocd -f tools/bscan/scan.cfg
(cd build/fpga/legacy/bscan && vivado -mode batch -source ../../../../tools/bscan/hardware.tcl -tclargs program)
```

确认两次下载都报告 JTAG DONE=1，中间扫描报告 PASS。目标文件 build/fpga/legacy/bscan/probe.bit 不提交。仅用本测试位流执行 scan.cfg，后续 DTM 复用 USER2 时不能再用本协议。

## 协议与结果

- [测试顶层](../../verification/bscan/probe.sv) 使用 BSCANE2 链 2，IR 长 6，USER2 为 0x03。DR 长 64 位，低字先传，每字低位先传。Capture 装载低字 0x12345678 和高字旧 scratch。仅在选中、恰好移入 64 位且低字等于 0x57524954 时，Update 将高字写入 scratch。读操作送全零。TAP Reset 清零。
- [XSim 测试](../../verification/bscan/probe_tb.sv) 从 JTAG_SIME2 驱动真实原语模型。通过读写、63/65 位、切换 USER1 后写入无效、TAP 复位。沙箱中 XSim 启动失败，外部执行同一快照通过。
- Vivado 实现结果为 57 LUT、103 FF、1 BSCANE2。TCK 约束 10 MHz，内部建立余量 96.811 ns，保持余量 0.105 ns。无未约束内部端点。初版 CFGBVS-1 已按板卡开发指南第 37、153 页核对并补入 CFGBVS=VCCO、CONFIG_VOLTAGE=3.3。重建后 DRC 为零。
- 下载器 Digilent USB Device，0403:6014，单 TAP 0x0362D093。两种工具均设 TCK 1 MHz。Vivado 初次下载 DONE=1，释放后 OpenOCD 读到 0x12345678 和初值零，交替写入 0x55555555、0xAAAAAAAA 共 64 次，逐次回读通过，最后清零。OpenOCD 退出后 Vivado 再次下载 DONE=1 并释放硬件。无 CPU target 的 GDB 提示符合本阶段配置。
- 仅验证配置和自定义扫描分时共用下载器。下一项 M04.3 用 USER2/USER3 接入 DTM 和模拟 DMI，从 OpenOCD 验证 busy、复位、跨域与响应归属。GDB、CPU 停核及 ELF 加载尚未验证。
