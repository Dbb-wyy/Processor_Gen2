#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
out=$(python3 -m tools.flow.paths tap)
temp_root=$(python3 -m tools.flow.paths tmp)
mkdir -p "$out"
printf '0000006f\n' >"$out/loop.mem"
verilator --cc --exe --build -j 3 --assert --top-module sim_tap --Mdir "$out/obj" \
    --timescale 1ns/1ps -f tools/filelists/io_soc.f rtl/debug/scan_dtm.sv verification/soc/sim_tap.sv \
    "$PWD/verification/soc/bitbang.cpp" >"$out/build.log"
root=$PWD
mkdir -p "$temp_root"
tmp=$(mktemp -d "$temp_root/tap-XXXXXXXX")
cd "$out"
socket=$(realpath --relative-to "$PWD" "$tmp")/tap
./obj/Vsim_tap "$socket" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -f "$tmp/tap" "$tmp/server.cfg" "$tmp/test.gdb"; rmdir "$tmp"' EXIT
for i in $(seq 1 100); do
    kill -0 "$pid" || exit 1
    if [ -S "$tmp/tap" ]; then break; fi
    sleep 0.02
done
"${CROSS_COMPILE:-riscv64-unknown-elf-}gcc" -march=rv32imc -mabi=ilp32 -nostdlib -Wl,--build-id=none,-Ttext=0x10000040 \
    "$root/verification/soc/debug_app.S" -o app.elf
cat >"$tmp/server.cfg" <<EOF
adapter driver remote_bitbang
remote_bitbang port 0
remote_bitbang host $socket
source {$root/config/openocd/xc7-dtm.cfg}
gdb_port pipe
tcl_port disabled
telnet_port disabled
init
halt
reg pc 0x10000040
EOF
cat >"$tmp/test.gdb" <<EOF
set pagination off
set confirm off
target extended-remote | openocd -f $tmp/server.cfg
load
set \$pc = 0x10000040
stepi
if \$a0 != 17
  quit 1
end
hbreak *0x10000048
continue
if \$pc != 0x10000048 || \$a0 != 22
  quit 1
end
delete breakpoints
stepi
if \$a0 != 23
  quit 1
end
break *0x10000048
continue
if \$pc != 0x10000048 || \$a0 != 23
  quit 1
end
delete breakpoints
detach
echo PASS GDB load, step, hardware and software breakpoints\n
EOF
timeout 40 gdb-multiarch -nx -batch -x "$tmp/test.gdb" app.elf
(cd "$root" && python3 -m verification.toolchain.ram_tap)
