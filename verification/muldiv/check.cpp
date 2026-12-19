#include "Vmuldiv.h"
#include <cstdint>
#include <cstdlib>
#include <cstdio>
#include <random>

static uint32_t ref(uint32_t a, uint32_t b, unsigned op) {
    int64_t x=int32_t(a), y=int32_t(b);
    switch(op) {
        case 0: return a*b;
        case 1: return uint64_t(x*y)>>32;
        case 2: return uint64_t(x*int64_t(b))>>32;
        case 3: return (uint64_t(a)*b)>>32;
        case 4: return b ? uint32_t(x/y) : UINT32_MAX;
        case 5: return b ? a/b : UINT32_MAX;
        case 6: return b ? uint32_t(x%y) : a;
        default:return b ? a%b : a;
    }
}
int main() {
    Vmuldiv d;
    auto tick=[&](){d.clk=0;d.eval();d.clk=1;d.eval();};
    unsigned active_op=0;
    uint32_t lhs=0,rhs=0;
    auto require=[&](bool ok) {
        if(!ok) {
            std::fprintf(stderr,"fail op=%u a=%08x b=%08x out=%08x\n",active_op,lhs,rhs,d.value);
            std::exit(1);
        }
    };
    d.rst=1;d.kill=0;d.start=0;d.take=0;tick();d.rst=0;
    unsigned total=0;
    std::mt19937 rng(3508);
    auto test=[&](unsigned op,uint32_t a,uint32_t b) {
        active_op=op;lhs=a;rhs=b;
        require(!d.busy && !d.done);
        d.op=op;d.a=a;d.b=b;d.start=1;tick();d.start=0;
        d.a=rng();d.b=rng();d.op=op^7;
        for(int i=0;i<(op<4?1:32);i++){require(d.busy&&!d.done);tick();}
        auto expected=ref(a,b,op);
        for(int n=rng()%4;n>=0;--n){
            require(d.done && d.busy && d.value==expected);
            d.take=n==0;tick();
        }
        d.take=0;total++;
    };
    uint32_t edge[]={0,1,2,3,0x40000000,0x7fffffff,0x80000000,0x80000001,0xfffffffe,0xffffffff};
    for(unsigned op=0;op<8;op++) {
        for(auto a:edge)for(auto b:edge)test(op,a,b);
        for(int i=0;i<4096;i++){auto a=rng();auto b=rng();test(op,a,b);}
        for(int j=0;j<(op<4?2:33);j++) {
          for(bool reset:{false,true}) {
            active_op=op;lhs=rng();rhs=rng();
            d.a=lhs;d.b=rhs;d.op=op;d.start=1;tick();d.start=0;
            for(int i=0;i<j;i++)tick();
            d.kill=!reset;d.rst=reset;tick();d.kill=0;d.rst=0;
            require(!d.busy && !d.done);
            test(op,0x80000000,0xffffffff);
          }
        }
    }
    std::printf("PASS: %u arithmetic results and 140 kill + 140 reset cases\n",total);
}
