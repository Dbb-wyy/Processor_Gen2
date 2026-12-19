#include "Vrvc_check.h"
#include <cstdio>
int main() {
    Vrvc_check dut;
    for(unsigned i=0;i<65536;++i) {
        dut.c=i;
        dut.eval();
        if(dut.mismatch) { std::fprintf(stderr,"decode mismatch %04x\n",i); return 1; }
        std::printf("%08x\n",dut.insn);
    }
}
