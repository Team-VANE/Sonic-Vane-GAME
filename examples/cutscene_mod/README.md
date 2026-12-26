# Lookout Relay

Lookout Relay is a data-only Sonic Vane level mod. It uses the game's cutscene and dialogue scripts with its own level, sequence, and dialogue resources. The live player walks to the Lookout, waits for Interact during the conversation, and gets an optional buddy reply or a solo sendoff.

## Install and play

Place `lookout_relay.pck` and `lookout_relay.pck.manifest.json` together under the distribution's `Data/Mods` directory. The next launch lists **Lookout Relay** in Level Select. Walk straight from the spawn toward the Lookout to enter the cutscene trigger. Tap and release **Interact** to advance, or hold **Interact** to skip.

## Build from source

Run from the Godot project root and supply an absolute output directory.

```sh
godot --headless --path . --script res://examples/cutscene_mod/pack.gd -- <output-directory>
```

Open `LookoutRelay.tscn` and choose **RelayCutscene** in the Cutscene Director to edit the sequence. The packer places the level document at `res://LS5Framework/Scenes/Levels/LVL_LookoutRelay.tres` inside the pack so Level Select can discover it. The remaining files keep their project-relative resource paths.

The example packer stages text scenes and resources. Use a Godot export preset if you add assets that require importing, such as GLB models or audio. Declare any additional shared pack dependencies in the manifest.
