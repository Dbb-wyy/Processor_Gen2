.section .init,"ax",@progbits
.globl _start
_start:
#ifdef __riscv_zicsr
    csrci mstatus, 8
#endif
    la sp, _stack_top
    .option push
    .option norelax
    la gp, __global_pointer$
    .option pop
#ifdef __riscv_zicsr
    la t0, trap_stop
    csrw mtvec, t0
#endif
    la a0, _data_start
    la a1, _data_load
    beq a0, a1, 1f
    la a2, _data_end
    sub a2, a2, a0
    call memcpy
1:  la a0, _bss_start
    li a1, 0
    la a2, _bss_end
    sub a2, a2, a0
    call memset
    call main
    .balign 4
trap_stop:
    j trap_stop
