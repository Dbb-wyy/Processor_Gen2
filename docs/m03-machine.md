# M03.8 · 机器模式与精确陷阱（冻结基线）

单 hart、仅 M 模式，独立调试态。以 [RISC-V Machine ISA 1.13](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html) 为依据。无虚拟地址转换、PMP、委托或嵌套中断硬件栈。未实现 CSR 访问及对只读地址的写产生非法指令。已实现寄存器的保留位读零写忽略，除下列固定值外复位为零。写值限制为本核支持的集合。

| 地址 | CSR | 实现约定 |
|---|---|---|
| F11–F14 | mvendorid、marchid、mimpid、mhartid | 只读 0，单核 ID 0 |
| 300 | mstatus | MIE[3]、MPIE[7] 可写，MPP[12:11] 固定 3 |
| 301 | misa | 固定 0x40001104，RV32 + I/M/C，写忽略 |
| 304、344 | mie、mip | 位 11/7/3 对应外部、定时、软件。mie 可写，mip 从输入读，清源通过外设 |
| 305 | mtvec | 仅直接入口，低两位固定零，启动代码在开中断前设置 |
| 310、31A | mstatush、menvcfgh | 固定零；menvcfg（30A）也固定零 |
| 320 | mcountinhibit | CY[0]、IR[2] 控制周期、退休计数 |
| 340–343 | mscratch、mepc、mcause、mtval | 32 位。mepc bit0 固定 0，保留 bit1。mcause 保留中断位及支持的原因 |
| B00/B80、B02/B82 | mcycle[h]、minstret[h] | 两个 64 位可写计数器。显式写优先于该次自增，高低半独立写 |
| B03–B1F、B83–B9F、323–33F | 其余 HPM 计数器与事件选择 | 固定零，性能分析另用仿真事件 |

Zicsr 六种操作按 M03.5 的读写抑制规则，在提交时原子生效。计数器读取得到该条退休前的值。mcycle 运行时每拍递增含等待，minstret 仅成功退休时加一，调试暂停冻结两者。使用高、低、高重读法。无 Zicntr 用户别名，机器时间走 MTIMER MMIO。M 模式 WFI 按合法空操作退休，暂不门控时钟。

## 入口与返回

- 同步异常保存出错指令起始 PC，中断保存首条未提交 PC。mcause[31] 为中断标记。入口执行 MPIE ← MIE、MIE ← 0、PC ← mtvec。MRET 恢复 MIE ← MPIE、MPIE ← 1、PC ← mepc。CSR 写和 MRET 后按新状态重新判中断。
- 异常原因及 mtval 依次为指令访问错误 1 返回故障字节地址（跨字第二半失败为 PC+2），非法指令 2 返回原编码零扩展，断点 3 返回指令 PC，Load 4/5、Store 6/7 分别为非对齐和访问错误并返回有效地址，M 模式 ECALL 11 返回零。先判自然对齐再发总线。IALIGN=16，合法跳转无原因 0。调试接管 EBREAK 时另见 M03.9。
- MIE 且源使能且挂起时按 MEI 11、MSI 3、MTI 7 的顺序响应。PLIC 具体源由软件 Claim/Complete，MSIP 写零，MTIP 重设比较值。不能靠写 mip 清除。入口默认不嵌套，软件保存上下文后才能重新开中断。仅明确跳过 ECALL 时加 4。
- 访存错误不得退休或写寄存器。单步触发同步陷阱时先形成陷阱状态，再在处理程序第一条执行前进入调试。边界见 [M03.7](m03-control.md)。

验收覆盖全部列出原因、只读 CSR 零源、上下半计数器进位、三源同拍、MRET 后立即重入、半字返回、跨界故障、中断夹在 Store 与后继之间，及任意等待下无重复提交。
