# Chaos Overdrive

3D horde-survival roguelite in Godot 4.8 (GDScript). Signature hook: kills drop scrap that piles
up into terrain ("the Pile") that weapons build, eat or reshape.

## Facts
- Godot: `C:\Godot\Godot_v4.8-stable_win64.exe`. Git: `C:\Program Files\Git\cmd\git.exe`.
- Check for errors: `Godot --headless --path . --quit-after 120 --log-file <file>`.
- Screenshot frames: `Godot --path . --write-movie <dir>\shot.png --fixed-fps 30 --quit-after 20`.
- Remote: https://github.com/jrkz/chaos_overdrive
- Export Windows build: `Godot --headless --path . --export-release "Windows Desktop" builds/windows/ChaosOverdrive.exe`
  (templates live in `C:\Godot\templates`, set in export_presets.cfg; builds/ is gitignored).
- Sounds are generated: edit recipes in `tools/generate_sfx.gd`, run it with `-s`, then `--import`.

## Status
- Prototype steps 1–7 done: movement, horde (normal/elite/boss), blaster, scrap pile, slopes,
  health, XP + 12 upgrades, Scrap Cannon + Shovel Slam (walls), flow-field routing,
  RunDirector (difficulty ramp, elite waves, boss at 8:00), victory/defeat screens.
- Debug keys: F3 overlay, F4 +100 enemies, F6 skip to boss.
- Test scripts run with `Godot --path . -s <script.gd>` (SceneTree scripts that load main.tscn).

## Rules
- Owner is a beginner with $0 budget: art is code-made primitives or CC0 (Kenney); explain changes plainly.
- Prototype steps, in order: movement → enemies (data arrays + MultiMesh, not one node each)
  → weapon + scrap pile → enemies on pile → XP/level-up → pile weapons → timer/death.
- Player and enemies are not physics bodies; height comes from sampling the pile grid.
- Input actions are registered in `scripts/core/game_input.gd` only.
- Build only what the current step needs.
