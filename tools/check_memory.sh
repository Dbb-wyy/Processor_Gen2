#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 tools/firmware.py boot --output "$tmp"
python3 tools/firmware.py app --output "$tmp"
verilator --binary -j 2 --assert --timing --Mdir "$tmp/obj" --top-module local_tb \
    rtl/core/core_types_pkg.sv rtl/generated/soc_map_pkg.sv rtl/memory/local_memory.sv \
    verification/memory/local_tb.sv > "$tmp/build.log" || { cat "$tmp/build.log"; exit 1; }
(cd "$tmp/rv32i" && "$tmp/obj/Vlocal_tb")
verilator --binary -j 2 --assert --timing --Mdir "$tmp/arb" --top-module arbiter_tb \
    rtl/core/core_types_pkg.sv rtl/generated/soc_map_pkg.sv rtl/memory/ram_arbiter.sv \
    verification/memory/arbiter_tb.sv > "$tmp/arb.log" || { cat "$tmp/arb.log"; exit 1; }
"$tmp/arb/Varbiter_tb"
