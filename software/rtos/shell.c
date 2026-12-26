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
typedef struct { char text[128]; } line_t;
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
static char cwd[128]="/";
static unsigned length(const char *p) {
    unsigned n=0;
    while(p[n]) n++;
    return n;
}

enum command { HELP, PWD, CLEAR, CD, LS, TREE, MKDIR, GET, PUT, BOOT, COUNT };
static const struct { const char *name,*usage; } manual[COUNT]={
    [HELP]={"help","help [CMD]   Show commands or CMD -h"},
    [PWD]={"pwd","pwd          Show current directory"},
    [CLEAR]={"clear","clear        Clear ANSI terminal"},
    [CD]={"cd","cd [DIR]     Change directory (default /)"},
    [LS]={"ls","ls [DIR]     List files and directories"},
    [TREE]={"tree","tree [DIR]   Show up to 8 levels"},
    [MKDIR]={"mkdir","mkdir DIR    Create directory"},
    [GET]={"get","get          Read NOTE.TXT here"},
    [PUT]={"put","put TEXT     Replace NOTE.TXT here"},
    [BOOT]={"boot","boot         Run /APP.BIN"}
};
static enum command lookup(const char *name) {
    for(unsigned i=0;i<COUNT;i++) if(eq(name,manual[i].name)) return i;
    return COUNT;
}
static int help_flag(const char *s) { return eq(s,"-h") || eq(s,"--help"); }

// Keep traversal state off the task stack. Leave room for one 8.3 name.
static int list(int tree) {
    static DIR dirs[8];
    static FILINFO entry;
    char path[128];
    unsigned ends[8], depth=0;
    if(f_getcwd(path,sizeof path)!=FR_OK) return 0;
    if(tree) { print(path); print("\r\n"); }
    ends[0]=length(path);
    if(f_opendir(&dirs[0],path)!=FR_OK) return 0;
    int ok=1;
    for(;;) {
        if(f_readdir(&dirs[depth],&entry)!=FR_OK) { ok=0; break; }
        if(!entry.fname[0]) {
            if(!depth) break;
            if(f_closedir(&dirs[depth])!=FR_OK) { ok=0; break; }
            depth--;
            path[ends[depth]]=0;
            continue;
        }
        if(eq(entry.fname,".") || eq(entry.fname,"..")) continue;
        if(tree) {
            for(unsigned i=0;i<depth;i++) print("|   ");
            print("|-- ");
        }
        print(entry.fname);
        int dir=entry.fattrib & AM_DIR;
        if(dir) put('/');
        if(tree && dir) {
            unsigned n=ends[depth];
            if(depth==7 || n+1+length(entry.fname)>=sizeof path) print(" [...]");
            else {
                if(path[n-1]!='/') path[n++]='/';
                for(unsigned i=0;entry.fname[i];i++) path[n++]=entry.fname[i];
                path[n]=0;
                if(f_opendir(&dirs[depth+1],path)!=FR_OK) {
                    print("\r\n"); ok=0; break;
                }
                ends[++depth]=n;
            }
        }
        print("\r\n");
    }
    do {
        if(f_closedir(&dirs[depth])!=FR_OK) ok=0;
    } while(depth--);
    return ok;
}

enum result { ERROR, SILENT, OK, LAUNCH };
static enum result disk_command(enum command op,const char *arg) {
    if(op==BOOT) {
        // The ROM always looks in the root, including after cd.
        if(f_open(&file,"0:/APP.BIN",FA_READ)!=FR_OK) return ERROR;
        int valid=f_size(&file)>16;
        return f_close(&file)==FR_OK && valid ? LAUNCH : ERROR;
    }
    if((op==PUT || arg[0]!='/') && !(op==CD && !*arg) && f_chdir(cwd)!=FR_OK) return ERROR;
    if(op==CD || op==LS || op==TREE) {
        if(f_chdir(*arg ? arg : op==CD ? "/" : ".")!=FR_OK) return ERROR;
        if(op!=CD) return list(op==TREE) ? SILENT : ERROR;
        char path[sizeof cwd];
        if(f_getcwd(path,sizeof path)!=FR_OK) return ERROR;
        for(unsigned i=0;i<=length(path);i++) cwd[i]=path[i];
        return SILENT;
    }
    if(op==MKDIR) return f_mkdir(arg)==FR_OK ? OK : ERROR;
    UINT n;
    if(op==PUT) {
        if(f_open(&file,"NOTE.TXT",FA_WRITE|FA_CREATE_ALWAYS)!=FR_OK) return ERROR;
        unsigned size=length(arg);
        int ok=f_write(&file,arg,size,&n)==FR_OK && n==size;
        return f_close(&file)==FR_OK && ok ? OK : ERROR;
    }
    if(f_open(&file,"NOTE.TXT",FA_READ)!=FR_OK) return ERROR;
    line_t data;
    int ok=f_size(&file)<sizeof data.text &&
           f_read(&file,data.text,sizeof data.text-1,&n)==FR_OK && n==f_size(&file);
    if(f_close(&file)!=FR_OK || !ok) return ERROR;
    data.text[n]=0;
    print(data.text); print("\r\n");
    return SILENT;
}

static enum result execute(char *name) {
    while(*name==' ') name++;
    if(!*name) return SILENT;
    char *arg=name;
    while(*arg && *arg!=' ') arg++;
    if(*arg) *arg++=0;
    enum command op=help_flag(name) ? HELP : lookup(name);
    if(op==COUNT) return ERROR;
    if(op!=PUT) {
        while(*arg==' ') arg++;
        unsigned n=length(arg);
        while(n && arg[n-1]==' ') arg[--n]=0;
    }
    if(op==HELP || help_flag(arg)) {
        if(op==HELP && *arg && !help_flag(arg)) op=lookup(arg);
        if(op==COUNT) return ERROR;
        if(op==HELP) print("Use CMD -h or CMD --help\r\n");
        for(unsigned i=0;i<COUNT;i++) if(op==HELP || op==i) {
            print(manual[i].usage); print("\r\n");
        }
        return SILENT;
    }
    if((op==PWD || op==CLEAR || op==GET || op==BOOT) && *arg) return ERROR;
    if((op==PUT || op==MKDIR) && !*arg) return ERROR;
    if(op==PWD) { print(cwd); print("\r\n"); return SILENT; }
    if(op==CLEAR) { print("\033[2J\033[H"); return SILENT; }
    enum result result=ERROR;
    if(f_mount(&fs,"0:",1)==FR_OK && fs.fs_type==FS_FAT32)
        result=disk_command(op,arg);
    if(f_mount(NULL,"0:",0)!=FR_OK) return ERROR;
    return result;
}

// The shell waits for the reply, so the worker can stream long listings directly.
static void files(void *arg) {
    (void)arg;
    for(;;) {
        line_t cmd;
        xQueueReceive(commands,&cmd,portMAX_DELAY);
        enum result result=execute(cmd.text);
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
        line_t line={{0}};
        enum result result=ERROR;
        unsigned len=0;
        int bad=0;
        print("rv:"); print(cwd); print("> ");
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
        if(!bad) {
            xQueueSend(commands,&line,portMAX_DELAY);
            xQueueReceive(results,&result,portMAX_DELAY);
        }
        if(result==ERROR) print("ERR\r\n");
        if(result==OK || result==LAUNCH) print("OK\r\n");
        if(result==LAUNCH) {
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
    static uint8_t bytes[160],request[sizeof(line_t)],reply[sizeof(enum result)];
    input=xQueueCreateStatic(sizeof bytes,1,bytes,q);
    commands=xQueueCreateStatic(1,sizeof(line_t),request,q+1);
    results=xQueueCreateStatic(1,sizeof(enum result),reply,q+2);
    configASSERT(input && commands && results);
    configASSERT(xTaskCreateStatic(files,"files",1024,NULL,1,stack[0],tcb));
    configASSERT(xTaskCreateStatic(shell,"shell",1024,NULL,2,stack[1],tcb+1));
    vTaskStartScheduler();
    vPortFail(__LINE__);
}
