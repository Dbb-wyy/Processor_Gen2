# Processor_gen2

面向正点原子达芬奇 Lite（XC7A35T-FGG484-2）的五级流水线 RISC-V SoC 项目。目标是运行 GCC 编译的 RV32IMC_Zicsr_Zifencei 裸机程序和 FreeRTOS。

[工程路线](docs/roadmap.md) · [系统架构](docs/architecture.md) · [M03 冻结清单](docs/m03-freeze.md) · [地址映射](docs/memory-map.md)

当前已完成架构冻结。仓库包含接口定义、验证样例和初始 Vivado 工程，尚无完整 CPU 或可上板的 SoC。下一阶段为 M04.1 独立 BSCAN 验证。

## 离线检查

在项目根目录运行下列命令。需要 Python 3、PyYAML、Verilator、C++ 编译器、Make、RISC-V 裸机 GCC 工具链和 OpenOCD。默认交叉编译前缀为 `riscv64-unknown-elf-`。

```sh
sh tools/check_m03.sh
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
