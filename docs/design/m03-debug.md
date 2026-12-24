# M03.9 · C2 调试与提交追踪（冻结基线）

采用 [RISC-V External Debug 0.13.2](https://docs.riscv.org/reference/debug-trace-ras/debug/v0.13.2/_attachments/riscv-debug.pdf) 的单 hart 外部调试方案。以下为开发目标，完整兼容性需 OpenOCD 和 GDB 实测。

## 传输

依据 Vivado 2025.2.1 的 xc7a35t_fgg484.bsd，外部 TAP IR 长 6，IDCODE 指令 0x09，器件 ID 0x0362D093（忽略版本）。USER2 0x03 连接 DTMCS，USER3 0x22 连接 DMI，各用独立 BSCANE2，保留 USER1 给 Debug Hub。构建时检查实际 Hub 链号。直接用 [OpenOCD set_ir](https://openocd.org/doc/html/Architecture-and-Core-Commands.html) 重映射，不加第二层 TAP。M04.1 先单独用 USER2 做移位寄存器测试。M04.3 才启用[目标配置](../../config/openocd/xc7-dtm.cfg)。

DTMCS.version=1，abits=7，idle 初值 3，DMI 扫描 41 位，自低向高为 op[1:0]、data[31:0]、address[6:0]。一次一笔，Update 提交，Capture 读前次结果，NOP 取回。请求、应答使用跨域握手，负载保持至确认。忙时不重复发请求，粘滞 busy/failed 用 dmireset 清除，未完成操作仍需隔离。单侧复位先重建握手基线。实测长延迟与停 TCK。

## 最小命令与运行控制

- 实现 dmcontrol、dmstatus（version=2）、hartinfo、abstractcs、command、data0，含 dmactive、ndmreset、haltreq、resumereq、havereset 与确认、单 hart 枚举、busy/cmderr。调试复位域在 ndmreset 时保持可通信。无程序缓冲，未支持命令明确报错。
- 停核后 Access Register 支持 32 位 x0–x31（0x1000–101F）及已实现 CSR 原编号。dcsr 0x7B0 含 xdebugver=4、prv=M、cause、step、ebreakm，stepie 固定 0，stopcount 固定 1。dpc 0x7B1 半字对齐。只在调试态访问调试 CSR。
- 四个 mcontrol 执行地址精确匹配触发器，tselect/tdata1/2/tinfo，支持 M、execute、dmode、进入调试动作，按实际指令起始 PC 比较，执行前停住。断点必须随错误路径冲刷。ebreakm 置位时 EBREAK/C.EBREAK 保存本条 PC，否则走普通断点异常。单步禁止异步中断，至多执行一条，触发器或调试断点优先，正常跳转后停在真实目标。
- 停核完成后冻结 DMA 新事务并排空旧操作，核外调试总线 SBA 支持 sbcs、sbaddress0、sbdata0、8/16/32 位自然对齐、自动递增、读地址/数据触发和忙错处理。仅开放主 RAM，其他区域返回错误。禁止运行中后台访问。恢复前排空所有调试写、刷新取指，恢复 DMA 和外设，按 dpc 继续。调试暂停冻结系统计时、看门狗和通用定时器，外部输入及正在发送的串行帧仍需独立处理。
- DEBUG_EN=0 时无 DM、调试寄存器或触发器，EBREAK 仍产生异常。外部信号遵循 [M03.2](m03-interfaces.md)。

## trace_t 约定

每拍最多一条。RETIRE 的 next_pc 表示未计入随后异步事件的下一 PC。EXCEPTION 报故障 PC 和陷阱入口，不报写回。INTERRUPT 单独报告被打断 PC 和入口。DEBUG_ENTRY 的 pc 与 next_pc 均记 dpc，cause 记 dcsr.cause。无指令事件长度 0，取指不全时原码和长度置零。有效成功数据访问记录原字节地址、总线通道掩码和移位后的写字或完整读字。其余掩码清零。连续事件分拍记录并阻止新提交覆盖。性能对比另在仿真统计分支、误预测、等待和冲刷，不占标准 CSR。

验收按 M04.1–3、M06–08、M11 分层执行，包含调试与配置交替、非零 cmderr 清除、四断点、单步跨异常、半字软件断点恢复、ELF 下载回读与 DEBUG_EN 裁剪。
