#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
python3 tools/check_jtag.py
for entry in soc isa core_contract bram_timing mul layout dtm_cfg; do
  echo "=== $entry ==="
  sh "tools/check_$entry.sh"
done
echo "PASS: M03 offline checks (Vivado OOC separate)"
