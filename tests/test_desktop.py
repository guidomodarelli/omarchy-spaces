import json
from pathlib import Path
import tempfile
import unittest

from extras.desktop.switch_profile import place_tools, switch, write_json
from extras.desktop.recent import recent


class DesktopTests(unittest.TestCase):
    def test_profiles_keep_layout_and_other_settings(self):
        with tempfile.TemporaryDirectory() as temp:
            state = Path(temp)
            config = state / "shell.json"
            personal = {"dock": {"pinned": ["folio"], "visibility": "hidden"},
                        "bar": {"layout": {"left": [{"id": "gmodarelli.spaces"}]}}, "theme": "lake"}
            write_json(config, personal)
            switch(config, state)
            family = json.loads(config.read_text())
            self.assertEqual(family["bar"]["position"], "top")
            self.assertEqual(family["bar"]["layout"]["right"][-1],
                             {"id": "omarchy.clock", "format": "dddd d MMM HH:mm"})
            self.assertEqual(family["bar"]["layout"]["right"][-3:-1],
                             [{"id": "omarchy.power"}, {"id": "gmodarelli.spaces", "spacesTools": True}])
            self.assertEqual(family["dock"]["visibility"], "first-app")
            self.assertEqual(family["dock"]["pinned"], ["folio"])
            layout = family["bar"]["layout"]
            layout["center"].append(layout["left"].pop(0))
            family["theme"] = "night"
            write_json(config, family)
            switch(config, state)
            self.assertEqual(json.loads(config.read_text()), {**personal, "theme": "night"})
            switch(config, state)
            self.assertEqual(json.loads(config.read_text()), family)

    def test_removed_tools_stay_removed_after_round_trip(self):
        with tempfile.TemporaryDirectory() as temp:
            state = Path(temp)
            config = state / "shell.json"
            write_json(config, {"bar": {"layout": {"left": [{"id": "gmodarelli.spaces"}]}}, "dock": {}})
            switch(config, state)
            family = json.loads(config.read_text())
            self.assertTrue(family["bar"]["layout"]["right"].pop(-2)["spacesTools"])
            write_json(config, family)
            switch(config, state)
            switch(config, state)
            self.assertEqual(json.loads(config.read_text()), family)

    def test_tools_preserve_custom_positions_and_require_spaces(self):
        bar = {"layout": {"left": [], "right": [{"id": "omarchy.audio"}]}}
        place_tools(bar)
        self.assertEqual(bar["layout"]["right"], [{"id": "omarchy.audio"}])
        bar["layout"]["left"].append({"id": "gmodarelli.spaces"})
        place_tools(bar)
        right = bar["layout"]["right"]
        self.assertEqual(right[-1], {"id": "gmodarelli.spaces", "spacesTools": True})
        bar["layout"]["center"] = [right.pop()]
        place_tools(bar)
        self.assertEqual(right, [{"id": "omarchy.audio"}])
        self.assertEqual(bar["layout"]["center"], [{"id": "gmodarelli.spaces", "spacesTools": True}])

    def test_saved_family_updates_only_the_previous_clock_format(self):
        for previous, expected in [("HH:mm   dd/MM", "dddd d MMM HH:mm"), ("h:mm AP", "h:mm AP")]:
            with self.subTest(previous=previous), tempfile.TemporaryDirectory() as temp:
                state = Path(temp)
                config = state / "shell.json"
                clock = {"id": "omarchy.clock", "format": previous, "verticalFormat": "HH\nmm"}
                personal = {"bar": {"layout": {"right": [clock]}}, "dock": {}}
                family = {"bar": {"layout": {
                    "left": [{"id": "gmodarelli.spaces", "spacesFamily": True}],
                    "center": [clock],
                }}, "dock": {}}
                write_json(config, personal)
                write_json(state / "family.json", family)
                switch(config, state)
                restored = json.loads(config.read_text())
                self.assertEqual(restored["bar"]["layout"]["right"],
                                 [{"id": "gmodarelli.spaces", "spacesTools": True}])
                self.assertEqual(restored["bar"]["layout"]["center"], [{**clock, "format": expected}])
                switch(config, state)
                self.assertEqual(json.loads(config.read_text()), personal)

    def test_recent_files_ignore_private_and_remote_entries(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            history = folder / "history.xbel"
            for name in ["a b", ".hidden", "private"]:
                (folder / name).touch()
            history.write_text(f'<xbel><bookmark href="{folder.as_uri()}/a%20b"/>'
                               f'<bookmark href="{folder.as_uri()}/private"><private/></bookmark>'
                               f'<bookmark href="{folder.as_uri()}/.hidden"/>'
                               '<bookmark href="https://example.org"/></xbel>')
            self.assertEqual(recent(history), [{"name": "a b", "url": (folder / "a b").as_uri()}])
            history.write_text("<bad>")
            self.assertEqual(recent(history), [])
