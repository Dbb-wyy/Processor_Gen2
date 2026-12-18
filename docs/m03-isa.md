# M03.1 · ISA 与软件 ABI（已确认）

v1.0 采用单核 RV32IMC_Zicsr_Zifencei，机器模式 M 和独立 Debug Mode。GCC 使用 `-march=rv32imc_zicsr_zifencei -mabi=ilp32`。ELF32、小端、软浮点调用约定、栈 16 字节对齐。Boot ROM、应用及 FreeRTOS 使用相同 ABI。暂缓 A、F、D、B、V 和自定义指令。禁用 A 后需核对内核移植及第三方库的原子操作依赖，单核临界区不能替代 DMA 缓冲所有权。

## 实施边界

- M06 从 RV32I 子集开始回归。M03 就需定义半字对齐取指、跨字拼接、冲刷及原始指令长度传递。M08 完成所选扩展后才能加载完整配置软件。无 C 的工具链对照组为 rv32im_zicsr_zifencei。
- M 实现全部八条，测试高半乘积符号组合、除零、最小负数除 -1。Zicsr 六条及 M 模式 CSR 权限、异常和中断分开验证。Zifencei 需先等代码写入完成，再丢弃旧取指状态；DMA 先等完成，调试写入在恢复时另行同步。
- 跳转链接地址、单步和取指错误需保留原始 PC。验证 32 位指令从字内 +2 开始、跨界第二半字不可读、跳转时丢弃半条指令。调试器分别测试 16 位 C.EBREAK 和 32 位 EBREAK，不覆盖邻接半字。
- FreeRTOS 端口单独审查同步异常返回路径。ECALL 为 4 字节，仅在明确跳过该调用时推进 4。中断原址恢复，其他异常按原因重试、终止或经确认跳过。禁止对所有同步异常无条件加 4。Debug Mode 独立处理 dpc。

## 工具链检查

运行 `sh tools/check_isa.sh`，从 0x10000000 链接临时探针，检查反汇编与 ELF 属性。GCC 13.2.0、-Os、关闭链接松弛，含 libgcc 64 位除法。无 C 与有 C 的 text 分别为 1488 B、1460 B。开启 C 时在 0x10000002 放置 32 位 CSR 指令。探针只验证工具链，不验证 CPU。早期 FatFs 读写核心样本对应为 10928 B、7682 B，不能据此推断整机压缩率。

参考 [RISC-V 指令长度](https://docs.riscv.org/reference/isa/v20240411/unpriv/intro.html)、[FreeRTOS 移植汇编](https://github.com/FreeRTOS/FreeRTOS-Kernel/blob/main/portable/GCC/RISC-V/portASM.S)。集成时固定内核版本并复核。
