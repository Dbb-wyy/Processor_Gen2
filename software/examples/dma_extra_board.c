// Supplemental M12.6 tests for the six DMA channels wired on the board.
#include <stdint.h>
#include "soc_map.h"

#define REG(name) (*(volatile uint32_t *)(SOC_##name##_ADDR))
#define CH(channel, name) (*(volatile uint32_t *)(SOC_DMA_CH0_##name##_ADDR+32u*(channel)))
#define REQUIRE(condition) do { if (!(condition)) fail(#condition); } while (0)

enum { UART_RX=0, I2C_RX=4, I2C_TX=5, HALF=128, ROUNDS=8 };
static volatile uint8_t ring[2*HALF];
static uint8_t pointer_bytes[]={0xa0,0x00,0x00};
static uint8_t read_address=0xa1;
static volatile uint8_t i2c_result[18];
static volatile uint8_t recovery;

static void send(const char *message) {
    while (*message) {
        while (!(REG(UART0_STATUS)&1)) {}
        REG(UART0_TXDATA)=(unsigned char)*message++;
    }
}

static void fail(const char *condition) {
    CH(UART_RX,CTRL)=0;
    send("FAIL "); send(condition); send("\r\n");
    for (;;) {}
}

static uint32_t now(void) { return REG(MTIMER_TIME_LO); }

static void arm(unsigned channel, uintptr_t address, unsigned len, unsigned ctrl) {
    CH(channel,BASE)=address;
    CH(channel,LEN)=len;
    CH(channel,CTRL)=ctrl;
}

static void wait_left(unsigned channel, unsigned left) {
    uint32_t start=now();
    while (CH(channel,LEFT)!=left) {
        REQUIRE(!(CH(channel,FLAGS)&4));
        REQUIRE(now()-start<20000);
    }
}

static void wait_flags(unsigned channel, unsigned flags) {
    uint32_t start=now();
    while ((CH(channel,FLAGS)&flags)!=flags) REQUIRE(now()-start<2000000);
    REQUIRE(CH(channel,FLAGS)==flags);
}

static void i2c_cmd(unsigned command) {
    REG(I2C0_CMD)=command;
    uint32_t start=now();
    unsigned status;
    do {
        REQUIRE(now()-start<20000);
        status=REG(I2C0_STATUS);
    } while (status&1);
    REQUIRE((status&23)==2);
}

static void cpu_write(unsigned data, unsigned cmd) {
    REG(I2C0_TX)=data;
    i2c_cmd(cmd);
}

static void i2c_dma(void) {
    uint8_t expected[16];
    REG(I2C0_DIV)=249;
    cpu_write(0xa0,1);
    cpu_write(0,0);
    cpu_write(0,0);
    cpu_write(0xa1,1);
    for (unsigned i=0;i<sizeof expected;i++) {
        i2c_cmd(i+1==sizeof expected ? 14 : 4);
        expected[i]=REG(I2C0_RX);
    }
    for (unsigned i=0;i<sizeof i2c_result;i++) i2c_result[i]=0xa5;
    for (unsigned i=0;i<sizeof expected;i++) i2c_result[i+1]=expected[i]^255u;

    arm(I2C_TX,(uintptr_t)pointer_bytes,sizeof pointer_bytes,5);
    for (unsigned i=0;i<sizeof pointer_bytes;i++) {
        wait_left(I2C_TX,sizeof pointer_bytes-i-1);
        i2c_cmd(i==0 ? 1 : 0);
    }
    wait_flags(I2C_TX,3);
    REQUIRE(!(CH(I2C_TX,CTRL)&1));
    arm(I2C_TX,(uintptr_t)&read_address,1,5);
    wait_left(I2C_TX,0);
    i2c_cmd(1);
    wait_flags(I2C_TX,3);
    arm(I2C_RX,(uintptr_t)&i2c_result[1],sizeof expected,5);
    for (unsigned i=0;i<sizeof expected;i++) {
        i2c_cmd(i+1==sizeof expected ? 14 : 4);
        wait_left(I2C_RX,sizeof expected-i-1);
    }
    wait_flags(I2C_RX,3);
    REQUIRE(!(CH(I2C_RX,CTRL)&1));
    for (unsigned i=0;i<sizeof expected;i++) REQUIRE(i2c_result[i+1]==expected[i]);
    REQUIRE(i2c_result[0]==0xa5 && i2c_result[sizeof expected+1]==0xa5);
    REQUIRE(!(REG(I2C0_STATUS)&8));
    send("I2C DMA PASS\r\n");
}

static uint8_t pattern(unsigned round, unsigned index) {
    return (uint8_t)((round*29u+index*13u+5u)^(index>>2));
}

static void uart_circular(void) {
    REG(UART0_RXCTRL)=2;
    arm(UART_RX,(uintptr_t)ring,sizeof ring,7);
    for (unsigned round=0;round<ROUNDS;round++) {
        send("RING FIRST\r\n");
        wait_flags(UART_RX,1);
        REQUIRE(CH(UART_RX,LEFT)==HALF);
        for (unsigned i=0;i<HALF;i++) REQUIRE(ring[i]==pattern(round,i));
        CH(UART_RX,FLAGS)=1;
        REQUIRE(CH(UART_RX,FLAGS)==0);

        send("RING SECOND\r\n");
        wait_flags(UART_RX,2);
        REQUIRE(CH(UART_RX,LEFT)==sizeof ring && (CH(UART_RX,CTRL)&1));
        for (unsigned i=0;i<sizeof ring;i++) REQUIRE(ring[i]==pattern(round,i));
        CH(UART_RX,FLAGS)=2;
        REQUIRE(CH(UART_RX,FLAGS)==0 && !(REG(UART0_STATUS)&28));
    }
    CH(UART_RX,CTRL)=0;
    REQUIRE(!(CH(UART_RX,CTRL)&1));
    send("UART CIRCULAR PASS\r\n");
}

static void uart_error(void) {
    recovery=0x5a;
    REG(PLIC_ENABLE0)=1u<<SOC_DMA_CH0_IRQ;
    *(volatile uint32_t *)(SOC_PLIC_PRIO1_ADDR+4*(SOC_DMA_CH0_IRQ-1))=3;
    arm(UART_RX,SOC_MAIN_RAM_BASE+SOC_MAIN_RAM_SIZE,1,0x405);
    send("ERROR READY\r\n");
    wait_flags(UART_RX,4);
    REQUIRE(!(CH(UART_RX,CTRL)&1) && CH(UART_RX,LEFT)==1);
    REQUIRE(REG(PLIC_CLAIM_COMPLETE)==SOC_DMA_CH0_IRQ);
    REQUIRE(recovery==0x5a && (REG(UART0_STATUS)&28)==4 && REG(UART0_RXDATA)==0x63);
    CH(UART_RX,FLAGS)=4;
    REG(PLIC_CLAIM_COMPLETE)=SOC_DMA_CH0_IRQ;
    REQUIRE(!CH(UART_RX,FLAGS) && !REG(PLIC_CLAIM_COMPLETE));

    arm(UART_RX,(uintptr_t)&recovery,1,5);
    send("RECOVERY READY\r\n");
    wait_flags(UART_RX,3);
    REQUIRE(!(CH(UART_RX,CTRL)&1) && !CH(UART_RX,LEFT));
    REQUIRE(recovery==0xac && !(REG(UART0_STATUS)&28));
    send("DMA ERROR RECOVERY PASS\r\n");
}

int main(void) {
    i2c_dma();
    uart_circular();
    uart_error();
    return 0;
}
