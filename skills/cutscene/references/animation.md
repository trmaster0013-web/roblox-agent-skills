# Game animation for cutscenes

What to know about animation for cutscene acting:
- playing clips in a scene, and how a clip gets from Blender to Roblox;
- the 12 principles;
- video mocap;
- creature rigs;
- effect beats and screen feedback.

This skill includes the camera baker, not an R15 rig builder or animation exporter. Use your own rig and exporter;
section 3 lists the facts they must respect.

## Contents
1. Cutscene acting: what to animate and how it plays
2. R15 rig facts
3. Blender → Roblox: what the exporter must do
4. Authoring techniques that worked
5. The 12 principles as a checklist (with cutscene notes)
6. Video mocap
7. Creature (non-R15) rigs
8. Effect beats, screen feedback, audio sync
9. Gotchas

## 1. Cutscene acting

- **Who acts:**
  - the player's own character: `rig = "player"`;
  - a clone of the character, made in `setup()` and anchored: safest, since the real character can't wander;
  - an NPC rig in a replicated folder, or one cloned on the client.
- **What plays:** `anim` events load each clip on the rig's Animator during prepare, before the lock, and run `ContentProvider:PreloadAsync` on them. A clip that isn't preloaded starts late on first play. That was a measured bug, fixed by preloading at spawn.
- **Priority:**
  - Action (the default) beats the idle and walk;
  - Action2–4 layer on top, for example a breathing loop over a paused clip;
  - set `looped` for idles inside a scene.
- **Root motion:** avatar clips play in place; only LowerTorso can translate, for bounce. To move a character across the scene, use a `move` event (tween the anchored clone's pivot) while a walk or run clip plays. Match the ground speed to the clip so the feet don't slide.
- **Markers:** clips exported with `markers` fire `track:GetMarkerReachedSignal(name)`. In a cutscene it is usually simpler to put events at the same times, because the clip time equals the cutscene time when the speed is 1.
- **Camera and acting together:** for anything beyond a simple gesture, animate both in one Blender scene (see `blender-camera.md`). The camera then frames the real pose, and the timing matches to the frame.

## 2. R15 rig facts (verified 2026-12-12)

- Standard R15 avatars (no custom StarterCharacter): each player keeps their own avatar.
- Joints are **AnimationConstraints** (Avatar Joint Upgrade, the default for new places), not Motor6D:
  - `IsA("Motor6D")` is false;
  - `C0`, `C1`, `Part0` and `Part1` are read-only aliases;
  - `Transform` works like it does on a Motor6D.
- The engine relation: `Part1 = Part0 * C0 * Transform * C1:Inverse()`. Verified to 0.00003 studs.
- On the standard rig every C0/C1 is a pure translation.
- Axes: Roblox (x, y, z) → Blender (−x, z, y). In Blender the character faces −Y. 1 Blender unit = 1 stud.

## 3. Blender → Roblox: what the exporter must do

1. **Rig:** an armature with one bone per R15 part (HumanoidRootPart, LowerTorso, …), built from the C0/C1 offsets above.
2. **Author:** key poses first, leg IK to planted foot paths, direct upper-body rotations. Read back the *visual* pose, so constraints are included.
3. **Export:** sample each frame, convert to Roblox Pose CFrames (axes above) and build a `KeyframeSequence`. The Pose tree must be HumanoidRootPart > LowerTorso > …, and the last keyframe must be named `End`.
4. **Preview in Studio (no upload):** in a playtest, `AnimationClipProvider:RegisterAnimationClip(kfs)` on the client gives a temporary id. It works in Studio only. CutscenePlayer's `anim.id` also accepts a KeyframeSequence directly and registers it.
5. **Publish:** save the sequence as `.rbxmx` and upload it from Studio, or with Open Cloud (POST `/assets/v1/assets`, assetType `Animation`, your own creator id, file part **contentType `model/x-rbxm`**; the `.rbxmx` default was rejected). Poll the operation for the asset id. Ask the user before uploading.
6. **Background Blender** (no window): `Blender -b file.blend --python driver.py`. Renders work with `bpy.ops.render.render(write_still=True, scene=...)`.

## 4. Authoring techniques that worked

- **Spins and flips:** don't guess a pivot. Measure the body's centre each frame (volume-weighted proxy centres) and shift the Root so the body turns about its middle.
- **Sword moves: key the sword, not the arm.**
  - Key the grip frame relative to the shoulder (yaw, pitch, distance, blade direction). The arm follows by IK, with Copy Rotation on the hand.
  - IK pole angles: right 57°, left 123°.
  - Reaching the left-hip sheath needs about 56° of chest yaw and about −30° of pitch.
  - Hold: `Handle = RightHand * RightGripAttachment * Ry(-90°) * Rz(60°) * CFrame.new(Grip.Position):Inverse()`.
- **Keep a frozen pose alive:** when a clip pauses (`AdjustSpeed(0)`), play a short loop of that pose (breathing, a little strain) at a higher priority, fading in and out. Use whole-number wave cycles so the loop has no seam. Nothing in a cutscene should be perfectly still.
- **Adding anticipation to a finished clip:** shift all keys after t = 0 by the lead time and add a wind-up key. Then update every script and cutscene event that uses the beat times.
- **Check from the actual camera.** A pose that reads from the side can be foreshortened from behind. In a cutscene you choose the camera: stage the action for that camera (silhouette perpendicular to the lens).
- **Locomotion ground speed:** the default Animate script plays run clips at `speed × 1.25 / 16 / (HipHeight/2)`. Design run clips for `12.8 × HipHeight/2` studs/s at 1× (14.03 on the default rig) so the feet stay planted.

## 5. The 12 principles (checklist for every clip, camera move and UI motion)

| # | Principle | Check (cutscene note) |
|---|---|---|
| 1 | Squash and stretch | weight shows, volume is preserved. R15 has poses only (crouch before, extend at take-off). Real squash on UI, effects and props |
| 2 | Anticipation | a small opposite move before the action. **The camera anticipates too:** a slight pull back before a push in, a beat of stillness before the reveal |
| 3 | Staging | one clear action at a time; the camera chooses the angle that reads best; nothing unimportant moves |
| 4 | Straight ahead / pose to pose | key poses first (Blender), then fill in. Mocap is straight ahead: a base to push |
| 5 | Follow-through and overlap | hands, head and tails settle after the body. **Camera:** let it settle a little after the move (ease out, `Back` easing used sparingly) |
| 6 | Slow in, slow out | ease every start and stop (camera `ease = "Sine"/"Quad"`, tweens never Linear) |
| 7 | Arcs | hands, heads and blades travel on curves; camera paths curve too (add a middle key) |
| 8 | Secondary action | a breath, a lean, a head turn that supports the main action without stealing focus; handheld 0.2 on held shots |
| 9 | Timing and spacing | frame count sets weight and mood; spacing sets the easing |
| 10 | Exaggeration | push poses beyond life, as far as the game's art style allows |
| 11 | Solid posing | balanced weight, clear silhouette, no twinning (mirrored left and right) |
| 12 | Appeal | readable and characterful: decide what the character should make the player feel, and push every pose toward it |

An R15 Pose stores only a CFrame, so animations can't scale parts.

## 6. Video mocap (when the user sends a video of a movement)

- A free, local route is MediaPipe Pose on the video, then retargeting the landmarks to the R15 rig.
  - "Hybrid" depth worked best: take on-screen angles from the 2D landmarks, and only the tilt toward the camera from 3D.
  - Check the result by projecting the retargeted pose back over the video. A mean angle error around 2° means it matches.
- Polish the clip in Blender, then export it (section 3).
- Best input: one person, whole body in view, steady camera, under 15 s.
- Limits:
  - no fingers or face;
  - fast spins and hidden limbs are guesses;
  - a moving camera breaks the root height (ignore it and key the height by hand).
- Roblox's own video-to-animation uses a Spine/Chest skeleton, so on standard R15 the head and arms don't move. Use it as a backup only.

## 7. Creature rigs (bone rigs, not R15)

- Roblox skinned meshes allow:
  - at most 4 influences per vertex;
  - a root bone at the origin with no influences;
  - bone scale 1;
  - at most 20k triangles per mesh;
  - rotation and position only (no scale).
- Don't rely on the FBX's baked action. Export a KeyframeSequence `.rbxmx` computed from the bone rests Studio reports (A-matrix conversion, every second frame, linear keys, last key named `End`).
- **Bones without skin weights are dropped by the importer**, so they can't animate. Give every animated bone some vertices.
- Client side:
  - an `Animator` under the `AnimationController`;
  - random start `TimePosition` and speed 0.9–1.1× per copy, so a crowd doesn't move in step;
  - pause the idle when the creature is far away.
- Idles: functions of loop phase with whole-number sine cycles and an asymmetric breath (quick in, slow out); chain lag for ears, tails and capes. Breathing must be visible: 0.11 studs on a 2.6-stud creature worked, 0.05 did not.

## 8. Effect beats, screen feedback, audio sync

- **Effect time structure**, which matches the beat sheet of a good cutscene moment:
  1. anticipation (2–14 frames, heavier hits longer);
  2. contact flash (2–5 frames, gone immediately);
  3. body;
  4. secondary motion;
  5. dissipation.

  Each phase hands over to the next.
- **Screen feedback, on big hits only:**
  - camera shake trauma 0.3 for a heavy hit, 0.6–0.8 for a finisher (`shake` event; trauma² × Perlin noise, decaying linearly);
  - full-screen flash 1–3 frames, since longer reads as a fade (`flash` event with `dur` 0.05–0.12);
  - hit-stop 0.05–0.1 s.

  Only the biggest beat gets this; on every hit it stops meaning anything.
- **Hit-stop in a cutscene:** pause the actor's track (`AdjustSpeed(0)`) in a `fn` event and resume after 0.06–0.1 s, while the camera holds.
- **Sound:**
  - every cut and every impact gets a sound;
  - whooshes go on fast camera moves;
  - the sound starts on the frame of the action (prepare it before the lock; CutscenePlayer waits for `AudioPlayer.IsReady`).
  - Claude can't hear, so the user judges sounds. Pick by measurement: no silence at the start, the right length and loudness.
- **Effects** can be ParticleEmitters or sprite sheets. Fire them with `fn` events at the beat times.

## 9. Gotchas

- Animators don't move parts in Edit mode, so preview acting in Play.
- `Humanoid:MoveTo()` works from `execute_luau`; `Humanoid:Move()` is overridden by the controls. CutscenePlayer's lock overrides both for the player.
- Connections made inside one `execute_luau` call end when it returns. Keep test listeners in a LocalScript.
- Blender:
  - baking an action can remove the IK constraints, so set them up again before the next clip;
  - update the rig scene's own view layer;
  - the IK chain must start pre-bent;
  - unassign the action before testing poses;
  - Blender 5 actions are slotted (layers → strips → channelbags);
  - `keyframe_insert` ignores the linear preference, so set interpolation after baking.
- A rig in a hidden or excluded collection isn't evaluated, so its pose stays frozen.
