#include <stdint.h>
#include "soc_map.h"

#define REG(address) (*(volatile uint32_t *)(address))

int main(void) {
    const char *message = "MIXED " BOOT_MARKER "\r\n";
    while (*message) {
        while (!(REG(SOC_UART0_STATUS_ADDR) & 1u)) {}
        REG(SOC_UART0_TXDATA_ADDR) = (unsigned char)*message++;
    }
    for (;;) {}
}
