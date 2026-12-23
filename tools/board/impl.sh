#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
python3 tools/check_jtag.py
FS_HZ=100000000 FS_OUT=build/m11/fw sh tools/fs_build.sh
[ "$#" -gt 0 ] || set -- 1 0
for mode do
    case "$mode" in 0|1) ;; *) exit 2;; esac
    out=build/m11/board$mode
    mkdir -p "$out"
    cp build/m11/fw/rv32imc_zicsr_zifencei/boot/image.mem "$out/boot.mem"
    (cd "$out" && vivado -mode batch -source "$root/tools/board/impl.tcl" -tclargs "$mode")
    python3 tools/board/check_reports.py "$out" "$mode"
done
