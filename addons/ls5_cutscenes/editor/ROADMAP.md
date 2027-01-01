# Cutscene Director roadmap

Keep this order until revised together. Check this list before planning further Director work.

1. [x] Camera motion paths with editable cubic Bézier handles.
2. [x] Deterministic cinematic movement.
3. [x] Player and actor paths, jumps and flight.
4. [x] Static ground attachment and ledge drops.
5. [x] Dynamic attachment, parenting and gameplay handoff.
6. [x] Continuous interpolation and momentum across adjoining clips.
7. [ ] Animation-driven movement and cinematic abilities.
8. [x] Multi-selection and group editing. Add box selection, Shift/Ctrl selection, group moves, duplication and deletion.
9. [x] Camera targeting. Track actors, markers and world points with adjustable offsets and tracking strength.
10. [x] Timeline navigation. Add cursor-centered Ctrl+wheel zoom, middle-drag panning, frame stepping and loop regions.
11. [ ] Smoothing presets. Add Linear, Smooth, Cinematic and custom curves plus a maximum smoothing shortcut.

## Camera targeting

Select a camera clip and set Camera target to Actor, Marker or World point. Actor accepts player, buddy and bound actor roles, including moving platforms. Marker follows a scene binding independently of the shot’s own pose marker. Target offset uses the subject’s local axes. World point uses absolute coordinates.

Tracking strength mixes the authored rotation with the aimed view. Track in and Track out fade that weight over a timed clip. Zero Track out keeps following until the next shot. A cut starts tracking immediately. Edit Shot changes the underlying pose. Staging View draws a green guide from the selected endpoint to the target at the playhead. Missing preview targets retain the authored rotation. Validate checks scene bindings.

## Timeline editing

- Drag empty track space to box-select. Shift adds, Ctrl toggles a clip and Ctrl+A selects all. Click empty space to clear and seek. The gold outline marks the active clip for inspector, trim and easing edits.
- Drag a selected clip to move the group. Ctrl+D duplicates the group with unique IDs and extends the sequence when needed. Delete removes the selection. Each group edit takes one undo. Esc cancels a drag.
- Scrub on the ruler. Ctrl+wheel zooms around the pointer. Middle-drag pans. Left and Right step one frame at 30 fps with timeline focus.
- Loop plays the selection span or the whole sequence. Shift-drag the ruler to set a custom range. Switch Loop off to clear it. Loop regions are preview-only.

## Camera paths

Select a camera clip with a positive duration. In Staging View, press R for Path and F to frame the curve. Drag the departure or arrival diamond in the view plane. Orbit to edit depth. Ctrl temporarily inverts snapping and Esc cancels the drag.

Each clip owns the path into its destination. The path starts at the previous camera pose or the scene camera for the first move. Hard cuts establish a new start without drawing a connecting path.

The inspector stores signed handle displacements in director space from the one-third and two-thirds points of the straight segment. Straighten path resets both offsets. Ease in and ease out control progress along the curve. Shot rotation and FOV retain their own endpoints.

## Edit Shot

In Shot Camera, select a camera clip and choose Edit Shot. The view moves to its destination, including any moving reference. Right-drag to look, middle-drag to pan and scroll to dolly. WASD flies along the camera axes, Q/E moves down/up and Z/X rolls. Hold Shift for speed or Ctrl for precision. Click the viewport to restore keyboard focus.

Apply or Enter writes the pose as one undoable change in the clip’s reference space. Cancel or Esc discards it. Seeking, playing or changing views also discards the temporary pose. The lens and path handles are unchanged.

## Continuous interpolation

Set Momentum blend on the incoming camera, player or actor move. Try 0.35 seconds for a turn. The turquoise strip shows the requested interval, limited by clip length. Zero leaves the existing path and attachment carry rules in place.

Two timed clips must touch on the same channel. The incoming clip matches the previous velocity and turn rate, then rejoins its own eased Bézier path. Camera clips with an FOV override also match zoom speed. The shared endpoint and final destination stay fixed. Longer blends can travel farther outside the original curve. Check the sampled path in Staging View.

A cut, gap, gameplay traversal or snapped attachment breaks continuity. Use Keep world pose on entry for a continuous attachment. Momentum blend takes precedence over the preceding attachment’s velocity switches and uses the full sampled motion. Grounded moves still project onto collision. Ease out on the previous clip slows the incoming motion.

## Cinematic movement foundation

New player movement clips use Cinematic. Choose Gameplay in the clip inspector for live traversal. The label above the viewport follows the playhead. Gameplay preview approximates route progress, jump height and timing. Physics, attachment and arrival checks run in game.

Cinematic player and actor moves share the camera path tools. Choose Move, Jump or Flight, set a duration, then use R and F to edit the path. Jump height is measured above the straight path at its midpoint before handle edits. World up is the default. Use takeoff up for a rotated starting surface. Reset handles restores the base arc.

A gameplay clip keeps control until the next cinematic move. That move starts at the authored traversal target, so a live arrival within the acceptance radius can cause a small correction. A zero-duration cinematic clip sets an explicit pose. Skippable gameplay traversal requires a safe skip pose. When the final mode is cinematic, skipping uses the final authored pose.

The foundation covers pose paths and timing. Obstacle avoidance remains future work.

## Ground attachment

On a cinematic Move, enable Attach to ground. Clearance is the root height along the probe axis. Reach limits the height change between samples. World up is the default. Probe along starting up uses the initial pose as a fixed reference. Static surfaces steeper than 60 degrees from that reference and No Player Alignment surfaces are ignored. Refresh the preview after editing collision.

Move follows the ground and holds its last height when support disappears. Missing contact is flagged in the preview and staging view. Use a Drop to walk off a ledge with a downward arc, or a Jump to add upward lift. Ground landing projects the endpoint only. Flight ignores attachment. Neither airborne path checks obstacles.

VaneTest includes Ground Attachment beside Cutscene Traversal. The course demonstrates slope alignment, a 2.4 m drop and a jump over a hurdle.

## Dynamic attachment

Reference space is set per camera, cinematic player or actor move. Director uses the original marker or director transform. World uses absolute scene coordinates. Node paths are relative to the Director. Actor accepts a bound role or player for the cinematic player marker. Bone uses a Skeleton3D and a bone name. Path uses start and end distances on a Path3D. Static surface projection remains available on free cinematic movement.

Animate platforms with actor blocking clips. The Director resolves parent tracks first, including ancestors of a selected child. Circular dependencies are rejected. An optional reference AnimationPlayer and clip supply position and rotation samples starting at sequence time zero, including bone tracks. This reads the source animation without playing its events. Targets moved by external scripts or live physics have no scrub history. Use authored tracks for reproducible motion.

Keep world pose on entry starts at the previous pose and interpolates to the local offset. Match starting offset copies that relative position and facing for a fixed ride. Disable Keep world pose to snap to the offset. Inherit position and rotation independently. Attach and detach blends interpolate between the free trajectory and the moving frame.

Inherit parent velocity includes motion around a rotating pivot. Keep relative momentum adds motion within the parent frame. Both affect the departure tangent of an immediately following timed clip while preserving its destination. A hold breaks the carry.

## Gameplay handoff

The Sequence inspector sets exit velocity, contact and camera return time. Completion and skip use the same final cinematic pose. The default exit stops movement and preserves contact. Gameplay inherits yaw and pitch from the final shot within rig limits. Roll levels to gameplay up as position and framing blend to the live gameplay camera over 0.45 seconds by default. The lens follows speed changes and accounts for viewport aspect ratio. Zero seconds keeps the inherited aim and switches lenses immediately. Cinematic velocity uses the final timeline derivative, so finish the move at the end of the timeline to exit at speed. Parent velocity requires an attached final clip. Custom launch uses director axes in metres per second. Grounded projects velocity onto the final pose plane. Airborne allows vertical launch. Gameplay traversal keeps its own release rules.

VaneTest places Dynamic Attachment at (54, 0, 22), next to Ground Attachment and Cutscene Traversal. The shuttle carries the player into a jump, the turntable rotates the player and camera, and the runway releases control at 6.25 m/s with a 0.45 s camera return.
