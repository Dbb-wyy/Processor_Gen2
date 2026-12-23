#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=build/flash
isa=rv32imc_zicsr_zifencei
python3 tools/firmware.py app software/examples/hello.c --isa "$isa" --output "$out"
PYTHONPATH=tools/boot python3 - <<'PY'
from upload import packet
from pathlib import Path
d=Path("build/flash")
(d/"flash.bin").write_bytes(packet((d/"rv32imc_zicsr_zifencei/app/image.bin").read_bytes()))
PY
verilator --binary --timing --assert -j 3 --Mdir "$out/obj" --top-module flash_tb \
    -f tools/io_soc.f verification/soc/flash_tb.sv >"$out/compile.log"
for mode in single quad; do
    defs=
    if [ "$mode" = quad ]; then defs=-DFLASH_QUAD; fi
    python3 tools/firmware.py boot software/boot/uart.c software/boot/flash_boot.c \
        -DFLASH_BOOT -DFLASH_SLOT=0x400000u $defs --isa "$isa" --output "$out"
    (cd "$out" && ./obj/Vflash_tb "+$mode" && ./obj/Vflash_tb "+$mode" +bad)
done
