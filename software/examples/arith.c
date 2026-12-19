#include <stdint.h>

volatile int32_t dividend = -1234567, divisor = 37;
volatile uint32_t result;

int main(void) {
    int32_t a = dividend, b = divisor;
    uint32_t u = (uint32_t)a, v = (uint32_t)b;
    result = (a * b == -45678979 && a / b == -33366 && a % b == -25 &&
              u / v == 4293732729u / 37 && u % v == 4293732729u % 37 &&
              ((uint64_t)u * v >> 32) == 36) ? 0x600dcafe : 0xdeadbeef;
    return 0;
}
