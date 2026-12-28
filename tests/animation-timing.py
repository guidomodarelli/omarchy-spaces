"""Resume los tiempos de dibujo de Qt por animación y falla si uno es alto."""
import collections
import re
import sys

# Un cuarto del plazo de un cuadro a 60 Hz: deja aire para equipos más lentos.
# Se compara la mediana, que no cambia si otro programa ocupa el equipo.
RENDER_LIMIT_MS = 4
FRAME = re.compile(r"window (0x\w+)\].*frame rendered in \d+ms, sync=(\d+), render=(\d+)")
ESCAPES = re.compile(r"\x1b\[\d*m")


def percentile(values, fraction):
    return sorted(values)[int((len(values) - 1) * fraction)]


def main(log_path, marks_path):
    with open(log_path, errors="ignore") as log:
        lines = [ESCAPES.sub("", line) for line in log]
    with open(marks_path) as marks_file:
        marks = [(int(line), name) for line, name in map(str.split, marks_file)]
    slow = []
    print(f"{'animación':22}{'cuadros':>8}{'mitad':>7}{'p95':>5}{'máx':>5}  (ms de dibujo)")
    for (start, name), (end, _) in zip(marks, marks[1:]):
        frames = collections.defaultdict(list)
        for line in lines[start:end]:
            match = FRAME.search(line)
            if match:
                frames[match[1]].append(int(match[2]) + int(match[3]))
        if not frames:
            sys.exit(f"animation-timing: «{name}» no dibujó ningún cuadro.")
        times = max(frames.values(), key=len)
        middle = percentile(times, .5)
        print(f"{name:22}{len(times):8}{middle:7}{percentile(times, .95):5}{max(times):5}")
        if middle >= RENDER_LIMIT_MS:
            slow.append(f"{name} ({middle} ms)")
    if slow:
        sys.exit(f"Animaciones lentas, {RENDER_LIMIT_MS} ms o más por cuadro: {', '.join(slow)}")


main(*sys.argv[1:])
