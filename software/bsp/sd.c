#include "soc_map.h"
#include "sd.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define SPI(a) REG(SOC_SPI0_##a##_ADDR)
#define CH(n,a) REG(SOC_DMA_CH0_##a##_ADDR + (n)*32)
#ifndef CLK_HZ
#define CLK_HZ 50000000u
#endif
static int ready;
static uint32_t us(void) { return REG(SOC_MTIMER_TIME_LO_ADDR); }
static unsigned xfer(unsigned b) {
    SPI(TX)=b;
    while (!(SPI(STATUS)&2)) {}
    return SPI(RX);
}
static int finish(int result) {
    SPI(CTRL)=0;
    xfer(255);
    if (result) ready=0;
    return result;
}
static unsigned command(unsigned cmd,uint32_t arg) {
    SPI(CTRL)=1;
    xfer(255);
    xfer(64+cmd);
    for(int i=24;i>=0;i-=8) xfer(arg>>i);
    xfer(cmd==0 ? 0x95 : cmd==8 ? 0x87 : 1);
    for(int i=0;i<10;i++) {
        unsigned b=xfer(255);
        if (b<128) return b;
    }
    return 255;
}
static uint32_t response(void) {
    uint32_t r=0;
    for(int i=0;i<4;i++) r=(r<<8)|xfer(255);
    return r;
}
int sd_init(void) {
    ready=0;
    SPI(CTRL)=0;
    SPI(DIV)=(CLK_HZ+799999)/800000-1;
    for(int i=0;i<10;i++) xfer(255);
    if(command(0,0)!=1) return finish(-1);
    finish(0);
    if(command(8,0x1aa)!=1 || response()!=0x1aa) return finish(-2);
    finish(0);
    uint32_t start=us();
    for(;;) {
        if(command(55,0)>1) return finish(-3);
        finish(0);
        unsigned r=command(41,1u<<30);
        finish(0);
        if(!r) break;
        if(r!=1 || us()-start>1000000) return -4;
    }
    if(command(58,0) || (response()>>30)!=3) return finish(-5);
    finish(0);
    SPI(DIV)=(CLK_HZ+24999999)/25000000-1;
    ready=1;
    return 0;
}
#ifdef SD_DMA
static int block(int ch,uintptr_t addr) {
    if(addr<SOC_MAIN_RAM_BASE || addr>SOC_MAIN_RAM_BASE+SOC_MAIN_RAM_SIZE-512) return -1;
    SPI(CTRL)=ch==2 ? 9 : 5;
    CH(ch,BASE)=addr;
    CH(ch,LEN)=512;
    CH(ch,CTRL)=5;
    uint32_t start=us();
    while(CH(ch,CTRL)&1) {
        if(us()-start>100000) { CH(ch,CTRL)=0; break; }
    }
    while(SPI(STATUS)&4) {}
    SPI(CTRL)=1;
    if(SPI(STATUS)&2) (void)SPI(RX);
    return CH(ch,FLAGS)==3 ? 0 : -1;
}
#endif
int sd_read(uint32_t lba,uint8_t *buf) {
    if(!ready) return -1;
    if(command(17,lba)) return finish(-2);
    uint32_t start=us();
    unsigned token;
    do {
        token=xfer(255);
        if(us()-start>100000) return finish(-3);
    } while(token==255);
    if(token!=0xfe) return finish(-4);
#ifdef SD_DMA
    if(block(2,(uintptr_t)buf)) return finish(-5);
#else
    for(int i=0;i<512;i++) buf[i]=xfer(255);
#endif
    xfer(255); xfer(255);
    return finish(0);
}
int sd_write(uint32_t lba,const uint8_t *buf) {
    if(!ready) return -1;
    if(command(24,lba)) return finish(-2);
    xfer(255); xfer(0xfe);
#ifdef SD_DMA
    if(block(3,(uintptr_t)buf)) return finish(-3);
#else
    for(int i=0;i<512;i++) xfer(buf[i]);
#endif
    xfer(255); xfer(255);
    if((xfer(255)&31)!=5) return finish(-4);
    uint32_t start=us();
    while(xfer(255)!=255) if(us()-start>500000) return finish(-5);
    return finish(0);
}
