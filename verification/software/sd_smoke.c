// Destructive test for the simulated block device only.
#include "soc_map.h"
#include "sd.h"
#define OUT (*(volatile uint32_t *)SOC_GPIO_OUT_ADDR)
#define CHECK(x) do { if(!(x)) { OUT=0xf0000000u|__LINE__; for(;;){} } } while(0)
int main(void) {
    static uint8_t tx[512],rx[512];
    CHECK(!sd_init());
    for(int i=0;i<512;i++) tx[i]=(uint8_t)(i*13+17);
    CHECK(!sd_write(123,tx));
    CHECK(!sd_read(123,rx));
    for(int i=0;i<512;i++) CHECK(tx[i]==rx[i]);
    OUT=1;
    CHECK(sd_read(123,rx)<0);
    OUT=2;
    CHECK(!sd_init());
    CHECK(!sd_read(123,rx));
    for(int i=0;i<512;i++) CHECK(tx[i]==rx[i]);
    OUT=3;
    return 0;
}
