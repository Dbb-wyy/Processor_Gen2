#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
isa=${1:-rv32i}
case "$isa" in
    rv32i) dir=$root/build/m06; set -- ;;
    rv32im) dir=$root/build/m08; set -- "-GM_EN=1'b1" ;;
    *) exit 2 ;;
esac
mkdir -p "$dir"
python3 tools/firmware.py jump --output "$dir"
python3 tools/firmware.py app --output "$dir"
if [ "$isa" = rv32im ]; then
    python3 tools/firmware.py app software/examples/arith.c --isa rv32im --output "$dir"
fi
verilator "$@" --binary --assert --timing --top-module core_tb -j 3 --Mdir "$dir/obj" \
    -f tools/core.f verification/protocol/channel_check.sv verification/core/core_tb.sv \
    > "$dir/compile.log" || { cat "$dir/compile.log"; exit 1; }
python3 verification/core/run.py "$isa"
