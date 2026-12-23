#include <stdint.h>
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define CH(n,a) REG(SOC_DMA_CH0_##a##_ADDR + (n)*32)
#define CHECK(expr) do { if (!(expr)) { REG(SOC_GPIO_OUT_ADDR)=0xf0000000u|__LINE__; for (;;) {} } } while (0)
static volatile uint8_t ring[4], recv[512], send[512];
static void start(unsigned n, volatile uint8_t *addr, unsigned size, unsigned cfg) {
    CH(n,BASE)=(uintptr_t)addr;
    CH(n,LEN)=size;
    CH(n,CTRL)=cfg | 5;
}
static void wait_done(unsigned n) {
    while (CH(n,CTRL)&1) {}
    CHECK(CH(n,FLAGS)==3);
}
int main(void) {
    REG(SOC_GPIO_OE_ADDR)=~0u;
    CHECK(REG(SOC_SYSCTRL_CAUSE_ADDR)==1);
    CHECK(REG(SOC_GPIO_IN_ADDR)==0xa5);
    REG(SOC_TIMER0_TOP_ADDR)=99;
    REG(SOC_TIMER0_CMPA_ADDR)=50;
    REG(SOC_TIMER0_CTRL_ADDR)=7;
    REG(SOC_I2C0_DIV_ADDR)=5;
    CHECK(REG(SOC_I2C0_DIV_ADDR)==5);
    for (unsigned i=0;i<512;i++) send[i]=(uint8_t)(i*7+3);
    REG(SOC_SPI0_DIV_ADDR)=8;
    REG(SOC_SPI0_CTRL_ADDR)=1;
    start(0,ring,4,0x702);
    start(2,recv,512,0x700);
    start(3,send,512,0x700);
    REG(SOC_GPIO_OUT_ADDR)=1;
    wait_done(3);
    wait_done(2);
    REG(SOC_SPI0_CTRL_ADDR)=0;
    for (unsigned i=0;i<512;i++) CHECK(recv[i]==(uint8_t)~send[i]);
    CHECK(CH(0,FLAGS)==3 && CH(0,LEFT)==4);
    CH(0,CTRL)=0;
    CHECK((REG(SOC_UART0_STATUS_ADDR)&28)==0);
    for(unsigned i=0;i<4;i++) CHECK(ring[i]==0x45+i);
    CHECK(REG(SOC_TIMER0_FLAG_ADDR)==1);
    CHECK((REG(SOC_PLIC_PENDING0_ADDR)&0x690)==0x690);
    start(1,ring,4,0);
    wait_done(1);
    while (!(REG(SOC_UART0_STATUS_ADDR)&2)) {}
    REG(SOC_GPIO_OUT_ADDR)=2;
    return 0;
}
