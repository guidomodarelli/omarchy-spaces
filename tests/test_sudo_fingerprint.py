"""Casos de selección de solicitante sin tocar el lector ni pedir privilegios."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

PANEL = Path(__file__).resolve().parents[1] / "extras/fingerprint"
sys.path.insert(0, str(PANEL))
try:
    from monitor import sudo_label
except ImportError as error:
    raise unittest.SkipTest(f"El aviso de huella necesita python-gobject: {error}")


class SudoLabelTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.process = Path(directory.name)
        self.write("status", "Name: sudo\nUid: 1000 0 0 0\n")
        self.write("comm", "sudo\n")
        self.write("cgroup", "0::/user.slice/user-1000.slice/user@1000.service/app.slice/terminal.scope")
        self.write("stat", "121 (sudo) S 101 121 101 34817 121")
        self.write("cmdline", "sudo\0-k\0/usr/bin/pacman\0-S\0paquete\0")

    def write(self, name, value):
        (self.process / name).write_text(value)

    def test_program_without_arguments(self):
        self.assertEqual(sudo_label(self.process, 1000), "sudo pacman")

    def test_private_or_ambiguous_arguments(self):
        for arguments in ("-v", "-u\0root\0true", "KEY=/ruta/valor\0true", "programa\ntexto"):
            with self.subTest(arguments=arguments):
                self.write("cmdline", "sudo\0" + arguments + "\0")
                self.assertEqual(sudo_label(self.process, 1000), "sudo")

    def test_graphical_validation_does_not_open_a_second_panel(self):
        self.write("cmdline", "sudo\0-S\0-p\0Contraseña de sudo\n\0-v\0")
        self.assertIsNone(sudo_label(self.process, 1000))

    def test_unrelated_clients(self):
        for name, value in (
            ("comm", "polkit-agent-helper-1"),
            ("status", "Uid: 1001 0 0 0"),
            ("status", "Uid: 1000 1000 1000 1000"),
            ("cgroup", "0::/user.slice/user-1000.slice/session-8.scope"),
            ("stat", "121 (sudo) S 101 121 101 0 121"),
        ):
            with self.subTest(name=name, value=value):
                original = (self.process / name).read_text()
                self.write(name, value)
                self.assertIsNone(sudo_label(self.process, 1000))
                self.write(name, original)

    def test_installer_links_the_plugin_folder(self):
        root = self.process / "equipo"
        calls = root / "llamadas"
        systemctl = root / "bin/systemctl"
        systemctl.parent.mkdir(parents=True)
        systemctl.write_text(f'#!/bin/bash\necho "$*" >> "{calls}"\n')
        systemctl.chmod(0o755)
        config = root / "config"
        config.mkdir()
        # Un equipo que ya usaba la copia de system-config.
        (config / "sudo-fingerprint").symlink_to(root / "anterior")
        environment = dict(os.environ, PATH=f"{systemctl.parent}:{os.environ['PATH']}", XDG_CONFIG_HOME=str(config))
        subprocess.run(["bash", PANEL / "install.sh"], env=environment, check=True)
        self.assertEqual(PANEL, (config / "sudo-fingerprint").readlink())
        self.assertEqual(PANEL / "sudo-fingerprint.service",
                         (config / "systemd/user/sudo-fingerprint.service").readlink())
        self.assertEqual(["--user daemon-reload", "--user enable sudo-fingerprint.service",
                          "--user restart sudo-fingerprint.service"], calls.read_text().splitlines())


if __name__ == "__main__":
    unittest.main()
