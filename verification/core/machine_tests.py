"""Directed M-mode tests, checked for every commit with and without jitter."""
def run_machine(run):
    run('csr_ops','''
        li a0,-1
        csrrw a1,mscratch,a0
        csrrci a2,mscratch,17
        csrrsi a3,mscratch,16
        csrrwi a4,mscratch,3
        csrrs a5,mscratch,a0
        csrrc a6,mscratch,a3
        csrr a7,mscratch
        csrw mscratch,zero
        csrr a1,mscratch
        csrr a2,mhartid
        csrrci a3,mvendorid,0
        csrrsi a4,marchid,0
        csrrc a5,mimpid,zero
        csrw misa,a0
        csrr a1,misa
        csrw mstatus,a0
        csrr a1,mstatus
        csrw mie,a0
        csrr a1,mie
        csrw mip,a0
        csrr a1,mip
        csrw mtvec,a0
        csrr a1,mtvec
        csrw mepc,a0
        csrr a1,mepc
        csrw mcause,a0
        csrr a1,mcause
        wfi
    ''')
    run('csr_zero','li t0,-1\n'+'\n'.join(
        f'csrw {addr},t0\ncsrr a0,{addr}' for addr in
        (0x310,0x30a,0x31a,*range(0xb03,0xb20),*range(0xb83,0xba0),*range(0x323,0x340))))
    run('counters','''
        csrr a0,mcycle
        csrr a1,minstret
        li a2,-1
        csrw mcycle,a2
        csrr a3,mcycleh
        csrw minstreth,zero
        csrw minstret,a2
        csrr a4,minstret
        csrr a5,minstreth
        csrwi mcountinhibit,5
        csrr a0,mcycle
        csrr a1,minstret
        div a2,a2,a1
        csrr a3,mcycle
        csrr a4,minstret
        csrw mcycleh,a1
        csrw minstreth,a0
        csrwi mcountinhibit,0
        csrr a5,mcycleh
        csrr a6,minstreth
        csrr a7,mcycle
    ''')
    run('ro_write','csrw mhartid,zero',2)
    run('ro_nonzero_field','li t0,0\ncsrrs a0,mhartid,t0',2)
    run('ro_immediate','csrrwi zero,mhartid,0',2)
    run('unimplemented','csrr zero,0xc00',2)
    run('fence_i','''
        la t0,patched
        li t1,0x02a00513
        sw t1,0(t0)
        fence.i
        .balign 4
patched:
        .word 0x00100513
        li a1,42
        beq a0,a1,2f
        ebreak
2:      nop
    ''')
    # A handler before main keeps the final self jump outside the vector.
    handler='''
        j main
        .balign 4
vector:
        csrr s1,mcause
        csrr s2,mtval
        csrr s3,mepc
        csrr s4,mstatus
        bltz s1,restore
        csrw mepc,s5
restore:
        mret
main:
        la s0,vector
        csrw mtvec,s0
        li s0,0x888
        csrw mie,s0
        csrsi mstatus,8
    '''
    run('trap_return',handler+'''
        la s5,back
        ecall
        .balign 4
        c.nop
back:   la s5,again
        c.ebreak
again:  la s5,after
        .2byte 0x8002
after:  csrr a1,mstatus
        csrr a2,minstret
    ''',events=[11,3,2])
    run('irq_priority',handler+'csrr a1,mstatus\ncsrr a2,mip',
        events=[0x8000000b,0x80000003,0x80000007],irq=1)
    run('irq_store',handler+'''
        lui t0,0x10010
        li t1,37
        sw t1,0(t0)
        sw t1,4(t0)
        lw t2,0(t0)
    ''',events=[0x80000007],irq=2)
    run('irq_div',handler+'li t0,100\nli t1,7\ndiv t2,t0,t1\nadd t2,t2,t1',
        events=[0x80000007],irq=3)
    run('irq_fault',handler+'''
        la s5,back
        lui t0,0x40000
        lw t1,0(t0)
        sw t1,0(zero)
back:   csrr a1,mstatus
    ''',events=[5,0x80000007],irq=4)
