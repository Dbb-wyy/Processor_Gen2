#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
temp_root=$(python3 -m tools.flow.paths tmp)
mkdir -p "$temp_root"
tmp=$(mktemp -d "$temp_root/contract-XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
ulimit -c 0
verilator --binary -j 2 --timing --Mdir "$tmp" -Irtl/core --top-module contract_tb \
  rtl/core/core_types_pkg.sv verification/protocol/channel_check.sv \
  verification/protocol/contract_tb.sv > "$tmp/build.log" || { cat "$tmp/build.log"; exit 1; }
"$tmp/Vcontract_tb"
for fault in unstable_req unstable_rsp unexpected_rsp second_req; do
  if { "$tmp/Vcontract_tb" "+$fault"; } >"$tmp/log" 2>&1; then exit 1; fi
  grep -q "$fault" "$tmp/log" || { cat "$tmp/log"; exit 1; }
  echo "rejected $fault"
done
