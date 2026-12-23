/* RV32 single-hart ILP32, shared gp, no TLS runtime. Frame slots 0,2,3
 * hold mepc, mstatus and nesting. SP is implicit, x4..31 include tp. */
.section .text
.balign 4
.global portTrap
portTrap:
    addi sp,sp,-128
    sw ra,4(sp)
    .irp n,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    sw x\n,4*\n(sp)
    .endr
    csrr t0,mepc
    sw t0,0(sp)
    csrr t0,mstatus
    sw t0,8(sp)
    lw t0,criticalDepth
    sw t0,12(sp)
    lw t0,pxCurrentTCB
    sw sp,0(t0)
    mv a0,sp
    csrr a1,mcause
    la sp,_stack_top
    call portDispatch
.global portRestore
portRestore:
    lw t0,pxCurrentTCB
    lw sp,0(t0)
    lw t0,0(sp)
    csrw mepc,t0
    lw t0,8(sp)
    csrw mstatus,t0
    lw t0,12(sp)
    sw t0,criticalDepth,t1
    lw ra,4(sp)
    .irp n,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    lw x\n,4*\n(sp)
    .endr
    addi sp,sp,128
    mret
