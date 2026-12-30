# Cinematography for Roblox cutscenes

This is standard film grammar, translated into CutscenePlayer numbers. A cutscene looks "directed" when every shot has one job, the camera moves for a reason, and the cuts follow the rules below.

## Contents
1. Shot sizes and what they are for
2. Lenses: FOV in Roblox
3. Angles and height
4. Composition
5. Continuity: the 180° rule, the 30° rule, screen direction
6. Camera moves
7. Cutting and transitions
8. Pacing and length
9. Game-specific rules
10. Shot-list template

## 1. Shot sizes (CutscenePlayer `M.SHOT_SIZES`)

| Size | Frames | Use it for |
|---|---|---|
| extremeWide | the subject is tiny in the place | establishing where we are, scale, loneliness |
| wide | the whole body and a lot of space | geography: who is where, entrances |
| full | head to feet, the body fills the height | action and body language |
| cowboy | mid-thigh up | stand-offs, weapon on hip (swords at the side) |
| medium | waist up | dialogue, gestures |
| mediumClose | chest up | reactions, emotion with context |
| closeUp | face, head and shoulders | emotion, the reveal of a face |
| extremeCloseUp | eyes, a hand, an object detail | tension, the key detail |

- Go from wide to close as the tension rises. Return to wide to release it, or to show a new place.
- Open a new place with an establishing shot (wide or extremeWide).
- The sizes in `M.SHOT_SIZES` (fill of the frame height, eye height) are tuned for Roblox avatars, whose heads are about a quarter of the body. Human film proportions framed a planned chest-up shot as a face close-up, so they were recalibrated on 2026-12-19, and `M.frame` scales the fill by (1 − 2 × letterbox). If a game uses unusual rigs (tall creatures, chibi), check one screenshot per size and adjust.
- R15 faces are small and simple. A closeUp of a blocky avatar can look empty, so medium and mediumClose usually read better. Faces with expressions (dynamic heads) can carry a closeUp.

## 2. Lenses: FOV in Roblox

- `Camera.FieldOfView` is **vertical** by default (FieldOfViewMode Vertical, default 70). Values are clamped to 1–120.
- Full-frame lens equivalents use vertical FOV = 2·atan(12 / focal mm):

| Lens | Vertical FOV | Character |
|---|---|---|
| 17 mm | 70° (Roblox default) | gameplay-wide; stretches edges |
| 24 mm | 53° | wide establishing, dramatic depth |
| 35 mm | 38° | natural "documentary" wide |
| 50 mm | 27° | neutral, close to how the eye sees |
| 85 mm | 16° | portrait: flattering, flat background |
| 135 mm | 10° | compression, isolation, voyeur |

- Wide lenses (high FOV) exaggerate depth and speed. Things near the camera look big, and a camera move feels fast. Use them for action and scale.
- Long lenses (low FOV) flatten depth and isolate the subject from the background. Use them for close emotion and menace (a monster that looks "stacked" behind the hero).
- **Cutscene defaults:** 35–45° for most shots, 25–30° for close-ups, 55–70° only for big wide action.
- A **dolly zoom** (move toward while widening the FOV, or away while narrowing, keeping the subject the same size) gives a vertigo or realisation feeling. Use it once at most. The distance for a constant size comes from `M.distanceFor(height, fill, fov)`.
- Change FOV inside a shot slowly, or not at all. A fast zoom looks like a camcorder. Cut to a new size instead.

## 3. Angles and height

- **Eye level** is neutral.
- **Low angle** (camera below the subject's eyes, looking up; `pitch` negative in `M.frame`) makes the subject powerful or threatening. Use it for a boss or a villain appearing.
- **High angle** (looking down; `pitch` positive) makes the subject small, weak or overwhelmed.
- **Dutch angle** (`roll`) means unease. Keep it small (5–15°) and rare.
- **Over-the-shoulder:** the camera behind one character's shoulder, looking at the other. It connects two characters in a dialogue or face-off.
- **POV:** what a character sees. Use it sparingly.

## 4. Composition

- **Rule of thirds:** put the eyes or the subject on a third line, not the centre (`thirds = "left"/"right"` in `M.frame`). Centre framing is for symmetry, power, or a direct confrontation.
- **Lead room (look room):** leave more space in front of the direction a subject faces or moves. If the subject faces right, frame them on the left third.
- **Headroom:** a little space above the head in medium shots. In close-ups, cropping the top of the head is fine; cropping the chin is not.
- **Depth:** a foreground element (a pillar edge, a fence, a crystal), the subject in the middle, a background behind. Foreground moving past a moving camera gives parallax and makes the move feel expensive.
- **Contrast leads the eye:** the brightest or most saturated thing in the frame is where the player looks. Put the subject there, and keep the background quieter (VFX rule "the background doesn't compete").
- **Mind the letterbox:** with 0.11 bars, the top and bottom 11% are hidden. Frame inside them, and keep subtitles in the bottom bar.

## 5. Continuity

- **180° rule:** draw a line through two characters (or a character and their goal). Keep the camera on one side for a whole sequence, so left stays left and right stays right. To cross the line, show the camera moving across it in one continuous move, or cut to a neutral shot on the line first.
- **30° rule:** between two shots of the same subject, change the angle by at least 30–35°, or change the shot size clearly (wide → medium). Otherwise the cut looks like a jump or a glitch.
- **Screen direction:** if something moves left to right, it keeps moving left to right in the next shot (within about 90°). Otherwise it seems to turn back.
- **Eyeline match:** when a character looks off-screen, the next shot shows what they see, from roughly their side of the line.

## 6. Camera moves (keys between 2+ points; easing over the whole shot)

| Move | How in CutscenePlayer | Means |
|---|---|---|
| Static (locked off) | 1 key | stability, observation; let the action move |
| Push in (dolly in) | 2 keys, the second closer | rising importance, a realisation |
| Pull out | 2 keys, the second farther | reveal the context, isolation, an ending |
| Orbit (arc) | `M.orbitKeys` (60–120° over 3–5 s) | showcase, admiration, a power-up |
| Track (truck) | keys move sideways with the subject | follow action, parallax |
| Crane / pedestal | keys rise or fall | rising up = hope or reveal; down = arrival or descent |
| Pan / tilt | same `pos`, `look` moves | look around, show a relationship between two things |
| Handheld | `handheld = 0.2–0.5` | tension, chaos, documentary (`ReducedMotion` turns it off) |
| Whip pan | a fast `look` change, then a cut | energy, a time skip |

- **Motivate every move.** The camera moves because something moves, or because we learn something. Don't move just to look busy.
- **Ease in and out** (`ease = "Sine"` is the default, `"Quad"` is snappier, `"Quint"` gives a long glide). Use linear only for constant-speed tracking that is cut before it would stop.
- Combine a slow push with a held action. The camera's motion keeps a long held moment alive.
- Keys are joined with centripetal Catmull-Rom, so add a middle key for a curved path, not a straight line.

## 7. Cutting and transitions

- **Cut** is the default transition: instant and invisible when it follows the rules above.
- **Cut on action:** cut during a movement (a swing, a turn, a landing). The eye follows the motion across the cut.
- **Cut on a sound:** an impact or a musical hit hides a cut.
- **Blend (`transition = { blend = 0.4–0.8 }`)** is a camera move between two shots. Use it when the shots are spatially close, or to flow back to gameplay.
- **Fade to and from black** marks time passing or a scene ending (`fade` events, 0.3–0.6 s).
- **Flash (white or colour)** is an impact or magic transition (`flash` event, or `exit = { flash = Color3 }`).
- Hold a shot long enough to read it: at least 1.0–1.5 s for a simple image, longer for text or a complex frame. Payoff shots hold longer than set-up shots.

## 8. Pacing and length

- Blizzard rewrote one opening cinematic 13–14 times, mostly to make it **shorter**. Cut ruthlessly.
- Game moments run 3–8 s (reveal, unlock, boss intro). Story scenes should stay under about 30 s. The player came to play.
- Rhythm: vary shot lengths. Many fast cuts build energy, a long held shot gives weight. Build a sequence like a sentence: set-up → build → payoff → breath.
- The first time a player sees something, show it properly. On repeats, shorten it or skip it (store a "seen" flag; offer SKIP).
- **Anticipation** makes the payoff land: a camera push, sound swelling, a beat of silence (0.2–0.5 s) before the reveal.

## 9. Game-specific rules

- **Hand control back cleanly.** End close to where the gameplay camera will be (or blend 0.4–0.8 s), so the player isn't disoriented. Never end facing a wall.
- **Don't fight the player:**
  - movement is locked during the scene (CutscenePlayer does it);
  - keep scenes short in multiplayer, because the world doesn't stop;
  - other players still see your character standing still.
- **Small screens:** phones are the most common players. Big subjects, bold title text, subtitles inside the bottom bar. Check a phone-size viewport.
- **Reduced motion:** shake and handheld noise are off and flashes are softened when `GuiService.ReducedMotionEnabled` is on (handled by CutscenePlayer).
- **Readable silhouettes:** a dark creature against a dark sky disappears. Light or rim the subject, and keep backgrounds contrasting.

## 10. Shot-list template

```
Cutscene: <name>   Length target: <s>   Trigger: <what>   Seen by: <one player / all>   Repeat: <every time / first time>
Feeling: <...>     Must be true afterwards: <...>
| # | t start | dur | size | angle (yaw/pitch) | lens (FOV) | move | subject placement | transition in | events (anim/sound/fx/ui) |
|---|---------|-----|------|-------------------|------------|------|-------------------|---------------|---------------------------|
| 1 | 0.0 | 1.5 | wide | 30 / 10 | 45 | slow push | centre | cut | sound: whoosh |
| 2 | 1.5 | 2.0 | mediumClose | -20 / -8 (low) | 30 | static, handheld 0.3 | right third, lead room left | cut on action | anim: roar; shake 0.6 at 1.8 |
```

Sources:
- Standard film grammar (Mascelli, *The Five C's of Cinematography*; Murch, *In the Blink of an Eye*).
- Blizzard's GDC talk on cinematic iteration.
- Full-frame lens maths (sensor height 24 mm).
- Roblox Camera API docs (FieldOfView is vertical).
