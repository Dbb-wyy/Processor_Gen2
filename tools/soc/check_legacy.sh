#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
source_c=${1:-../My_frist_CPU_RV32I_20260828/Test/test_C/code/test_bubble_uart.c}
test -r "$source_c" || { echo "missing legacy program: $source_c"; exit 1; }
dir=$PWD/build/legacy
python3 tools/firmware.py jump --output "$dir"
python3 tools/firmware.py app "$source_c" --output "$dir"
cp "$dir/rv32i/jump/image.mem" "$dir/jump.mem"
cp "$dir/rv32i/app/image.mem" "$dir/app.mem"
verilator --binary --assert --timing -j 3 --Mdir "$dir/sim" --top-module uart_boot_tb \
  -f tools/soc.f verification/soc/uart_boot_tb.sv >"$dir/compile.log"
cd "$dir"
./sim/Vuart_boot_tb +bubble
