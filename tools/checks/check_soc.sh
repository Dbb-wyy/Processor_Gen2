#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
python3 tools/gen_soc.py --check
temp_root=$(python3 -m tools.flow.paths tmp)
mkdir -p "$temp_root"
tmp=$(mktemp -d "$temp_root/map-XXXXXXXX")
trap 'rm -f "$tmp/soc_map_check.sv" "$tmp/probe.o"; rmdir "$tmp"' EXIT
cat > "$tmp/soc_map_check.sv" <<'SV'
module soc_map_check(output logic [31:0] addr);
  import soc_map_pkg::*;
  assign addr = PLIC_CLAIM_COMPLETE_ADDR;
endmodule
SV
verilator --lint-only --top-module soc_map_check rtl/generated/soc_map_pkg.sv "$tmp/soc_map_check.sv"
"${CROSS_COMPILE:-riscv64-unknown-elf-}gcc" -march=rv32i -mabi=ilp32 -ffreestanding -Isoftware/bsp/include -x c -c -o "$tmp/probe.o" - <<'C'
#include "soc_map.h"
_Static_assert(SOC_MAIN_RAM_SIZE == 128*1024 && SOC_BOOT_RAM_SIZE == 4096 && SOC_BOOT_ROM_SIZE == 16384, "memory budget");
_Static_assert(SOC_MAIN_RAM_BASE + SOC_MAIN_RAM_SIZE == 0x10020000, "stack top");
_Static_assert(SOC_UART0_TXDATA_ADDR == 0x30000000 && SOC_UART0_STATUS_ADDR == 0x30000004, "UART ABI");
_Static_assert(SOC_PLIC_PENDING1_ADDR == SOC_PLIC_BASE+0x1004 && SOC_PLIC_ENABLE1_ADDR == SOC_PLIC_BASE+0x2004, "ID 32");
_Static_assert(SOC_PLIC_CLAIM_COMPLETE_ADDR == 0x31200004, "PLIC context");
C
echo "SoC map checks passed"
