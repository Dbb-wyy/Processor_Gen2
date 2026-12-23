#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
case ${1:-rv32i} in
    rv32i) dir=build/m06_opt ;;
    rv32im) dir=build/m08_shell ;;
    rv32imc) dir=build/m08c_shell ;;
    rv32imc_queue) dir=build/m08q_shell ;;
    io_soc) dir=build/io_shell ;;
    debug_soc) dir=build/debug_shell ;;
    irq_soc) dir=build/m08irq_shell ;;
    machine) dir=build/m08s_shell ;;
    *) exit 2 ;;
esac
mkdir -p "$dir"
cd "$dir"
# Full nonconstant contents so unused ROM addresses cannot collapse.
python3 - <<'PY'
import random
r=random.Random(35)
for name,words in [('rom',4096),('ram',32768)]:
    with open(name+'.mem','w') as f:
        for i in range(words):
            print('%08x'%r.getrandbits(32),file=f)
PY
vivado -mode batch -source "$root/verification/core/system_ooc.tcl" -tclargs "${1:-rv32i}"
