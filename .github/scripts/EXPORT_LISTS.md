# Sonic Vane export lists

Run from the project root with Python 3.10 or newer. Use the same Godot version that imported the project. The editor is not required for the fast check.

## Godot editor

Open **Project → Tools → Export Manager**. A quick scan runs when the window opens. The editor looks for Python on PATH and can use a Blender installation on Windows. Set the VANE_PYTHON environment variable to a Python executable and restart Godot to override the search.

1. Select a preset to browse the files it lists. Search for a filename to see which presets contain it.
2. Choose **Full scan** to check imported dependencies. **Warnings** identify items to investigate, including unreferenced assets. **Errors** must be resolved before applying changes.
3. Inspect **Changes**. Select **Apply changes** and confirm to save the entire reviewed plan. Filtering only changes what is shown. Close the window to leave the lists untouched.
4. The manager backs up both files, saves and scans again. Restart Godot before using the built-in Export dialog to reload its cached presets. Review and commit both updated files together.

The **Backups** button opens the local recovery folder. See the recovery section below for restoration. If the menu is missing, enable Export Manager in Project Settings → Plugins.

## Assign to Pack

1. Select a loose file in **Warnings** or a level in **Levels**, then click **Assign to Pack…**. Double-clicking the row also opens the picker. To start with a destination, select the preset first and use **Choose file…**.
2. Check the resource path and destination. **All desktop platforms** covers Windows, Linux and macOS together. Selecting a level document limits the choices to level packs.
3. Click **Preview assignment**. Repeat for other files, or choose **Clear staged** to discard all manual choices and rescan. The last choice for each file is used. Existing saved assignments are preserved.
4. Inspect the complete **Changes** list, then use **Apply changes → Back up and apply**. Only this final step writes the selections.

The **Levels** tab reads the level documents in LS5Framework/Scenes/Levels. Each row shows the level name, LVL resource and existing pack. Selecting the row displays the document, playable scene and optional placement JSON. The manager checks the explicit placements_file first, then looks for a same-name .placements.json beside the scene. Godot includes ordinary dependencies such as referenced thumbnails and models automatically.

For an unassigned level, choose the document in **Levels** or its ownership error in **Errors**. Select an existing level preset. The preview lists each missing file separately, including raw JSON in the include filter. To attach extra assets to a level, select its row, open **Assign to Pack…**, and choose another file. If the required preset does not exist, create a selected-resources preset named **Level - Name** first. Use the ownership configuration for persistent folder-wide rules. Individual choices are saved in the export lists.

## Build checks

Branch pushes and pull requests run the Python tests and quick check. The release workflow checks lists before importing. The build script runs the full dependency scan and startup validation before creating any packs, including when reusing staged packs. Dry runs use the quick scan and startup validation. Missing files, pending edits or a stale startup manifest block packaging. Warnings do not block it. Builds never apply a preview.

## Check and review

The default command checks the current selections without writing project files. A nonzero exit means a required edit or an error. Warnings alone do not block the check.

```powershell
python -B .github/scripts/validate_export_lists.py
```

For a dependency scan, pass the Godot executable and a new path for the review file. The following example uses the Windows console build. The review file is created only if the path is unused.

```powershell
$validator = ".github/scripts/validate_export_lists.py"
$godot = "Godot_v4.7.2-stable_win64_console.exe"
$plan = Join-Path $env:TEMP "vane-exports-$(Get-Date -Format yyyyMMdd-HHmmss).json"
python -B $validator --godot $godot --preview $plan
Get-Content -Raw $plan
```

Review each addition, warning and the startup manifest flag. Correct ownership in export_ownership.json and generate a fresh plan if needed. To apply the reviewed changes, use the same project, presets, rules and scan mode.

```powershell
python -B $validator --godot $godot --apply $plan
python -B $validator
python -B .github/scripts/validate_startup_dependencies.py
```

For manual assignments, pass the same `--assign "res://LS5Framework/path/to/resource" "Pack name"` arguments to preview and apply. Use `desktop` for all desktop platforms. Repeat the option for additional resources.

Apply recalculates the plan and rejects discrepancies. It appends selections, adds raw file includes and refreshes the startup manifest when needed. It never removes existing selections, creates packs, changes pack output paths or edits scenes. A second scan should report no additions. The release build requires the reviewed updates to be saved first.

## Ownership

Paths in [export_ownership.json](export_ownership.json) are relative to LS5Framework. Pack names must match the editor exactly. The current presets remain the authority for manual selections. The baseline names cover 27 presets, including two empty level placeholders.

- **desktop** expands to the three platform presets. Their effective selections stay in sync. Startup references reuse the discovery code in validate_startup_dependencies.py.
- **levels** maps each pack to folders relative to Scenes/Levels. Add a new level preset in Godot, then add its name and folder here. Level documents, scenes and placement JSON must be available together. The Freeplay Hub document can point from the desktop into a mounted pack.
- **rules** uses the first matching pattern for new scripts, shaders and scenes. Level folders take precedence. Existing assignments are preserved.
- **required** adds explicit ownership, including multiple packs, for dynamically loaded files and shared resources. Use an exact path for a mandatory asset. A wildcard must match at least one file. Use **sequences** for numbered assets whose range must be complete, such as the water frames.
- **shared_levels** records intentional multi-level selections. **ignore** omits development files from automatic discovery. It does not alter Godot export filters. A required file blocked by a preset exclusion is an error.

For example, to assign an optional audio asset after confirming its use, add an entry such as `"Sounds/Events/MyEvent.ogg": ["Audio pack"]` under **required**. Use **required** for other runtime paths assembled in code. The scanner cannot infer every possible runtime string.

The optional Godot scan follows resource dependencies and reports uncovered assets for review. It does not automatically bundle every loose texture or audio file. Missing references, ambiguous level assignments and invalid exclusions require review. Renames and deletions are never inferred. Verification of the contents of built PCK files is separate.

## Recovery and tests

Before an actual write, both files are copied into a timestamped folder under LS5Engine3_CodexFiles/ExportCoverage. If the second write fails, the first is rolled back. To restore manually, close the Godot export window, preserve any newer edits, then copy the saved export_presets.cfg to the project root and PlayerStartupDependencies.json to LS5Framework/Resources/Diagnostics. Recheck both files after restoration.

Use `--presets-cfg` for a scratch preset copy. An alternate copy cannot update the live manifest. Use `--root` with an isolated project to test edits that also change startup dependencies.

```powershell
python -B -m unittest discover -s .github/scripts/tests
```
