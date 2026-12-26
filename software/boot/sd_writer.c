// Temporary MAIN_RAM program. OpenOCD exchanges aligned blocks while halted.
#include "ff.h"
#include "soc_map.h"

enum { WRITE=1, LAST=2, RESET=3, READY=0x53440001, DONE=0x53440002 };
struct {
    volatile uint32_t state, count, shell, run;
    uint8_t data[16384];
} mailbox;
static FATFS fs;
static FIL file;
static FILINFO info;

static void fail(unsigned code) {
    mailbox.state=0xe0000000u | code;
    for (;;) {}
}
static void check(FRESULT result) {
    if (result!=FR_OK) fail(result);
}
static int exists(const char *name) {
    FRESULT result=f_stat(name,&info);
    if (result==FR_NO_FILE) return 0;
    check(result);
    if (info.fattrib & (AM_DIR|AM_RDO)) fail(101);
    return 1;
}
// Never overwrite another file, even after an interrupted transfer.
static void unused_name(char *path, const char *target, char type) {
    unsigned i=0;
    while (target[i]!='.') { path[i]=target[i]; i++; }
    path[i++]='.';
    path[i++]=type;
    path[i+2]=0;
    for (unsigned n=0;n<100;n++) {
        path[i]='0'+n/10;
        path[i+1]='0'+n%10;
        if (!exists(path)) return;
    }
    fail(111);
}
static void verify(const char *path, const uint32_t *header) {
    uint32_t crc=UINT32_MAX, pos=0;
    check(f_open(&file,path,FA_READ));
    if (f_size(&file)!=header[1]+16) fail(102);
    while (pos<f_size(&file)) {
        UINT n;
        check(f_read(&file,mailbox.data,sizeof mailbox.data,&n));
        if (!n) fail(103);
        for (UINT i=0;i<n;i++,pos++) {
            uint8_t b=mailbox.data[i];
            if (pos<16 && b!=((const uint8_t *)header)[pos]) fail(104);
            if (pos<4 || (pos>=12 && pos<16)) continue;
            crc^=b;
            for (unsigned j=0;j<8;j++) crc=(crc>>1)^((crc&1)?0xedb88320u:0);
        }
    }
    check(f_close(&file));
    if (~crc!=header[3]) fail(105);
}
int main(void) {
    check(f_mount(&fs,"0:",1));
    if (fs.fs_type!=FS_FAT32) fail(100);
    uint32_t header[4], total=0;
    const char *target=0;
    char backup[13], temp[13];
    int old=0;
    for (;;) {
        mailbox.state=READY;
        while (mailbox.state==READY) {}
        __asm__ volatile("fence" ::: "memory");
        unsigned op=mailbox.state, count=mailbox.count;
        if ((op!=WRITE && op!=LAST) || !count || count>sizeof mailbox.data) fail(106);
        if (!total) {
            if (count<16) fail(107);
            for (unsigned i=0;i<16;i++) ((uint8_t *)header)[i]=mailbox.data[i];
            if (header[0]!=0x31553247 || header[1]<2 || header[1]>SOC_MAIN_RAM_SIZE ||
                header[2]>header[1]-2 || (header[2]&1)) fail(108);
            target=mailbox.shell ? "0:/BOOT.BIN" : "0:/APP.BIN";
            old=exists(target);
            if (old) unused_name(backup,target,'B');
            unused_name(temp,target,'T');
            check(f_open(&file,temp,FA_CREATE_NEW|FA_WRITE));
        }
        total+=count;
        if (total>header[1]+16 || (op==LAST)!=(total==header[1]+16)) fail(109);
        UINT n;
        check(f_write(&file,mailbox.data,count,&n));
        if (n!=count) fail(110);
        if (op==LAST) break;
    }
    check(f_close(&file));
    verify(temp,header);
    if (old) check(f_rename(target,backup));
    FRESULT result=f_rename(temp,target);
    if (result && old) check(f_rename(backup,target));
    check(result);
    verify(target,header);
    mailbox.state=DONE;
    while (mailbox.state==DONE) {}
    if (mailbox.state!=RESET) fail(112);
    // Allow OpenOCD to observe resumeack before software reset clears the DM.
    volatile uint32_t *timer=(volatile uint32_t *)SOC_MTIMER_TIME_LO_ADDR;
    uint32_t start=*timer;
    while ((uint32_t)(*timer-start)<500000) {}
    *(volatile uint32_t *)SOC_SYSCTRL_BOOTSEL_ADDR=mailbox.run;
    *(volatile uint32_t *)SOC_SYSCTRL_RESET_ADDR=0x52535421;
    for (;;) {}
}
