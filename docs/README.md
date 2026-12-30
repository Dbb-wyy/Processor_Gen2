# 文档导航

[项目首页](../README.zh-CN.md) · [工程路线](roadmap.md) · [系统架构](architecture.md) · [地址映射](memory-map.md) · [构建和测试工具](../tools/README.md)

首次了解项目可以从[取指前端图解](guides/fetch-guide.pdf)开始。复现当前版本时，先按[完整构建](../README.zh-CN.md#复现完整构建)准备依赖，再看[仿真与时序检查](verification/m11-simulation.md)。

[工程路线](roadmap.md)列出了各阶段的交付范围。查 V1.0 的实测结论请看[标准版验收](bringup/m13-1-5-reset.md)，查当前输出路径请看[M13.2 构建目录与归档](verification/m13-2-build.md)。早期文档保留当时的设计方案和测试配置。例如 M03 提议比较静态预测，V1.0 实际使用顺序取指。

使用 G2R1 调试接口时，参阅 [JTAG 一次性启动与实板检查](bringup/m13-1-5-reset.md)。`make test` 可在没有开发板的电脑上运行。`make test-board` 会复位已连接的处理器并改变正在运行的程序。

| 目录 | 内容 |
| --- | --- |
| [design](design/) | [规格评审](design/m02-review.md)、[架构冻结清单](design/m03-freeze.md)、[ISA](design/m03-isa.md)、[五级流水线](design/m03-pipeline.md)与[调试接口](design/m03-debug.md) |
| [core](core/) | [存储与总线](core/m05-fabric.md)、[处理器核](core/m06-core.md)、[乘除法](core/m08-muldiv.md)、[压缩指令](core/m08-rvc.md)、[机器模式](core/m08-machine.md)与[中断](core/m08-irqs.md) |
| [bringup](bringup/) | [BSCAN](bringup/m04-bscan.md)、[DTM](bringup/m04-dtm.md)、[裸机固件](bringup/m04-firmware.md)、[首次上板](bringup/m07-bringup.md)、[UART 引导](bringup/m09-loader.md)、[100 MHz 实板验收](bringup/m12-cpu.md)、[基础外设实测](bringup/m12-io.md)、[SPI 和 I²C 实测](bringup/m12-storage.md)、[DMA 验收](bringup/m12-dma.md)、[系统验收](bringup/m12-system.md)与[标准位流验收](bringup/m13-standard.md) |
| [verification](verification/) | [SoC 联调与软件依赖](verification/m10-offline.md)、[双仿真器回归与 100 MHz 布线验收](verification/m11-simulation.md)、[工具链重构](verification/m11-5-toolchain.md)、[构建目录与归档](verification/m13-2-build.md) |
| [guides](guides/) | [RV Shell 使用指南](guides/rv-shell.md)、[Make 与串口 Shell](guides/host-shell.md)、取指前端入门讲义，提供 [PDF 版](guides/fetch-guide.pdf)与 [HTML 源文件](guides/fetch-guide.html) |
