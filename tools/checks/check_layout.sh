#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
temp_root=$(python3 -m tools.flow.paths tmp)
mkdir -p "$temp_root"
out=$(mktemp -d "$temp_root/layout-XXXXXXXX")
trap 'rm -rf "$out"' EXIT
python3 - "$out" <<'PY'
import sys, yaml
from pathlib import Path
r=yaml.safe_load(Path("config/soc.yaml").read_text())["regions"]
for name, code, data, stack in [("boot","BOOT_ROM","BOOT_RAM",1024),("app","MAIN_RAM","MAIN_RAM",2048)]:
    c,cl=r[code][:2]
    d,dl=r[data][:2]
    # Use one common region for the app so the data follows text.
    ram="ROM" if code==data else "RAM"
    extra="" if ram=="ROM" else f"RAM (rw) : ORIGIN = {d}, LENGTH = {dl}"
    Path(sys.argv[1], name+".ld").write_text(f"""
ENTRY(_start)
MEMORY {{
 ROM (rwx) : ORIGIN = {c}, LENGTH = {cl}
 {extra}
}}
PHDRS {{ code PT_LOAD FLAGS(5); data PT_LOAD FLAGS(6); }}
SECTIONS {{
 .text : {{ KEEP(*(.init)) *(.text*) *(.rodata*) }} > ROM :code
 .data : {{ *(.data*) *(.sdata*) }} > {ram} AT> ROM :data
 .bss (NOLOAD) : {{ *(.bss*) *(.sbss*) *(COMMON) }} > {ram} :data
 _end = ALIGN(16);
 _stack_top = ORIGIN({ram}) + LENGTH({ram});
 ASSERT(_end + {stack} <= _stack_top, "stack collision")
 ASSERT((_stack_top & 15) == 0, "unaligned stack")
 ASSERT(_start == ORIGIN(ROM), "bad entry")
}}""")
PY
cd "$out"
cc=${CROSS_COMPILE:-riscv64-unknown-elf-}gcc
cat > test.c <<'C'
volatile unsigned seed=42;
volatile unsigned char buffer[SIZE];
__attribute__((section(".init"))) void _start(void){buffer[0]=seed; for(;;){}}
C
link() {
  "$cc" -march=rv32imc_zicsr_zifencei -mabi=ilp32 -Os -nostdlib -static \
     -Wl,--build-id=none -T "$1.ld" -DSIZE="$2" test.c -o "$1.elf"
}
for mode in boot app; do
  link "$mode" 32
  case "$mode" in boot) size=3072;; app) size=129024;; esac
  if link "$mode" "$size" >err 2>&1; then echo "accepted oversized $mode"; exit 1; fi
  grep -q 'stack collision' err || { cat err; exit 1; }
  echo "PASS: $mode entry, alignment, stack collision rejection"
done
