"""Inicia una validación local de sudo únicamente desde la terminal activa."""

import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from monitor import palette, program_label

if __name__ == "__main__":
    if not os.isatty(0) or os.tcgetpgrp(0) != os.getpgrp():
        sys.exit("La validación gráfica de sudo necesita una terminal en primer plano.")
    view = Path(__file__).with_name("authenticate.qml")
    environment = {**os.environ, **palette(), "PANEL_COMMAND": program_label(sys.argv[1:])}
    os.execve("/usr/bin/qs", ["qs", "--log-rules", "*.info=false;*.debug=false", "-p", str(view)], environment)
