#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build/m07
verilator --binary --assert --timing -j 3 --Mdir build/m07/apb --top-module uart_apb_tb \
    rtl/generated/soc_map_pkg.sv rtl/bus/lite_pkg.sv rtl/peripherals/uart_tx.sv \
    verification/soc/uart_apb_tb.sv >build/m07/apb.log
(cd build/m07 && ./apb/Vuart_apb_tb)
