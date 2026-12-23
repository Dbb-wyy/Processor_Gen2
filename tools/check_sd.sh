#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=build/sd
python3 tools/firmware.py jump --output "$out"
verilator --binary --timing --assert -j 3 --Mdir "$out/obj" --top-module sd_tb \
    -f tools/io_soc.f verification/soc/sdhc_model.sv verification/soc/sd_tb.sv >"$out/compile.log"
for mode in poll dma; do
    defs=
    if [ "$mode" = dma ]; then defs=-DSD_DMA; fi
    python3 tools/firmware.py app verification/software/sd_smoke.c software/bsp/sd.c $defs \
        --isa rv32imc_zicsr_zifencei --output "$out"
    (cd "$out" && ./obj/Vsd_tb "+$mode")
done
