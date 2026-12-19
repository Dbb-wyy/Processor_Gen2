#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/m08irq
verilator --binary --timing --assert -j 3 --Mdir build/m08irq/unit --top-module irq_unit_tb \
    rtl/generated/soc_map_pkg.sv rtl/bus/lite_pkg.sv rtl/peripherals/mtimer.sv \
    rtl/peripherals/plic32.sv verification/soc/irq_unit_tb.sv >build/m08irq/unit.log
build/m08irq/unit/Virq_unit_tb
