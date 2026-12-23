#!/bin/sh
# Only compilation, simulation and dummy-adapter configuration checks.
set -eu
cd "$(dirname "$0")/.."
for test in check_m03 check_firmware check_memory check_bus check_fabric check_irq_units \
    soc/check_uart soc/sim boot/check_rx boot/sim check_irq_soc check_io check_io_soc \
    check_sd check_fs check_flash check_rtos check_debug; do
    echo "=== $test ==="
    sh "tools/$test.sh"
done
echo 'PASS offline SoC regression'
