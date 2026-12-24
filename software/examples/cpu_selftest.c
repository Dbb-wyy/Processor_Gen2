// M12.3 RAM application for the ordinary (DEBUG=0) SoC.
#include <stdint.h>
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(a))
#define CSR(name) ({ uint32_t v; __asm__ volatile("csrr %0," #name : "=r"(v)); v; })
#define CHECK(e) do { if (!(e)) fail(); } while (0)
#define OP(op,a,b,want) do { uint32_t out; \
    __asm__ volatile(#op " %0,%1,%2" : "=r"(out) : "r"((uint32_t)(a)), "r"((uint32_t)(b))); \
    CHECK(out == (uint32_t)(want)); } while (0)

extern void forwarding(void), fault_sequence(volatile uint32_t *);
extern const char fault_start[];
static volatile uint32_t ram[24576];
static volatile unsigned faults;

static void send(const char *s) {
    while (*s) {
        while (!(REG(SOC_UART0_STATUS_ADDR)&1)) {}
        REG(SOC_UART0_TXDATA_ADDR)=*s++;
    }
}
static void fail(void) {
    send("FAIL\r\n");
    for (;;) {}
}

__attribute__((interrupt("machine"),aligned(4)))
static void handler(void) {
    static const unsigned causes[]={11,3,2,4,6,5,7};
    unsigned i=faults;
    uintptr_t pc=(uintptr_t)fault_start+4*i;
    CHECK(i<7 && CSR(mepc)==pc && CSR(mcause)==causes[i]);
    uintptr_t value=i==0 ? 0 : i==1 ? pc : i==2 ? UINT32_MAX :
                    i<5 ? (uintptr_t)ram+1 : 0x40000000u;
    CHECK(CSR(mtval)==value);
    faults=i+1;
    __asm__ volatile("csrw mepc,%0"::"r"(pc+4):"memory");
}

int main(void) {
    __asm__ volatile("csrw mtvec,%0"::"r"((uintptr_t)handler):"memory");
    CHECK(CSR(misa)==0x40001104);
    __asm__ volatile("csrw mscratch,%0\ncsrsi mscratch,3\ncsrci mscratch,1"::"r"(0xaa00u));
    CHECK(CSR(mscratch)==0xaa02);
    uint32_t start=CSR(mcycle);
    CHECK(CSR(mcycle)!=start);
    send("CSR PASS\r\n");

    OP(add,-1,1,0); OP(sub,0,1,-1); OP(slt,-1,0,1); OP(sltu,-1,0,0);
    OP(sll,1,63,0x80000000); OP(sra,-2,1,-1); OP(srl,-2,1,0x7fffffff);
    OP(and,0xab,0x55,1); OP(or,0xaa,0x55,255); OP(xor,0xaa,0x33,0x99);
    ram[0]=0xdeadbeef;
    __asm__ volatile("sb %1,1(%0)\nsh %2,2(%0)\nfence.i" ::
                     "r"(ram),"r"(0xaa),"r"(0x8899):"memory");
    CHECK(ram[0]==0x8899aaef);
    send("RV32I PASS\r\n");

    OP(mul,-7,3,-21); OP(mulh,-7,3,-1); OP(mulhsu,-2,-1,-2); OP(mulhu,-1,-1,-2);
    OP(div,-7,3,-2); OP(rem,-7,3,-1); OP(divu,-1,2,0x7fffffff); OP(remu,-1,2,1);
    OP(div,7,0,-1); OP(divu,7,0,-1); OP(rem,7,0,7); OP(remu,7,0,7);
    OP(div,0x80000000,-1,0x80000000); OP(rem,0x80000000,-1,0);
    send("M PASS\r\n");
    forwarding();
    send("C PASS\r\n");
    ram[1]=0x12345678;
    fault_sequence(ram);
    CHECK(faults==7 && ram[0]==0x8899aaef && ram[1]==0x12345678);
    send("TRAP PASS\r\n");

    for (unsigned i=0;i<24576;i++) ram[i]=0xa55a5aa5u^i;
    for (unsigned i=0;i<24576;i++) CHECK(ram[i]==(0xa55a5aa5u^i));
    send("RAM PASS\r\n");
    for (unsigned i=0;i<100000;i++) {
        forwarding();
        __asm__ volatile("sw %1,0(%0)\nlw t1,0(%0)\nbne t1,%1,1f\nj 2f\n"
                         "1: ebreak\n2:"::"r"(ram),"r"(i):"t1","memory");
    }
    send("PIPE PASS\r\nCPU PASS\r\n");
    while (!(REG(SOC_UART0_STATUS_ADDR)&2)) {}
    __asm__ volatile("jalr zero,0(zero)":::"memory");
    __builtin_unreachable();
}
