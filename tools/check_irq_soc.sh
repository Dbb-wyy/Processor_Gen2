#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=build/m08irq
python3 tools/firmware.py jump --output "$out"
python3 tools/firmware.py app software/examples/irq_smoke.c --isa rv32imc_zicsr_zifencei --output "$out"
for hz in 50000000 100000000; do
    verilator --binary --timing --assert -j 3 --Mdir "$out/obj$hz" -GHZ=$hz --top-module irq_boot_tb \
        -f tools/soc.f verification/soc/irq_boot_tb.sv >"$out/compile$hz.log"
    (cd "$out" && "./obj$hz/Virq_boot_tb")
done
