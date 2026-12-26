"""Check a Da Vinci Lite sample_io.cfg log using XC7A35T FGG484 BSDL cells."""
import statistics
import sys
from pathlib import Path

samples = []
for line in Path(sys.argv[1]).read_text().splitlines():
    if line.startswith("SAMPLE "):
        _, ms, *words = line.split()
        value = sum(int(w, 16) << (32*i) for i, w in zip((2, 3, 4, 13, 15), words))
        samples.append((int(ms), value))

if not samples or samples[-1][0]-samples[0][0] < 3000:
    sys.exit("short capture")
if max(b[0]-a[0] for a,b in zip(samples,samples[1:])) > 6:
    sys.exit("capture gap exceeds 6 ms, repeat SAMPLE")
print(len(samples), "samples")
for cell, pin, period, high in [(80,"V5",200,50), (134,"AB1",200,150),
                                (110,"AA4",250,100), (137,"AA1",250,150),
                                (446,"AB21",1000,500), (443,"AB22",1000,500)]:
    # Cell before output is active-low output enable. Next cell samples the pad.
    edges = []
    previous = None
    for ms, value in samples:
        control = (value >> (cell-1)) & 7
        if control not in (0, 6):
            sys.exit(f"{pin} disabled or readback mismatch at {ms} ms")
        if previous is not None and previous != control:
            edges.append((ms, control))
        previous = control
    rises = [t for t, level in edges if level]
    periods = [b-a for a,b in zip(rises, rises[1:])]
    widths = [b-a for (a,level),(b,_) in zip(edges,edges[1:]) if level]
    if len(periods) < 2 or any(abs(t-period)>6 for t in periods) or any(abs(t-high)>6 for t in widths):
        sys.exit(f"{pin} unexpected periods/widths {periods} {widths}")
    mean = statistics.mean(periods)
    print(f"{pin}: {mean:.2f} ms, {100*statistics.mean(widths)/mean:.2f}%")
if any(((v>>446) ^ (v>>443)) & 1 == 0 for _, v in samples):
    sys.exit("LEDs not complementary")
print("PASS PWM and LED")
