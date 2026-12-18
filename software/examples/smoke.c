#include <stdint.h>
volatile uint32_t seed = 0x13579bdf;
volatile uint32_t result;
int main(void) {
    result = (!result && seed == 0x13579bdf) ? 0x600dcafe : 0xdeadbeef;
    return 0;
}
