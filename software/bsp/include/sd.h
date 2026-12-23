#pragma once
#include <stdint.h>
// SPI0 SDHC/SDXC, 512-byte logical blocks. Zero means success.
int sd_init(void);
int sd_read(uint32_t lba, uint8_t *buf);
int sd_write(uint32_t lba, const uint8_t *buf);
