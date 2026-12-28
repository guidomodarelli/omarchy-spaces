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
                                     "XDG_DATA_DIRS": str(self.home / "share"),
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
        settings = json.loads(self.shell.read_text())
        self.assertTrue(settings["bar"]["layout"]["left"][0]["spacesFamily"])
        personal = json.loads((self.state / "omarchy-spaces/profiles/personal.json").read_text())
        self.assertEqual(personal, {key: self.settings[key] for key in ("bar", "dock")})
        self.run_setup()
        self.assertEqual(json.loads(self.shell.read_text()), settings)
        style = tomllib.loads(self.style.read_text())
        self.assertEqual(style["popups"]["background-alpha"], .8)
        self.assertEqual(style["popups"]["border-width"], 0)
        self.assertEqual(style["local"]["key"], 3)
        self.assertIn("# conservar", self.style.read_text())
        self.assertEqual(self.menu.read_text(), '{"local": {}}')
        self.assertEqual((self.config / "language").read_text(), "it")
        self.assertEqual(self.background.read_text(), "propio")

    def family_widgets(self):
        layout = json.loads(self.shell.read_text())["bar"]["layout"]
        return layout["left"], layout["right"]

    def test_moved_bar_gets_the_same_layout(self):
        self.settings["bar"]["position"] = "bottom"
        self.settings["bar"]["background"] = "auto"
        self.settings["dock"].update(position="left", visibility="always", background="opaque", transparent=False)
        self.shell.write_text(json.dumps(self.settings))
        self.run_setup()
        settings = json.loads(self.shell.read_text())
        self.assertEqual(settings["bar"]["position"], "top")
        self.assertEqual((settings["dock"]["position"], settings["dock"]["visibility"]), ("bottom", "first-app"))
        self.assertEqual((settings["bar"]["background"], settings["dock"]["background"]), ("glassy", "glassy"))
        self.assertNotIn("transparent", settings["dock"])

    def test_previous_family_is_updated_in_place(self):
        clock = {"id": "omarchy.clock", "format": "HH:mm   dd/MM"}
        self.settings["bar"]["layout"] = {
            "left": [{"id": SPACES_WIDGET, "spacesFamily": True}, {"id": TASKBAR}],
            "right": [{"id": "local.widget"}, clock]}
        self.shell.write_text(json.dumps(self.settings))
        self.run_setup()
        _, right = self.family_widgets()
        self.assertEqual(right, [{"id": "local.widget"}, {"id": SPACES_WIDGET, "spacesTools": True},
                                 {"id": "omarchy.clock", "format": "dddd d MMM HH:mm"}])
        self.assertFalse((self.state / "omarchy-spaces/profiles/personal.json").exists())

    def test_saved_family_is_activated_once(self):
        profiles = self.state / "omarchy-spaces/profiles"
        profiles.mkdir(parents=True)
        (profiles / "family.json").write_text(json.dumps({"bar": {"layout": {
            "left": [{"id": SPACES_WIDGET, "spacesFamily": True}],
            "right": [{"id": "omarchy.clock", "format": "HH:mm   dd/MM"}]}}, "dock": {"pinned": ["viejo"]}}))
        self.run_setup()
        left, right = self.family_widgets()
        self.assertTrue(left[0]["spacesFamily"])
        self.assertEqual(right[-1]["format"], "dddd d MMM HH:mm")
        self.assertEqual(json.loads(self.shell.read_text())["dock"]["pinned"], ["folio"])

    def test_saved_profile_that_is_not_family_is_replaced(self):
        profiles = self.state / "omarchy-spaces/profiles"
        profiles.mkdir(parents=True)
        (profiles / "family.json").write_text(json.dumps({"bar": self.settings["bar"], "dock": {}}))
        self.run_setup()
        self.assertTrue(self.family_widgets()[0][0]["spacesFamily"])

    def test_installed_claude_is_pinned_once(self):
        for folder in ("share", ".local/share"):
            with self.subTest(folder=folder):
                self.setUp()
                self.check_claude_pin(folder)

    def check_claude_pin(self, folder):
        entry = self.home / folder / "applications/com.anthropic.Claude.desktop"
        entry.parent.mkdir(parents=True)
        entry.touch()
        self.run_setup()
        settings = json.loads(self.shell.read_text())
        self.assertEqual(settings["dock"]["pinned"], ["folio", "com.anthropic.Claude"])
        personal = json.loads((self.state / "omarchy-spaces/profiles/personal.json").read_text())
        self.assertEqual(personal["dock"]["pinned"], ["folio"])
        settings["dock"]["pinned"].remove("com.anthropic.Claude")
        self.shell.write_text(json.dumps(settings))
        self.run_setup()
        self.assertEqual(json.loads(self.shell.read_text()), settings)

    def test_later_family_edits_are_kept(self):
        self.run_setup()
        settings = json.loads(self.shell.read_text())
        settings["bar"]["background"] = "none"
        settings["bar"]["layout"]["right"][-1]["format"] = "h:mm AP"
        del settings["bar"]["layout"]["right"][-2]
        self.shell.write_text(json.dumps(settings))
        self.run_setup()
        self.assertEqual(json.loads(self.shell.read_text()), settings)

    def test_resume_after_saving_personal(self):
        saved = self.state / "omarchy-spaces/profiles/personal.json"
        saved.parent.mkdir(parents=True)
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
