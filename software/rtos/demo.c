#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "soc_map.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
static QueueHandle_t queue;
static volatile uint32_t loops;
static TaskHandle_t low;
static void worker(void *arg) {
    configASSERT((uintptr_t)arg==123);
    for (;;) ++loops;
}
BaseType_t appExternalIRQ(void) {
    BaseType_t wake=pdFALSE;
    unsigned id=REG(SOC_PLIC_CLAIM_COMPLETE_ADDR);
    configASSERT(id==SOC_UART0_IRQ && (REG(SOC_UART0_STATUS_ADDR)&28)==4);
    uint8_t byte=REG(SOC_UART0_RXDATA_ADDR);
    configASSERT(xQueueSendFromISR(queue,&byte,&wake)==pdPASS);
    REG(SOC_PLIC_CLAIM_COMPLETE_ADDR)=id;
    return wake;
}
#ifdef BOARD_RTOS
static void send(unsigned byte) {
    while (!(REG(SOC_UART0_STATUS_ADDR)&1)) {}
    REG(SOC_UART0_TXDATA_ADDR)=byte;
}
#endif
static void receiver(void *arg) {
    (void)arg;
    REG(SOC_PLIC_PRIO1_ADDR)=3;
    REG(SOC_PLIC_ENABLE0_ADDR)=1u<<SOC_UART0_IRQ;
    REG(SOC_UART0_RXCTRL_ADDR)=3;
#ifdef BOARD_RTOS
    const unsigned count=128;
#else
    const unsigned count=16;
#endif
    for(unsigned k=0;k<count;k++) {
        uint32_t before=loops;
        TickType_t tick=xTaskGetTickCount();
        vTaskDelay(2);
        configASSERT(loops!=before && xTaskGetTickCount()-tick==2);
        REG(SOC_GPIO_OUT_ADDR)=k+1;
        uint8_t b;
#ifdef BOARD_RTOS
        send('R');
        configASSERT(xQueueReceive(queue,&b,1000)==pdPASS && b==(65+k)%256);
        send(b);
#else
        configASSERT(xQueueReceive(queue,&b,10)==pdPASS && b==65+k);
        REG(SOC_UART0_TXDATA_ADDR)=b;
#endif
    }
    REG(SOC_GPIO_OUT_ADDR)=0x10000000 | uxTaskGetStackHighWaterMark(NULL);
    REG(SOC_GPIO_OUT_ADDR)=0x20000000 | uxTaskGetStackHighWaterMark(low);
#ifdef BOARD_RTOS
    unsigned high=uxTaskGetStackHighWaterMark(NULL), spare=uxTaskGetStackHighWaterMark(low);
    configASSERT(high && high<512 && spare && spare<512);
    const char *msg="RTOS PASS\r\n";
    while (*msg) send(*msg++);
    send(high>>8); send(high&255);
    send(spare>>8); send(spare&255);
#endif
    while (!(REG(SOC_UART0_STATUS_ADDR)&2)) {}
    REG(SOC_GPIO_OUT_ADDR)=0x30000000;
    vTaskSuspend(NULL);
    vPortFail(__LINE__);
}
int main(void) {
    static StaticTask_t tcbs[2];
    static StackType_t stacks[2][512];
    static StaticQueue_t q;
    static uint8_t slots[4];
    REG(SOC_GPIO_OE_ADDR)=~0u;
    queue=xQueueCreateStatic(4,1,slots,&q);
    low=xTaskCreateStatic(worker,"worker",512,(void *)123,1,stacks[0],tcbs);
    configASSERT(queue && low && xTaskCreateStatic(receiver,"rx",512,NULL,2,stacks[1],tcbs+1));
    vTaskStartScheduler();
    vPortFail(__LINE__);
}
