# Testing a cutscene (Studio MCP)

A cutscene is done only when it looks right in a playtest and every exit path restores the game. This is the procedure that validated CutscenePlayer on 2026-12-18. Use it for every new cutscene: the module is tested, but your definition, rigs, assets and the game's own scripts are not.

## 1. Harness (temporary; delete before saving)

- A LocalScript in `StarterPlayer.StarterPlayerScripts`, named for example `CutsceneTestRunner`. It listens for a player attribute and plays the cutscene, because `execute_luau` connections die when the call returns.
- It writes results back as attributes:
  - `CutsceneTestStart` = "started" or the refusal reason;
  - `CutsceneTestEnd` = "skipped:reason" from `onEnd`;
  - `CutsceneTestLog`: JSON with a before/after snapshot (CameraType, FOV, enabled ScreenGui count, enabled BillboardGui count, CoreGui PlayerList flag), whether the actors/props/UI are gone, the attribute value, and samples every 0.25 s (camera type, FOV, position, subtitle and title state, letterbox size, sounds playing, root-part position).

```lua
-- trigger and read (Client data model)
local p = game.Players.LocalPlayer
for _, a in {"CutsceneTestLog","CutsceneTestStart","CutsceneTestEnd"} do p:SetAttribute(a, nil) end -- clear stale results first!
p:SetAttribute("CutsceneTest", "main")
```

**Always clear the old result attributes before a new run.** A stale log from the previous run looks like a pass or a fail. This happened.

**Trigger in a call that returns at once.** The Studio Assistant resets `CameraType` to Custom when an `execute_luau` call that changed it ends. A call kept open across the start or end of a scene makes the camera look broken when it isn't. Set the attribute and return; wait and read results in later calls.

**Screenshots of later beats:** each `screen_capture` takes about 1 s, so let the harness accept a number and start the scene part-way: `def.startServerTime = workspace:GetServerTimeNow() - offset`. Trigger with the offset of the beat, then capture right away. Events more than 1 s in the past are applied silently, so the frame looks like the real moment. A capture taken right at the start can catch the first frame of a just-started subtitle.

## 2. Runs (all of them)

| Run | How | Pass when |
|---|---|---|
| Normal | trigger and wait | `reason = "finished"`; the after snapshot equals before (CameraType Custom, FOV back, same GUI and billboard counts, PlayerList back); actors, props and UI gone; attribute nil; samples show `Scriptable` during and the timeline beats at the right times |
| Screenshots | `screen_capture` (Client) at each beat | the framing matches the shot list; subject readable; letterbox, subtitle and title placed well; nothing in front of the subject; no HUD visible |
| Input held | `user_keyboard_input`: keyDown W, Space, wait 1.5 s, keyUp, during the scene | the root part didn't move (sample the HRP position) |
| SKIP | `user_mouse_input` click `LocalPlayer.PlayerGui.CutscenePlayer.Skip` (or `handle:Skip()`) | `skipped = true, reason = "skipped"`; essential events ran with `instant = true`; full restore |
| Error | add a test event `{ at = 0.5, fn = function() error("x") end }` | stops with `reason = "error"`, essentials ran, full restore, a warning in the output |
| Bad setup | make `setup` error | `play` returns nil and "prepare failed…"; camera, GUIs and attribute **unchanged** |
| Death | Server data model: `Humanoid.Health = 0` mid-scene | `reason = "died"`, essentials ran, restore. After respawn the CameraSubject is the new Humanoid |
| Overlap | trigger twice | the second call is refused ("another cutscene is playing") unless `interrupt = true` |
| Phone | resize the viewport or check the layout math (if UI matters) | the title fits, the subtitle stays inside the bottom bar |
| Repeat | play it 3× in a row | the same result each time; no leftover instances (`game:GetDescendants()` name check) |

**Verified results for the module (2026-12-18):**
- normal finished with a full restore;
- camera stayed Scriptable the whole time (after the per-frame fix);
- W and Space held: root part moved 0.0;
- both sounds played on cue;
- SKIP by mouse click: essential instant, full restore;
- error: stopped at 0.83 s, essentials ran (after the fix in `fail`), restore;
- bad setup: refused, nothing changed;
- death: restore, new Humanoid as subject;
- HUD that re-enables itself was held hidden (after the fix);
- baked Blender camera matched Blender renders to the pixel, and the cut was instant.

**Verified for the example template (2026-12-19):** finished in 6.07 s with a full restore. Screenshots: the wide-to-full push reads; the orbit is a low hero angle showing nearly the whole body; the hero `mediumClose` is chest-up on the right third with the title clear of the face (after the shot-size recalibration). A late start at 4.3 s suppressed the 0.2 s subtitle, played the 4.1 s title, and the essential event ran.

## 3. Look at it like a player

- **Read** the screenshots as a contact sheet:
  - Is each shot's subject obvious within 1 s?
  - Does each cut change angle by more than 30°?
  - Is the 180° line kept?
  - Is screen direction consistent?
- **Timing:** is there any dead air? Is the payoff held long enough? Is the total length under target?
- **Ending:** the camera returns without a jarring jump, and the player can move immediately.
- **The 12 principles** for any acting: anticipation, ease, arcs, overlap, silhouette, no twinning.
- **Show the user** the key screenshots, or a short `video_capture` if motion smoothness matters. Ask for their verdict on feel. Don't declare it polished on your own if it is a new kind of scene.

## 4. Clean up

- Stop the playtest.
- Destroy the harness LocalScript and any test folders or modules.
- `script_grep` for the harness name, and a `GetDescendants` name check for test actors and props.
- Save the place once at the end of the task, if the cutscene itself is meant to stay.
- Record the results (what was tested, screenshots) in the project's docs.
