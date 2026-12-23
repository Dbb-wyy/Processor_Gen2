#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=build/rtos
kernel=${FREERTOS_KERNEL:-"$HOME/Workspace/STM32/RM_Class/temp_freertos/Middlewares/Third_Party/FreeRTOS/Source"}
test -f "$kernel/tasks.c" || { echo "Set FREERTOS_KERNEL to FreeRTOS Kernel V10.3.1 Source" >&2; exit 1; }
python3 tools/firmware.py jump --output "$out"
python3 tools/firmware.py app software/rtos/port.c software/rtos/context.S software/rtos/demo.c \
    "$kernel/tasks.c" "$kernel/queue.c" "$kernel/list.c" -I software/rtos/include -I "$kernel/include" \
    --isa rv32imc_zicsr_zifencei --output "$out"
for hz in 50000000 100000000; do
    verilator --binary --timing --assert -j 3 --Mdir "$out/obj$hz" -GHZ=$hz --top-module rtos_tb \
        -f tools/io_soc.f verification/soc/rtos_tb.sv >"$out/compile$hz.log"
    (cd "$out" && "./obj$hz/Vrtos_tb")
done
