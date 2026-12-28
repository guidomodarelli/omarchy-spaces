"""Prueba los instaladores de Spaces con dobles de Omarchy y de sudo."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

EXTRAS = Path(__file__).resolve().parents[1] / "extras"
LOADER = 'dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/gmodarelli.spaces/hypr/spaces.lua")'
COMPONENTS = ["titlebars", "snap", "scroll", "quake"]


def plugins(replaced_enabled=True, kinds=("service", "bar-widget")):
    return json.dumps([{"id": "gmodarelli.spaces", "kinds": list(kinds), "enabled": True},
                       {"id": "omarchy.workspaces", "kinds": ["bar-widget"], "enabled": replaced_enabled}])


class InstallerTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.calls = self.root / "llamadas"
        self.environment = dict(os.environ, PATH=f"{self.root}/bin:{os.environ['PATH']}", CALLS=str(self.calls),
                                HOME=str(self.root), XDG_CONFIG_HOME=str(self.root / ".config"), XDG_STATE_HOME=str(self.root / "state"))
        (self.root / "bin").mkdir()

    def fake(self, name, body):
        path = self.root / "bin" / name
        path.write_text(f"#!/bin/bash\n{body}\n")
        path.chmod(0o755)

    def run_installer(self, path, *arguments, **environment):
        self.calls.write_text("")
        result = subprocess.run(["bash", path, *arguments], env={**self.environment, **environment},
                                capture_output=True, text=True)
        self.errors = result.stderr
        return result.returncode, self.calls.read_text().splitlines()


class DesktopInstallerTest(InstallerTest):
    def setUp(self):
        super().setUp()
        # Una copia con compilaciones y diseño simulados: el instalador es el real.
        self.extras = self.root / "extras"
        for component in COMPONENTS:
            (self.extras / component).mkdir(parents=True)
            (self.extras / component / "build.sh").write_text(f'echo "build {component}" >> "$CALLS"\n')
        (self.extras / "desktop").mkdir()
        shutil.copy(EXTRAS / "desktop/install.sh", self.extras / "desktop")
        (self.extras / "desktop/setup_desktop.py").write_text(
            'import os\nopen(os.environ["CALLS"], "a").write("diseño\\n")\n')
        self.fake("omarchy", 'if [[ "$*" == "plugin list --json" ]]; then printf %s "$PLUGINS"; '
                             'else echo "$*" >> "$CALLS"; fi')
        self.fake("omarchy-shell", ":")
        self.bindings = self.root / ".config/hypr/bindings.lua"
        self.environment["SPACES_SCAN_DELAY"] = "0"

    def install(self, *arguments, registered=None):
        return self.run_installer(self.extras / "desktop/install.sh", *arguments, PLUGINS=registered or plugins())

    def test_installs_everything_and_can_be_repeated(self):
        self.bindings.parent.mkdir(parents=True)
        self.bindings.write_text("-- Atajos locales\n")
        code, calls = self.install()
        self.assertEqual(0, code, self.errors)
        self.assertEqual([*(f"build {component}" for component in COMPONENTS),
                          "plugin enable gmodarelli.spaces --after omarchy.workspaces",
                          "plugin disable omarchy.workspaces", "diseño"], calls)
        expected = f"-- Atajos locales\n\n{LOADER}\n"
        self.assertEqual(expected, self.bindings.read_text())
        code, calls = self.install("--defer-layout", registered=plugins(replaced_enabled=False))
        self.assertEqual(0, code, self.errors)
        self.assertEqual("plugin enable gmodarelli.spaces", calls[-1])
        self.assertEqual(expected, self.bindings.read_text())

    def test_loader_follows_a_custom_configuration_directory(self):
        custom = self.root / "propia"
        self.environment["XDG_CONFIG_HOME"] = str(custom)
        self.assertEqual(0, self.install()[0], self.errors)
        self.assertEqual(f'\ndofile("{custom}/omarchy/plugins/gmodarelli.spaces/hypr/spaces.lua")\n',
                         (custom / "hypr/bindings.lua").read_text())

    def test_stops_at_the_first_failure(self):
        self.assertEqual((1, []), self.install("--otra"))
        code, calls = self.install(registered=plugins(kinds=["service"]))
        self.assertEqual(1, code)
        self.assertIn("omarchy restart shell", self.errors)
        self.assertFalse(self.bindings.exists())
        (self.extras / "snap/build.sh").write_text("exit 1\n")
        code, calls = self.install()
        self.assertEqual((1, ["build titlebars"]), (code, calls))
        self.assertIn("snap", self.errors)


class TouchpadRuleTest(InstallerTest):
    def test_installs_updates_and_reports(self):
        rules = self.root / "rules.d"
        source = EXTRAS / "touchpad-pinch/70-omarchy-spaces-touchpad-uaccess.rules"
        target = rules / source.name
        self.fake("sudo", 'echo "$*" >> "$CALLS"; "$@"')
        self.fake("udevadm", ":")
        installer = EXTRAS / "touchpad-pinch/install.sh"

        def install():
            return self.run_installer(installer, UDEV_RULES_DIR=str(rules))

        code, calls = install()
        self.assertEqual(0, code, self.errors)
        self.assertEqual(source.read_text(), target.read_text())
        self.assertEqual(0o644, target.stat().st_mode & 0o777)
        self.assertEqual(["udevadm control --reload", "udevadm trigger --subsystem-match=input --action=change"], calls[-2:])
        self.assertEqual((0, []), install())
        target.write_text("# versión vieja\n")
        self.fake("udevadm", "exit 1")
        self.assertEqual(1, install()[0])
        self.assertIn("reboot", self.errors)
        self.assertEqual(source.read_text(), target.read_text())
        target.unlink()
        self.fake("sudo", "exit 1")
        self.assertNotEqual(0, install()[0])
        self.assertFalse(target.exists())


if __name__ == "__main__":
    unittest.main()
