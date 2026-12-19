// Simulation harness pulses external source 32 before main enables it.
#include <stdint.h>
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))

static volatile uint32_t sequence;
static uint64_t time_us(void) {
    uint32_t hi,lo;
    do {
        hi=REG(SOC_MTIMER_TIME_HI_ADDR);
        lo=REG(SOC_MTIMER_TIME_LO_ADDR);
    } while (hi!=REG(SOC_MTIMER_TIME_HI_ADDR));
    return ((uint64_t)hi<<32)|lo;
}
static inline void deadline(uint64_t t) {
    REG(SOC_MTIMER_CMP_LO_ADDR)=UINT32_MAX;
    REG(SOC_MTIMER_CMP_HI_ADDR)=t>>32;
    REG(SOC_MTIMER_CMP_LO_ADDR)=(uint32_t)t;
}

__attribute__((interrupt("machine"),aligned(4)))
static void handler(void) {
    uint32_t cause;
    __asm__ volatile("csrr %0, mcause":"=r"(cause));
    if (cause==0x80000003u) {
        REG(SOC_MSIP_VALUE_ADDR)=0;
    } else if (cause==0x80000007u) {
        deadline(UINT64_MAX);
    } else if (cause==0x8000000bu) {
        uint32_t id=REG(SOC_PLIC_CLAIM_COMPLETE_ADDR);
        REG(SOC_PLIC_CLAIM_COMPLETE_ADDR)=id;
        if (id!=32) sequence=UINT32_MAX;
    } else {
        for (;;) {}
    }
    sequence=(sequence<<4)|(cause&15);
}

int main(void) {
    __asm__ volatile("csrw mtvec,%0"::"r"((uintptr_t)handler):"memory");
    __asm__ volatile("csrw mie,%0\ncsrsi mstatus,8"::"r"(0x888u):"memory");
    REG(SOC_MSIP_VALUE_ADDR)=1;
    while (sequence!=3) {}
    deadline(time_us()+20);
    while (sequence!=0x37) {}
    REG(SOC_PLIC_PRIO1_ADDR+31*4)=5;
    REG(SOC_PLIC_ENABLE1_ADDR)=1;
    while (sequence!=0x37b) {}
    for (const char *s="IRQ PASS\r\n"; *s; ++s) {
        while (!(REG(SOC_UART0_STATUS_ADDR)&1)) {}
        REG(SOC_UART0_TXDATA_ADDR)=*s;
    }
    return 0;
}
