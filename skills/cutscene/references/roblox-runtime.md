# Roblox runtime facts for cutscenes

**[V]** = verified in Studio by test (date given). **[D]** = from official Roblox docs or Roblox's best-practices tool. **[A]** = assumption or community report, not tested. Re-test [A] items before relying on them.

## Contents
1. Camera
2. Timing
3. Player lock and input
4. UI: HUD, CoreGui, billboards, letterbox
5. Streaming and replication
6. Audio
7. Animation playback
8. Multiplayer and sync
9. Safety architecture (why CutscenePlayer is built the way it is)
10. Studio MCP testing facts

## 1. Camera

- Each client owns its camera (`workspace.CurrentCamera`); the server can't move it. Cutscenes run in LocalScripts. [D]
- `CameraType = Scriptable` set once is taken back by the default camera scripts.
  - Bind a function with `RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 1, fn)` that writes `CFrame`/`FieldOfView` every frame. [V 2026-12-12]
  - In the 2026-12-18 tests the type seemed to flip back to `Custom` mid-scene. The cause was the test tool: Output showed "The execute_luau changed camera type. Resetting from Enum.CameraType.Scriptable back to Enum.CameraType.Custom", so the Studio Assistant resets the type when an `execute_luau` call that changed it ends. This is not something players would hit. CutscenePlayer still reasserts `Scriptable` every frame as a cheap guard. [V 2026-12-19]
- A Scriptable camera set from a single `execute_luau` call is reset when the call returns. [V]
- Set `Camera.Focus` every frame while Scriptable. The engine uses Focus for level of detail and streaming priority. [D]
- `FieldOfView` is vertical by default (`FieldOfViewMode.Vertical`) and clamped to 1–120; the default is 70. [D]
- Restore after the scene: `CameraType`, `CameraSubject` (use the current character's Humanoid if the saved subject was destroyed, for example after death), `FieldOfView`, `CFrame`. [V 2026-12-18]
- Orthographic projection exists as a beta. The baker supports perspective cameras only. [A]

## 2. Timing

- **Never time a sequence with `RenderStepped:Wait()`.** RenderStepped stops when nothing renders (locked screen, minimised window). Measured: RenderStepped 0/s, Heartbeat 53/s. A cutscene timed on it never ends, and the player stays locked. [V 2026-12-18]
- Drive the timeline from `Heartbeat` with `os.clock()` elapsed time. Only the camera write is a render step. Playback by elapsed time (not frame counts) stays in sync on slow devices. [V]
- For a shared scene started by the server, use `workspace:GetServerTimeNow()`: send the start time, and clients compute `t = GetServerTimeNow() - startServerTime`. [D] The precision across clients is untested. [A] A `startServerTime` in the past starts the scene part-way through; CutscenePlayer applies events that are more than 1 s overdue silently (instant mode), so a late joiner doesn't get old subtitles or sounds. [V 2026-12-19]

## 3. Player lock and input

- **Verified lock** [V 2026-12-18]: a render step at `Enum.RenderPriority.Input.Value + 1` that calls `humanoid:Move(Vector3.zero, false)` and sets `humanoid.Jump = false` every frame. W held and Space pressed during the test: the root part moved 0.0 studs.
- Best-practice alternative [D]: an Input Action System `InputContext` with a higher priority and `Sink = true`, enabled during the scene, blocks gameplay actions. Use it if the game's controls are built on `InputAction`s. The legacy `PlayerModule:GetControls():Disable()` is listed as outdated.
- If the game binds ability keys through its own `InputContext`, the movement lock alone doesn't stop abilities. Either sink them with a higher-priority context, or have ability scripts check `player:GetAttribute("CutscenePlaying")`. [A, not tested]
- SKIP: a GUI button, plus Backspace or gamepad B in CutscenePlayer. Don't use Escape, because the Roblox menu owns it. [D]

## 4. UI

- Hide every enabled `ScreenGui` in PlayerGui (except the cutscene's own) and later restore exactly those. Catch GUIs added during the scene with `ChildAdded` (deferred). [V]
- **Game HUD scripts re-enable their GUIs.** In testing, a round-timer script set its GUI to `Enabled = true` during the scene. Hold each hidden GUI off with `GetPropertyChangedSignal("Enabled")` until cleanup. [V 2026-12-18]
- CoreGui: read with `StarterGui:GetCoreGuiEnabled(type)` (pcall), disable, and restore the saved values. The top-bar buttons can't be hidden this way. [D]
- Up close, floating `BillboardGui` labels look huge, so disable them during the scene and restore them. [V]
- Letterbox: two black frames tweened to 11% of the screen height (about 2.39:1 on 16:9). Subtitles go in the bottom bar. Set `IgnoreGuiInset` so the bars cover the top bar area. [V]
- `GuiService.ReducedMotionEnabled` is a hidden property; read it with pcall. When it is on: no shake, no handheld noise, softer flashes. [D]
- Typewriter subtitles: `TextLabel.MaxVisibleGraphemes` counts up. [V]
- **A child named like a property is hidden by it:** `frame.Name` is the Name string, not a child called "Name". Keep references in a table. [V]

## 5. Streaming and replication

- With `StreamingEnabled` on, parts far from the player may not exist on the client. [V]
- Call `player:RequestStreamAroundAsync(position, timeout)` from a LocalScript before the shot. The effect is temporary (about 5 s, no guarantee), so call it in the prepare phase and again for distant shots. [D]
- **An Instance sent in a RemoteEvent in the same frame it was parented arrives as nil** on clients that haven't streamed it. Send a CFrame or position plus an id, and find or clone the object on the client. [V]
- Safest: actors and props are clones made on the client in `setup()` from ReplicatedStorage templates. They always exist, can be anchored, and are destroyed by `ctx:keep()`. [V]

## 6. Audio

- New 2D audio [D]: `AudioPlayer` (set `.Asset`) → `Wire` → `AudioDeviceOutput`. Wait for `AudioPlayer.IsReady` before the lock (CutscenePlayer waits up to 3 s, with pcall). The old `Sound` objects still work.
- Both test sounds played on time through the AudioPlayer route (1 AudioPlayer playing at each cue). [V 2026-12-18]
- Spatial audio in a scene needs an `AudioEmitter` on a part and an `AudioListener` on the camera. Untested here. [A]

## 7. Animation playback

- Load tracks on the rig's `Animator` (`Humanoid.Animator` or `AnimationController.Animator`), then `ContentProvider:PreloadAsync({animation})` before the scene. If the first play has to download the clip, it starts late. [V]
- A Studio-only temporary id from `AnimationClipProvider:RegisterAnimationClip(kfs)` previews an unpublished KeyframeSequence in a playtest. [V]
- Animators don't move parts in Edit mode. [V]
- IKControl (`Type = LookAt`) can turn heads and eyes toward a target during a scene. [D, untested here]
- Animation Graphs exist (a newer animation state system). Not needed for cutscenes. [D]

## 8. Multiplayer and sync

- A per-player scene (a reward or reveal for one player): fire a RemoteEvent to that one client. Everyone else keeps playing.
- A shared scene (a boss intro for the whole server): `FireAllClients` with the def name, the anchor CFrame and `startServerTime = GetServerTimeNow() + 0.5`, so every client prepares, then starts on the same server clock. Players who are dead or busy skip it (`Cutscene.play` returns nil).
- Other players still see your real character during your cutscene. Use an actor clone and/or make the real character not matter (it is locked, standing where it was).
- The server should never wait on a cutscene for game logic. Apply results immediately, and let `essential` events show them on the client.

## 9. Safety architecture (what CutscenePlayer guarantees and why)

1. **Prepare in a pcall, before any change:**
   - resolve the anchor, run `setup`, request streaming;
   - load and preload tracks, make the AudioPlayers;
   - build the timeline.

   If anything fails, `play` returns `nil, "prepare failed: …"` and nothing was changed. [V: "badsetup" test]
2. **Save, then lock:** the camera state, GUI states and CoreGui flags are saved, then everything is hidden and locked, and the attribute `CutscenePlaying = name` is set.
3. **Run:**
   - the camera render step is wrapped in pcall;
   - events run from Heartbeat, each in pcall;
   - an error stops the scene through `handle:Stop("error")`, which still runs the essential events.

   [V: "error" test; essentials ran]
4. **One cleanup for every exit** (finished, SKIP, Stop, error, died, character removed):
   - restore the camera, GUIs, billboards and CoreGui;
   - stop the tracks and looped sounds;
   - destroy kept instances;
   - clear the attribute;
   - call `onEnd(ctx, skipped, reason)`;
   - fire `Finished`.

   [V: finished, skipped, error, died. After death the camera went to the new character's Humanoid]

## 10. Studio MCP testing facts

- `execute_luau` connections end when the call returns, so test harnesses must be LocalScripts. Trigger them with player attributes and read the results back from attributes. [V]
- The Assistant resets `CameraType` when an `execute_luau` call that changed it returns. Trigger a scene in a call that returns at once (set the attribute, return). Don't keep a call open across the start or end of a scene. [V 2026-12-19]
- `screen_capture` takes about 1 s per frame and grabs the image when called, so it can't hit a beat 3 s into a scene from the same turn. Start the scene part-way with `startServerTime = GetServerTimeNow() - offset` and capture right after. [V 2026-12-19]
- Edits made in Edit during a playtest don't reach the running playtest. Stop and restart it. A new script sometimes doesn't appear in the first playtest after creating it (probably a Team Create sync delay), and restarting fixes it. [V]
- `user_keyboard_input` (W, Space) is real input for lock tests. `user_mouse_input` can click the SKIP button by instance path, `LocalPlayer.PlayerGui.CutscenePlayer.Skip`. [V]
- Kill the character from the Server data model (`Humanoid.Health = 0`) to test the death path. [V]
- `screen_capture` (Client) shows the real frame, including letterbox and subtitles. Take one per beat. [V]
- Check a module's source by computing a checksum in Studio and locally, and test-compile it with `loadstring` in Edit. [V]
