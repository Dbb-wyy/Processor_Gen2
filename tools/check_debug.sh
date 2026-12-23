#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=build/debug
mkdir -p "$out"
verilator --binary --timing --assert -j 3 --Mdir "$out/obj" --top-module debug_tb \
    -f tools/core.f verification/core/debug_tb.sv >"$out/compile.log"
"$out/obj/Vdebug_tb"
verilator --binary --timing --assert -j 3 --Mdir "$out/dmi" --top-module dmi_tb \
    -f tools/io_soc.f verification/soc/dmi_tb.sv >"$out/dmi.log"
"$out/dmi/Vdmi_tb"
