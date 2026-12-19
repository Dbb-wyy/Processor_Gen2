"""Generate deterministic RV32 tests, drive RTL, compare every commit."""
from pathlib import Path
import os
import sys
import random
import shutil
import subprocess
from reference import check, BASE

root = Path(__file__).resolve().parents[2]
mode = sys.argv[1] if len(sys.argv)>1 else 'rv32i'
sys_en=mode=='machine'
isa = 'rv32imc_zicsr_zifencei' if sys_en else mode.removesuffix('_queue')
m_en = isa!='rv32i'
c_en = isa.startswith('rv32imc')
out = root/'build'/dict(machine='m08s',rv32i='m06',rv32im='m08',rv32imc='m08c',rv32imc_queue='m08q')[mode]
expansions=(root/'build/m08c/ref.bin').read_bytes() if c_en else None
images = out/'rv32i'
cross = os.getenv('CROSS_COMPILE','riscv64-unknown-elf-')
exe = out/'obj/Vcore_tb'
counts = [0,0]
coverage = set()


def run(name, code=None, stop=-1, app=images, loop=True, events=None, irq=0):
    work = out/'tests'/name
    work.mkdir(parents=True,exist_ok=True)
    for target in ('jump','app'):
        (work/target).mkdir(exist_ok=True)
    for suffix in ('bin','mem'):
        shutil.copy(images/f'jump/image.{suffix}',work/f'jump/image.{suffix}')
    result=None
    if code is None:
        for suffix in ('bin','mem'):
            shutil.copy(app/f'app/image.{suffix}',work/f'app/image.{suffix}')
        symbols=subprocess.check_output([cross+'nm',app/'app/image.elf'],text=True)
        result=next(int(l.split()[0],16) for l in symbols.splitlines() if l.endswith(' result'))
    else:
        (work/'test.S').write_text('.text\n.globl _start\n_start:\n'+code+('\n1: j 1b\n' if loop else '\n'))
        subprocess.run([cross+'gcc','-march='+isa,'-mabi=ilp32','-nostdlib',
                        '-Wl,--no-relax,--build-id=none,-Ttext='+hex(BASE),
                        'test.S','-o','test.elf'],cwd=work,check=True)
        subprocess.run([cross+'objcopy','-O','binary','test.elf','app/image.bin'],cwd=work,check=True)
        raw=(work/'app/image.bin').read_bytes().ljust(131072,b'\0')
        assert len(raw)==131072
        (work/'app/image.mem').write_text(''.join(raw[k:k+4][::-1].hex()+'\n' for k in range(0,len(raw),4)))
    for seed in (0, 35, 123456789, 7919):
        args=[] if seed==0 else ['+jitter','+seed='+str(seed)]
        if events is not None: args.append('+handler')
        if irq: args.append('+irq='+str(irq))
        log=subprocess.check_output([exe,*args],cwd=work,text=True)
        try:
            n,seen=check(work,stop,result,m_en,expansions,sys_en,events)
        except Exception:
            print(name,seed,log)
            raise
        coverage.update(seen)
        counts[0]+=1
        counts[1]+=n
        (work/'trace.txt').rename(work/f'trace-{seed}.txt')
        if seed==0:
            print(name,log.splitlines()[0])

run('smoke')
run('hazards','''
    .option norvc
    lui s0,0x10010
    li a0,-128
    sw a0,0(s0)
    lw a1,0(s0)
    add a2,a1,a1
    addi a2,a2,1
    add a3,a2,a2
    lw a4,0(s0)
    sw a4,4(s0)
    lb a4,4(s0)
    beq a0,a4,2f
    sw a0,0(zero)
    .word 0xffffffff
2:  lbu a5,4(s0)
    sh a0,6(s0)
    lh t2,6(s0)
    lhu t3,6(s0)
    sb a5,5(s0)
    lw zero,4(s0)
    fence
    auipc t0,0
    addi t0,t0,17
    jalr t0,0(t0)
    sw a0,0(zero)
    addi t0,t0,4
    jal ra,3f
    sw a0,0(zero)
3:  li a1,4
4:  addi a1,a1,-1
    bne a1,zero,4b
    blt a0,a1,5f
    ebreak
5:  bge a1,a0,6f
    ebreak
6:  bltu a1,a0,7f
    ebreak
7:  bgeu a0,a1,8f
    ebreak
8:  li t1,9
    sw t1,8(s0)
    lw t1,8(s0)
    sub t1,t1,t1
''')
for name,op,cause in [
    ('ecall','ecall',11), ('ebreak','ebreak',3), ('bad',' .word 0xffffffff',2),
    ('no_m','.word 0x02000033',2), ('invalid_shift','.word 0x02001013',2),
    ('unaligned_l','lh a0,1(s0)',4), ('unaligned_s','sw a0,2(s0)',6),
    ('access_l','lw zero,0(t0)',5),('access_s','sw a0,0(zero)',7),
    ('apb','sw a0,0(t1)',7),('bad_pc','jalr ra,2(zero)',0),
    ('fetch_fault','jalr zero,0(t0)',1)]:
    if m_en and name=="no_m": continue
    if c_en and name=="bad_pc": continue
    run(name, f'lui s0,0x10010\nlui t0,0x40000\nlui t1,0x30000\nli a0,7\n{op}\nsw a0,0(s0)',cause)

if m_en:
    run('arith',app=out/isa)
    run('md_fault','lui t0,0x40000\nlw t1,0(t0)\ndiv a0,t0,t0\nsw a0,0(zero)',5)
    run('md_chain','''
        lui s0,0x10010
        li t0,0x80000000
        li t1,-1
        sw t0,0(s0)
        lw t2,0(s0)
        div t3,t2,t1
        rem t4,t3,t1
        mul t5,t4,t3
        bnez t5,2f
        div t5,t3,zero
        sw t5,4(s0)
        rem t6,t3,zero
        mulhu zero,t6,t5
        beq t6,t0,3f
2:      div t0,t1,t1
        ebreak
3:      mulhsu t0,t6,t1
        mulh t0,t0,t1
    ''')
    gen=random.Random(3508)
    md_ops='mul mulh mulhsu mulhu div divu rem remu'.split()
    seq=['li a0,-7']
    for k in range(500):
        seq.extend([f'li a1,{gen.getrandbits(32)}',f'{gen.choice(md_ops)} a0,a1,a0'])
    run('md_random','\n'.join(seq))
    assert all(('M',f) in coverage for f in range(8))

if c_en:
    # Each compressed consumer must see the loaded word even when WB waits.
    run('c_load_use','''
        lui s0,0x10010
        c.li a0,-7
        c.sw a0,0(s0)
        c.lw a1,0(s0)
        c.add a1,a0
        c.sw a1,4(s0)
        c.lw a2,4(s0)
        c.sw a2,8(s0)
        c.lw a3,8(s0)
        c.bnez a3,2f
        c.ebreak
2:      c.lw a4,8(s0)
        c.srai a4,1
        c.sub a4,a0
        c.beqz a4,3f
        c.ebreak
3:      c.nop
    ''')
    run('c_illegal','.2byte 0x8002',2)
    run('c_break','c.ebreak',3)
    run('c_split','''
        c.nop
        .option norvc
        addi a1,zero,7
        addi a2,a1,4
        .option rvc
        c.jal 2f
        c.j 3f
2:      c.addi a1,1
        c.jr ra
3:      c.j 4f
        .word 0xffffffff
4:      c.add a2,a1
    ''')
    run('c_jalr','''
        la a0,2f
        c.jalr a0
        c.j 3f
        c.ebreak
2:      c.mv a2,ra
        c.jr a2
3:      c.addi a2,1
    ''')
    run('c_end','li t0,0x1001fffe\njr t0\n.org 0x1fffe\n.2byte 0x0013',1,loop=False)
    run('c_end_short','li t0,0x1001fffe\njr t0\n.org 0x1fffe\nc.ebreak',3,loop=False)
    run('c_end_jump','li t0,0x1001fffe\njr t0\n.org 0x1fffe',-1)

if sys_en:
    from machine_tests import run_machine
    run_machine(run)
rng=random.Random(3506)
ops=['add','sub','slt','sltu','and','or','xor','sll','srl','sra']
imm=['addi','slti','sltiu','ori','xori','andi','slli','srli','srai']
reg=lambda: 'x'+str(rng.randrange(16))
lines=['lui s10,0x10010']+[f'li x{r},{rng.getrandbits(32)}' for r in range(1,16)]
for k in range(32):
    lines.append(f'sw zero,{4*k}(s10)')
for k in range(1200):
    pick=rng.randrange(4)
    if pick==0:
        lines.append(f'{rng.choice(ops)} {reg()},{reg()},{reg()}')
    elif pick==1:
        op=rng.choice(imm)
        arg=rng.randrange(32) if op in imm[-3:] else rng.randrange(-2048,2048)
        lines.append(f'{op} {reg()},{reg()},{arg}')
    elif pick==2:
        op=rng.choice(['lw','lh','lhu','lbu','lb','sb','sh','sw'])
        align=dict(w=4,h=2,b=1)[op[1]]
        lines.append(f'{op} {reg()},{rng.randrange(0,128,align)}(s10)')
    else:
        op=rng.choice(['beq','bne','blt','bge','bltu','bgeu'])
        lines.extend([f'{op} {reg()},{reg()},2f',f'addi {reg()},{reg()},1','2:'])
run('mixed','\n'.join(lines))
for op,fields in [(0x33,range(8)),(0x13,range(8)),(3,[0,1,2,4,5]),(35,[0,1,2]),(99,[0,1,4,5,6,7])]:
    if not all((op,f) in coverage for f in fields): raise RuntimeError('missing opcode coverage')
print(f'PASS: {counts[0]} runs, {counts[1]} trace events compared')
