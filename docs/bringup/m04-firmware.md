# M04.4 · 裸机镜像

以下命令从仓库根目录生成 M04.4 的独立测试镜像。双链传输的板级验收见 [M04.3](m04-dtm.md)。后来完成的 [M09 UART 引导](m09-loader.md) 和 [M12.9 FreeRTOS 实板验收](m12-system.md#m129-freertos) 使用各自的固件入口。

```sh
make test-firmware
python3 tools/software/firmware.py boot
python3 tools/software/firmware.py app
python3 tools/software/firmware.py app software/examples/smoke.c --isa rv32imc_zicsr_zifencei
```

默认 `rv32i`，输出 `build/firmware/boot/ISA/{boot,jump}/` 或 `build/firmware/tests/ISA/app/` 下的 ELF、映射、反汇编、二进制和小端 32 位逐字 `image.mem`。支持传入一个或多个 C/汇编文件。`boot` 和 `app` 是独立测试镜像，均默认编译 `smoke.c`。用 `python3 tools/software/firmware.py jump` 生成 M06 的 8 字节 ROM 跳板，配合 `app` 预载主 RAM 使用。裸机运行库初始化 `sp` 和 `gp`、按需复制 `.data`、清 `.bss`、调用 `main`，返回后自旋。含 Zicsr 时关闭全局中断并安装临时自旋陷阱入口。这个测试运行库的范围是裸机启动与基础内存函数。

M04.4 回归在主机执行四个基础内存函数，交叉链接 `boot` 和 `app` 的两种 ISA 配置，拒绝栈冲突，核对 ELF 加载段和逐字镜像。第一代 `test_bubble_uart.c` 已用 RV32I 重新链接，`.text` 为 880 B。后续 [M06 核级仿真](../core/m06-core.md#验收) 执行了默认 C 程序，并核对 `result=0x600dcafe`。
