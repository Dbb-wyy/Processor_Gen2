#include <stdint.h>
#include "soc_map.h"
#define REG(addr) (*(volatile uint32_t *)(addr))
int main(void) {
    uint32_t start=REG(SOC_MTIMER_TIME_LO_ADDR);
    for (;;) {
        for (const char *p="GEN2 FLASH BOOT PASS\r\n"; *p; ++p) {
            while (!(REG(SOC_UART0_STATUS_ADDR)&1)) {}
            REG(SOC_UART0_TXDATA_ADDR)=*p;
        }
        while (REG(SOC_MTIMER_TIME_LO_ADDR)-start<200000) {}
        start=REG(SOC_MTIMER_TIME_LO_ADDR);
    }
}
