# M12.1–M12.3 实板验收

2026-12-25，达芬奇 Lite XC7A35T，基于 a806187 的 RTL。Vivado 识别到唯一的 xc7a35t_0，TCK 1 MHz。串口使用 CH340，115200 8N1。全程只配置 FPGA SRAM 和片上 RAM，未写 Flash，未更改原生 JTAG 设置。

| 阶段 | 操作及通过依据 |
| --- | --- |
| M12.1 · 50 MHz 基线 | M09 拒收错误长度、入口、CRC 和超时帧，随后应用 A 返回 ROM，应用 B 连续输出。手动按系统复位键后，重新上传中断程序并收到 IRQ PASS。 |
| M12.2 · 100 MHz 普通版 | 无卡回退到 UART。A、B 依次运行，B 的 1000 行输出与预期逐字节一致。首次下载及两次原生 JTAG 复下载均为 DONE=1，三次均能加载程序。 |
| M12.3 · CPU | 100 MHz 下连续三轮，第二次复下载后再一轮。每轮依次收到 CSR、RV32I、M、C、TRAP、RAM、PIPE、CPU 的 PASS。50 和 100 MHz 均实测 MSIP、MTIP、MEIP，收到 READY 后主机发送 U 触发 UART RX，PLIC 返回 ID 1，经三次 MRET 后收到 IRQ PASS。 |

[时钟程序](../../software/examples/clock_probe.c) 在 START 和 STOP 之间等待 mcycle 增加至少一亿。主机单调时钟测得 1.0013、1.0008、1.0007 秒。±5% 窗口用于识别倍频是否生效，串口和主机调度会引入误差。

[CPU 自检](../../software/examples/cpu_selftest.c) 覆盖整数运算、字节和半字写、FENCE.I 执行、八种 M 指令、除零和有符号溢出。[汇编向量](../../software/examples/cpu_vectors.S) 复用跨字 BNE 的两种源操作数顺序，通过错误路径上的 C.EBREAK 检查冲刷。每轮读写 96 KiB，执行 10 万次前递和访存相关循环。异常测试核对 mcause、mepc、mtval 和返回位置，包含 ECALL、EBREAK、非法指令、非对齐读写、预留窗口访问错误。该窗口一旦接入加速器，须替换测试地址。

## 复现

使用已安装 pyserial 的环境，关闭其他串口终端，取出 SD 卡。先在仓库根目录执行 make images-m12。多串口时给 accept.py 指定 --port。M09 采用 M11.5 隔离目录里与当前 RTL 一致的构建，保留了旧恢复位流。参考 [M09](m09-loader.md) 加载 50 MHz 版本后执行以下命令。

```sh
python3 tools/boot/board_check.py
# 按一次系统 RESET，松开后再执行下一条
python3 tools/boot/accept.py irq
```

100 MHz 使用 [M11](../verification/m11-simulation.md) 普通版。缺少有效位流时先执行 make bit DEBUG=0。以下 program 命令会替换板上易失配置。每条命令成功后再继续。

```sh
make program DEBUG=0
python3 tools/boot/accept.py clock
python3 tools/boot/upload.py build/firmware/boot/uart-loader/return_rom.bin --expect A
sleep 1
python3 tools/boot/accept.py stream
make program DEBUG=0
python3 tools/boot/accept.py clock
for i in 1 2 3; do python3 tools/boot/accept.py cpu || break; sleep 1; done
python3 tools/boot/accept.py irq
make program DEBUG=0
python3 tools/boot/accept.py cpu
python3 tools/boot/accept.py clock
```

stream 会持续打印，irq 结束后停在运行库，需复位或重新配置。cpu 与 clock 会跳回 ROM。板测位流 SHA-256 如下。

- 50 MHz · `8c9f08bd8fb7a8d297a46c8c041f627059215aeda4010395dc379f0b7f0ca9fa`
- 100 MHz DEBUG=0 · `226cf4eceecdc44e3da5ebdb39b4a20835eb8afc212b1a2f524faa6bd6b280f1`

本次未覆盖调试版、DMA 并发、其他外设、真实介质启动、FreeRTOS 和长时间稳定性。
