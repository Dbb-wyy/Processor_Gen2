"""Decode C with GNU objdump, then reassemble equivalent RV32I instructions."""
from pathlib import Path
import os
import subprocess

prefix=os.getenv('CROSS_COMPILE','riscv64-unknown-elf-')
def expand(c, pc, op, args):
    if not op.startswith('c.') or op.startswith('c.f') or op=='c.unimp':
        return '.word 0'
    name=op[2:]
    rd,_,src=args.partition(',')
    if name in ('slli64','srli64','srai64'):
        return f'{name[:-2]} {rd},{rd},0'
    if name in ('slli','srli','srai') and int(src,0)>=32:
        return '.word 0'
    if name=='addi16sp' and int(src,0)==0:
        return '.word 0'
    if name in ('addi','addi16sp','slli','srli','srai','andi','sub','xor','or','and','add'):
        return f'{name.replace("16sp","")} {rd},{rd},{src}'
    if name=='li':
        return f'addi {rd},x0,{src}'
    if name=='mv':
        return f'add {rd},x0,{src}'
    if name in ('jr','jalr'):
        return f'jalr x{int(name=="jalr")},0({rd})'
    if name in ('j','jal','beqz','bnez'):
        offset=(int(src or rd,16)-pc+2**31)%2**32-2**31
        if src:
            return f'{name[:-1]} {rd},x0,.{offset:+d}'
        return f'jal x{int(name=="jal")},.{offset:+d}'
    if name in ('lw','sw','lwsp','swsp','addi4spn','lui','ebreak'):
        return name.replace('4spn','').removesuffix('sp')+' '+args
    raise ValueError(hex(c),op,args)

halfwords=[i for i in range(65536) if i%4!=3]
Path('c.bin').write_bytes(b''.join(i.to_bytes(2,'little') for i in halfwords))
dump=subprocess.check_output([prefix+'objdump','-D','-z','-b','binary','-m','riscv:rv32',
                              '-M','no-aliases,numeric','c.bin'],text=True)
asm=['.word 0']*65536
count=0
for row in dump.splitlines():
    col=row.split()
    if len(col)<3 or col[0]=='c.bin:' or not col[0].endswith(':'):
        continue
    pc=int(col[0][:-1],16)
    c=int(col[1],16)
    assert c==halfwords[count] and pc==2*count
    asm[c]=expand(c,pc,col[2],col[3] if len(col)>3 else '')
    count+=1
assert count==len(halfwords)
Path('ref.s').write_text('.text\n'+'\n'.join(asm)+'\n')
subprocess.run([prefix+'as','-march=rv32i','-mabi=ilp32','-mno-relax','ref.s','-o','ref.o'],check=True)
subprocess.run([prefix+'objcopy','-O','binary','-j','.text','ref.o','ref.bin'],check=True)
raw=Path('ref.bin').read_bytes()
actual=Path('actual.txt').read_text().splitlines()
assert len(raw)==65536*4 and len(actual)==65536
for c,value in enumerate(actual):
    expected=int.from_bytes(raw[4*c:4*c+4],'little')
    if int(value,16)!=expected:
        raise SystemExit(f'{c:04x}: {asm[c]} expected {expected:08x} got {value}')
print('PASS: 65536 halfwords,',65536-asm.count('.word 0'),'integer C expansions including hints')
