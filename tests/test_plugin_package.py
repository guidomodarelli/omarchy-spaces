"""Verifica el paquete que Omarchy recibe al clonar el repositorio."""

import subprocess
import unittest
from pathlib import Path


class PluginPackageTest(unittest.TestCase):
    def test_no_symbolic_links(self):
        root = Path(__file__).resolve().parents[1]
        entries = subprocess.check_output(
            ["git", "ls-files", "--stage", "-z"], cwd=root
        ).split(b"\0")
        links = [
            entry.split(b"\t", 1)[1].decode(errors="replace")
            for entry in entries
            if entry.startswith(b"120000 ")
        ]
        self.assertFalse(
            links,
            f"Omarchy rechaza estos enlaces simbólicos. Guardalos como archivos regulares: {links}",
        )


if __name__ == "__main__":
    unittest.main()
