#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
for mode in 0 1; do
out=build/m08irq
defs=
if [ "$mode" = 1 ]; then out=build/uart_irq; defs=-DUART_IRQ; fi
python3 tools/firmware.py jump --output "$out"
python3 tools/firmware.py app software/examples/irq_smoke.c $defs --isa rv32imc_zicsr_zifencei --output "$out"
for hz in 50000000 100000000; do
    verilator --binary --timing --assert -j 3 --Mdir "$out/obj$hz" -GHZ=$hz "-GUART_IRQ=1'b$mode" --top-module irq_boot_tb \
        -f tools/soc.f verification/soc/irq_boot_tb.sv >"$out/compile$hz.log"
    (cd "$out" && "./obj$hz/Virq_boot_tb")
done
done
