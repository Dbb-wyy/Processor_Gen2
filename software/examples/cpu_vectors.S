// Match the two crossing BNEs from verification/core/forward_tb.sv.
.text
.balign 4
.global forwarding
forwarding:
    mv t0,ra
    li a5,1
    .balign 4
    .option push
    .option norvc
    li a2,1
    .option rvc
    c.nop
    c.jal 1f
    .space 20
1:  c.li a5,0
    .option norvc
    bne a5,a2,2f
    .option rvc
    c.ebreak
2:  .option norvc
    li a5,1
    nop
    .option rvc
    c.li a5,0
    .option norvc
    bne a2,a5,3f
    .option rvc
    c.ebreak
3:  jr t0
    .option pop

// All intentional traps are exactly four bytes apart.
.balign 4
.global fault_sequence
fault_sequence:
    li t0,0x40000000
    .option push
    .option norvc
.global fault_start
fault_start:
    ecall
    ebreak
    .word 0xffffffff
    lw zero,1(a0)
    sw zero,1(a0)
    lw zero,0(t0)
    sw zero,0(t0)
    .option pop
    ret
