#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
dir=$root/build/m06
mkdir -p "$dir"
python3 tools/firmware.py jump --output "$dir"
python3 tools/firmware.py app --output "$dir"
verilator --binary --assert --timing --top-module core_tb -j 3 --Mdir "$dir/obj" \
    -f tools/core.f verification/protocol/channel_check.sv verification/core/core_tb.sv \
    > "$dir/compile.log" || { cat "$dir/compile.log"; exit 1; }
python3 verification/core/run.py
