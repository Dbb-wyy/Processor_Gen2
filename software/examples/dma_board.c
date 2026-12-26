// M12.6 at 100 MHz. Only the blank pre-partition sector of the GEN2 card is writable.
#include <stdint.h>
#include "soc_map.h"
#include "sd.h"

#define REG(name) (*(volatile uint32_t *)(SOC_##name##_ADDR))
#define CH(n, name) (*(volatile uint32_t *)(SOC_DMA_CH0_##name##_ADDR + 32u*(n)))
#define UART_BYTES 2048
#define SCRATCH_LBA 2047u

static uint8_t rx[UART_BYTES], tx[UART_BYTES];
static volatile uint32_t scratch[256];
static uint8_t backup[512], pattern[512], readback[512];

static void put(unsigned ch) {
    while (!(REG(UART0_STATUS)&1)) {}
    REG(UART0_TXDATA)=ch;
}

static void send(const char *p) {
    while (*p) put((unsigned char)*p++);
}

static void fail(const char *where) {
    send("FAIL "); send(where); send("\r\n");
    for (;;) {}
}

static void run_channel(unsigned ch, const void *address) {
    CH(ch,BASE)=(uintptr_t)address;
    CH(ch,LEN)=UART_BYTES;
    CH(ch,CTRL)=5;
}

static void uart_dma(void) {
    for (unsigned i=0;i<UART_BYTES;i++) tx[i]=(uint8_t)(19*i+31);
    REG(UART0_RXCTRL)=2;
    send("DMA READY\r\n");
    while (!(REG(UART0_STATUS)&2)) {}
    run_channel(0,rx);
    run_channel(1,tx);
    unsigned start=REG(MTIMER_TIME_LO);
    unsigned rounds=0, overlap=0;
    while ((CH(0,CTRL)|CH(1,CTRL))&1) {
        unsigned rx_before=CH(0,LEFT), tx_before=CH(1,LEFT);
        for (unsigned i=0;i<256;i++) {
            if (scratch[i] != (rounds ? ((rounds-1)^i^0x5a5aa5a5u) : 0))
                fail("CPU RAM");
            scratch[i]=rounds^i^0x5a5aa5a5u;
        }
        if (CH(0,LEFT)<rx_before && CH(1,LEFT)<tx_before) overlap++;
        rounds++;
        if (REG(MTIMER_TIME_LO)-start>5000000) fail("UART DMA timeout");
    }
    while (!(REG(UART0_STATUS)&2)) {}
    if (!overlap || CH(0,FLAGS)!=3 || CH(1,FLAGS)!=3 ||
        CH(0,LEFT) || CH(1,LEFT) || (REG(UART0_STATUS)&24)) fail("UART DMA progress");
    for (unsigned i=0;i<UART_BYTES;i++)
        if (rx[i]!=(uint8_t)(13*i+7)) fail("UART DMA RX data");
    send("UART DMA CPU PASS\r\n");
}

static uint32_t le32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1]<<8 | (uint32_t)p[2]<<16 | (uint32_t)p[3]<<24;
}

static int equal(const uint8_t *a, const uint8_t *b) {
    for (unsigned i=0;i<512;i++) if (a[i]!=b[i]) return 0;
    return 1;
}

static void check_card(void) {
    if (sd_read(0, readback) || readback[510]!=0x55 || readback[511]!=0xaa ||
        readback[450]!=0x0c || le32(readback+454)!=2048 ||
        le32(readback+458)!=122136576u) fail("GEN2 MBR");
    for (unsigned i=462;i<510;i++) if (readback[i]) fail("extra partition");
    if (sd_read(2048,readback) || le32(readback+67)!=0xcddc5e31u) fail("GEN2 volume");
    if (sd_read(SCRATCH_LBA,backup)) fail("backup read");
    for (unsigned i=0;i<512;i++) if (backup[i]) fail("scratch sector occupied");
}

int main(void) {
    uart_dma();
    if (!(REG(GPIO_IN)&4)) fail("expected empty slot");
    send("SD WAIT\r\n");
    while (REG(GPIO_IN)&4) {}
    unsigned start=REG(MTIMER_TIME_LO);
    while (REG(MTIMER_TIME_LO)-start<50000) {}
    if (sd_init()) fail("SD DMA init");
    check_card();
    send("SCRATCH BACKUP ZERO PASS\r\n");
    for (unsigned i=0;i<512;i++) pattern[i]=(uint8_t)((i*37u+11)^(i>>8));
    int write_status=sd_write(SCRATCH_LBA,pattern);
    int tested=!write_status && !sd_read(SCRATCH_LBA,readback) && equal(pattern,readback);
    // Even a failed write may have changed the card. Attempt restoration in either case.
    if (sd_init() || sd_write(SCRATCH_LBA,backup) ||
        sd_read(SCRATCH_LBA,readback) || !equal(backup,readback)) fail("scratch restore");
    send("SCRATCH RESTORE PASS\r\n");
    if (write_status) {
        send("SPI write status ");
        put((unsigned)('0'-write_status));
        send("\r\n");
    }
    if (!tested) fail("SPI DMA write-read");
    send("SPI DMA WRITE READ PASS\r\n");
    return 0;
}
