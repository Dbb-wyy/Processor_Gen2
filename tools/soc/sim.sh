#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
sh tools/soc/images.sh
verilator --binary --assert --timing -j 3 --Mdir build/m07/sim --top-module uart_boot_tb \
  -f tools/soc.f verification/soc/uart_boot_tb.sv >build/m07/compile.log
cd build/m07
./sim/Vuart_boot_tb
