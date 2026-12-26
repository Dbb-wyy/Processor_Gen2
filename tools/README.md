# Build and verification · 构建与验证

[Quick start](../README.md#quick-start) · [快速开始](../README.zh-CN.md#快速开始) · [依赖版本](../docs/verification/m10-offline.md) · [整机验收](../docs/verification/m11-simulation.md)

Run GNU Make from the repository root. The default goal prints help. All regression and implementation targets work without a board. Only `program` and `upload` access physical hardware.

在仓库根目录运行 `make` 查看帮助，`make list` 列出全部目标。首次体验只需 Python 3.9+、PyYAML、Verilator、Make、C++ 和支持 RV32 的 GCC/Binutils。完整回归还需要 C 编译器、OpenOCD、GDB、mkfs.fat、XSim 和两份外部源码。请先加载 Vivado 环境，在命令行指定 FREERTOS_KERNEL 和 XILFFS_SRC，示例见[中文首页](../README.zh-CN.md#复现完整构建)。

## Common targets · 常用入口

| Command | Scope · 覆盖范围 |
| --- | --- |
| `make doctor` | 检查工具路径和 FreeRTOS、FatFs 必要文件。实际版本兼容性由回归验证 |
| `make test-tools` | 工具链自测，检查任务覆盖、失败传播、日志、清理范围及上板前的参数检查 |
| `make test-core` | 默认 machine。ISA 可选 rv32i、rv32im、rv32imc、rv32imc_queue、machine |
| `make test-cores` | 上述五种配置分别与参考模型比对 |
| `make test-soc` | 存储、总线、引导、中断、外设、DMA、SD、Flash、FatFs、FreeRTOS、调试模块 |
| `make test-offline` | 基础规格、固件检查和 test-soc，使用 OpenOCD dummy，无需 XSim |
| `make test-dma` | DMA 单元测试。要验证 UART 和 SPI 并发，再跑 `make test-io-soc` |
| `make test-dual` | Verilator 和 XSim 共用前递与 GCC 外设并发测试 |
| `make test-tap` | 通过本机 Unix socket 运行 OpenOCD 和 GDB 仿真 |
| `make sim` | 板级 XSim，覆盖 MMCM、复位、UART 回退。可用 DEBUG 选择单版 |
| `make test` | 全部 36 项自带功能回归，含 test-offline、乘除法、五种核、TAP、双仿真器、板级及两项扫描链仿真 |
| `make test-legacy SOURCE=/path/to/app.c` | 可选的上代冒泡排序串口示例，外部输入不随仓库分发 |
| `make images-shell` | 构建 100 MHz 板用 G2U1 镜像，输出 build/sd-shell/BOOT.BIN 和 APP.BIN |
| `make images-m12` | 离线构建 10 份实板应用。串口操作见 [M12 验收步骤](../docs/bringup/m12-cpu.md) |
| `make firmware APP=hello` | 构建 software/examples/hello.c，输出 build/firmware/&lt;ISA&gt;/app/image.bin 等文件。默认 rv32imc_zicsr_zifencei |
| `make test-map` / `make generate` | 分别检查或重新生成地址表、C 头文件和 SV 包 |
| `make clean` | 清理 build 下的模拟器编译缓存，保留位流、固件、报告和 Vivado 检查点 |

[config/flow.yaml](../config/flow.yaml) 定义测试组合和默认路径，环境变量与 Make 命令行参数可以覆盖路径。`CROSS_COMPILE` 默认 riscv64-unknown-elf-，`JOBS` 默认 3，控制共享 Verilator 编译器的并行度。多个目标会写入同一组固件，请在一个 make 调用中依次指定，避免在同一工作区并发启动多个构建。

测试出错立即返回非零状态。查看 `build/reports/<target>.json` 的 plan 及 results，后者记录已执行项目的状态和耗时。只有所有预期项目均为 PASS 才算通过。XSim 目标会额外核对通过标记和错误输出。`COMPILE_ONLY=1` 仅跳过 XSim 执行，对应结果标记为 COMPILED。完整 test 拒绝只编译或仅测单个 DEBUG 配置。

## FPGA builds · FPGA 构建

- `make synth` 生成综合检查点。`make impl` 从固件开始重建并检查布线、约束、CDC、DRC、建立、保持和脉宽。`make bitstream` 完成同样检查后才从 routed.dcp 生成 davinci_soc.bit。三个目标可以独立调用，无需逐个运行。
- 默认 DEBUG=both，先构建调试版，再构建普通版。设置 DEBUG=1 或 DEBUG=0 可选其中一版。输出目录分别为 build/m11/board1 与 build/m11/board0。
- `make ooc-system ISA=debug_soc` 用于独立实现。除五种 CPU 配置外还接受 irq_soc、io_soc、debug_soc。默认 rv32i。OOC 不计入完整板级时序验收。
- `make build-boot` 等早期工程使用原有 Vivado Tcl，可能覆盖同名构建产物。需保留 M09 恢复位流时请先备份。

**Hardware only · 仅实板使用**。以下操作不会被测试、综合或位流生成自动调用。

- `make program DEBUG=0` 或 `make program DEBUG=1` 会通过原生 JTAG 替换 FPGA 当前 SRAM 配置。要求已有相应的最新位流、通过报告检查且只连接一条预期的 Digilent / XC7A35T 链路。不会写配置 Flash。
- `make upload APP=hello PORT=/dev/ttyUSB0` 编译后向已处于 UART 引导状态的板子发送应用，需要 pyserial。省略 PORT 时仅自动选择唯一的 CH340。只运行可信固件。

## Migration · 旧入口对照

旧路径相对 tools/。原先脚本的位置参数改用 ISA、DEBUG 或 SOURCE。常用的 check_offline.sh 和 check_dual.sh 仍可调用，内部转入 Make。旧版 check_core.sh 不带参数时测试 RV32I，当前 make test-core 默认测试完整机器模式。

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
