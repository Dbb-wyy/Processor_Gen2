// Read-only, polled boot path. The file uses the UART G2U1 packet format.
#include "ff.h"
#include "soc_map.h"
#include "boot.h"
static FATFS fs;
static FIL image;
static uint32_t update(uint32_t crc, uint8_t byte) {
    crc^=byte;
    for(int i=0;i<8;i++) crc=(crc>>1)^((crc&1u)?0xedb88320u:0u);
    return crc;
}
void try_sd(enum boot_mode mode) {
    uint32_t h[4];
    volatile uint32_t *sel=(volatile uint32_t *)SOC_SYSCTRL_BOOTSEL_ADDR;
    const char *name=(mode==BOOT_AUTO ? *sel!=0 : mode==BOOT_APP) ? "0:/APP.BIN" : "0:/BOOT.BIN";
    *sel=0;
    UINT n;
    if(f_mount(&fs,"0:",1)!=FR_OK || fs.fs_type!=FS_FAT32 ||
       f_open(&image,name,FA_READ)!=FR_OK ||
       f_read(&image,h,sizeof h,&n)!=FR_OK || n!=sizeof h || h[0]!=0x31553247u) return;
    uint32_t len=h[1],entry=h[2],crc=UINT32_MAX;
    if(len<2 || len>SOC_MAIN_RAM_SIZE || f_size(&image)!=len+sizeof h ||
       (entry&1u) || entry>len-2) return;
    uint8_t *dst=(uint8_t *)SOC_MAIN_RAM_BASE;
    if(f_read(&image,dst,len,&n)!=FR_OK || n!=len || f_close(&image)!=FR_OK) return;
    for(unsigned i=4;i<12;i++) crc=update(crc,((uint8_t *)h)[i]);
    for(unsigned i=0;i<len;i++) crc=update(crc,dst[i]);
    if(~crc!=h[3] || ((dst[entry]&3)==3 && len-entry<4)) return;
    if(mode!=BOOT_AUTO) boot_notice(mode,"OK");
    __asm__ volatile("fence.i\njalr zero,0(%0)"::"r"(SOC_MAIN_RAM_BASE+entry):"memory");
    __builtin_unreachable();
}
