# M12.4 基础外设实板验收

2026-12-26，达芬奇 Lite，使用 [M12.2 普通版](m12-cpu.md) 的 100 MHz 位流。起初 DONE=1，拔卡并按系统复位后 UART 没有应答，原因未确定。核对位流 SHA-256 后重载 FPGA SRAM，UART 恢复。未改 RTL、Flash 或 SD 卡内容。

## 复现

使用空卡槽，确保四路 PWM 引脚没有外部驱动。关闭占用串口和 JTAG 的其他程序。先运行以下命令，已有同一普通版时可用外部 RESET 代替 program。

```sh
make images-m12 check-jtag
make program DEBUG=0
python3 tools/boot/accept.py io
```

看到 PWM ON 对应的按键操作提示后，观察两颗用户 LED，依次按下并松开 KEY0、KEY1，再插入并完全拔出 SD 卡。各状态保持约 1 秒。此时只检测卡槽开关。程序持续输出 PWM，保持无卡。随后运行以下命令。

```sh
mkdir -p artifacts/acceptance/io
openocd -f tools/bscan/sample_io.cfg >artifacts/acceptance/io/pwm.log 2>&1
python3 tools/bscan/check_io.py artifacts/acceptance/io/pwm.log
python3 tools/boot/accept.py io-reset
```

io-reset 向运行中的 [自检程序](../../software/examples/io_board.c) 发送 R，两次内部复位后分别重新加载同一程序。最后跳回 Boot ROM。首次实测分步上传和监听 GPIO，随后将流程合并为 io 子命令。io-reset 子命令已直接实测。

## 结果

- GPIO 的 SET、CLR 和 OE 通过。两灯交替闪烁，用户目视确认。输入从 7 分别变为 6、5、3，再各自恢复到 7。边沿掩码为 1、2、4，PLIC 领取 ID 6 后清除并完成。机械触点可能产生重复边沿。
- Timer0 和 Timer1 各执行一次 10 ms 单次定时，使用 MTIMER 核对，允许误差 50 µs。检查自动停表、标志清除与 PLIC 领取和完成 ID 4、5。这里使用轮询领取。
- SysCtrl 外部、软件、WDT 复位原因依次为 1、2、4。验证 FREEZE 读写和复位默认值。WDT 装载 1000 万周期，连续 4 次喂狗，每次等待 60 ms 核对剩余计数，最后停止喂狗并确认超时复位。

| PWM 引脚 | 目标周期 | 两轮平均周期（各轮） | 占空比目标 | 第一次有效采样 | 第二次有效采样 |
|---|---|---|---|---|---|
| V5 | 200 ms | 200 ms | 25% | 25.06% | 25.06% |
| AB1 | 200 ms | 200 ms | 75% | 75.09% | 75.12% |
| AA4 | 250 ms | 250 ms | 40% | 40.00% | 39.91% |
| AA1 | 250 ms | 250 ms | 60% | 60.03% | 59.97% |

OpenOCD 0.12 先显式选择 IDCODE，再按 XC7A35T FGG484 BSDL 使用 SAMPLE，读取 812 位边界寄存器并恢复 IDCODE。核对输出使能、数据和引脚回读。首轮存在 36 ms 主机采样空隙，弃用。两次有效采样各 3.4 秒，分别取得 3570、3497 个样本。拒绝超过 6 ms 的采样间隔或周期、脉宽偏差。此方法验证低频数字波形，未测电压、上升时间和高频抖动。未验收 SD 数据传输和调试停核冻结。
