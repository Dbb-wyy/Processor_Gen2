#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
mode=${1:-rv32i}
isa=$mode
case "$isa" in
    rv32i) dir=$root/build/m06; set -- ;;
    rv32im) dir=$root/build/m08; set -- "-GM_EN=1'b1" ;;
    rv32imc) dir=$root/build/m08c; sh tools/check_rvc.sh; set -- "-GM_EN=1'b1" "-GC_EN=1'b1" ;;
    machine)
        isa=rv32imc_zicsr_zifencei
        dir=$root/build/m08s
        sh tools/check_rvc.sh
        set -- "-GM_EN=1'b1" "-GC_EN=1'b1" "-GSYS_EN=1'b1" ;;
    rv32imc_queue)
        isa=rv32imc
        dir=$root/build/m08q
        sh tools/check_rvc.sh
        set -- "-GM_EN=1'b1" "-GC_EN=1'b1" "-GFETCH_QUEUE=1'b1" ;;
    *) exit 2 ;;
esac
mkdir -p "$dir"
python3 tools/firmware.py jump --output "$dir"
python3 tools/firmware.py app --output "$dir"
if [ "$isa" != rv32i ]; then
    python3 tools/firmware.py app software/examples/arith.c --isa "$isa" --output "$dir"
fi
verilator "$@" --binary --assert --timing --top-module core_tb -j 3 --Mdir "$dir/obj" \
    -f tools/core.f verification/protocol/channel_check.sv verification/core/core_tb.sv \
    > "$dir/compile.log" || { cat "$dir/compile.log"; exit 1; }
python3 verification/core/run.py "$mode"
