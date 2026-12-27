#include <stdint.h>
#include "soc_map.h"
#include "boot.h"
#ifndef FLASH_SLOT
#error Supply a verified read-only slot address
#endif
_Static_assert((FLASH_SLOT&3)==0 && FLASH_SLOT<=0x1000000u-SOC_MAIN_RAM_SIZE-16,"24-bit slot range");
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
static uint32_t read_word(uint32_t addr) {
#ifdef FLASH_QUAD
    addr|=1u<<24;
#endif
    REG(SOC_QSPI_READ_ADDR)=addr;
    while(!(REG(SOC_QSPI_STATUS_ADDR)&2)) {}
    return REG(SOC_QSPI_DATA_ADDR);
}
static uint32_t update(uint32_t crc, uint8_t byte) {
    crc^=byte;
    for(int i=0;i<8;i++) crc=(crc>>1)^((crc&1u)?0xedb88320u:0u);
    return crc;
}
void try_flash(enum boot_mode mode) {
    uint32_t h[4];
    for(unsigned i=0;i<4;i++) h[i]=read_word(FLASH_SLOT+4*i);
    uint32_t len=h[1],entry=h[2],crc=UINT32_MAX;
    if(h[0]!=0x31553247u || len<2 || len>SOC_MAIN_RAM_SIZE ||
       (entry&1u) || entry>len-2) return;
    for(unsigned i=4;i<12;i++) crc=update(crc,((uint8_t *)h)[i]);
    volatile uint8_t *dst=(volatile uint8_t *)SOC_MAIN_RAM_BASE;
    for(unsigned i=0;i<len;i+=4) {
        uint32_t word=read_word(FLASH_SLOT+16+i);
        for(unsigned j=0;j<4 && i+j<len;j++) {
            dst[i+j]=(uint8_t)word;
            crc=update(crc,word);
            word>>=8;
        }
    }
    if(~crc!=h[3] || ((dst[entry]&3)==3 && len-entry<4)) return;
    if(mode!=BOOT_AUTO) boot_notice(mode,"OK");
    __asm__ volatile("fence.i\njalr zero,0(%0)"::"r"(SOC_MAIN_RAM_BASE+entry):"memory");
    __builtin_unreachable();
}
