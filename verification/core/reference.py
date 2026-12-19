"""Independent sequential RV32I oracle for M06 ROM + RAM and faulting MMIO."""
from pathlib import Path

MASK = (1 << 32) - 1
BASE = 0x10000000


def signed(x, bits=32):
    sign = 1 << (bits-1)
    return (x ^ sign) - sign


def check(folder, stop, result=None, m_en=False, expansions=None, sys_en=False, events=None):
    if sys_en:
        from machine_ref import Machine
        machine=Machine()
    rom = (folder/'jump/image.bin').read_bytes().ljust(0x4000, b'\0')
    ram = bytearray((folder/'app/image.bin').read_bytes().ljust(0x20000, b'\0'))
    boot = bytearray(4096)
    x = [0]*32
    pc = 0
    accepted, expected = [], []
    n = 0
    end = False
    seen = set()

    def eq(a, b, field):
        if a != b:
            raise AssertionError(f'#{n} PC={pc:08x} {field}: got {a!r}, expected {b!r}')

    def region(a):
        if a < len(rom):
            return rom, a
        if 0x4000 <= a < 0x5000:
            return boot, a-0x4000
        if BASE <= a < BASE+len(ram):
            return ram, a-BASE
        return None, 0

    def word(data, off):
        return int.from_bytes(data[off:off+4], 'little')

    for line in (folder/'trace.txt').read_text().splitlines():
        eq(end, False, 'event after stop')
        tag, *fields = line.split()
        values = [int(v,16) for v in fields]
        if tag=='S' and sys_en:
            machine.sample(*values)
            continue
        if tag == 'D':
            addr, wr, be, wd = values
            accepted.append((addr, wr, be, wd if wr else 0))
            continue
        eq(tag, 'T', 'trace format')
        n += 1
        at, raw, npc, we, rd, data, ma, rm, wm, wd, rv, kind, cause, tval, length = values
        eq(at, pc, 'pc')
        if sys_en and kind==2:
            expected_irq=machine.irq()
            eq(cause,expected_irq,'enabled IRQ priority')
            eq((raw,length,we,rm,wm,tval),(0,0,0,0,0,0),'interrupt effects')
            pc=machine.enter(pc,cause,0)
            eq(npc,pc,'interrupt target')
            machine.finish(False)
            continue
        mem, pos = region(pc)
        fetch_err = mem is None or mem is boot
        i = 0 if fetch_err else word(mem,pos)
        narrow=expansions is not None and i&3!=3
        step=2 if narrow else 4
        second=not fetch_err and pos+step>len(mem)
        fetch_err |= second
        original=0 if fetch_err else i&0xffff if narrow else i
        eq(raw, original, 'instruction')
        eq(length,0 if fetch_err else step,'length')
        if narrow:
            i=word(expansions,4*original)
        op, dest, f, f7 = i & 127, (i >> 7) & 31, (i >> 12) & 7, i >> 25
        a, b = x[(i >> 15) & 31], x[(i >> 20) & 31]
        imm = signed(i >> 20,12)
        next_pc = (pc+step) & MASK
        value = fault = None
        masks = (0,0)
        if fetch_err:
            fault = (1,pc+2 if second else pc)
        elif op in (0x37,0x17):
            value = (i & ~4095) + (pc if op==0x17 else 0)
        elif m_en and op==0x33 and f7==1:
            if f<4:
                value=[a*b, signed(a)*signed(b)>>32, signed(a)*b>>32, a*b>>32][f]
            else:
                num,den=(a,b) if f&1 else (signed(a),signed(b))
                q=-1
                if den:
                    q=abs(num)//abs(den)
                    if (num<0)!=(den<0):
                        q=-q
                value=q if f<6 else num-q*den
            seen.add(('M',f))
        elif op in (0x13,0x33):
            reg = op == 0x33
            y = b if reg else imm & MASK
            sh = y & 31
            if reg or f in (1,5):
                if f7 and not (f7==32 and (f==5 or (reg and f==0))):
                    fault = (2,i)
            value = [a-y if reg and f7==32 else a+y, a<<sh,
                     int(signed(a)<signed(y)), int(a<y), a^y,
                     signed(a)>>sh if f7==32 else a>>sh, a|y, a&y][f]
        elif op==0x63 and f not in (2,3):
            offset = signed(((i>>31)<<12) | ((i>>7&1)<<11) |
                            ((i>>25&63)<<5) | ((i>>8&15)<<1),13)
            if [a==b,a!=b,False,False,signed(a)<signed(b),signed(a)>=signed(b),a<b,a>=b][f]:
                next_pc=(pc+offset)&MASK
        elif op==0x6f:
            offset=signed(((i>>31)<<20) | (i&0xff000) |
                          ((i>>20&1)<<11) | ((i>>21&1023)<<1),21)
            value,next_pc=next_pc,(pc+offset)&MASK
        elif op==0x67 and f==0:
            value,next_pc=next_pc,((a+imm)&MASK)&~1
        elif (op==3 and f in (0,1,2,4,5)) or (op==35 and f<3):
            store=op==35
            size=1<<(f%4)
            offset=signed((f7<<5)|dest,12) if store else imm
            addr=(a+offset)&MASK
            buf,k=region(addr)
            if addr%size:
                fault=(6 if store else 4,addr)
            else:
                mask=((1<<size)-1)<<(addr%4)
                shifted=(b<<(8*(addr%4)))&MASK
                expected.append((addr,int(store),mask,shifted if store else 0))
                if buf is None or (store and buf is rom):
                    fault=(7 if store else 5, addr)
                else:
                    eq(ma,addr,'memory address')
                    if store:
                        eq(wd,shifted,'store data')
                        masks=(0,mask)
                        buf[k:k+size]=b.to_bytes(4,'little')[:size]
                    else:
                        eq(rv,word(buf,k&~3),'load bus word')
                        masks=(mask,0)
                        value=int.from_bytes(buf[k:k+size],'little',signed=f<4)
        elif sys_en and op==0x73 and f in (1,2,3,5,6,7):
            value,fault=machine.csr(i,a)
        elif sys_en and i==0x30200073:
            next_pc=machine.mret()
        elif sys_en and (i==0x10500073 or (op==15 and f==1)):
            pass
        elif op==15 and f==0:
            pass
        elif i==0x73:
            fault=(11,0)
        elif i==0x100073:
            fault=(3,pc)
        else:
            fault=(2,original)
        if next_pc & (3 if expansions is None else 1):
            fault=(0,next_pc)
        eq((rm,wm),masks,'byte masks')
        eq(kind,int(fault is not None),'event')
        eq((cause,tval),fault or (0,0),'trap metadata')
        if fault:
            next_pc=machine.enter(pc,*fault) if sys_en else 0
        if sys_en:
            machine.finish(not fault)
        eq(npc,next_pc,'next pc')
        write=value is not None and dest!=0 and not fault
        eq(we,int(write),'write enable')
        if write:
            x[dest]=value&MASK
            eq((rd,data),(dest,x[dest]),'register write')
        if (fault and events is None) or (not fault and i==0x6f):
            eq(fault[0] if fault else -1,stop,'termination')
            end=True
        seen.add((op,f))
        pc=next_pc
    if events is not None:
        eq(machine.events,events,'trap sequence')
    eq(end,True,'missing stop')
    eq(accepted,expected,'data transactions')
    if result is not None:
        eq(word(ram,result-BASE),0x600dcafe,'C result')
    return n,seen
