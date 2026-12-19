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
int main(void) {
    volatile uint32_t work[4] = {3, 5, 7, 11};
    unsigned sum = seed + zero;
    for (unsigned i = 0; i < 4; ++i) sum += work[i];
    zero = sum;
    for (;;) {
        print(zero == 43 ? "GEN2 RV32I C PASS 43\r\n" : "GEN2 FAIL\r\n");
        for (volatile unsigned i = 0; i < 250000; ++i) {}
    }
}
