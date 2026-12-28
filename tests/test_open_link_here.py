"""Prueba dónde se abren los enlaces y la instalación de su lanzador."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

LINKS = Path(__file__).resolve().parents[1] / "extras/links"
URL = "https://example.com"
NEW_WINDOW = f"/usr/bin/google-chrome-stable --new-window {URL}"
# Cada doble anota su llamada en $CALLS.
FAKES = {
    "hyprctl": """case "$1" in
  clients) printf '%s' "$CLIENTS" ;;
  activeworkspace) echo '{"id": 5}' ;;
  dispatch) echo "hyprctl dispatch $2" >> "$CALLS" ;;
esac""",
    "omarchy-cmd-default-browser": '[[ -n $NO_BROWSER ]] && exit 1; echo google-chrome.desktop',
    "omarchy-launch-browser": 'echo "omarchy-launch-browser $*" >> "$CALLS"',
    "omarchy-cmd-browser-handoff": 'echo "handoff $*" >> "$CALLS"; exit "$HANDOFF_EXIT"',
    "systemd-run": 'echo "systemd-run ${*: -4}" >> "$CALLS"',
    "systemd-cat": "cat > /dev/null",
    "update-desktop-database": ":",
}


def window(address, name, workspace, order):
    return {"address": address, "class": name, "workspace": {"id": workspace}, "focusHistoryID": order}


class LinksTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.applications = self.root / "data/applications"
        self.applications.mkdir(parents=True)
        (self.applications / "google-chrome.desktop").write_text(
            "[Desktop Entry]\nExec=/usr/bin/google-chrome-stable %U\nStartupWMClass=google-chrome\n")
        (self.root / "bin").mkdir()
        for name, body in FAKES.items():
            fake = self.root / "bin" / name
            fake.write_text(f"#!/bin/bash\n{body}\n")
            fake.chmod(0o755)
        self.environment = dict(
            os.environ, PATH=f"{self.root}/bin:{os.environ['PATH']}", CALLS=str(self.root / "calls"), CLIENTS="[]",
            HANDOFF_EXIT="0", NO_BROWSER="", HYPRLAND_INSTANCE_SIGNATURE="prueba",
            XDG_DATA_HOME=str(self.root / "data"), XDG_DATA_DIRS=str(self.root / "empty"),
            OMARCHY_PATH=str(self.root / "omarchy"))

    def open(self, *arguments, **environment):
        calls = self.root / "calls"
        calls.write_text("")
        result = subprocess.run([LINKS / "open-link-here.sh", *arguments], env={**self.environment, **environment},
                                capture_output=True, text=True, check=True)
        self.errors = result.stderr
        return calls.read_text().splitlines()

    def test_opens_a_new_window_when_the_desktop_has_none(self):
        # Una ventana en otro escritorio y una web app no cuentan.
        for client in (window("0xotra", "google-chrome", 2, 0), window("0xapp", "chrome-web.whatsapp.com__-Default", 5, 0)):
            with self.subTest(client=client["class"]):
                self.assertEqual([f"handoff {NEW_WINDOW}"], self.open(URL, CLIENTS=json.dumps([client])))

    def test_starts_a_closed_browser(self):
        self.assertIn(f"systemd-run -- {NEW_WINDOW}", self.open(URL, HANDOFF_EXIT="1"))

    def test_uses_the_most_recent_window_of_the_desktop(self):
        clients = [window("0xvieja", "google-chrome", 5, 4), window("0xreciente", "google-chrome", 5, 1),
                   window("0xotra", "google-chrome", 2, 0)]
        self.assertEqual(['hyprctl dispatch hl.dsp.focus({ window = "address:0xreciente" })',
                          f"omarchy-launch-browser {URL}"], self.open(URL, CLIENTS=json.dumps(clients)))

    def test_delegates_to_omarchy(self):
        self.assertEqual(["omarchy-launch-browser "], self.open())
        self.assertEqual([f"omarchy-launch-browser --private {URL}"], self.open("--private", URL))
        self.assertEqual([f"omarchy-launch-browser {URL}"], self.open(URL, HYPRLAND_INSTANCE_SIGNATURE=""))
        self.assertEqual([f"omarchy-launch-browser {URL}"], self.open(URL, NO_BROWSER="1"))
        self.assertIn("no se encontró el navegador por defecto", self.errors)

    def install(self, installer=LINKS / "install.sh"):
        return subprocess.run(["bash", installer], env=self.environment, capture_output=True, text=True).returncode

    def test_installer_only_changes_the_command(self):
        entry = self.applications / "omarchy-browser.desktop"
        self.assertNotEqual(0, self.install())
        source = self.root / "omarchy/applications/omarchy-browser.desktop"
        source.parent.mkdir(parents=True)
        source.write_text("[Desktop Entry]\nExec=omarchy-launch-browser %U\nMimeType=x-scheme-handler/https;\n")
        expected = f"[Desktop Entry]\nExec={LINKS}/open-link-here.sh %U\nMimeType=x-scheme-handler/https;\n"
        for _ in range(2):
            self.assertEqual(0, self.install())
            self.assertEqual(expected, entry.read_text())
        entry.write_text("[Desktop Entry]\nName=Propio\nExec=/anterior/open-link-here.sh %U\n")
        self.assertEqual(0, self.install())
        self.assertEqual(f"[Desktop Entry]\nName=Propio\nExec={LINKS}/open-link-here.sh %U\n", entry.read_text())
        spaced = self.root / "con espacios"
        shutil.copytree(LINKS, spaced)
        self.assertNotEqual(0, self.install(spaced / "install.sh"))
        self.assertIn(f"Exec={LINKS}/", entry.read_text())


if __name__ == "__main__":
    unittest.main()
