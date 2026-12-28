"""Abre Folio en una sesión desechable sin leer las preferencias ni los archivos del usuario."""

import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

with TemporaryDirectory() as temporary:
    home = Path(temporary)
    folder = home / "archivos de prueba"
    folder.mkdir()
    for index in range(240):
        (folder / f"ejemplo-{index}.txt").touch()
    config = home / ".config" / "folio"
    config.mkdir(parents=True)
    mode = sys.argv[1]
    (config / "folio.conf").write_text(f"[General]\nviewMode={mode}\nzoom=1\n")
    build = Path.cwd()
    environment = dict(os.environ, HOME=temporary, XDG_CONFIG_HOME=str(config.parent),
                       XDG_DATA_HOME=str(home / "share"), XDG_CACHE_HOME=str(home / "cache"),
                       QT_PLUGIN_PATH=str(build / "probe"), QT_QPA_GENERIC_PLUGINS="folio-scroll-probe",
                       FOLIO_TEST_VIEW=mode, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1",
                       QT_QPA_PLATFORMTHEME="generic", QT_QUICK_BACKEND="software",
                       FOLIO_PLUGINS_PATH=str(home / "plugins"))
    subprocess.run(["dbus-run-session", "--", str(build / "folio"), str(folder)],
                   env=environment, check=True, timeout=15)
