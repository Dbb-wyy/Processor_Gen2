#include "diskio.h"
#include "sd.h"

static DSTATUS status=STA_NOINIT;
DSTATUS disk_initialize(BYTE drive) {
    if (drive) return STA_NOINIT;
    status=sd_init() ? STA_NOINIT : 0;
    return status;
}
DSTATUS disk_status(BYTE drive) { return drive ? STA_NOINIT : status; }
DRESULT disk_read(BYTE drive,BYTE *buf,LBA_t sector,UINT count) {
    if (drive || !count || sector>UINT32_MAX-(count-1)) return RES_PARERR;
    if (status) return RES_NOTRDY;
    while(count--) {
        if(sd_read(sector++,buf)) { status=STA_NOINIT; return RES_ERROR; }
        buf+=512;
    }
    return RES_OK;
}
#ifndef FILE_SYSTEM_READ_ONLY
DRESULT disk_write(BYTE drive,const BYTE *buf,LBA_t sector,UINT count) {
    if (drive || !count || sector>UINT32_MAX-(count-1)) return RES_PARERR;
    if (status) return RES_NOTRDY;
    while(count--) {
        if(sd_write(sector++,buf)) { status=STA_NOINIT; return RES_ERROR; }
        buf+=512;
    }
    return RES_OK;
}
#endif
DRESULT disk_ioctl(BYTE drive,BYTE cmd,void *buf) {
    (void)buf;
    if (drive || cmd!=CTRL_SYNC) return RES_PARERR;
    return status ? RES_NOTRDY : RES_OK;
}
DWORD get_fattime(void) { return ((2026u-1980u)<<25)|(1u<<21)|(1u<<16); }
char *strchr(const char *s,int c) {
    do { if (*s==(char)c) return (char *)s; } while(*s++);
    return 0;
}
