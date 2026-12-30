# Method B: author the camera in Blender, play it in Roblox

Use it when acting and camera must line up exactly, for complex moves, or for many cuts. It was verified on 2026-12-18:
- a test scene with an anchor moved to (10, 5, 0) and turned 30°;
- two cameras (35 mm moving, then 50→70 mm zooming) with a marker cut at frame 31;
- baked, played in Studio at an anchor rotated 20° at (0, 400, 0).

Frames 15 and 45 matched the Blender renders to the pixel: same cube outlines, same marker positions, the cut instant.

## Scene setup in Blender

1. **Units:** 1 Blender unit = 1 stud (use the same scale for the R15 rig). Roblox (x, y, z) = Blender (−x, z, y).
2. **Anchor:** add an Empty named, for example, `CS_Anchor` where the scene's origin will be in Roblox.
   - Characters that should face the anchor's LookVector in Roblox face **−Y** of the Empty in Blender (so build or import the R15 rig facing −Y).
   - Put the R15 actors, the props and blockout geometry of the Roblox location in the same scene. Import the location as FBX/OBJ, or build boxes measured in studs.
3. **Camera data:** set the sensor fit to **Vertical** (`camera.data.sensor_fit = 'VERTICAL'`, sensor height 24).
   - Roblox keeps vertical FOV constant on every screen, so vertical fit makes Blender frame exactly like Roblox at any aspect.
   - Set the render size to the target aspect for previews (1920×794 is a 16:9 screen with 11% letterbox bars; 1920×1080 without bars).
   - Lens → vertical FOV: 24 mm 53°, 35 mm 37.8°, 50 mm 27°, 85 mm 16°. Roblox's 70° is about 17 mm.
4. **Cuts:** make one camera object per shot and bind them to timeline markers (select the camera, then Marker → Bind Camera to Markers, Ctrl+B). The baker records a cut wherever the active camera changes, and the player never blends across it.
5. **Animate:** keyframe camera location and rotation (or a Track To constraint on an Empty: constraints are baked too, since the baker reads `matrix_world`) and `lens`. Use the Graph Editor for easing. Don't key camera scale.
6. **Timing:** set the scene fps (30 is fine; the baker writes `fps`, and Roblox plays by elapsed time and interpolates between frames).

## Bake

Inside Blender (MCP `execute_blender_code`):

```python
import os
exec(open(os.path.expanduser('~/.claude/skills/cutscene/scripts/blender_camera_bake.py')).read())
bake(out='/path/Intro_Camera.luau', scene='Cutscene', anchor='CS_Anchor', start=1, end=240)
```

In the background (no window):

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b scene.blend --python ~/.claude/skills/cutscene/scripts/blender_camera_bake.py -- --anchor CS_Anchor --start 1 --end 240 --out /path/Intro_Camera.luau
```

Options:
- `--camera NAME` bakes one camera and ignores markers;
- `--step 2` bakes every 2nd frame (half the size);
- `--scale` sets studs per Blender unit when the scene isn't 1:1;
- `--json` writes JSON instead of Luau.

The output is `return { fps, fovMode = "Vertical", cuts = {frameIndex...}, frames = {{x,y,z, R00..R22, fov}, ...} }`, relative to the anchor. It is about 1 KB per 10 frames: 10 s at 30 fps is about 30 KB, well within ModuleScript limits.

## Play

1. Put the file's text in a ModuleScript (`ReplicatedStorage.Cutscenes.Intro_Camera`) with `multi_edit` (`className = "ModuleScript"`).
2. In the cutscene definition:

```lua
anchor = workspace.Cutscenes.IntroAnchor,          -- a Part placed where CS_Anchor is; its LookVector = Empty's -Y
shots = { { baked = require(script.Parent.Intro_Camera) } },
```

- The shot length is `(#frames-1)/fps`. Add `speed = 0.9` to slow it down, and events at the same seconds as the Blender frames (`frame / fps`).
- `space = "world"` skips the anchor, but only if the Blender scene uses Roblox world coordinates.
- Key shots and baked shots can follow each other in one definition.

## Acting from the same scene

- Export the R15 actors' clips from the same timeline range (see `animation.md`, section 3). Start them with `anim` events at `at = (startFrame - sceneStart) / fps`.
- Place the actor clones at the same anchor-relative CFrame as in Blender. Convert positions with p_rbx = A·p_blender, A = [[-1,0,0],[0,0,1],[0,1,0]]. For a rig standing on the Empty facing −Y, that is `anchor * CFrame.new(0, hipHeightOffset, 0)`.
- Check a few frames: render the Blender frame and screenshot Studio at the same time (play the scene with the camera fixed on that frame, as the selftest does). Compare silhouettes.

## The maths (in case it must be re-derived)

- The axis change A (Roblox ← Blender): x_r = −x_b, y_r = z_b, z_r = y_b. A is its own inverse, with det +1, so it is a proper rotation and keeps handedness.
- Both Blender and Roblox cameras look down their local −Z with +Y up, so no extra camera-axis correction is needed. M_roblox = A · (Anchor⁻¹ · M_blender), with A applied only on the left.
- Vertical FOV:
  - fit VERTICAL: 2·atan(sensor_height / 2 / lens);
  - fit HORIZONTAL: compute fov_h from sensor_width, then fov_v = 2·atan(tan(fov_h/2) / aspect);
  - fit AUTO: the sensor width applies to the larger image side.
- In Roblox, `CFrame.new(x,y,z, r00..r22)` builds each frame. Frames are lerped (position linear, rotation slerp), and the FOV is linear.

## Self-test (run it after changing the baker)

```bash
cd <scratch> && /Applications/Blender.app/Contents/MacOS/Blender -b --python ~/.claude/skills/cutscene/scripts/bake_selftest_scene.py -- $PWD/bake_test.blend
/Applications/Blender.app/Contents/MacOS/Blender -b bake_test.blend --python ~/.claude/skills/cutscene/scripts/blender_camera_bake.py -- --anchor CS_Anchor --out $PWD/BakeTest_Camera.luau
```

1. In Studio, build the same cubes relative to an anchor:
   - blue 4-stud cube at anchor-space (0, 2, 0);
   - red 1-stud cube at (−3, 0.5, 0);
   - green 1-stud cube at (0, 0.5, −3).
2. Play single frames 15 and 45 (`{ baked = { fps = 30, frames = { f, f } } }`) and compare them with `bake_test_f15.png` and `bake_test_f45.png`.
3. Expected: identical framing, and cuts `{31}`.
