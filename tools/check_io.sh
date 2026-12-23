#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
python3 tools/gen_soc.py --check
out=build/io
mkdir -p "$out"
for tb in basic serial dma; do
    verilator --binary --timing --assert -j 3 --Mdir "$out/$tb" --top-module "${tb}_tb" \
        -f tools/fabric.f -f tools/io.f \
        "verification/peripherals/${tb}_tb.sv" >"$out/$tb.log"
    "$out/$tb/V${tb}_tb"
done
