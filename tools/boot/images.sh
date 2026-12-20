#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
out=build/m09
isa=rv32imc_zicsr_zifencei
python3 tools/firmware.py boot software/boot/uart.c --isa "$isa" --output "$out"
cmp -s "$out/$isa/boot/image.mem" "$out/loader.mem" || cp "$out/$isa/boot/image.mem" "$out/loader.mem"
for name in return_rom hello; do
    python3 tools/firmware.py app software/examples/$name.c --isa "$isa" --output "$out/$name"
    cp "$out/$name/$isa/app/image.bin" "$out/$name.bin"
done
