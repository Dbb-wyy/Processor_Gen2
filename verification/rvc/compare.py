"""Compare ordered retirement and bus streams independently across front ends."""
from pathlib import Path

build = Path(__file__).resolve().parents[2]/'build'
direct = build/'m08c/tests'
queued = build/'m08q/tests'

def cases(folder):
    return {p.relative_to(folder) for p in folder.glob('*/trace-*.txt')}

def streams(path):
    events = path.read_bytes().splitlines()
    return {k:[e for e in events if e.startswith(k)] for k in (b'T ', b'D ')}

tests = cases(direct)
if not tests or tests != cases(queued):
    raise SystemExit('Run both rv32imc and rv32imc_queue regressions first')
for name in sorted(tests):
    a,b = streams(direct/name), streams(queued/name)
    if not a[b'T '] or a != b:
        raise SystemExit(f'Front end mismatch in {name}')
print(f'PASS: {len(tests)} traces agree on retirement and data requests')
