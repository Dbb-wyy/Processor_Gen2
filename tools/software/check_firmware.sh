#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
temp_root=$(python3 -m tools.flow.paths tmp)
mkdir -p "$temp_root"
tmp=$(mktemp -d "$temp_root/firmware-XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
cc -std=c11 -Wall -Wextra -Werror -fno-builtin software/runtime/memory.c verification/software/memory_test.c -o "$tmp/test"
"$tmp/test"
cat > "$tmp/large.c" <<'C'
volatile char buf[130048];
int main(void) {return buf[0];}
C
for mode in boot app; do
    if python3 tools/software/firmware.py "$mode" "$tmp/large.c" --output "$tmp/negative" >"$tmp/err" 2>&1; then
        echo "unexpected oversized image accepted"; exit 1
    fi
    grep -q 'stack collision' "$tmp/err" || { cat "$tmp/err"; exit 1; }
    for isa in rv32i rv32imc_zicsr_zifencei; do
        python3 tools/software/firmware.py "$mode" --isa "$isa" --output "$tmp/images"
        python3 - "$tmp/images/$isa/$mode" "$mode" <<'PY'
from pathlib import Path
from struct import unpack_from
import sys,yaml
p=Path(sys.argv[1])
app=sys.argv[2]=='app'
r=yaml.safe_load(Path("config/soc.yaml").read_text())["regions"]
base,size=r["MAIN_RAM" if app else "BOOT_ROM"][:2]
elf=(p/'image.elf').read_bytes()
raw=(p/'image.bin').read_bytes()
mem=b''.join(bytes.fromhex(w)[::-1] for w in (p/'image.mem').read_text().splitlines())
def require(test):
    if not test: raise SystemExit("bad image: "+str(p))
require(mem==raw.ljust(size,b'\0') and len(mem)==size)
require(elf[:6]==b'\x7fELF\x01\x01' and unpack_from('<I',elf,24)[0]==base)
phoff=unpack_from('<I',elf,28)[0]
stride,count=unpack_from('<HH',elf,42)
loads=[]
for i in range(count):
    kind,off,vma,lma,n,extent,flags,align=unpack_from('<8I',elf,phoff+i*stride)
    if kind!=1: continue
    require(base<=lma and lma+n<=base+size and mem[lma-base:lma-base+n]==elf[off:off+n])
    loads.append((vma,lma,flags))
require(len(loads)==2 and loads[0]==(base,base,5) and loads[1][2]==6)
vma,lma,_=loads[1]
require(vma==(lma if app else r['BOOT_RAM'][0]))
require(mem[lma-base:lma-base+4]==bytes.fromhex('df9b5713'))
PY
    done
done
echo 'PASS: memory primitives, negative links, boot/app ELF load segments and little-endian BRAM words'
python3 tools/software/firmware.py jump --output "$tmp/images"
python3 - "$tmp/images/rv32i/jump/image.bin" <<'PY'
import sys,struct,yaml
from pathlib import Path
base=yaml.safe_load(Path('config/soc.yaml').read_text())['regions']['MAIN_RAM'][0]
lui,jalr=struct.unpack('<II',Path(sys.argv[1]).read_bytes())
if lui & 4095 != 0x2b7 or jalr & 0xfffff != 0x28067 or ((lui & ~4095)+((jalr>>20)^2048)-2048)&0xfffffffe != base:
    raise SystemExit("unexpected reset shim")
print("PASS: 8-byte ROM reset shim")
PY
