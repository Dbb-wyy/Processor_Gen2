// Send a short signature, then re-enter the ROM without FPGA reset.
#include <stdint.h>
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
int main(void) {
    while (!(REG(SOC_UART0_STATUS_ADDR)&1u)) {}
    REG(SOC_UART0_TXDATA_ADDR)='A';
    while (!(REG(SOC_UART0_STATUS_ADDR)&2u)) {}
    __asm__ volatile("jalr zero,0(zero)":::"memory");
    __builtin_unreachable();
}
