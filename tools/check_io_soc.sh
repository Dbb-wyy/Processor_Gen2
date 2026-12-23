#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=${IO_OUT:-build/io_soc}
python3 tools/firmware.py jump --output "$out"
python3 tools/firmware.py app software/examples/io_smoke.c --isa rv32imc_zicsr_zifencei --output "$out"
for hz in 50000000 100000000; do
    verilator --binary --timing --assert -j 3 --Mdir "$out/obj$hz" -GHZ=$hz --top-module io_soc_tb \
        -f tools/io_soc.f verification/soc/io_soc_tb.sv >"$out/compile$hz.log"
    (cd "$out" && "./obj$hz/Vio_soc_tb")
done
verilator --binary --timing --assert -j 3 --Mdir "$out/debug" "-GDEBUG_EN=1'b1" --top-module io_soc_tb \
    -f tools/io_soc.f verification/soc/io_soc_tb.sv >"$out/debug.log"
(cd "$out" && ./debug/Vio_soc_tb)
