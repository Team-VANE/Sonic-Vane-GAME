"""Review export ownership and apply a previously inspected, additive plan."""

import argparse
from collections import defaultdict
from datetime import datetime
from fnmatch import fnmatchcase
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from validate_startup_dependencies import MANIFEST, PLATFORMS, discover, read_presets

HERE = Path(__file__).resolve().parent
BASE = "res://LS5Framework/"
LEVELS = BASE + "Scenes/Levels/"
RAW = {".json", ".cfg", ".csv", ".txt"}
CODE = {".gd", ".gdshader", ".gdshaderinc", ".glsl"}
ASSETS = {".tres", ".res", ".glb", ".obj", ".png", ".svg", ".jpg", ".wav",
          ".mp3", ".ogg", ".exr", ".tga", ".bmp", ".ttf", ".otf", ".fbx"}


def matches(path, patterns):
    return any(pattern and (fnmatchcase(path, pattern) or fnmatchcase(path[6:], pattern))
               for pattern in patterns)


def dependencies(root, godot, paths):
    with tempfile.TemporaryDirectory() as directory:
        report = Path(directory) / "graph.json"
        report.write_text(json.dumps(sorted(paths), ensure_ascii=False), encoding="utf-8")
        subprocess.run([godot, "--headless", "--path", str(root), "--script",
                        str(HERE / "export_dependencies.gd"), "--", str(report)], check=True)
        result = json.loads(report.read_text(encoding="utf-8"))
        if not isinstance(result, dict):
            raise ValueError("Godot did not return a dependency graph")
        return result


def level_pack_conflict(path, rules, names):
    allowed = rules.get("shared_levels", {}).get(path[len(BASE):], [])
    return not names.issubset(allowed)


def level_links(root, source):
    fields = dict(re.findall(r'^(level_scene|placements_file|level_name) = "([^"]+)"',
                             source.read_text(encoding="utf-8-sig"), re.M))
    scene = fields.get("level_scene", "")
    placement = fields.get("placements_file", "")
    if not placement and scene.startswith("res://"):
        sidecar = scene.rsplit(".", 1)[0] + ".placements.json"
        if (root / sidecar[6:]).is_file():
            placement = sidecar
    return fields.get("level_name", source.stem), scene, placement


def plan(root, presets, rules, godot=None, *, assignments=None, review=None):
    assignments = assignments or {}
    level_names = set(rules["levels"]) | {p["name"] for p in presets if p["name"].startswith("Level - ")}
    issues, levels = {}, {}
    if review is not None:
        review.update(levels=levels, issues=issues, level_packs=sorted(level_names),
                      destinations=["desktop"] + rules["packs"] + sorted(level_names))
    presets = [dict(p, files=p["files"].copy()) for p in presets]
    packs = {p["name"]: p for p in presets}
    expected = set(rules["desktop"] + rules["packs"]) | set(rules["levels"])
    if len(packs) != len(presets) or len({p["id"] for p in presets}) != len(presets):
        raise ValueError("Duplicate preset name or index")
    if expected - packs.keys() or set(rules["desktop"]) != PLATFORMS:
        raise ValueError(f"Check preset baseline. Missing {sorted(expected - packs.keys())}")
    errors, warnings, additions = set(), set(), set()
    owners = defaultdict(set)
    raw = defaultdict(set)
    for name, p in packs.items():
        if p["filter"] != "resources":
            raise ValueError(f"Unsupported export mode in {name}")
        for path in p["files"] + p["includes"]:
            if not path or matches(path, p["excludes"]):
                continue
            if not path.startswith("res://") or "*" in path or "?" in path:
                continue
            if not (root / path[6:]).is_file():
                errors.add(f"{name} references missing file {path}")
            owners[path].add(name)
            if path in p["includes"]:
                raw[path].add(name)
        if len(set(p["files"])) != len(p["files"]):
            warnings.add(f"Duplicate selection in {name}")

    def require(path, targets, reason, *, explicit=False):
        if not (root / path[6:]).is_file():
            errors.add(f"Missing {path} ({reason})")
            return
        names = set(targets)
        if "desktop" in names:
            names.remove("desktop")
            names.update(PLATFORMS)
        for name in names:
            if name not in packs or matches(path, packs[name]["excludes"]):
                errors.add(f"{name} unavailable or excludes {path}")
                continue
            is_raw = Path(path).suffix in RAW
            if is_raw and name not in raw[path] and not matches(path, packs[name]["includes"]):
                additions.add((name, "include_filter", path, reason))
                raw[path].add(name)
            if (explicit and path not in packs[name]["files"]) or (not is_raw and name not in owners[path]):
                additions.add((name, "export_files", path, reason))
                packs[name]["files"].append(path)
            owners[path].add(name)

    for path, names in list(owners.items()):
        level_owners = names & rules["levels"].keys()
        if len(level_owners) > 1 and path.startswith(LEVELS) and level_pack_conflict(path, rules, level_owners):
            warnings.add(f"Multiple level packs select {path}: {sorted(level_owners)}")
        if names & PLATFORMS and not PLATFORMS <= names:
            require(path, PLATFORMS, "desktop parity")

    associated = defaultdict(set)

    def level_pack(path):
        return {name for name, folders in rules["levels"].items()
                if any(path.startswith(LEVELS + folder + "/") for folder in folders)}

    for sequence in rules.get("sequences", []):
        for index in range(sequence["first"], sequence["last"] + 1):
            require(BASE + sequence["pattern"] % index, sequence["packs"], "runtime sequence")

    pending = set(assignments)
    candidates = {}
    files = sorted((root / "LS5Framework").rglob("*"))
    for source in files:
        suffix = source.suffix.lower()
        if suffix not in CODE | ASSETS | RAW | {".tscn"} or not source.is_file():
            continue
        relative = source.relative_to(root / "LS5Framework").as_posix()
        path = BASE + relative
        for pattern, targets in rules["required"].items():
            if fnmatchcase(relative, pattern):
                require(path, targets, "required ownership")
        if any(fnmatchcase(relative, pattern) for pattern in rules["ignore"]):
            continue
        if all(matches(path, p["excludes"]) for p in presets):
            continue
        destination = assignments.get(path)
        if destination:
            pending.discard(path)
            if destination not in level_names | set(rules["packs"]) | {"desktop"}:
                errors.add(f"Unknown pack {destination} for {path}")
                continue
        if source.parent == root / LEVELS[6:] and source.match("LVL*.tres"):
            title, scene, placement = level_links(root, source)
            if not scene.startswith("res://") or (placement and not placement.startswith("res://")):
                errors.add(f"Check level_scene and placements_file in {path}")
                continue
            mapped = level_pack(scene)
            assigned = owners[path] & level_names
            targets = mapped or assigned or (owners[scene] & level_names)
            levels[path] = dict(title=title, scene=scene, placement=placement,
                                owners=sorted(assigned), desktop=bool(owners[path] & PLATFORMS),
                                suggested=sorted(targets))
            if destination:
                if destination not in level_names:
                    errors.add(f"Select a level pack for {path}")
                    continue
                if not mapped and assigned and destination not in assigned:
                    errors.add(f"Conflicting level ownership for {path}")
                    continue
                require(path, [destination], "manual assignment")
                targets = mapped | {destination}
            if not targets or (len(targets) > 1 and not destination):
                message = f"Select a level pack for {path}"
                errors.add(message)
                issues[message] = dict(path=path, suggested=sorted(targets))
                continue
            if not owners[path] & PLATFORMS:
                require(path, targets, "level document")
            associated[scene.rsplit("/", 1)[0] + "/"].update(targets)
            require(scene, targets, source.name)
            if placement:
                require(placement, targets, source.name)
        elif destination:
            require(path, [destination], "manual assignment")
        elif not owners[path]:
            targets = level_pack(path)
            if not targets:
                targets = next((names for pat, names in rules["rules"].items()
                                if fnmatchcase(relative, pat)), [])
            if targets and (suffix in CODE or suffix == ".tscn"):
                require(path, targets, "folder ownership")
            else:
                candidates[path] = targets

    for path in pending:
        errors.add(f"Cannot assign missing, excluded or unsupported resource {path}")

    for pattern in rules["required"]:
        if not any(fnmatchcase(path[len(BASE):], pattern) for path in owners if path.startswith(BASE)):
            errors.add(f"No resource matches required rule {pattern}")

    manifest = discover(root, presets)
    for entry in manifest["required_resources"]:
        require(entry["path"], PLATFORMS, "startup", explicit=True)
    require(MANIFEST, PLATFORMS, "startup", explicit=True)

    covered = {path for path, names in owners.items() if names}
    if godot:
        graph = dependencies(root, godot, covered)
        for parent, children in graph.items():
            for child in children:
                if not (root / child[6:]).is_file():
                    errors.add(f"{parent} references missing {child}")
                covered.add(child)
    for path, targets in candidates.items():
        if path in covered:
            continue
        if not targets and path.startswith(LEVELS):
            folders = [folder for folder in associated if path.startswith(folder)]
            if folders:
                targets = associated[max(folders, key=len)]
        if Path(path).suffix in CODE:
            message = f"No owner for {path}"
            errors.add(message)
        elif godot or Path(path).suffix in RAW | {".tscn"}:
            message = f"Review {path} ({', '.join(sorted(targets)) or 'no rule'})"
            warnings.add(message)
        else:
            continue
        issues[message] = dict(path=path, suggested=sorted(targets))
    return sorted(additions), sorted(errors), sorted(warnings), manifest


def render(original, presets, additions):
    text = original.decode("utf-8")
    ids = {p["name"]: p["id"] for p in presets}
    changes = defaultdict(list)
    for name, key, path, _ in additions:
        changes[ids[name], key].append(path)
    for (index, key), paths in changes.items():
        section = re.search(r"\[preset\." + index + r"\]\r?\n(.*?)(?=\n\[|\Z)", text, re.S)
        match = re.search(r"^" + key + r"=([^\r\n]+)", section[1], re.M)
        if not match:
            raise ValueError(f"Missing {key} in preset {index}")
        old = match[1]
        if key == "export_files":
            if not old.startswith("PackedStringArray(") or not old.endswith(")"):
                raise ValueError(f"Unsupported file list in preset {index}")
            sep = "" if old.endswith("()") else ", "
            new = old[:-1] + sep + ", ".join(json.dumps(p, ensure_ascii=False) for p in paths) + ")"
        else:
            if any("," in p for p in paths):
                raise ValueError("Raw include paths cannot contain commas")
            entries = [json.loads(old), *paths]
            new = json.dumps(",".join(filter(None, entries)), ensure_ascii=False)
        start = section.start(1) + match.start(1)
        text = text[:start] + new + text[start + len(old):]
    return text.encode("utf-8")


def replace(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as output:
        output.write(data)
    tmp = Path(output.name)
    try:
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)


def commit(root, originals, updates):
    changed = [path for path in originals if originals[path] != updates[path]]
    if not changed:
        return
    backup = root / "LS5Engine3_CodexFiles/ExportCoverage" / datetime.now().strftime("Sync_%Y%m%d_%H%M%S_%f")
    backup.mkdir(parents=True)
    for path, data in originals.items():
        if path.read_bytes() != data:
            raise ValueError(f"{path} changed during scan. Preview again.")
        (backup / path.name).write_bytes(data)
    print(f"Backup: {backup}")
    written = []
    try:
        for path in changed:
            replace(path, updates[path])
            written.append(path)
    except OSError:
        for path in written:
            replace(path, originals[path])
        raise


def digest(data):
    return hashlib.sha256(data).hexdigest()


def run(args):
    root = args.root.resolve()
    cfg = root / args.presets_cfg
    manifest_path = root / MANIFEST[6:]
    original = cfg.read_bytes()
    current = manifest_path.read_bytes()
    rules = args.rules.read_bytes()
    presets = read_presets(original.decode("utf-8-sig").replace("\r\n", "\n"))
    assignments = dict(getattr(args, "assign", None) or [])
    if assignments and not (args.preview or args.apply):
        raise ValueError("Manual assignments require --preview or --apply")
    review = {}
    additions, errors, warnings, manifest = plan(root, presets, json.loads(rules), args.godot,
                                               assignments=assignments, review=review)
    updated = render(original, presets, additions)
    encoded = (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode()
    if current.replace(b"\r\n", b"\n") == encoded:
        encoded = current
    elif b"\r\n" in current:
        encoded = encoded.replace(b"\n", b"\r\n")
    report = {
        **review, "assignments": assignments,
        "presets": len(presets), "deep_scan": bool(args.godot),
        "selections": {p["name"]: len(set(p["files"] + p["includes"]) - {""}) for p in presets},
        "source_sha256": digest(original), "rules_sha256": digest(rules),
        "manifest_sha256": digest(current), "result_sha256": digest(updated),
        "manifest_result_sha256": digest(encoded), "refresh_manifest": encoded != current,
        "additions": [dict(preset=p, field=k, path=f, reason=r) for p, k, f, r in additions],
        "errors": errors, "warnings": warnings,
    }
    for name, key, path, reason in additions:
        print(f"+ {name} {key} {path} ({reason})")
    if encoded != current:
        print("+ Refresh startup manifest")
    for issue in warnings:
        print(f"WARNING {issue}")
    for issue in errors:
        print(f"ERROR {issue}", file=sys.stderr)
    print(f"{len(presets)} presets, {len(additions)} additions, {len(warnings)} warnings, {len(errors)} errors")
    if args.preview:
        # A preview must never overwrite a project file.
        with args.preview.open("x", encoding="utf-8") as output:
            json.dump(report, output, indent=2, ensure_ascii=False)
            output.write("\n")
    if errors:
        return 1
    if args.apply:
        if cfg.resolve() != root / "export_presets.cfg" and encoded != current:
            raise ValueError("A separate preset copy cannot refresh the live startup manifest. Use an isolated root.")
        if json.loads(args.apply.read_bytes()) != report:
            raise ValueError("Preview is stale or modified. Generate a new preview.")
        if updated != original:
            proposed = read_presets(updated.decode("utf-8-sig").replace("\r\n", "\n"))
            remaining, failures, _, resolved = plan(root, proposed, json.loads(rules))
            if remaining or failures or resolved != manifest:
                raise ValueError(f"Proposed lists did not converge: {remaining} {failures}")
        commit(root, {cfg: original, manifest_path: current}, {cfg: updated, manifest_path: encoded})
    elif not args.preview and (additions or encoded != current):
        print("Review pending changes in Godot under Project > Tools > Export Manager.", file=sys.stderr)
        return 1
    return 0


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--root", type=Path, default=HERE.parents[1])
    cli.add_argument("--presets-cfg", type=Path, default=Path("export_presets.cfg"))
    cli.add_argument("--rules", type=Path, default=HERE / "export_ownership.json")
    cli.add_argument("--godot", help="Godot console executable for dependency traversal")
    cli.add_argument("--assign", nargs=2, action="append", metavar=("RESOURCE", "PACK"),
                     help="Stage an explicit resource assignment with a preview or apply")
    mode = cli.add_mutually_exclusive_group()
    mode.add_argument("--preview", type=Path, help="Write a new JSON change plan")
    mode.add_argument("--apply", type=Path, help="Recheck and apply an unchanged plan")
    try:
        return run(cli.parse_args())
    except (OSError, ValueError, SyntaxError, KeyError, subprocess.CalledProcessError) as error:
        print(f"Export validation failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
