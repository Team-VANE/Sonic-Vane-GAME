# Sonic Vane level authoring with Blender

This guide covers the **Sonic Vane Placements 0.48.0** extension, the Blender-to-Godot workflow, and the 37 placement types in the current catalog. The workflow has been exercised with Blender 5.3 and Godot 4.7. Use the placement catalog bundled with the game project you are testing.

- [Quick start](#quick-start)
- [Choose where to author a behavior](#choose-where-to-author-a-behavior)
- [Export from Blender](#export-from-blender)
- [Import and test in Godot](#import-and-test-in-godot)
- [Placement reference](#placement-reference)
- [Worked examples](#worked-examples)
- [Package and troubleshoot](#package-and-troubleshoot)

## Quick start

1. In Blender, open **Edit → Preferences → Get Extensions**. Use the top-right menu’s **Install from Disk** command and select the distributed Sonic Vane Placements ZIP. Enable it under **Add-ons** if necessary. [Blender extension installation](https://docs.blender.org/manual/en/4.5/editors/preferences/extensions.html#installing-extensions)
2. In **Scene Properties → Sonic Vane Placements**, enter a **Level ID**, for example `harbor_test`. Start it with a lowercase letter and use lowercase letters, digits, and underscores. Keep Blender’s unit scale at **1.0**.
3. Click **Register Asset Library**. In an **Asset Browser**, choose the **Sonic Vane** library, then expand the **Sonic VANE** catalog. Choose an **Append** import method to make drops editable in the level file. **References** contains authoring aids such as the player sizing reference.
4. Drag a **Player Spawn**, a **Spring**, and a **Ring** into the 3D View in Object Mode. The add-on marks palette drops, assigns their placement UUIDs, and puts them in **Sonic Vane Gameplay**. The spawn’s facing arrow and the spring model help with orientation.
5. Select a placement and open **Object Properties → Sonic Vane Placement**. Its **Type** controls the settings shown. For custom Blender objects, select the intended type there and assign a UUID. Use a Bézier curve for spline placements.
6. Export the track as `harbor_track.glb` and the placements as `harbor_test.placements.json`. In Godot, instance the imported track in a playable wrapper named `harbor_test.tscn`, verify its collision, and run the wrapper with **F6**. For Level Select, add a matching `LVL_*.tres` as described below.

### Editing and duplicating

- Move or rotate the placement in Blender. Use its dedicated **Size**, **Dimensions**, **Width**, or path settings where available. The sidecar exports position and rotation, with Blender Z-up converted to Godot Y-up. It has no general object-scale field. Edit a generated child box’s scale when the panel exposes it as **Dimensions**.
- Select and move child markers such as a spring target, checkpoint respawn point, or camera point to edit their local offsets. The relevant enable or mode setting controls which markers appear and export.
- Keep a placement’s UUID when moving, renaming, or retuning it. Duplicated placements receive new identities automatically when Blender detects the new objects. Use **Assign Missing UUIDs** for older objects and **Find and Replace Duplicate UUIDs** to repair collisions. **Assign New UUID** gives the active placement a new identity.
- To share settings, select the destinations first and the source last. Click **Copy Settings to Selected**. It copies settings, variants, and local marker offsets to selected objects of the same type. Each destination keeps its UUID, position, and links to the level. Rail designers can also use **Copy Appearance to Selected Rails**.
- Under **Presentation**, **Invisible** hides the spawned object’s visuals, and **Inaudible** mutes its own sound. Its gameplay remains active. Use the object’s **Active** or **Enabled** setting where available to control gameplay.
- Set the level’s default ring or enemy variant under **Scene Properties**. Use a placement’s **Variant** selector for an exception. Choose variants the runtime catalog knows about.

## Choose where to author a behavior

| What you want | Where to author it | How it works |
| --- | --- | --- |
| A spring, ring, enemy, camera trigger, or other reusable gameplay scene | Blender placement **Type** and its settings | The JSON records the placement’s UUID, type, transform, and overrides. Vane instantiates the matching Godot scene when the level loads. The Blender model is the viewport preview. |
| A behavior on an existing piece of solid track | **Surface Behavior → Apply To → Track Targets** | The placement references one or more meshes. The GLB carries a target ID on each mesh, and Vane applies the selected behavior to its imported collision. Use this for icy traction, adhesion, or forced rolling on contact with that surface. |
| A gameplay rule within an area | A **Surface Behavior** in volume mode, or a specialized volume such as **Hurt Volume** | The JSON spawns a filled trigger with dimensions you author. Occupancy controls continuous effects, and entry triggers effects such as damage. |
| A small collision rule embedded directly in a Godot scene or imported mesh name | Godot collider metadata such as `surface_ice`, or supported import tags such as `_ice` | The collider carries the rule. For an Area3D using metadata, use the framework’s trigger template so the area registers its behavior. |
| A scene-specific object or script outside the Blender palette | A scene instance in the Godot level wrapper | Set its Inspector fields and node references in the wrapper. The wrapper survives a geometry reimport and ships with its level or mod pack. |

The placement UUID identifies a spawned gameplay instance. The track target ID, `vane_surface_target_id`, links a modifier to imported collision geometry. A Surface Behavior in **Track Targets** mode needs both its own placement record and the target ID on each exported track mesh. In **Volume** mode, the modifier supplies its own trigger dimensions. For example, link an icy floor as a target surface to change traction on contact, or place a rolling volume over a route to force rolling throughout that space.

On a Surface Behavior, an **Inherit** choice defers that setting to existing behavior. Use explicit overrides for the traits you need and set the priority deliberately when modifiers overlap. **Ice** needs a supporting solid surface. **Force Cling** still needs a nearby eligible wall and a character with the relevant ability. **Visibility** on a target modifier affects its linked meshes. The placement’s own **Presentation** toggles apply to the spawned placement. [Surface trait examples](../Objects/Surface/Examples/README.md) · [Metadata examples](../Objects/MetadataExamples/README.md) · [Collision import tags](../../addons/ls5_surface_attach_import/README.md)

## Export from Blender

### 1. Export the track GLB

1. In Object Mode, select track meshes, visual decorations, and any meshes designated for collision. Use the glTF exporter’s **Selected Objects** option or restrict the export to dedicated geometry collections. Keep the **Sonic Vane Gameplay** preview objects, guide helpers, and sizing references outside the geometry selection. Select ordinary track meshes linked to Surface Behaviors as part of the track.
2. Use **File → Export → glTF 2.0**, choose **glTF Binary (.glb)**, and enable **Include → Custom Properties**. This preserves the track target IDs. For the standard coordinate conversion, use the exporter’s **+Y Up** setting.
3. Export to the level’s Godot folder. Where you rely on evaluated geometry, verify the resulting mesh, UVs, materials, and transforms in Godot. For a generated rail visual, use a separate evaluated mesh copy and select that copy for the GLB. Leave the gameplay rail curve in the placement scene for the JSON.
4. Provide level collision. In Godot you can configure physics per mesh in the GLB’s **Advanced Import Settings**. With Vane’s surface import plug-in enabled, a name such as `Deck_GENCOL` tells the importer to enable **Generate Physics** for that mesh. Keep details such as railing trim out of the collision if they should be purely visual. [Godot glTF import](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes/available_formats.html) · [Vane surface import rules](../../addons/ls5_surface_attach_import/README.md)

For a GLB with native material animation, the tested export recipe uses **Active actions merged**, **Animation Pointer**, and **Custom Properties**. The sample combines UV scrolling and emissive animation into one clip. A merged name ending in `-loop` imports as a looping animation. Set the imported animation to autoplay in a Godot wrapper if the material should animate on entry. The merged setting also combines other active actions in that export, so check files with independently controlled animations.

### 2. Export the placement JSON

1. With the intended Blender **scene** active, confirm **Level ID** and repair any UUID issues.
2. Use **Scene Properties → Sonic Vane Placements → Export Placements**, or **File → Export → Sonic Vane Placements (.json)**. The operator exports marked placements in the **current scene**. The selection used for GLB export has no effect on the JSON selection. Set **Type** to **None**, remove a placement, or move it to another Blender scene when it should be omitted.
3. Write `harbor_test.placements.json` beside the **playable wrapper** `harbor_test.tscn` for automatic discovery. The GLB can have a different filename. When using an explicit **Placements File** in the level document, use the exact `res://` path. The export dialog normalizes the suffix to `.placements.json`.
4. Check the exported count and resolve validation errors. Keep the unmodified Blender source as the authoring master. Re-export the JSON after gameplay changes; re-export the GLB after geometry, material, collision-target, or other imported-data changes.

## Import and test in Godot

1. Open the Vane project. Place the GLB and JSON under the project’s level folder, then let the editor finish importing the GLB.
2. Open or create a playable `.tscn` wrapper with a **Node3D** root. Instance the GLB below the root. Keep geometry and placements aligned by leaving the imported track at the same origin, rotation, and scale used in Blender. The [VaneTest scene](../Scenes/Levels/VaneTest/test_level.tscn) shows a wrapper with separate geometry, objects, and an environment system.
3. Check physics shapes and layers in the imported track. Instance an **EnvironmentWeatherSystem** when the level uses authored sky, time, or weather settings. Keep Godot-authored objects, cameras, and special scripts in the wrapper. Use one authoring source per gameplay instance to avoid spawning a second copy from the sidecar.
4. Provide a **Player Spawn** in the sidecar or a native **SpawnPoint** in the wrapper. Run the wrapper with **F6** for a quick test. Vane’s level loader materializes the objects under **LevelPlacements** when it loads the level. Use the running game or the Remote scene tree to inspect the generated nodes.
5. For **Level Select**, create `LVL_HarborTest.tres` under `res://LS5Framework/Scenes/Levels/`. Use a `LevelDoc` resource. Set **Level Name** and **Level ID**, point **Scene** to `res://LS5Framework/Scenes/Main.tscn`, and set **Level Scene** to your wrapper. Leave **Placements File** empty to use the adjacent same-name JSON, or set it explicitly for a different name or folder. The JSON Level ID must match a registered level’s ID. [LevelDoc reference](LevelDocs.md)

Moving an existing Blender placement and re-exporting updates its authored transform on the next level load. When iterating, reload the level or restart the running scene to test the new data. Changes in the Remote tree are good for debugging; make lasting edits in the Blender source or on Godot-authored instances.

## Placement reference

Start with the corresponding Asset Browser entry where available. Use the placement panel to tune the options below. Values behind enable checkboxes and mode selectors appear when the corresponding feature is relevant.

### Traversal and physics

| Placement | How to place and tune it |
| --- | --- |
| **Spring** | Place the base where the player will touch it and aim its local launch axis. Tune **Strength**, momentum handling, and movement or action locks. Enable **Use Trajectory Target** and move **Target Offset** to aim at a point. **Follow Arc** adds a guided arc with its own height, speed, up direction, and input-cancel setting. The **Dash Ring** palette asset uses the same placement type with a different **Spring Variant**. |
| **Dash Panel** | Place flat on the travel surface and check the direction guide. Choose the **Launch Axis**, tune **Strength**, and set **Size** so the player will hit the trigger. Use **Additive Launch**, the lock settings, and **Override Player Max Speed** to control what happens after activation. **Dynamic Object Layers** controls which physics props can use it. |
| **Ramp** | Line up the entrance with the approach. Set **Size**, forward and up speeds, and **Launch Direction**. Use hold times to sustain launch components and **Additive Launch** to combine with incoming movement. Test at low and high approach speeds. |
| **Rail** | Edit a single Bézier spline in Edit Mode. Use tilt and the **Rail Up** guide for banking, **Rider Height** for separation from the guide, and **Path Interval** for runtime samples. Set reverse travel, jump exit, minimum or locked grind speed, and gravity scale. **Rail Variant** and **Rail Appearance** select the preview cross section, width, height, and finish. |
| **Rail Booster** | Select its **Rail** from the same Blender scene, then set **Rail Position** as a percentage along the spline. Choose the boost mode and speed. Enable **Reverse Direction** for the opposite sense and check **Show Direction** against the rail’s **Allow Reverse** setting. |
| **Vault Bar** | Orient the bar across the approach and tune **Bar Length**, **Bar Radius**, and **Grab Radius**. Set the swing direction, spin count, and speed. Position **Launch Aim Origin** and **Launch Target**, with a separate opposite target if needed. Use **Vertical Arc** for a curved launch and tune its height and up direction. |
| **Fan** | Aim the local up axis along the desired airflow or use the player’s gravity up. Set **Column Radius**, **Column Height**, **Float Speed**, and fall catch strength. Mesh **Size** is separate from the airflow dimensions. **Manual Blade Speed** overrides the default rotation driven by float speed. Use **Lift Switch Balls** when the puzzle calls for lifting a loose ball. |
| **Switch** | Place the base and decide whether the ball **Starts Connected**. For an empty base, use **Spawn Loose Ball** and move **Loose Ball Spawn**, or disable it and place a separate Switch Ball. Tune **Loose Ball Capture Radius** and select **Latched**, **Timed**, or **Toggle**. A timed switch can hold the countdown while pressed. Use **Add Activation Target** and pick a supported receiver in this scene. |
| **Switch Ball** | Place a loose ball with room to roll toward an empty base. Use a separate placement when the puzzle needs its own starting point. A carried ball can be aimed at an empty base; rolling and dropped balls can also dock. |
| **Bumper** | Position at the expected contact point. Choose the launch mode or specified local direction, then tune minimum and maximum impulse, tangential velocity, and rehit cooldown. Spin, flash, and bounce settings tune its feedback. |
| **Flipper** | Choose **Side**, orient it into the playfield, and test with that side’s input binding. Tune strike and return speed, stroke angle, input range, and launch assist. Check both sides of a pair in the pinball approach you intend to use. |
| **Homing Target** | Put the target at the actual point you want the player to reach. Set its homing range, pop-up speed, pass-through policy, and optional magnetism overrides. Enable **Targetable by Thrown Props** if the target should also accept aiming from carry throws. |

### Collectibles, races, and progression

| Placement | How to place and tune it |
| --- | --- |
| **Ring** | Put it at the pickup position. Set its variant, value, respawn delay, and Light Speed Dash eligibility. **Terrain Warp** snaps it to suitable collision below it; configure the height and terrain layers. |
| **Ring Trail** | Edit one Bézier spline through the pickup route. Set **Ring Spacing**, respawn, and optional Terrain Warp. The level ring variant can supply the default, and the trail can select its own variant. |
| **Item Monitor** | Pick the **Grounded**, **Floating**, or **Balloon** style, then set **Reward**, ring count if applicable, size, and respawn. Check **Break on Contact** and **Homing Target** for the intended interaction. Balloon rewards appear in the HUD. |
| **Checkpoint** | Align the gate across the route. Tune the base **Width** and **Trigger** dimensions, or use **Match Post Spacing**. Position the respawn marker, set its facing and speed, and test from both travel directions. |
| **Player Spawn** | Set the start position and use the model or arrow to check facing. Higher **Spawn Priority** wins when choosing a default spawn. Use ground snap, search distance, and clearance when required. Test the entry point in F6 and Level Select. |
| **Teleporter Entrance** | Place at the approach and set its trigger radius, rehit cooldown, and one-shot behavior. For **This Level**, choose a **Teleporter Exit** in the same scene. For **Other Level**, enter its registered Level ID and optional exit UUID; a blank exit UUID uses that level’s spawn. Tune exit offset, velocity retention, and exit rotation. |
| **Teleporter Exit** | Place and orient it at the landing point. Tune ground snap, search distance, and clearance. Keep space around the exit for the arriving player and any retained velocity. |
| **Race Start** | Align it with the starting line, choose a race type, and give multiple races distinct IDs of one to eight letters or digits. Link its **Finish Goal** where appropriate. Tune countdown, control lock, and offline or online interaction. Set the add-on’s **Godot Project Folder** before browsing for **Race Music**. The selected track is a `res://` resource and must ship in a mounted pack. |
| **Goal Ring** | Place its trigger where the finish should register. Link **Race Start** for an explicit race relationship. Adjust the goal pose and optional camera, FOV, ground snap, and results delay. Check the stop pose in the level at game speed. |
| **Emerald Shard** | Place on the intended collection route and link it to a **Collection Race** start when used as a race pickup. Tune pickup radius, count eligibility, spin, and the homing-in feedback. |

### Spline, camera, gravity, and hazards

| Placement | How to place and tune it |
| --- | --- |
| **Automation Spline** | Edit one Bézier route, choose a preset and direction, then choose an activation mode. **Occupancy Volume** uses overlap; **Endpoint Planes** and **Gate Volume Crossings** use crossings; **Script Only** requires a game event. Use **Follow Spline** for generated triggers or edit child boxes in **Custom Boxes**. Tune capture distance, steering, input restrictions, and transitions. Use **Add Junction** to link another route and **Add Progress Event** to give event code an ID to listen for. Closed routes use Occupancy or Script Only. |
| **Camera Constraint** | Fit the **Occupancy** box or edit the **Entry Gate**. For a latched gate shot, author an exit gate, lifetime, distance release, or a scripted release. Turn on the relevant overrides for position, aim, and FOV. **Path Camera** adds a child Bézier path to edit. Tune priority, axis limits, influence falloff, and blends after position and release are working. |
| **Planetary Gravity** | Place the origin at the field’s center. Set its influence radius, strength, falloff, and affected bodies. Use **Field Only** for gravity without a planet surface preview. For a solid planet, tune surface radius and raycast settings to match the actual collision. |
| **Gravity Modifier** | Size the trigger and choose a nonzero **Gravity Up** direction. **Use Local Direction** rotates that direction with the placement. Tune multiplier, priority, planetary blending, and optional duration. Check follower layers and the clear-on-death or respawn settings. |
| **Enemy** | Choose the level default or a variant such as **Rhino Tank** or **GUN Beetle**. Position it on suitable ground or in the intended flight space and orient it along its initial route. Tune the enabled components for perception, movement, brain, health, contact, attack, and respawn. Disable **Projectile Attack** for enemies that should keep their other behaviors without firing. |
| **Spike Strip** | Align the spikes with the danger area and set size. Choose starting pose, **Stay Up**, damage, and the timing of raise and retract. **Hide Base Plate** and **Disable Base Collision** control the two aspects of the base independently. |
| **Spike Ball** | Place the hazard and choose its movement mode. Set collision radius, contact damage, and damage margin. Tune drop and rise timing for crash-down movement, or use mass, bounce, damping, and gravity settings for a physical ball. |
| **Hurt Volume** | Fit **Dimensions** to the intended damage region, then test entry from likely approach angles. Use a Surface Behavior’s damage override if you need to configure damage alongside other surface or volume traits. |
| **Death Plane** | Put its box below the fall route or over the intended pit. Tune delay, player input and camera restrictions, and the fade if needed. Leave enough depth to catch fast falls. |

### Surfaces, weather, and water

| Placement | How to place and tune it |
| --- | --- |
| **Surface Behavior** | Choose **Track Targets** for existing track collision or **Volume** for an overlap region. Use the relevant movement, attachment, hazard, and visibility settings. In target mode assign meshes as shown below. In volume mode use **Volume Dimensions**. |
| **Adventure Water Volume** | Pick a shape, size the water region, and align **Surface Offset** with its visible waterline. Choose visible and runnable surface behavior, then tune waves, refraction, depth, buoyancy, and current. Test both crossing the surface and being submerged. |
| **Rain Occluder** | Fit **Cover Dimensions** around overhead rain cover. Use **Add Box** for additional pieces, then edit each box’s center, rotation, and dimensions. |
| **Rain Shelter** | Fit **Interior Dimensions** to a room or tunnel where the player should be sheltered. Use additional boxes where the interior bends. A shelter describes interior occupancy; an occluder describes cover. |
| **Carryable Respawn Volume** | Cover the region where a lost prop should return to its spawn. Check **Carryable Layers** against the object being tested. Use **Add Box** to cover separated regions and set **One Shot** when a single activation is intended. |
| **Environment Transition** | Place a trigger where time, weather, or sky should change and enable at least one override. Set its target values and blend times, then test each approach. It runs in offline play. If the level limits weather presets, pick one in its allowed list. Use **Add Box** for an irregular transition region. |

To set the whole level’s starting environment, open **Scene Properties → Sonic Vane Placements → Environment**. Check the overrides you intend to export, such as **Sky Profile**, **Starting Hour**, or **Starting Weather**. Unchecked settings use Godot’s authored values. Hours are decimal, so `6.5` means 06:30. Persistent time and weather channels let levels share state. The 3D View’s **Sonic Vane → Environment Preview** tab previews the selected hour and weather in Blender. The game uses the settings you checked for export. [Environment Weather System](EnvironmentWeatherSystem.md)

## Worked examples

### Make one section of track icy

1. Drop **Surface Behavior** and set **Apply To** to **Track Targets**. Set **Ice** to enabled.
2. In Object Mode select the ordinary track mesh or meshes, then select the modifier last so it is active. Click **Add Selected Track Meshes**. The operator gives the selected track meshes their target IDs.
3. Export the geometry with those meshes selected and **Custom Properties** enabled. Export the placement JSON, then confirm that the imported track has usable collision and test traction on the marked segment and the adjoining section.
4. To make a separate rolling zone nearby, add another **Surface Behavior**, choose **Volume**, set its dimensions, and enable forced rolling. Test entry and exit independently of the ice surface.

### Turn a mesh edge into a rail and add a booster

1. In mesh Edit Mode, select a single connected edge chain and use **F3 → Convert Edge to Rail**. Use **Smooth Bends** if you want automatic handles, **Reverse Direction** to choose the start end, and **Rider Offset** to move the rider’s path away from the edge.
2. Edit the new spline and check the rail guides and tilt. Add a **Rail Booster**, link it to your rail, then choose its position percentage and direction.
3. Include the visible rail in the GLB and the rail curve and booster in the JSON. Test that the rail visual follows the ridden path and that the booster fires while approaching from the intended direction.

### Wire a timed switch to a fan

1. Place a **Fan** and turn off **Active at Start**. Place a **Switch** and choose **Timed**. Set a short **Timer Duration** for the first test.
2. Add the fan under the switch’s **Activation Targets**. The Blender palette currently exposes fans as switch receivers. Leave **Hold Timer While Pressed** enabled if the countdown should pause until the player moves off.
3. Dock or press the ball, check that the fan starts, and verify that it stops after expiry. Try a second switch if multiple sources should keep the same fan active.
4. For a Godot-authored **Sliding Gate** or **Floor Button**, instance its scene in the wrapper and connect the source’s **Activation Target Paths** to the receiver relative to the source. A custom receiver can expose `set_activation_source(source, enabled)`. Mod scenes carry these connections with their own authored nodes. [Switch and fan example](../Objects/Switch/SwitchFanExample.tscn) · [Floor Button scene](../Objects/FloorButton/FloorButton.tscn)

### Set up a camera shot along a guided route

1. Start with an open **Automation Spline** and a **Guided Run** preset. Extend the route past the approach and choose **Endpoint Planes** or **Occupancy Volume**. Test entry, travel, and release before adding a camera.
2. Add a **Camera Constraint**, choose **Occupancy**, and size the box to the section you want to frame. Turn on **Override Position**, choose **Fixed Camera**, and move the **Camera Point** marker. Enable **Override Aim** if the shot needs its own aim rule.
3. Turn on **Override FOV** to author a lens change. Tune the entry and exit blends and watch where the normal camera resumes. For a shot that stays active after crossing a gate, switch to **Entry Gate** and place a separate **Exit Gate** or enable another release condition.
4. Try entering at speed, reversing out, and re-entering. If the route or shot never releases, check the runtime activation mode, generated gates, and release conditions. [Automation Splines](AutomationSplines.md)

## Package and troubleshoot

For a standalone level pack, select the playable wrapper and `LVL_*.tres` in the Godot export preset. Include the placement JSON through **Filters to export non-resource files** using its `res://` path. Include the level’s custom assets and any dynamically loaded files such as race music in the appropriate mounted pack. The shared placement catalog and stock gameplay scenes are in the **Objects pack**. Preserve the runtime resource paths when distributing packs. Test your level with the base game and the dependencies you expect users to have installed. [Content pack layout and manifests](ContentPacks.md)

| Symptom | What to check |
| --- | --- |
| GLB appears, placements are missing | Run the playable wrapper through Vane. Check the sidecar basename or the explicit **Placements File**, the registered Level ID, and the export count. In a packaged build, verify the raw JSON and Objects pack are present. |
| F6 opens a scene without a player | Run the wrapper instead of the raw imported GLB. Provide a native SpawnPoint or a Player Spawn in the sidecar. Check the JSON association and spawn priority. |
| One placed object appears twice | Look for a palette preview included in the GLB, a native instance in the wrapper, or a second marked Blender object. Check the Remote scene tree to see where each copy came from. |
| “Repeats placement UUID” or a missing linked object | Repair duplicates in Blender and re-export. Check that the linked rail, exit, fan, or race target belongs to the current scene and has a UUID. |
| Surface modifier cannot resolve a unique collider | Confirm **Custom Properties** on the track GLB, ensure the target has imported collision, and reimport. If a duplicated track mesh shares a target ID, clear `vane_surface_target_id` from the intended copy’s Blender custom properties, remove that target from the modifier, and add it again before exporting both files. |
| Placement looks out of alignment or has different sizing | Check Unit Scale 1.0 and the wrapper’s track transform. Use the dedicated size fields and local child guides. On rails, compare visual mesh, gameplay curve, tilt, and rider height. On volumes, check full dimensions and center. |
| A switch powers on and the fan never stops | Check **Active at Start**, **Activation Mode**, **Hold Timer While Pressed**, and whether another source is still claiming the fan. Verify the target reference resolves in the mounted level. |
| Editor works and the packaged level does not | Compare the installed Objects and level pack versions with your authoring checkout. Inspect game logs for the first missing resource, unknown property, or invalid link. Verify raw sidecar and dynamically loaded assets in the actual archives. |

For advanced route behavior and per-player camera control, see [Automation Splines](AutomationSplines.md). For shader, physics, or scripting work, use the Godot wrapper and the corresponding framework scene as the reference.
