"""Commit-level M-mode model. Clock samples include all stalled cycles."""
class Machine:
    def __init__(self):
        self.r={0x300:0x1800,0x301:0x40001104,0x304:0,0x305:0,0x320:0,
                0x340:0,0x341:0,0x342:0,0x343:0,0x344:0}
        self.zeros={0x310,0x30a,0x31a,*range(0xf11,0xf15),*range(0x323,0x340),
                    *range(0xb03,0xb20),*range(0xb83,0xba0)}
        self.count=[0,0]
        self.last=0
        self.events=[]

    def sample(self,cycle,pins):
        self.tick(cycle-self.last-1,False)
        self.last=cycle
        self.r[0x344]=sum(1<<bit for idx,bit in enumerate((3,7,11)) if pins & (1<<idx))
        self.written=None
        self.before=self.r[0x320]

    def tick(self,elapsed,retired):
        for idx,inc in enumerate((elapsed,int(retired))):
            if inc and not self.r[0x320] & (1<<(2*idx)):
                self.count[idx]=(self.count[idx]+inc) % (1<<64)

    def finish(self,retire):
        # Inhibit changes take effect after this edge. A counter write
        # suppresses the entire increment, including carry into its high half.
        updated=self.r[0x320]
        self.r[0x320]=self.before | (0 if self.written is None else 1<<(2*self.written))
        self.tick(1,retire)
        self.r[0x320]=updated

    def csr(self,i,a):
        addr=i>>20
        op=i>>12&7
        src=i>>15&31
        arg=src if op>=5 else a
        write=op in (1,5) or src!=0
        count=addr in (0xb00,0xb02,0xb80,0xb82)
        if write and addr>=0xc00:
            return None,(2,i)
        if count:
            index=addr>>1&1
            shift=32 if addr&128 else 0
            old=self.count[index]>>shift & 0xffffffff
        elif addr in self.r or addr in self.zeros:
            old=self.r.get(addr,0)
        else:
            return None,(2,i)
        if write:
            v={1:arg,2:old|arg,3:old&~arg}[op&3]
            if count:
                self.written=index
                self.count[index]=(self.count[index]&~(0xffffffff<<shift)) | (v<<shift)
            elif addr==0x300:
                self.r[addr]=0x1800 | (v&0x88)
            elif addr==0x342:
                if v in (*range(8),11,0x80000003,0x80000007,0x8000000b):
                    self.r[addr]=v
            elif addr in (0x304,0x305,0x320,0x340,0x341,0x343):
                self.r[addr]=v & {0x304:0x888,0x305:0xfffffffc,0x320:5,0x341:0xfffffffe}.get(addr,0xffffffff)
        return old,None

    def irq(self):
        if self.r[0x300]&8:
            for bit in (11,3,7):
                if self.r[0x344]&self.r[0x304]&(1<<bit):
                    return 0x80000000|bit
        return None

    def enter(self,pc,cause,tval):
        self.events.append(cause)
        self.r[0x341],self.r[0x342],self.r[0x343]=pc,cause,tval
        self.r[0x300]=0x1800 | (self.r[0x300]&8)<<4
        return self.r[0x305]

    def mret(self):
        self.r[0x300]=0x1880 | (self.r[0x300]&128)>>4
        return self.r[0x341]
