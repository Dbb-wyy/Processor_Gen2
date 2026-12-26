#include <stdint.h>
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(a))
static volatile unsigned seed = 17;
static volatile unsigned zero;
static void print(const char *s) {
    while (*s) {
        while (!(REG(SOC_UART0_STATUS_ADDR) & 1u)) {}
        REG(SOC_UART0_TXDATA_ADDR) = (unsigned char)*s++;
    }
}
#ifdef SHELL_RETURN
static void check_cancel(void) {
    unsigned status=REG(SOC_UART0_STATUS_ADDR);
    if(status&24u) {
        REG(SOC_UART0_RXCTRL_ADDR)=2;
        return;
    }
    if((status&4u) && REG(SOC_UART0_RXDATA_ADDR)==3) {
        print("^C\r\n");
        while(!(REG(SOC_UART0_STATUS_ADDR)&2u)) {}
        REG(SOC_SYSCTRL_BOOTSEL_ADDR)=0;
        REG(SOC_SYSCTRL_RESET_ADDR)=0x52535421;
        for (;;) {}
    }
}
#endif
int main(void) {
    volatile uint32_t work[4] = {3, 5, 7, 11};
    unsigned sum = seed + zero;
    for (unsigned i = 0; i < 4; ++i) sum += work[i];
    zero = sum;
#ifdef SHELL_RETURN
    REG(SOC_UART0_RXCTRL_ADDR)=2;
#endif
    for (;;) {
        print(zero == 43 ? "GEN2 RV32I C PASS 43\r\n" : "GEN2 FAIL\r\n");
#ifdef SHELL_RETURN
        unsigned start=REG(SOC_MTIMER_TIME_LO_ADDR);
        do {
            check_cancel();
        } while(REG(SOC_MTIMER_TIME_LO_ADDR)-start<30000);
#else
        for (volatile unsigned i = 0; i < 250000; ++i) {}
#endif
    }
}
