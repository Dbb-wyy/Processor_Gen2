#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
out=build/m11/forward
mkdir -p "$out"
tb=verification/core/forward_tb.sv
verilator --binary --assert --timing -Wno-TIMESCALEMOD -j 3 --top-module forward_tb \
    --Mdir "$out/obj" -f tools/core.f "$tb" > "$out/compile.log"
"$out/obj/Vforward_tb"
awk '/\.sv$/ {print base "/" $0}' base="$root" tools/fabric.f tools/core.f >"$out/files.f"
cd "$out"
xvlog --sv -i "$root/rtl/core" -f files.f "$root/$tb"
xelab forward_tb -s forward_sim -timescale 1ns/1ps
if [ "${COMPILE_ONLY:-0}" = 1 ]; then exit 0; fi
xsim forward_sim -runall
grep -q '^PASS WB to EX' xsim.log
if grep -Eiq '^(fatal|error):|assertion failed' xsim.log; then exit 1; fi
