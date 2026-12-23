#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=build/fs
sh tools/fs_build.sh
python3 tools/firmware.py jump --output "$out"
mkfs.fat -F 32 -s 1 -C "$out/card.new" 65536
mv "$out/card.new" "$out/card.img"
verilator --binary --timing --assert -j 3 --Mdir "$out/obj" --top-module sd_tb \
    -f tools/io_soc.f verification/soc/sdhc_model.sv verification/soc/sd_tb.sv >"$out/compile.log"
(cd "$out" && ./obj/Vsd_tb +fs)
python3 tools/firmware.py app software/examples/hello.c --isa rv32imc_zicsr_zifencei --output "$out/hello"
verilator --binary --timing --assert -j 3 --Mdir "$out/boot_obj" --top-module sd_tb "-GBOOT=1'b1" \
    -f tools/io_soc.f verification/soc/sdhc_model.sv verification/soc/sd_tb.sv >"$out/boot_compile.log"
for kind in good bad shell; do
    python3 tools/boot/fs_fixture.py "$kind"
    (cd "$out" && ./boot_obj/Vsd_tb +fs "+$kind")
done
