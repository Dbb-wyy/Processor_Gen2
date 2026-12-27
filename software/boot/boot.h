#ifndef GEN2_BOOT_H
#define GEN2_BOOT_H

enum boot_mode { BOOT_AUTO, BOOT_SHELL, BOOT_APP, BOOT_FLASH, BOOT_UART };

void boot_notice(enum boot_mode mode, const char *result);
void try_sd(enum boot_mode mode);
void try_flash(enum boot_mode mode);

#endif
