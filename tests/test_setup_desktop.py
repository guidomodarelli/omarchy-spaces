import json
import os
from pathlib import Path
import subprocess
import tempfile
import tomllib
import unittest

from extras.desktop.setup_desktop import ASSETS, MENU, SPACES_WIDGET, TASKBAR
from extras.desktop.switch_profile import switch


class DesktopSetupTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.home = Path(temporary.name)
        self.config = self.home / ".config/omarchy"
        self.state = self.home / ".local/state"
        self.defaults = self.home / "distribution/config/omarchy"
        self.shell = self.config / "shell.json"
        self.menu = self.config / "extensions" / MENU
        self.style = self.config / "shell.toml"
        self.background = self.state / "omarchy/current/background"
        self.menu.parent.mkdir(parents=True)
        (self.defaults / "extensions").mkdir(parents=True)
        (self.defaults / "extensions" / MENU).write_text("{\n// original\n}")
        self.menu.write_text("{\n// original\n}")
        waves = self.home / "distribution/themes/catppuccin/backgrounds/2-waves.webp"
        waves.parent.mkdir(parents=True)
        waves.touch()
        self.settings = {"bar": {"position": "top", "background": "none", "layout": {
            "left": [{"id": "omarchy.workspaces"}], "right": [{"id": "omarchy.audio"}]}},
            "dock": {"background": "auto", "pinned": ["folio"]}, "idle": {"lock": 42}}
        (self.defaults / "shell.json").write_text(json.dumps(self.settings))
        self.settings["bar"]["layout"]["left"] = [{"id": SPACES_WIDGET}, {"id": TASKBAR}]
        self.shell.write_text(json.dumps(self.settings))

    def run_setup(self, success=True):
        result = subprocess.run(["python3", ASSETS / "setup_desktop.py"], capture_output=True,
                                env={"HOME": str(self.home), "PATH": os.environ["PATH"],
                                     "OMARCHY_PATH": str(self.home / "distribution")})
        self.assertEqual(result.returncode, 0 if success else 1, result.stderr)

    def test_fresh_desktop_and_repeat(self):
        self.run_setup()
        settings = json.loads(self.shell.read_text())
        self.assertEqual(settings["dock"]["pinned"], ["folio"])
        self.assertEqual(settings["idle"]["lock"], 42)
        for section in ("bar", "dock"):
            self.assertEqual(settings[section]["background"], "glassy")
        layout = settings["bar"]["layout"]
        self.assertTrue(layout["left"][0]["spacesFamily"])
        self.assertTrue(layout["right"][-2]["spacesTools"])
        self.assertEqual(layout["right"][-1]["format"], "dddd d MMM HH:mm")
        self.assertEqual(tomllib.loads(self.style.read_text())["popups"]["background-alpha"], .95)
        self.assertEqual(json.loads(self.menu.read_text())["appearance.workspace-layout"]["when"], "false")
        self.assertEqual(self.background.resolve().name, "2-waves.webp")
        self.assertEqual((self.config / "language").read_text().strip(), "es-MX")
        before = {path: path.stat().st_mtime_ns for path in (self.style, self.menu, self.shell)}
        self.run_setup()
        self.assertEqual(before, {path: path.stat().st_mtime_ns for path in before})
        switch(self.shell, self.state / "omarchy-spaces/profiles")
        self.run_setup()
        self.assertEqual(json.loads(self.shell.read_text()), self.settings)

    def test_filter_tracks_installed_plugin_and_preserves_local_override(self):
        plugin = self.config / "plugins/gmodarelli.spaces"
        plugin.parent.mkdir()
        plugin.symlink_to(ASSETS.parents[1])
        override = self.home / ".config/systemd/user/omarchy-crash-watch.service.d/50-spaces.conf"
        self.run_setup()
        self.run_setup()
        self.assertTrue(override.samefile(plugin / "extras/test-session/50-spaces.conf"))
        override.unlink()
        override.write_text("# local")
        self.run_setup()
        self.assertEqual(override.read_text(), "# local")

    def test_customized_desktop(self):
        self.settings["bar"]["layout"]["right"].append({"id": "local.widget"})
        self.shell.write_text(json.dumps(self.settings))
        self.style.write_text("# conservar\n[popups]\nbackground-alpha = 0.8\n[local]\nkey = 3\n")
        self.menu.write_text('{"local": {}}')
        (self.config / "language").write_text("it")
        self.background.parent.mkdir(parents=True)
        self.background.write_text("propio")
        self.run_setup()
        self.run_setup()
        self.assertEqual(json.loads(self.shell.read_text()), self.settings)
        style = tomllib.loads(self.style.read_text())
        self.assertEqual(style["popups"]["background-alpha"], .8)
        self.assertEqual(style["popups"]["border-width"], 0)
        self.assertEqual(style["local"]["key"], 3)
        self.assertIn("# conservar", self.style.read_text())
        self.assertEqual(self.menu.read_text(), '{"local": {}}')
        self.assertEqual((self.config / "language").read_text(), "it")
        self.assertEqual(self.background.read_text(), "propio")

    def test_resume_after_saving_personal(self):
        saved = self.state / "omarchy-spaces/profiles/personal.json"
        saved.parent.mkdir(parents=True)
        (saved.parent / ".setup-pending").touch()
        saved.write_text(json.dumps({key: self.settings[key] for key in ("bar", "dock")}))
        self.style.write_text("menu.border-width = 3\n[ popups ]\nborder-width = 4\n")
        self.run_setup()
        self.assertTrue(json.loads(self.shell.read_text())["bar"]["layout"]["left"][0]["spacesFamily"])
        settings = tomllib.loads(self.style.read_text())
        for table, border in (("menu", 3), ("popups", 4)):
            self.assertEqual(settings[table]["border-width"], border)
            self.assertEqual(settings[table]["background-alpha"], .95)

    def test_restoring_personal_manually_is_not_an_interrupted_install(self):
        original = self.shell.read_text()
        self.run_setup()
        self.shell.write_text(original)
        self.run_setup()
        self.assertEqual(self.shell.read_text(), original)

    def test_invalid_style_leaves_layout_intact(self):
        self.style.write_text("[menu")
        self.run_setup(False)
        self.assertEqual(json.loads(self.shell.read_text()), self.settings)
        self.assertFalse(self.background.exists())
