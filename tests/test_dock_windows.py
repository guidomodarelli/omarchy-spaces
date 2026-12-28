"""Prueba la instalación, las actualizaciones y los enlaces del dock."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

DOCK = Path(__file__).resolve().parents[1] / "extras/dock"
sys.path.insert(0, str(DOCK))
from dock_windows import sync

ENTRY = "[Desktop Entry]\nType=Application\nName=Editor\nExec=editor\n"


class DockWindowsTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.local = self.root / "local"
        self.source = self.root / "system"
        self.source.mkdir()
        self.original = self.source / "editor.desktop"
        self.target = self.local / self.original.name
        self.original.write_text(ENTRY)

    def refresh(self):
        sync(self.local, [self.source])

    def test_install_repeat_upgrade_and_remove(self):
        self.refresh()
        self.assertIn("X-Omarchy-Dock-Click=new\n", self.target.read_text())
        previous = self.target.stat()
        self.refresh()
        self.assertEqual(previous.st_ino, self.target.stat().st_ino)
        self.original.write_text(ENTRY.replace("Exec=editor", "Exec=editor2"))
        self.refresh()
        self.assertIn("Exec=editor2\n", self.target.read_text())
        self.original.unlink()
        self.refresh()
        self.assertFalse(self.target.exists())

    def test_preserve_local_edits_and_actions(self):
        self.refresh()
        action = "[Desktop Action edit]\nExec=custom\n"
        self.target.write_text(self.target.read_text().replace("=new", "=workspace") + action)
        self.original.unlink()
        self.refresh()
        self.assertTrue(self.target.read_text().endswith(action))
        self.assertIn("X-Omarchy-Dock-Click=new\n", self.target.read_text())

    def test_claude_window_and_url(self):
        self.local.mkdir()
        entry = self.local / "com.anthropic.Claude.desktop"
        entry.write_text(ENTRY.replace("Exec=editor", "Exec=claude-desktop %U"))
        self.refresh()
        executable = self.root / "claude-desktop"
        executable.write_text('#!/bin/bash\nprintf "%s\\n" "$@"\n')
        executable.chmod(0o755)
        environment = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}")
        launcher = (DOCK / "claude-window.sh")
        self.assertIn(f'Exec="{launcher}" %U', entry.read_text())
        for arguments, expected in [
            ([], ["claude://code/new?window=new&source=desktop_action"]),
            (["claude://open", "archivo local"], ["claude://open", "archivo local"]),
        ]:
            output = subprocess.check_output([launcher, *arguments], env=environment, text=True)
            self.assertEqual(output.splitlines(), expected)

    def test_claude_launcher_on_install_and_upgrade(self):
        self.local.mkdir()
        entry = self.local / "com.anthropic.Claude.desktop"
        action = '[Desktop Action new-window]\nExec=claude-desktop "claude://code/new?window=new"\n'
        for command in ("claude-desktop", '"/anterior/claude-window.sh"', "personalizado"):
            with self.subTest(command=command):
                entry.write_text(ENTRY.replace("Exec=editor", f"Exec={command} %U") + action)
                self.refresh()
                self.refresh()
                expected = "personalizado" if command == "personalizado" else f'"{(DOCK / "claude-window.sh")}"'
                self.assertIn(f"Exec={expected} %U\n", entry.read_text())
                self.assertTrue(entry.read_text().endswith(action))

    def test_folio_preserves_folder_actions_and_tracks_local_plugin(self):
        launcher = self.root / "system-config/folio-scroll/folio"
        launcher.parent.mkdir(parents=True)
        launcher.touch(mode=0o755)
        source = self.source / "folio.desktop"
        target = self.local / source.name
        action = "[Desktop Action folder]\nExec=folio %U\n"
        source.write_text(ENTRY.replace("Exec=editor", "Exec=folio %U") + action)
        sync(self.local, [self.source], folio_only=True)
        self.assertFalse(self.target.exists())
        self.assertNotIn("X-Omarchy-Dock-Click", target.read_text())
        self.assertIn(f"Exec={launcher} %U\n", target.read_text())
        self.assertTrue(target.read_text().endswith(action))
        source.write_text(source.read_text().replace("Editor", "Archivos"))
        sync(self.local, [self.source], folio_only=True)
        self.assertIn("Name=Archivos", target.read_text())
        self.assertNotIn("X-Omarchy-Dock-Click", target.read_text())
        self.refresh()
        self.assertIn("X-Omarchy-Dock-Click=new", target.read_text())
        self.assertIn(f"Exec={launcher} %U\n", target.read_text())
        launcher.unlink()
        self.refresh()
        self.assertNotIn(str(launcher), target.read_text())
        self.assertIn("Exec=folio %U", target.read_text())

    def test_folio_reverts_missing_launcher_without_losing_local_changes(self):
        launcher = self.root / "system-config/folio-scroll/folio"
        launcher.parent.mkdir(parents=True)
        launcher.touch(mode=0o755)
        target = self.local / "folio.desktop"
        self.local.mkdir()
        content = ENTRY.replace("Exec=editor", "Exec=folio %U") + "X-Omarchy-Dock-Click=workspace\n"
        target.write_text(content)
        sync(self.local, [self.source], folio_only=True)
        self.assertIn(f"Exec={launcher} %U\n", target.read_text())
        launcher.unlink()
        sync(self.local, [self.source], folio_only=True)
        self.assertEqual(content, target.read_text())

    def test_folio_respects_custom_command(self):
        launcher = self.root / "system-config/folio-scroll/folio"
        launcher.parent.mkdir(parents=True)
        launcher.touch(mode=0o755)
        target = self.local / "folio.desktop"
        self.local.mkdir()
        target.write_text(ENTRY.replace("Exec=editor", "Exec=mi-folio %U"))
        self.refresh()
        self.assertIn("Exec=mi-folio %U", target.read_text())


class DockInstallerTest(unittest.TestCase):
    """Genera las unidades reales con un systemctl que solo anota sus órdenes."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.calls = self.root / "llamadas"
        systemctl = self.root / "bin/systemctl"
        systemctl.parent.mkdir()
        systemctl.write_text(f'#!/bin/bash\necho "$*" >> "{self.calls}"\n')
        systemctl.chmod(0o755)
        self.units = self.root / "config/systemd/user"

    def install(self, *arguments, data="datos"):
        environment = dict(os.environ, PATH=f"{self.root}/bin:{os.environ['PATH']}",
                           XDG_CONFIG_HOME=str(self.root / "config"), XDG_DATA_HOME=str(self.root / data))
        self.calls.write_text("")
        subprocess.run(["bash", DOCK / "install.sh", *arguments], env=environment, check=True)
        return ((self.units / "omarchy-dock-windows.service").read_text(),
                (self.units / "omarchy-dock-windows.path").read_text())

    def test_folio_only_until_the_dock_is_enabled(self):
        service, watcher = self.install("--folio-only")
        self.assertIn(f'ExecStart=/usr/bin/python3 "{DOCK}/dock_windows.py" --folio-only\n', service)
        self.assertIn(f"PathChanged={self.root}/datos/applications\n", watcher)
        self.assertIn("--user enable omarchy-dock-windows.service omarchy-dock-windows.path", self.calls.read_text())
        service, _ = self.install("--folio-only", data="otros")
        self.assertIn(f'Environment="XDG_DATA_HOME={self.root}/otros"', service)
        with_dock, _ = self.install()
        self.assertIn(f'ExecStart=/usr/bin/python3 "{DOCK}/dock_windows.py"\n', with_dock)
        self.assertEqual(with_dock, self.install("--folio-only")[0])
        self.assertIn("--user restart omarchy-dock-windows.service", self.calls.read_text())

    def test_escapes_special_characters(self):
        service, watcher = self.install(data='datos 50% "ejemplo"')
        self.assertIn('datos 50%% "ejemplo"/applications', watcher)
        self.assertIn('datos 50%% \\"ejemplo\\"', service)


if __name__ == "__main__":
    unittest.main()
