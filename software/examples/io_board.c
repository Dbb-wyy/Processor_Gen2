// M12.4, 100 MHz. Reload after each reset to inspect the retained cause.
#include <stdint.h>
#include "soc_map.h"
#define R(n) (*(volatile uint32_t *)(SOC_##n##_ADDR))
#define REQUIRE(x) do { if (!(x)) { send("FAIL " #x "\r\n"); for (;;) {} } } while (0)

static void send(const char *s) {
    while (*s) {
        while (!(R(UART0_STATUS)&1)) {}
        R(UART0_TXDATA)=*s++;
    }
    while (!(R(UART0_STATUS)&2)) {}
}
static uint32_t now(void) { return R(MTIMER_TIME_LO); }
static void delay(uint32_t us) {
    uint32_t t=now();
    while (now()-t<us) {}
}
static void timer(unsigned id) {
    unsigned delta=id==4 ? 0 : SOC_TIMER1_BASE-SOC_TIMER0_BASE;
#define T(n) (*(volatile uint32_t *)(SOC_TIMER0_##n##_ADDR+delta))
    T(PSC)=99;
    T(TOP)=9999;
    uint32_t start=now();
    T(CTRL)=19; // one shot, IRQ, enabled
    while (!T(FLAG)) REQUIRE(now()-start<12000);
    REQUIRE(now()-start>=9950 && now()-start<10050);
    REQUIRE(!(T(CTRL)&1) && !T(COUNT));
    REQUIRE(R(PLIC_CLAIM_COMPLETE)==id);
    T(FLAG)=1;
    R(PLIC_CLAIM_COMPLETE)=id;
    REQUIRE(!T(FLAG));
    T(PSC)=9999;
    T(TOP)=id==4 ? 1999 : 2499;
    T(CMPA)=id==4 ? 500 : 1000;
    T(CMPB)=id==4 ? 1500 : 1500;
    T(CTRL)=13;
#undef T
}
int main(void) {
    unsigned cause=R(SYSCTRL_CAUSE);
    REQUIRE(R(SYSCTRL_FREEZE)==7 && !R(WDT_LOAD) && !R(WDT_COUNT));
    REQUIRE(!R(GPIO_OE) && !R(TIMER0_CTRL) && !R(TIMER1_CTRL));
    if (cause==4) {
        send("WDT RESET PASS 4\r\n");
        __asm__ volatile("jalr zero,0(zero)":::"memory");
        __builtin_unreachable();
    }
    if (cause==2) {
        send("SOFT RESET PASS 2\r\n");
        R(WDT_LOAD)=10000000;
        for (unsigned i=0;i<4;i++) {
            R(WDT_KEY)=0xa55a;
            REQUIRE(R(WDT_COUNT)>9900000);
            delay(60000);
            REQUIRE(R(WDT_COUNT)>3900000 && R(WDT_COUNT)<4100000);
        }
        send("WDT FEED PASS\r\n");
        delay(150000);
        send("FAIL no timeout\r\n");
        for (;;) {}
    }
    REQUIRE(cause==1);
    R(SYSCTRL_FREEZE)=2;
    REQUIRE(R(SYSCTRL_FREEZE)==2);
    R(SYSCTRL_FREEZE)=7;
    R(GPIO_SET)=3;
    R(GPIO_CLR)=2;
    REQUIRE(R(GPIO_OUT)==1);
    send("EXTERNAL RESET PASS 1\r\n");
    R(PLIC_ENABLE0)=0x70;
    for (unsigned i=3;i<=5;i++) *(volatile uint32_t *)(SOC_PLIC_PRIO1_ADDR+4*i)=3;
    timer(4);
    timer(5);
    R(GPIO_OE)=0xf03;
    R(GPIO_RISE)=7;
    R(GPIO_FALL)=7;
    send("TIMERS PASS PWM ON\r\n");
    unsigned last=8;
    for (;;) {
        R(GPIO_OUT)=now()/500000%2 ? 1 : 2;
        unsigned p=R(GPIO_IN)&7;
        if (p!=last) {
            char msg[]="IN 0\r\n";
            msg[3]+=p;
            send(msg);
            last=p;
        }
        if (R(GPIO_PENDING)) {
            REQUIRE(R(PLIC_CLAIM_COMPLETE)==6);
            unsigned edges=R(GPIO_PENDING);
            R(GPIO_PENDING)=edges;
            R(PLIC_CLAIM_COMPLETE)=6;
            char msg[]="EDGE 0\r\n";
            msg[5]+=edges;
            send(msg);
        }
        if ((R(UART0_STATUS)&4) && R(UART0_RXDATA)=='R' && (p&4)) {
            send("SOFT RESET REQUEST\r\n");
            R(SYSCTRL_RESET)=0x52535421;
        }
        delay(1000);
    }
}
