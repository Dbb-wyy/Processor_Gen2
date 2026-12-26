#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "soc_map.h"
#include "ff.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
static QueueHandle_t input,commands,results;
static FATFS fs;
static FIL file;
static volatile uint32_t dropped;
typedef struct { char text[48]; } line_t;
static void put(uint8_t byte) {
    while(!(REG(SOC_UART0_STATUS_ADDR)&1)) {}
    REG(SOC_UART0_TXDATA_ADDR)=byte;
}
static void print(const char *p) {
    while(*p) put((uint8_t)*p++);
}
static int eq(const char *a,const char *b) {
    while(*a && *a==*b) { ++a; ++b; }
    return *a==*b;
}
BaseType_t appExternalIRQ(void) {
    BaseType_t wake=pdFALSE;
    uint32_t id=REG(SOC_PLIC_CLAIM_COMPLETE_ADDR);
    if(id==SOC_UART0_IRQ) {
        unsigned status=REG(SOC_UART0_STATUS_ADDR);
        if(status&24) { REG(SOC_UART0_RXCTRL_ADDR)=3; ++dropped; }
        if(status&4) {
            uint8_t b=REG(SOC_UART0_RXDATA_ADDR);
            if(xQueueSendFromISR(input,&b,&wake)!=pdPASS) ++dropped;
        }
    }
    REG(SOC_PLIC_CLAIM_COMPLETE_ADDR)=id;
    return wake;
}
// Only this task owns the filesystem. Each request remounts removable media.
static void files(void *arg) {
    (void)arg;
    for(;;) {
        line_t cmd,result={"ERR"};
        xQueueReceive(commands,&cmd,portMAX_DELAY);
        int write=cmd.text[0]=='p' && cmd.text[1]=='u' && cmd.text[2]=='t' && cmd.text[3]==' ';
        int boot=eq(cmd.text,"boot");
        UINT n=0;
        if(f_mount(&fs,"0:",1)==FR_OK && fs.fs_type==FS_FAT32 &&
           f_open(&file,boot ? "0:/APP.BIN" : "0:/NOTE.TXT",write ? FA_WRITE|FA_CREATE_ALWAYS : FA_READ)==FR_OK) {
            int ok;
            if(write) {
                unsigned len=0;
                while(cmd.text[4+len]) len++;
                ok=f_write(&file,cmd.text+4,len,&n)==FR_OK && n==len;
            } else if(boot) ok=f_size(&file)>16;
            else {
                ok=f_size(&file)<sizeof result.text &&
                   f_read(&file,result.text,sizeof result.text-1,&n)==FR_OK;
                if(ok) result.text[n]=0;
            }
            if(f_close(&file)!=FR_OK || !ok) result=(line_t){"ERR"};
            else if(write || boot) result=(line_t){"OK"};
        }
        if(f_mount(NULL,"0:",0)!=FR_OK) result=(line_t){"ERR"};
        xQueueSend(results,&result,portMAX_DELAY);
    }
}
static void shell(void *arg) {
    (void)arg;
    REG(SOC_PLIC_PRIO1_ADDR)=3;
    REG(SOC_PLIC_ENABLE0_ADDR)=1u<<SOC_UART0_IRQ;
    REG(SOC_UART0_RXCTRL_ADDR)=3;
    int skip_lf=0;
    for(;;) {
        line_t line={{0}},result={"ERR"};
        unsigned len=0;
        int bad=0;
        print("rv> ");
        for(;;) {
            uint8_t c;
            xQueueReceive(input,&c,portMAX_DELAY);
            int paired_lf=skip_lf && c=='\n';
            skip_lf=0;
            if(paired_lf) continue;
            if(c=='\r' || c=='\n') {
                skip_lf=c=='\r';
                print("\r\n");
                break;
            }
            if(c==8 || c==127) {
                if(len) {
                    line.text[--len]=0;
                    print("\b \b");
                }
            } else if(c<32 || c>126 || len==sizeof line.text-1) bad=1;
            else {
                line.text[len++]=c;
                put(c);
            }
        }
        taskENTER_CRITICAL();
        if(dropped) { bad=1; dropped=0; }
        taskEXIT_CRITICAL();
        if(!bad && (eq(line.text,"get") || eq(line.text,"boot") ||
                    (line.text[0]=='p' && line.text[1]=='u' && line.text[2]=='t' && line.text[3]==' '))) {
            xQueueSend(commands,&line,portMAX_DELAY);
            xQueueReceive(results,&result,portMAX_DELAY);
        }
        print(result.text); print("\r\n");
        if(eq(line.text,"boot") && eq(result.text,"OK")) {
            while(!(REG(SOC_UART0_STATUS_ADDR)&2)) {}
            REG(SOC_SYSCTRL_BOOTSEL_ADDR)=1;
            REG(SOC_SYSCTRL_RESET_ADDR)=0x52535421;
            for(;;) {}
        }
    }
}
int main(void) {
    static StaticTask_t tcb[2];
    static StackType_t stack[2][1024];
    static StaticQueue_t q[3];
    static uint8_t bytes[64],request[sizeof(line_t)],reply[sizeof(line_t)];
    input=xQueueCreateStatic(64,1,bytes,q);
    commands=xQueueCreateStatic(1,sizeof(line_t),request,q+1);
    results=xQueueCreateStatic(1,sizeof(line_t),reply,q+2);
    configASSERT(input && commands && results);
    configASSERT(xTaskCreateStatic(files,"files",1024,NULL,1,stack[0],tcb));
    configASSERT(xTaskCreateStatic(shell,"shell",1024,NULL,2,stack[1],tcb+1));
    vTaskStartScheduler();
    vPortFail(__LINE__);
}
