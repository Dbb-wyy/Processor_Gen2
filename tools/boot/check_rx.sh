#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build/m09
verilator --binary --assert --timing -j 3 --Mdir build/m09/rx --top-module rx_tb \
    rtl/generated/soc_map_pkg.sv rtl/bus/lite_pkg.sv rtl/peripherals/uart_rx.sv \
    verification/boot/rx_tb.sv >build/m09/rx_compile.log
build/m09/rx/Vrx_tb
