#include "FreeRTOS.h"
#include "task.h"
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
extern void portTrap(void),portRestore(void) __attribute__((noreturn));
extern BaseType_t appExternalIRQ(void);
volatile uint32_t criticalDepth=1;
static uint64_t next_tick;

void vPortFail(unsigned line) {
    portDISABLE_INTERRUPTS();
    REG(SOC_GPIO_OUT_ADDR)=0xf0000000u|line;
    for (;;) {}
}
void vPortEnterCritical(void) {
    portDISABLE_INTERRUPTS();
    ++criticalDepth;
}
void vPortExitCritical(void) {
    configASSERT(criticalDepth);
    if (!--criticalDepth) portENABLE_INTERRUPTS();
}
static void taskReturned(void) { vPortFail(__LINE__); }
StackType_t *pxPortInitialiseStack(StackType_t *top, TaskFunction_t task, void *arg) {
    StackType_t *frame=(StackType_t *)((uintptr_t)top & ~15u)-32;
    for (int i=0;i<32;i++) frame[i]=0;
    frame[0]=(uintptr_t)task;
    frame[1]=(uintptr_t)taskReturned;
    frame[2]=0x1880;
    frame[10]=(uintptr_t)arg;
    return frame;
}
static void schedule_tick(void) {
    next_tick+=1000000u/configTICK_RATE_HZ;
    REG(SOC_MTIMER_CMP_LO_ADDR)=UINT32_MAX;
    REG(SOC_MTIMER_CMP_HI_ADDR)=next_tick>>32;
    REG(SOC_MTIMER_CMP_LO_ADDR)=next_tick;
}
BaseType_t xPortStartScheduler(void) {
    uint32_t hi,lo;
    do {
        hi=REG(SOC_MTIMER_TIME_HI_ADDR);
        lo=REG(SOC_MTIMER_TIME_LO_ADDR);
    } while (hi!=REG(SOC_MTIMER_TIME_HI_ADDR));
    next_tick=((uint64_t)hi<<32)|lo;
    schedule_tick();
    __asm__ volatile("csrw mtvec,%0\ncsrw mie,%1"::"r"(portTrap),"r"(0x880u):"memory");
    portRestore();
}
void vPortEndScheduler(void) { vPortFail(__LINE__); }
void portDispatch(uint32_t *frame,uint32_t cause) {
    BaseType_t swap=pdTRUE;
    if (cause==11) frame[0]+=4;
    else if (cause==0x80000007u) {
        schedule_tick();
        swap=xTaskIncrementTick();
    } else if (cause==0x8000000bu) swap=appExternalIRQ();
    else vPortFail(0x10000u | cause);
    if (swap) vTaskSwitchContext();
}
void vApplicationGetIdleTaskMemory(StaticTask_t **t,StackType_t **s,uint32_t *n) {
    static StaticTask_t idle;
    static StackType_t stack[configMINIMAL_STACK_SIZE];
    *t=&idle; *s=stack; *n=configMINIMAL_STACK_SIZE;
}
void vApplicationStackOverflowHook(TaskHandle_t t,char *name) {
    (void)t; (void)name;
    vPortFail(__LINE__);
}
