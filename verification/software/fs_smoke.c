#include <stddef.h>
#include "soc_map.h"
#include "ff.h"
#define OUT (*(volatile uint32_t *)SOC_GPIO_OUT_ADDR)
#define CHECK(x) do { if(!(x)) { OUT=0xf0000000u|__LINE__; for(;;){} } } while(0)
static FATFS fs;
static FIL file;
static BYTE buf[777];
int main(void) {
    UINT n;
    CHECK(f_mount(&fs,"0:",1)==FR_OK && fs.fs_type==FS_FAT32);
    CHECK(f_open(&file,"0:/LOG.BIN",FA_CREATE_ALWAYS|FA_WRITE)==FR_OK);
    for(unsigned i=0;i<sizeof buf;i++) buf[i]=(BYTE)(3*i+7);
    CHECK(f_write(&file,buf,sizeof buf,&n)==FR_OK && n==sizeof buf);
    CHECK(f_close(&file)==FR_OK);
    CHECK(f_mount(NULL,"0:",0)==FR_OK);
    for(unsigned i=0;i<sizeof buf;i++) buf[i]=0;
    CHECK(f_mount(&fs,"0:",1)==FR_OK);
    CHECK(f_open(&file,"0:/LOG.BIN",FA_READ)==FR_OK && f_size(&file)==sizeof buf);
    CHECK(f_read(&file,buf,sizeof buf,&n)==FR_OK && n==sizeof buf);
    CHECK(f_close(&file)==FR_OK);
    for(unsigned i=0;i<sizeof buf;i++) CHECK(buf[i]==(BYTE)(3*i+7));
    OUT=3;
    return 0;
}
