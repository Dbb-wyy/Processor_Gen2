// Measure 100 million core cycles against host time over UART.
#include <stdint.h>
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
static uint32_t cycles(void) {
    uint32_t v;
    __asm__ volatile("csrr %0,mcycle":"=r"(v));
    return v;
}
static void send(const char *s) {
    while (*s) {
        while (!(REG(SOC_UART0_STATUS_ADDR)&1u)) {}
        REG(SOC_UART0_TXDATA_ADDR)=*s++;
    }
    while (!(REG(SOC_UART0_STATUS_ADDR)&2u)) {}
}
int main(void) {
    send("START\r\n");
    uint32_t start=cycles();
    while (cycles()-start < 100000000u) {}
    send("STOP\r\n");
    __asm__ volatile("jalr zero,0(zero)":::"memory");
    __builtin_unreachable();
}
