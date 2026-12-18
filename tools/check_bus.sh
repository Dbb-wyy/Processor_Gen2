#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
verilator --binary -j 2 --assert --timing --Mdir "$tmp" --top-module lite_tb \
    rtl/core/core_types_pkg.sv rtl/generated/soc_map_pkg.sv rtl/bus/lite_pkg.sv \
    rtl/bus/lite_master.sv rtl/bus/lite_to_apb.sv verification/bus/lite_tb.sv \
    > "$tmp/compile.log" || { cat "$tmp/compile.log"; exit 1; }
(cd "$tmp" && ./Vlite_tb)
