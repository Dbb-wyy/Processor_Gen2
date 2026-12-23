#!/bin/sh
# Exercise identical RTL and self-checking stimulus with both simulators.
set -eu
cd "$(dirname "$0")/.."
root=$PWD
sh tools/check_forward.sh
IO_OUT=build/m11/dual_verilator sh tools/check_io_soc.sh
out=build/m11/dual
mkdir -p "$out"
cp -R build/m11/dual_verilator/rv32i build/m11/dual_verilator/rv32imc_zicsr_zifencei "$out/"
awk '/\.sv$/ {print base "/" $0}' base="$root" tools/fabric.f tools/core.f tools/soc.f tools/io.f tools/io_soc.f >"$out/files.f"
cd "$out"
xvlog --sv -i "$root/rtl/core" -f files.f "$root/verification/soc/io_soc_tb.sv"
for case_id in baseline fast debug; do
    hz=50000000
    debug=0
    case "$case_id" in
        fast) hz=100000000 ;;
        debug) debug=1 ;;
    esac
    xelab io_soc_tb -generic_top HZ="$hz" -generic_top DEBUG_EN="$debug" \
        -timescale 1ns/1ps -s "$case_id"
    xsim "$case_id" -runall -log "$case_id.log"
    grep -q "^PASS $hz Hz GCC SoC" "$case_id.log"
    if grep -Eiq '^(fatal|error):|assertion failed' "$case_id.log"; then exit 1; fi
    if [ "$debug" = 1 ]; then grep -q '^PASS DMA drain' "$case_id.log"; fi
done
echo 'PASS dual simulator regression'
