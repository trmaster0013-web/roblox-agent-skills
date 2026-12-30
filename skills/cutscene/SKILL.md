---
name: cutscene
description: Plan, build, polish and test cutscenes and scripted camera sequences in Roblox. Covers intros, cinematics, boss or item reveals, story beats, camera pans, orbits and fly-throughs, character acting (authored in Blender on an R15 rig), letterbox, subtitles, title cards, SKIP and a guaranteed camera and HUD restore. Ships a tested runtime module (CutscenePlayer.luau) and a Blender camera baker. Use it when the user says /cutscene, or asks for a cutscene, cinematic, intro sequence, camera sequence, reveal shot, "make the camera do X", or a scene where characters act, even if they don't say "cutscene". Includes cinematography and game-animation rules, so the result looks directed, not just functional.
---

# /cutscene: Roblox cutscenes that look directed and never break the game

A Roblox cutscene is a client script that drives the camera and fires timed events (animations, sounds,
effects, UI) while the player is locked and the HUD is hidden, then restores everything. Roblox has
no camera timeline. This skill supplies the runtime (`assets/CutscenePlayer.luau`), a Blender baker
(`scripts/blender_camera_bake.py`), a craft method and a test checklist. Every rule below comes from
a real test (2026-12-18) or from a cited source. Facts not verified are marked as assumptions in the references.

## Files

| File | Read it when |
|---|---|
| `assets/CutscenePlayer.luau` | Always: the runtime. Its header documents the full definition format |
| `assets/ExampleCutscene.luau` | Starting a new cutscene: copy it and edit |
| `assets/ServerTrigger.luau` | One player's (or everyone's) cutscene is triggered by server game logic |
| `references/cinematography.md` | Planning shots: shot sizes, lenses, 180° rule, cutting, camera moves, pacing |
| `references/animation.md` | Characters act in the scene: Blender R15 pipeline, ids, the 12 principles, mocap, creatures, VFX beats, screen feedback |
| `references/roblox-runtime.md` | Writing or debugging the runtime side: camera, timing, streaming, input, UI, audio. Verified vs assumed facts |
| `references/blender-camera.md` | The camera is authored in Blender (method B) |
| `references/testing.md` | Before calling it done: the Studio MCP test procedure and checklist |

## Hard rules (most were real bugs)

1. **Check the project's decisions first.** Read its design docs, and say exactly when and how often the scene will play before building it: a scene that interrupts play every time soon annoys players.
2. **Use CutscenePlayer. Don't hand-roll camera code.** It already handles the traps:
   - time runs on Heartbeat, not RenderStepped;
   - the camera is written every frame;
   - the Scriptable camera type is reasserted every frame (a cheap guard; the Custom flip seen in testing turned out to be the Studio Assistant resetting the camera, see `references/testing.md`);
   - events reached more than 1 s late (late join, past `startServerTime`) apply silently instead of replaying old subtitles and sounds;
   - Camera.Focus follows the shot;
   - anything that can fail runs before the lock;
   - every exit restores;
   - HUD scripts that re-enable their ScreenGui are held off.
3. **Author character animation on a real R15 rig** (Blender or another animation editor, or video mocap), not from `generate_animation` or procedural code. Generated clips put poses under bones R15 doesn't have, so the head and arms don't move. See `references/animation.md`.
4. **No paid tools needed.** Method A (scripted shots) and method B (Blender bake) are both free.
5. **Short beats long.** Cut every shot that doesn't add information or feeling. Most game moments are 3–8 s. A story scene should be under about 30 s, skippable, and played once.
6. **Skippable by default.** Use `essential = true` events for state the game needs afterwards: on SKIP or death they run instantly.
7. **Never trust code alone.** Watch it in a playtest: screenshots at each beat, plus the restore log. A cutscene is done when it looks polished in the game (screenshots shown) and the checklist in `references/testing.md` passes.

## Workflow

**1. Brief (agree it with the user before building anything bigger than a few seconds).**
- What is the moment for: reveal, reward, story, tutorial, boss intro?
- What should the player feel and learn?
- Where does it play (anchor), who sees it (one player or everyone), and how often (every time, or first time only)?
- What triggers it, and what must be true when it ends?
- Length target.

**2. Beat sheet.** One line per beat with a time.
- Example: 0.0 wide of the arena (establish) → 1.2 creature lands (impact, shake 0.6) → 2.0 close-up roar (title card) → 3.5 cut back to the player camera.
- Each beat has one idea. Put anticipation before every big hit: 0.2–0.5 s of build-up, a camera push or a held breath before the payoff.

**3. Shot list.** For each beat, write:
- the shot size;
- the angle (yaw/pitch, or high/low);
- the lens (FOV);
- the move: static, push, pull, orbit, track, crane, or handheld;
- the subject's screen position (thirds, lead room);
- the transition in: cut or blend.

Then check it against the 180° line, the ">30° change per cut" rule, and consistent screen direction (`references/cinematography.md`).

**4. Pick the camera method.**

| Need | Method |
|---|---|
| A few shots around things already in the world (reveal, orbit, push-in, flyover) | **A. Scripted shots**: `keys` with `M.frame(...)` for framing and `M.orbitKeys` for orbits (both return world-space points, so the shot needs `space = "world"`). Fast to iterate |
| Acting that must line up with the camera, complex moves, many cuts, hand-tuned timing | **B. Blender**: animate the camera in the same .blend as the R15 acting, bake with `blender_camera_bake.py`, play as `{ baked = ... }` |
| Camera has to react to where things really are at runtime | A, with keys from functions or `{target=, offset=}` points |

Both methods mix in one definition: a baked shot can follow or precede key shots.

**5. Blockout.** Build the definition with the camera only (no polish). Play it in Studio and take a screenshot at each beat. Show the user a contact sheet of the shots and fix framing and timing first. Timing and framing are cheap now and expensive after acting is done.

**6. Acting and assets.**
- Character clips: author on an R15 rig, upload, preload. CutscenePlayer preloads `anim` events in its prepare phase.
- Sounds: existing SFX ids, or new ones through the project's audio pipeline.
- Effects: the project's VFX pipeline.
- Props and actor clones are made in `setup(ctx)` and passed to `ctx:keep()`, so they are destroyed afterwards.

**7. Polish pass (in this order).**
1. Timing: trim dead air and hold the payoff a beat longer.
2. Easing: nothing linear starts or stops.
3. Secondary motion: a slight handheld on tense shots (0.2–0.4), drift on held shots.
4. Sound on every cut and impact.
5. Screen feedback, only on the biggest beat: shake 0.3 heavy / 0.6–0.8 finisher, a 1–3 frame flash.
6. Subtitles and title card.
7. Exit blend back to gameplay (0.4–0.8 s), or a cut with a flash.

**8. Test.** Follow `references/testing.md` fully:
- normal run;
- input held during the scene;
- SKIP;
- death mid-scene;
- an error thrown in an event;
- failed setup;
- the restore log;
- a phone-size viewport if UI matters.

**9. Clean up and document.**
- Remove test harnesses from the place.
- Save once at the end.
- Record the cutscene in the project's docs, if it has any.

## Install the runtime in a place

1. Create a folder `ReplicatedStorage.Cutscenes`. Put the text of `assets/CutscenePlayer.luau` in a ModuleScript `CutscenePlayer` inside it (Studio MCP `multi_edit` with `className = "ModuleScript"`). Check that it compiles: `loadstring(source)` in Edit.
2. Put one ModuleScript per cutscene definition in the same folder (copy `assets/ExampleCutscene.luau`). Put baked cameras next to them (for example `Intro_Camera`).
3. Play from a LocalScript:
   ```lua
   local handle, why = Cutscene.play(def)
   if not handle then warn(why) end
   ```
   - It returns nil if another cutscene is playing (`opts.interrupt = true` replaces it), if the character is dead, or if setup failed (nothing changes in those cases).
   - `handle:Wait()` returns `skipped, reason`.
   - Other gameplay scripts can check `player:GetAttribute("CutscenePlaying")` to pause their own UI or input.
4. Server-triggered or shared scenes: see `assets/ServerTrigger.luau`. It sends the def name, the anchor CFrame and `startServerTime`, so clients start in sync. It never sends an Instance created in the same frame, which arrives as nil.

## Frame quickly with the helpers

```lua
local C = Cutscene
local hero = C.frame(actor, { size = "mediumClose", yaw = 25, pitch = -8, fov = 35, thirds = "right" })
-- returns world-space { pos, look, fov } -> use in a shot with space = "world"
shots = {
	{ duration = 2, space = "world", keys = { C.frame(actor, {size="full", yaw=40, fov=45}), hero } },
	{ duration = 3, space = "world", keys = C.orbitKeys(center, center + Vector3.yAxis*3, 200, 290, 14, 10, 5, 4, 45, 38) },
}
```

- Sizes: extremeWide, wide, full, cowboy, medium, mediumClose, closeUp, extremeCloseUp. They are calibrated on a real Roblox avatar (big head, short legs) and already allow for the letterbox (`opts.letterbox`, default 0.11 per bar; pass 0 for a scene without bars). Verified 2026-12-19: `mediumClose` reads chest-up on the right third.
- `thirds` assumes a 16:9 screen. `orbitKeys` angle 0 points along world +X.
- `C.distanceFor(height, fillFraction, fov)` gives the camera distance at which a subject fills that fraction of the frame.
- `C.clearestView(pos, height, candidates)` picks the candidate camera position with clear sight lines (3 rays) so walls don't block the shot.
