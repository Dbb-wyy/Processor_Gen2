# Processor_gen2

面向正点原子达芬奇 Lite（XC7A35T-FGG484-2）的五级流水线 RISC-V SoC 项目。目标是运行 GCC 编译的 RV32IMC_Zicsr_Zifencei 裸机程序和 FreeRTOS。

[工程路线](docs/roadmap.md) · [系统架构](docs/architecture.md) · [M03 冻结清单](docs/m03-freeze.md) · [地址映射](docs/memory-map.md)

[单链测试](docs/m04-bscan.md)和[双链 DTM](docs/m04-dtm.md)已完成实板验证。[裸机工具](docs/m04-firmware.md)可生成镜像。[存储和互连](docs/m05-fabric.md)已通过功能仿真和 100 MHz 独立时序验证，[M06 五级核](docs/m06-core.md)已通过指令比对及 100 MHz 联合独立实现。[M07 板级验证](docs/m07-bringup.md)已在 50 MHz 下通过，实测连续 1,000 行串口输出。[M08.1 乘除法](docs/m08-muldiv.md)已通过 RV32IM 核级回归。[M08.2 压缩指令](docs/m08-rvc.md)的五级 RV32IMC 直通版已通过功能仿真和 100 MHz 联合独立布线检查，带缓冲版保留为备选。[M08.3 机器模式](docs/m08-machine.md)已接入五级核。[M08.4 中断外设](docs/m08-irqs.md)已通过 C 程序仿真及 100 MHz 联合独立时序检查。[M09 串口引导](docs/m09-loader.md)已在同一位流下实测两份应用，见[暂停点与后续工作](docs/roadmap.md)。主 XPR 仍是初始工程，实验使用独立批处理构建。

[M10 离线验证](docs/m10-offline.md)覆盖扩展 SoC、DMA、SDHC、FatFs、Flash 只读启动、FreeRTOS Shell 和 C2 仿真调试。板上基线仍为 M09。

[M11 整机离线验收](docs/m11-simulation.md)通过双仿真器专项回归和板级 XSim。调试版与普通版均已通过 100 MHz Vivado 布线后时序检查。

## 离线检查

在项目根目录运行下列命令。需要 Python 3、PyYAML、Verilator、C++ 编译器、Make、RISC-V 裸机 GCC 工具链和 OpenOCD。默认交叉编译前缀为 `riscv64-unknown-elf-`。

```sh
sh tools/check_m03.sh
sh tools/check_firmware.sh
sh tools/check_memory.sh
sh tools/check_bus.sh
sh tools/check_fabric.sh
sh tools/check_core.sh
sh tools/check_muldiv.sh
sh tools/check_core.sh rv32im
sh tools/check_core.sh rv32imc
sh tools/check_core.sh rv32imc_queue
sh tools/check_core.sh machine
sh tools/check_irq_units.sh
sh tools/check_irq_soc.sh
```

另可在已加载 Vivado 环境的终端运行乘法器独立综合。开发环境使用 Vivado 2025.2.1。

```sh
sh tools/check_mul_ooc.sh
```

## 目录约定

- `config/` 存放 SoC 映射源和 OpenOCD 目标配置。
- `rtl/` 存放 SystemVerilog 接口和生成的地址包。
- `verification/` 存放协议、时序和运算单元验证样例。
- `software/` 存放板级支持代码。
- `tools/` 存放生成与验证脚本。
- `docs/` 存放规格、评审记录和讲义。

修改 `config/soc.yaml` 后运行 `python3 tools/gen_soc.py`，将更新后的地址表、SystemVerilog 包与 C 头文件一并提交。
