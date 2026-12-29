#!/bin/sh
# Toolchain probe only. No firmware or board access.
set -eu
cd "$(dirname "$0")/../.."
temp_root=$(python3 -m tools.flow.paths tmp)
mkdir -p "$temp_root"
tmp=$(mktemp -d "$temp_root/isa-XXXXXXXX")
trap 'rm -f "$tmp/probe.c" "$tmp/start.S" "$tmp/test.elf" "$tmp/test.dump"; rmdir "$tmp"' EXIT
cd "$tmp"
cross=${CROSS_COMPILE:-riscv64-unknown-elf-}
cat > probe.c <<'C'
volatile unsigned a=8193, b=11;
volatile unsigned long long dividend=1000000007ULL;
unsigned calc(void) {
    unsigned x=a, y=b;
    return x*y + x/y + x%y + (unsigned)(dividend/y);
}
C
cat > start.S <<'ASM'
.section .text.init,"ax"
.globl _start
_start:
#ifdef __riscv_compressed
    c.nop
#endif
    csrr t0, mstatus
    fence.i
    li sp, 0x10020000
    call calc
    ecall
#ifdef __riscv_compressed
    c.ebreak
#endif
    .option push
    .option norvc
    ebreak
    .option pop
1:  j 1b
ASM
for isa in rv32im_zicsr_zifencei rv32imc_zicsr_zifencei; do
    echo "$isa"
    "${cross}gcc" -march="$isa" -mabi=ilp32 -Os -ffreestanding -nostdlib -msmall-data-limit=0 -Wl,-Ttext=0x10000000,--no-relax start.S probe.c -lgcc -o test.elf
    "${cross}readelf" -Ah test.elf | grep -E 'Flags:|Class:|Tag_RISCV_'
    "${cross}objdump" -d -M no-aliases test.elf > test.dump
    for op in csrrs 'fence[.]i' mul divu remu ecall ebreak; do
        grep -Eq "[[:space:]]${op}([[:space:]]|$)" test.dump || { echo "missing $op"; exit 1; }
    done
    case "$isa" in
        rv32imc*) grep -E '^10000002:.*csrrs' test.dump; grep -E '[[:space:]]c\.ebreak' test.dump ;;
        *) grep -E '^10000000:.*csrrs' test.dump ;;
    esac
    "${cross}size" test.elf
done
