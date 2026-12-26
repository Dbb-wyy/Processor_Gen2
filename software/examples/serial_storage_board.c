// M12.5 read-only board test, running at 100 MHz.
#include <stdint.h>
#include "soc_map.h"
#include "sd.h"

#define REG(name) (*(volatile uint32_t *)(SOC_##name##_ADDR))

static void put(unsigned ch) {
    while (!(REG(UART0_STATUS)&1)) {}
    REG(UART0_TXDATA)=ch;
}

static void send(const char *message) {
    while (*message) put((unsigned char)*message++);
}

static void hex(unsigned value) {
    const char *digits="0123456789abcdef";
    for (int shift=28; shift>=0; shift-=4) put(digits[(value>>shift)&15]);
}

static void fail(const char *step, unsigned code) {
    send("FAIL "); send(step); put(' '); hex(code); send("\r\n");
    for (;;) {}
}

static unsigned i2c(unsigned cmd) {
    REG(I2C0_CMD)=cmd;
    uint32_t start=REG(MTIMER_TIME_LO);
    unsigned status;
    do {
        status=REG(I2C0_STATUS);
        if (REG(MTIMER_TIME_LO)-start>20000) fail("I2C busy",status);
    } while (status&1);
    if (!(status&2) || (status&16)) fail("I2C status",status);
    return status;
}

static void i2c_write(unsigned value, unsigned cmd) {
    REG(I2C0_TX)=value;
    unsigned status=i2c(cmd);
    if (status&4) fail("EEPROM NACK",value);
}

static void eeprom_read(unsigned addr, uint8_t *buf, unsigned count) {
    i2c_write(0xa0,1);
    i2c_write(addr>>8,0);
    i2c_write(addr&255,0);
    i2c_write(0xa1,1);
    for (unsigned i=0;i<count;i++) {
        i2c(i+1==count ? 14 : 4);
        buf[i]=REG(I2C0_RX);
    }
}

#ifdef EEPROM_WRITE
static void eeprom_write_byte(unsigned addr, unsigned value) {
    i2c_write(0xa0,1);
    i2c_write(addr>>8,0);
    i2c_write(addr&255,0);
    i2c_write(value,2);
    // An address probe with STOP changes no EEPROM data.
    uint32_t start=REG(MTIMER_TIME_LO);
    do {
        REG(I2C0_TX)=0xa0;
        if (!(i2c(3)&4)) return;
    } while (REG(MTIMER_TIME_LO)-start<20000);
    fail("EEPROM write cycle",addr);
}
#endif

static uint32_t le32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1]<<8 | (uint32_t)p[2]<<16 | (uint32_t)p[3]<<24;
}

static void dump(const char *tag, const uint8_t *p, unsigned n) {
    const char *digits="0123456789abcdef";
    send(tag);
    for (unsigned i=0;i<n;i++) {
        put(digits[p[i]>>4]);
        put(digits[p[i]&15]);
    }
    send("\r\n");
}

static void read_block(unsigned lba, uint8_t *p) {
    int status=sd_read(lba,p);
    if (status) fail("CMD17",(unsigned)status);
}

int main(void) {
    uint8_t eeprom[16], again[16], sector[512], verify[512];
    if (!(REG(GPIO_IN)&4)) fail("expected empty slot",REG(GPIO_IN));
    send("NO CARD PASS\r\n");
    REG(I2C0_DIV)=249;
    // A write-address transaction sets only the EEPROM's read pointer.
    eeprom_read(0,eeprom,sizeof eeprom);
    eeprom_read(0,again,sizeof again);
    for (unsigned i=0;i<16;i++) if (eeprom[i]!=again[i]) fail("EEPROM compare",i);
    dump("EEPROM PASS ",eeprom,16);

#ifdef EEPROM_WRITE
    const unsigned cell=0x1fff;
    uint8_t original, actual;
    eeprom_read(cell,&original,1);
    dump("EEPROM BACKUP ",&original,1);
    // Require host confirmation after recording the original byte.
    while (!(REG(UART0_STATUS)&4)) {}
    if (REG(UART0_RXDATA)!='W') fail("EEPROM confirmation",cell);
    eeprom_write_byte(cell,original^0x5a);
    eeprom_read(cell,&actual,1);
    int success=actual==(original^0x5a);
    eeprom_write_byte(cell,original);
    eeprom_read(cell,&actual,1);
    if (actual!=original) fail("EEPROM restore",actual);
    dump("EEPROM RESTORE PASS ",&actual,1);
    if (!success) fail("EEPROM write-read",cell);
    send("EEPROM WRITE READ PASS\r\n");
    return 0;
#endif

    send("SD WAIT\r\n");
    while (REG(GPIO_IN)&4) {}
    uint32_t start=REG(MTIMER_TIME_LO);
    while (REG(MTIMER_TIME_LO)-start<50000) {}
    int status=sd_init();
    if (status) fail("SD INIT",(unsigned)status);
    send("SD INIT PASS\r\n");
    read_block(0,sector);
    if (sector[510]!=0x55 || sector[511]!=0xaa ||
        (sector[450]!=0x0b && sector[450]!=0x0c)) fail("MBR",sector[450]);
    unsigned lba=le32(sector+454);
    if (!lba) fail("partition LBA",lba);
    dump("MBR ",sector,512);
    read_block(lba,sector);
    read_block(lba,verify);
    for (unsigned i=0;i<512;i++) if (sector[i]!=verify[i]) fail("SD compare",i);
    if (sector[11]!=0 || sector[12]!=2 || sector[510]!=0x55 ||
        sector[511]!=0xaa || le32(sector+36)==0) fail("FAT32 BPB",lba);
    dump("BPB ",sector,512);
    send("SPI READ PASS\r\n");
    return 0;
}
