// G2U1: sync -> H -> length, entry offset, CRC32 -> D -> payload -> K.
// Fixed destination, little-endian fields. Only use trusted applications.
#include <stdint.h>
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))

static void send(unsigned byte) {
    while (!(REG(SOC_UART0_STATUS_ADDR)&1u)) {}
    REG(SOC_UART0_TXDATA_ADDR)=byte;
}
static int receive(void) {
    uint32_t start=REG(SOC_MTIMER_TIME_LO_ADDR);
    do {
        uint32_t status=REG(SOC_UART0_STATUS_ADDR);
        if (status & 24u) {
            REG(SOC_UART0_RXCTRL_ADDR)=2;
            return -1;
        }
        if (status & 4u) return (int)REG(SOC_UART0_RXDATA_ADDR);
    } while (REG(SOC_MTIMER_TIME_LO_ADDR)-start < 500000u);
    return -1;
}
static uint32_t update(uint32_t crc, uint8_t byte) {
    crc^=byte;
    for (int i=0;i<8;i++) crc=(crc>>1)^((crc&1u)?0xedb88320u:0u);
    return crc;
}

static void load(void) {
    uint32_t header[3]={0};
    uint32_t crc=UINT32_MAX;
    send('H');
    for (unsigned i=0;i<12;i++) {
        int b=receive();
        if (b<0) return;
        if (i<8) crc=update(crc,b);
        header[i/4]|=(uint32_t)b<<(8*(i%4));
    }
    uint32_t len=header[0],offset=header[1];
    if (len<2 || len>SOC_MAIN_RAM_SIZE || (offset&1) || offset>len-2) return;
    volatile uint8_t *ram=(volatile uint8_t *)SOC_MAIN_RAM_BASE;
    send('D');
    for (uint32_t i=0;i<len;i++) {
        int b=receive();
        if (b<0) return;
        ram[i]=(uint8_t)b;
        crc=update(crc,b);
    }
    if (~crc!=header[2] || (REG(SOC_UART0_STATUS_ADDR)&24u)) return;
    if ((ram[offset]&3)==3 && len-offset<4) return;
    send('K');
    while (!(REG(SOC_UART0_STATUS_ADDR)&2u)) {}
    __asm__ volatile("fence.i\njalr zero,0(%0)"::"r"(SOC_MAIN_RAM_BASE+offset):"memory");
    __builtin_unreachable();
}
int main(void) {
#ifdef SD_BOOT
    extern void try_sd(void);
    try_sd();
#endif
#ifdef FLASH_BOOT
    extern void try_flash(void);
    try_flash();
#endif
    uint32_t sync=0;
    REG(SOC_UART0_RXCTRL_ADDR)=2;
    for (;;) {
        int b=receive();
        sync=b<0 ? 0 : (sync<<8)|(uint32_t)b;
        if (sync==0x47325531u) {
            load();
            send('E');
            sync=0;
        }
    }
}
