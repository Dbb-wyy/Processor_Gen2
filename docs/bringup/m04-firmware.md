# M04.4 · 裸机镜像

```sh
make test-firmware
python3 tools/software/firmware.py boot
python3 tools/software/firmware.py app
python3 tools/software/firmware.py app software/examples/smoke.c --isa rv32imc_zicsr_zifencei
```

默认 rv32i，输出 build/firmware/boot/ISA/{boot,jump}/ 或 build/firmware/tests/ISA/app/ 下的 ELF、映射、反汇编、二进制和小端 32 位逐字 image.mem。支持传入一个或多个 C/汇编文件。boot 和 app 是独立测试镜像，boot 默认运行 ROM 内的 smoke。用 `python3 tools/software/firmware.py jump` 生成 M06 的 8 字节 ROM 跳板，配合 app 预载主 RAM 使用。M09 引导待实现。初始化 sp/gp、按需复制 data、清 BSS、调用 main，返回后自旋。含 Zicsr 时关闭全局中断并安装临时自旋陷阱入口。当前无堆、构造函数或操作系统。

回归在主机执行四个基础内存函数，交叉链接 boot/app × 两种 ISA，拒绝栈冲突，核对 ELF 加载段和逐字镜像。第一代 test_bubble_uart.c 已用 RV32I 重新链接，text 880 B。CPU 执行 smoke 后应得到 result=0x600dcafe，尚未执行。
