#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
ff=${XILFFS_SRC:-"$HOME/FPGA/Vivado/2025.2.1/data/embeddedsw/lib/sw_services/xilffs_v5_5/src"}
test -f "$ff/ff.c" || { echo "Set XILFFS_SRC to xilffs_v5_5/src" >&2; exit 1; }
out=${FS_OUT:-$(python3 -m tools.flow.paths fs)}
inc=$out/compat
mkdir -p "$inc"
# Only the FatFs C implementation is linked. No Xilinx storage driver or cache.
for name in xil_io xil_printf xstatus; do echo '#pragma once' >"$inc/$name.h"; done
cat >"$inc/xparameters.h" <<'H'
#pragma once
#define FILE_SYSTEM_INTERFACE_SD 1
#define FILE_SYSTEM_NUM_LOGIC_VOL 1
#define FILE_SYSTEM_MAX_SECTOR_SIZE 512
H
cat >"$inc/xil_types.h" <<'H'
#pragma once
#include <stdint.h>
typedef uint32_t u32;
#define INLINE inline
H
echo '#define XIL_BUILD_VERSION(major,minor) (((major)<<16)|(minor))' >"$inc/xil_util.h"
echo '#define Xil_DCacheFlushRange(ptr,len) ((void)0)' >"$inc/xil_cache.h"
echo 'char *strchr(const char *,int);' >"$inc/string.h"
cat software/rtos/include/string.h >>"$inc/string.h"
if [ "${FS_WRITER:-}" = 1 ]; then
    exec python3 tools/software/firmware.py app software/boot/sd_writer.c software/fs/disk.c software/bsp/sd.c "$ff/ff.c" \
        -I "$inc" -I "$ff/include" -DCLK_HZ=100000000 --isa rv32imc_zicsr_zifencei --output "$out"
fi
python3 tools/software/firmware.py app verification/software/fs_smoke.c software/fs/disk.c software/bsp/sd.c "$ff/ff.c" \
    -I "$inc" -I "$ff/include" -DCLK_HZ=${FS_HZ:-50000000} -DSD_DMA --isa rv32imc_zicsr_zifencei --output "$out"
set -- software/boot/uart.c software/boot/sd_boot.c
if [ -n "${FS_FLASH_SLOT:-}" ]; then
    set -- "$@" software/boot/flash_boot.c
fi
set -- "$@" software/fs/disk.c software/bsp/sd.c "$ff/ff.c"
if [ -n "${FS_FLASH_SLOT:-}" ]; then
    set -- "$@" "-DFLASH_SLOT=$FS_FLASH_SLOT" -DFLASH_BOOT
fi
python3 tools/software/firmware.py boot "$@" \
    -I "$inc" -I "$ff/include" -DCLK_HZ=${FS_HZ:-50000000} -DSD_BOOT -DFILE_SYSTEM_READ_ONLY --isa rv32imc_zicsr_zifencei --output "$out"
kernel=${FREERTOS_KERNEL:-"$HOME/Workspace/STM32/RM_Class/temp_freertos/Middlewares/Third_Party/FreeRTOS/Source"}
python3 tools/software/firmware.py app software/rtos/port.c software/rtos/context.S software/rtos/shell.c \
    "$kernel/tasks.c" "$kernel/queue.c" "$kernel/list.c" software/fs/disk.c software/bsp/sd.c "$ff/ff.c" -I "$inc" -I "$ff/include" \
    -I software/rtos/include -I "$kernel/include" -DFILE_SYSTEM_SET_FS_RPATH=2 \
    -DCLK_HZ=${FS_HZ:-50000000} -DSD_DMA --isa rv32imc_zicsr_zifencei --output "$out/shell"
