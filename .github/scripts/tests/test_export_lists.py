from contextlib import redirect_stdout
import io
import json
from pathlib import Path
from types import SimpleNamespace
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import validate_export_lists as exports


class ExportLists(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.args = SimpleNamespace(root=self.root, presets_cfg=Path("export_presets.cfg"),
                                    rules=self.root / "ownership.json", godot=None,
                                    preview=self.root / "plan.json", apply=None)
        self.rules = dict(desktop=sorted(exports.PLATFORMS), packs=["Shared", "Objects pack"],
                          levels={"Beach": ["Beach"]}, ignore=["Docs/*"],
                          rules={"Objects/*": ["Objects pack"], "Scripts/*": ["desktop"]},
                          required={"Shaders/*.gdshader": ["desktop", "Shared"]})
        self.args.rules.write_text(json.dumps(self.rules))
        self.cfg = self.root / self.args.presets_cfg
        self.write("Shaders/Water.gdshader")
        self.write("Objects/Orb.tscn")
        self.write("Objects/Manual.gd")
        self.write("Docs/Example.gd")
        self.write("Scripts/Player/Player.gd")
        self.write("Scripts/Managers/PlayerScriptValidation.gd")
        self.write("Scripts/Managers/VerifyPlayerStartup.gd")
        self.manifest = self.write("Resources/Diagnostics/PlayerStartupDependencies.json", "{}")
        self.write("Scenes/Levels/LVL_Beach.tres",
                   'level_scene = "res://LS5Framework/Scenes/Levels/Beach/Beach.tscn"\n'
                   'placements_file = "res://LS5Framework/Scenes/Levels/Beach/objects.json"\n')
        self.write("Scenes/Levels/Beach/Beach.tscn")
        self.write("Scenes/Levels/Beach/objects.json", "{}")
        blocks = []
        for index, name in enumerate(self.rules["desktop"] + self.rules["packs"] + ["Beach"]):
            files = '"res://LS5Framework/Objects/Manual.gd"' if name == "Shared" else ""
            blocks.append(f'[preset.{index}]\nname="{name}"\nexport_filter="resources"\n'
                          f'export_files=PackedStringArray({files})\ninclude_filter=""\nexclude_filter=""\n'
                          f'[preset.{index}.options]\ncustom="unchanged"\n')
        self.cfg.write_bytes("".join(blocks).replace("\n", "\r\n").encode())

    def write(self, path, content=""):
        dest = self.root / "LS5Framework" / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(content, encoding="utf-8")
        return dest

    def invoke(self):
        with redirect_stdout(io.StringIO()):
            return exports.run(self.args)

    def preview(self):
        self.assertEqual(self.invoke(), 0)
        self.args.apply, self.args.preview = self.args.preview, None
        return json.loads(self.args.apply.read_text(encoding="utf-8"))

    def test_preview_apply_and_repeat(self):
        before = self.cfg.read_bytes()
        report = self.preview()
        self.assertEqual(self.cfg.read_bytes(), before)
        self.assertEqual(self.manifest.read_text(), "{}")
        self.assertTrue(report["refresh_manifest"])
        self.assertEqual(self.invoke(), 0)
        result = self.cfg.read_bytes()
        self.assertEqual(result.count(b"Water.gdshader"), 4)
        self.assertEqual(result.count(b"Manual.gd"), 1)
        self.assertNotIn(b"Example.gd", result)
        self.assertIn(b'include_filter="res://LS5Framework/Scenes/Levels/Beach/objects.json"', result)
        self.assertEqual(result.count(b'custom="unchanged"\r\n'), 6)
        backup = next(self.root.glob("LS5Engine3_CodexFiles/ExportCoverage/Sync_*"))
        self.assertEqual((backup / self.cfg.name).read_bytes(), before)
        self.assertEqual((backup / self.manifest.name).read_bytes(), b"{}")
        self.args.apply = None
        self.assertEqual(self.invoke(), 0)
        self.assertEqual(self.cfg.read_bytes(), result)

    def test_stale_plan_is_rejected(self):
        self.preview()
        self.write("Objects/New.gd")
        before = self.cfg.read_bytes()
        with self.assertRaisesRegex(ValueError, "stale"):
            self.invoke()
        self.assertEqual(self.cfg.read_bytes(), before)

    def test_blocked_and_missing_paths(self):
        self.write("Objects/New.gd")
        self.rules["sequences"] = [dict(pattern="Frames/%d.png", first=1, last=2, packs=["Shared"])]
        presets = exports.read_presets(self.cfg.read_text())
        presets[0]["excludes"] = ["LS5Framework/Shaders/*"]
        presets[4]["files"].append("res://LS5Framework/Missing.tscn")
        _, errors, _, _ = exports.plan(self.root, presets, self.rules)
        for part in ["excludes", "Frames/1.png", "Frames/2.png", "Missing.tscn"]:
            self.assertTrue(any(part in e for e in errors), part)

    def test_dependency_coverage(self):
        self.write("Objects/Texture.png")
        self.write("Objects/Orphan.png")
        graph = {"res://LS5Framework/Objects/Orb.tscn": ["res://LS5Framework/Objects/Texture.png"]}
        with patch.object(exports, "dependencies", return_value=graph):
            self.args.godot = "godot"
            report = self.preview()
        self.assertEqual(len(report["warnings"]), 1)
        self.assertIn("Orphan.png", report["warnings"][0])

    def test_failed_second_write_rolls_back(self):
        self.preview()
        before = self.cfg.read_bytes()
        real = exports.replace

        def fail_manifest(path, data):
            if path == self.manifest:
                raise OSError("locked")
            real(path, data)

        with patch.object(exports, "replace", side_effect=fail_manifest):
            with self.assertRaisesRegex(OSError, "locked"):
                self.invoke()
        self.assertEqual(self.cfg.read_bytes(), before)
        self.assertEqual(self.manifest.read_bytes(), b"{}")

    def test_manual_assignment_is_staged_and_bound_to_preview(self):
        path = exports.BASE + "Objects/Beach photo.png"
        self.write("Objects/Beach photo.png")
        self.args.assign = [(path, "Beach")]
        report = self.preview()
        self.assertNotIn(path, self.cfg.read_text())
        self.assertIn(dict(preset="Beach", field="export_files", path=path,
                           reason="manual assignment"), report["additions"])
        self.args.assign = [(path, "Shared")]
        with self.assertRaisesRegex(ValueError, "stale"):
            self.invoke()
        self.args.assign = [(path, "Beach")]
        self.assertEqual(self.invoke(), 0)
        self.assertEqual(self.cfg.read_text().count(path), 1)

    def test_level_without_folder_rule_includes_sidecar_and_survives_rescan(self):
        doc = exports.LEVELS + "LVL_Seaside.tres"
        scene = exports.LEVELS + "Sea Wall/Cliffs.tscn"
        sidecar = scene.replace(".tscn", ".placements.json")
        self.write("Scenes/Levels/LVL_Seaside.tres", f'level_name = "Seaside"\nlevel_scene = "{scene}"')
        self.write("Scenes/Levels/Sea Wall/Cliffs.tscn")
        self.write("Scenes/Levels/Sea Wall/Cliffs.placements.json", "{}")
        self.write("Scenes/Levels/Sea Wall/music.ogg")
        self.args.assign = [(doc, "Beach")]
        report = self.preview()
        self.assertEqual(report["levels"][doc]["placement"], sidecar)
        for path in (doc, scene, sidecar):
            self.assertEqual([e["preset"] for e in report["additions"] if e["path"] == path], ["Beach"])
        self.assertEqual(self.invoke(), 0)
        self.args.assign, self.args.apply = [], None
        self.assertEqual(self.invoke(), 0)
        with patch.object(exports, "dependencies", return_value={}):
            info = {}
            _, errors, warnings, _ = exports.plan(self.root, exports.read_presets(self.cfg.read_text()),
                                                  self.rules, "godot", review=info)
            self.assertFalse(errors)
            self.assertEqual(info["issues"][warnings[0]]["suggested"], ["Beach"])

    def test_disallow_exclusions_nonlevel_destinations_and_unscanned_paths(self):
        self.write("Docs/Secret.gd")
        presets = exports.read_presets(self.cfg.read_text())
        assignments = {exports.LEVELS + "LVL_Beach.tres": "Shared",
                       exports.BASE + "Docs/Secret.gd": "Shared",
                       exports.BASE + "../private.cfg": "Shared",
                       exports.BASE + "Objects/Orb.tscn": "Beach"}
        presets[-1]["excludes"] = ["res://LS5Framework/Objects/*"]
        _, errors, _, _ = exports.plan(self.root, presets, self.rules, assignments=assignments)
        for name in assignments:
            self.assertTrue(any(name in error for error in errors))

    def test_manual_desktop_assignment_includes_all_platforms(self):
        path = exports.BASE + "Objects/metadata.json"
        self.write("Objects/metadata.json", "{}")
        self.args.assign = [(path, "desktop")]
        updates = self.preview()["additions"]
        self.assertEqual({e["preset"] for e in updates if e["path"] == path
                          and e["field"] == "include_filter"}, exports.PLATFORMS)
