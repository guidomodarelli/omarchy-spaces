from pathlib import Path
import tempfile
import unittest

from extras.desktop.search_files import MAX_RESULTS, search


class FileSearchTests(unittest.TestCase):
    def test_local_names_are_accent_insensitive_and_open_the_original_path(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            documents = home / "Mis documentos"
            folder = documents / "Año 2026"
            folder.mkdir(parents=True)
            document = folder / "Cálculos #5 con 20%?.ods"
            document.touch()
            locations = [documents.as_uri(), folder.as_uri(), (home / "Ausente").as_uri()]
            self.assertEqual(search("20% calculos", locations, home), [
                {"name": document.name, "kind": "file", "url": document.as_uri(), "parent": "Mis documentos/Año 2026"}
            ])
            self.assertEqual(search("ano", locations, home), [
                {"name": folder.name, "kind": "folder", "url": folder.as_uri(), "parent": "Mis documentos"}
            ])

    def test_home_disabled_folders_hidden_files_and_symlinks_are_excluded(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            documents = home / "Docs"
            private = home / ".privado"
            documents.mkdir()
            private.mkdir()
            (home / "Informe.txt").touch()
            (private / "Informe.docx").touch()
            (documents / ".informe").touch()
            (documents / "informe.desktop").touch()
            (documents / "enlace").symlink_to(private)
            (documents / "informe.url").symlink_to(home / "Informe.txt")
            self.assertEqual(search("informe", [home.as_uri(), documents.as_uri(), private.as_uri(),
                                               "https://example.org", "file://remote/shared"], home), [])

    def test_a_link_in_the_middle_of_an_xdg_path_is_excluded(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            home = base / "Home"
            home.mkdir()
            external = base / "Externa"
            documents = external / "Documentos"
            documents.mkdir(parents=True)
            (documents / "Fuera.pdf").touch()
            (home / "Disco").symlink_to(external)
            folder = home / "Disco" / "Documentos"
            self.assertEqual(search("fuera", [folder.as_uri()], home), [])

    def test_results_are_bounded_and_prefer_a_prefix(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            photos = home / "Fotos"
            photos.mkdir()
            for index in range(MAX_RESULTS + 3):
                (photos / f"Foto de viaje {index}.jpg").touch()
            (photos / "Viaje.jpg").touch()
            self.assertEqual(search("v", [photos.as_uri()], home), [])
            matches = search("viaje", [photos.as_uri()], home)
            self.assertEqual(len(matches), MAX_RESULTS)
            self.assertEqual(matches[0]["name"], "Viaje.jpg")
