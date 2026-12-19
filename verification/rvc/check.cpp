#include "Vexpand16.h"
#include <cstdio>
int main() {
    Vexpand16 dut;
    for(unsigned i=0;i<65536;++i) {
        dut.c=i;
        dut.eval();
        std::printf("%08x\n",dut.insn);
    }
}
