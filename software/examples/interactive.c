// UART line editor and text demo for the SD Shell's boot command.
#include <stdint.h>
#include "soc_map.h"
#define REG(addr) (*(volatile uint32_t *)(addr))

static void put(uint8_t c) {
    while (!(REG(SOC_UART0_STATUS_ADDR) & 1)) {}
    REG(SOC_UART0_TXDATA_ADDR) = c;
}

static void print(const char *s) {
    while (*s) put(*s++);
}

static int starts(const char *s, const char *prefix) {
    while (*prefix) if (*s++ != *prefix++) return 0;
    return 1;
}

static void respond(const char *line, unsigned len) {
    if (!len) return;
    if (len == 4 && starts(line, "help")) {
        print("Text: echo | upper TEXT | len TEXT | Ctrl+C: shell");
    } else if (starts(line, "upper ")) {
        for (unsigned i = 6; i < len; ++i) {
            char c = line[i];
            put(c >= 'a' && c <= 'z' ? c - 'a' + 'A' : c);
        }
    } else if (starts(line, "len ")) {
        unsigned n = len - 4; // At most 75 ASCII characters.
        if (n >= 10) put('0' + n / 10);
        put('0' + n % 10);
    } else {
        print("You typed: ");
        print(line);
    }
    print("\r\n");
}

int main(void) {
    char line[80];
    unsigned len = 0;
    int skip_lf = 0, bad = 0;
    REG(SOC_UART0_RXCTRL_ADDR) = 2;
    print("GEN2 UART | help | Ctrl+C: shell\r\napp> ");
    for (;;) {
        unsigned status = REG(SOC_UART0_STATUS_ADDR);
        if (status & 24) {
            REG(SOC_UART0_RXCTRL_ADDR) = 2;
            bad = 1;
        }
        if (!(status & 4)) continue;
        uint8_t c = REG(SOC_UART0_RXDATA_ADDR);
        if (c == 3) {
            print("^C\r\n");
            while (!(REG(SOC_UART0_STATUS_ADDR) & 2)) {}
            REG(SOC_SYSCTRL_BOOTSEL_ADDR) = 0;
            REG(SOC_SYSCTRL_RESET_ADDR) = 0x52535421;
            for (;;) {}
        }
        int paired = skip_lf && c == '\n';
        skip_lf = c == '\r';
        if (paired) continue;
        if (c == '\r' || c == '\n') {
            print("\r\n");
            line[len] = 0;
            if (bad) print("Input error: use up to 79 ASCII characters.\r\n");
            else respond(line, len);
            len = 0;
            bad = 0;
            print("app> ");
        } else if (c == 8 || c == 127) {
            if (len) {
                --len;
                print("\b \b");
            }
        } else if (c >= 32 && c <= 126 && len < sizeof line - 1) {
            line[len++] = c;
            put(c);
        } else {
            bad = 1;
        }
    }
}
