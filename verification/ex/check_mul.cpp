#include "Vmul_probe.h"
#include <cstdlib>
#include <cstdint>
#include <cstdio>
#include <random>
#include <deque>

int main() {
    Vmul_probe dut;
    std::mt19937 rng(35);
    std::deque<uint64_t> pending;
    unsigned checked = 0;
    auto cycle = [&](uint32_t a, uint32_t b, unsigned flags) {
        dut.a = a; dut.b = b;
        dut.signed_a = flags >> 1;
        dut.signed_b = flags & 1;
        // Independent reference: correct unsigned product modulo 2^64.
        uint64_t ref = uint64_t(a)*b;
        if (dut.signed_a && (a >> 31)) ref -= uint64_t(b) << 32;
        if (dut.signed_b && (b >> 31)) ref -= uint64_t(a) << 32;
        pending.push_back(ref);
        dut.clk = 0; dut.eval();
        dut.clk = 1; dut.eval();
        if (pending.size() < 3) return;
        if (dut.product != pending.front()) {
            std::fprintf(stderr,"product mismatch at vector %u\n",checked);
            std::exit(1);
        }
        pending.pop_front();
        ++checked;
    };
    const uint32_t edge[] = {0,1,2,0x7fffffff,0x80000000,0xfffffffe,0xffffffff};
    for (unsigned f=0; f<4; ++f)
        for (auto a: edge) for (auto b: edge) cycle(a,b,f);
    for (int i=0; i<10000; ++i) {
        uint32_t a=rng(), b=rng();
        cycle(a,b,i%4);
    }
    cycle(0,0,0); cycle(0,0,0);
    std::printf("PASS: %u multiplier vectors\n",checked);
}
