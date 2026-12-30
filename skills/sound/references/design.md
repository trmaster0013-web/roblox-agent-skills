# Sound design: from a description to a recipe

Claude can't hear. It designs a sound from what the words mean, builds it from layers whose behaviour
is known, and checks the result by measurement (length, attack, brightness over time, loudness,
spectrogram). The user's ears decide. Never describe a variant as sounding good; describe what it
is made of and how it moves.

## 1. Read the request as a brief

Fill these in from the user's words (quote them) and the game context. Ask one short question only
if something that changes the sound a lot is missing, usually *where it plays* or *how long*.

| Field | Ask yourself | Typical values |
|---|---|---|
| Use | UI, world (3D, at a part), reward, combat, ambience, loop? | sets length and loudness |
| Length | How long until it's quiet? | UI tick 0.02–0.08 s · click 0.05–0.15 · pickup 0.15–0.4 · reward 0.4–1.5 · whoosh 0.2–0.6 · impact 0.3–1.2 · charge 1–4 |
| Repeats? | Will it fire many times in a row? | yes → short, little tail, vary pitch at runtime (`Sound.PlaybackSpeed`) instead of many files |
| Attack | Hard or soft start? | hits/clicks < 3 ms · plucks 1–5 ms · swells 50–400 ms |
| Pitch motion | Rising (positive, building), falling (losing, power-down), steady? | glide in octaves with `sweep(..., kind="exp")` |
| Brightness motion | Opening (filter up = excitement), closing (filter down = fade, distance)? | `filter_sweep` |
| Texture | Tonal (sine/tri/FM/modal), noisy (filtered noise), both? | |
| Space | Dry (UI), small room, big hall (epic) | `reverb(size, wet)` |

## 2. Word → parameter table

| Word | What to do |
|---|---|
| punchy, impactful | < 3 ms attack transient + short low thump (60–120 Hz sine with a fast downward pitch drop, 30–80 ms) + mid "crack"; tiny bit of `drive` |
| heavy, big, powerful | add sub weight (45–80 Hz, but keep most energy above 120 Hz so phones play it), longer decay, `drive(2–4)`, a short reverb tail |
| light, small, cute | high pitch (800–3000 Hz), short, sine/triangle, rising, little low end |
| bright, sparkly, shiny | partials above 3 kHz, `grains` of tiny high pings, blue noise touch, a little reverb |
| magical, mystical | stacked harmonic or bell-like (`modal`) partials, slow shimmer (`vibrato_curve` depth 0.003–0.01), sparkle grains, reverb 0.4–0.6 wet; rising = casting, falling = fading |
| dark, shadowy | low register, `lowpass` 800–2000 Hz, brown/pink noise beds, minor-second or tritone clusters, slow attack. |
| airy, whooshy, wind | band-passed pink/white noise with a moving centre (`filter_sweep(kind="band")`), `env_ar` swell |
| crunchy, gritty | `drive(4–8)`, `crush`, noise layer through bandpass 1–4 kHz |
| retro, 8-bit, arcade | square/pulse waves, `crush(bits=6–8, rate=8–16 kHz)`, quick pitch steps (arpeggios) instead of glides |
| metallic | inharmonic `modal` (ratios like 1, 2.76, 5.40, 8.93) or `fm` ratio 1.4/3.5 with index 2–6 |
| glassy, crystal | harmonic `modal` partials above 1.5 kHz with long decays (0.3–1.5 s), soft strike |
| wooden, plastic | `modal` with short decays (5–40 ms) between 300 Hz and 4 kHz, plus `click` |
| satisfying | clean transient + a tonal part that rises or resolves to a consonant interval (fifth, octave) + short tail |
| epic, legendary | layers: impact + rising riser + major chord swell + long reverb; louder than common sounds |
| error, denied | two short descending tones, square/saw, slightly dissonant (minor second), dry |
| organic, alive, less robotic | avoid `crush`, pure FM and strong regular tremolo; detune more voices (`unison` 4–6, spread 0.02–0.03), let pitch and level drift slowly at random, get brightness from swept noise (air) instead of buzzy waveforms. In testing, a crushed pulse + FM + regular throb was heard as "robotic" |
| soft, gentle | slow attack (10–40 ms), lowpass, sine, quieter `--rms -20` |

## 3. Build in layers (transient → body → tail)

Most game sounds are 2–4 layers placed with `place([(t0, layer), ...])`:

1. **Transient** (the first 5–20 ms): `click()` or a short noise burst. It's what makes a sound feel instant.
2. **Body**: the tone or the main noise shape that carries the character (pitch, timbre).
3. **Tail**: decay, reverb, echoes, sparkle grains that trail off.
4. **Sweetener** (optional): a quiet extra that adds polish (a high shimmer on a reward, sub on an impact).

Shape every layer with an envelope. A raw oscillator with no envelope clicks and sounds cheap.

## 4. Starting points for common game sounds

All are sketches to adapt. Times in seconds.

- **UI click**: `click(0.003)` + `modal([(2200,.012,1),(3500,.008,.5)], .06)`; 0.04–0.08 s; dry.
- **Hover**: one soft sine ping 1200–1800 Hz, `env_exp(.05,.012)`, quiet (rms −22).
- **Popup / open**: sine sweep up 500→1100 Hz over 0.08 s + soft tick; closing = the same reversed or swept down.
- **Toggle on/off**: two ticks; on = second tick higher (×1.5), off = lower.
- **Coin / cash**: two bright `modal` metal pings a fourth apart (e.g. 1900 then 2530 Hz, 40 ms apart), decay 0.15–0.3 s, a few sparkle grains.
- **Pickup / collect**: quick rising sweep (600→1600 Hz, 0.08 s) into a bell ping; combos should be pitched up per pickup at runtime.
- **Reward / level up**: major arpeggio (root, third, fifth, octave; 50–80 ms apart) in triangle or bell timbre, sparkle tail, reverb 0.3. Rarer = more notes, higher, longer, more layers.
- **Rarity ladder**: keep one family (same timbre and key); go up a step in pitch, length and layers per tier.
- **Notification**: two-note chime (fifth up), soft attack, 0.4–0.8 s.
- **Countdown tick**: short pure tone; the final tick an octave higher and longer.
- **Error**: two descending square tones (e.g. 330→247 Hz, 0.09 s each), lowpassed at 3 kHz.
- **Whoosh / swing**: pink noise → `filter_sweep(kind="band", fc=[(0,400),(0.6,2500),(1,900)])` × `env_ar(d, d*.6, d*.4)`; faster swing = shorter and higher.
- **Impact / hit**: transient + low thump with pitch drop (`sweep(140,50,.12)` × `env_exp(.12,.04)`) + mid crack (bandpassed noise 1–4 kHz, 20 ms) + tiny room reverb.
- **Explosion**: brown+pink noise burst with lowpass closing from 6 kHz to 300 Hz over 1 s, thump, drive, crackle grains, long tail.
- **Magic cast**: rising FM or bell cluster + shimmer grains + band-noise swell; finish on a bright ping.
- **Charge / riser**: `sweep` up an octave or two over 1–3 s with rising `filter_sweep` and growing amplitude; add tremolo that speeds up (multiply by an LFO whose rate rises).
- **Shield / barrier**: a sustained hum (detuned `unison` of sines around 200–400 Hz) + a glassy ring on the hit.
- **Heal**: soft rising major chord swell, airy noise, sparkles; no hard transient.
- **Teleport / warp**: fast sweep down then up (or reversed reverb tail: `reverse(reverb(ping))` into a ping).
- **Dark absorb / drain**: a low pink-noise pull whose filter opens, a rising whine, a soft thump and a short dark bell; powerful, not scary.
- **Footstep**: tiny noise burst bandpassed 300–2000 Hz (grass: more highs; stone: shorter, harder click); vary pitch per step.

## 5. Make three variants, not one

A recipe renders 2–4 variants that differ in one clear way each (brighter / darker, shorter / longer,
more tonal / more noisy), named so the user can pick: `A_bright`, `B_softer`, `C_chunky`. Each
variant function gets a docstring the audition page shows ("Same as A but an octave lower, longer tail").

## 6. Check without ears

After `sfx render`, open `sheet.png` and read the JSON:

- The **waveform** shows the envelope: is the attack where you meant it, does the tail die cleanly?
- The **spectrogram** shows pitch lines and their motion, noise bands and how bright it is over time.
- `silence_at_start_ms` near 0 for anything triggered by an action.
- `centroid_start_hz → centroid_end_hz` confirms opening (rising) or closing (falling).
- `low_below_120hz_pct` above ~45 %: most players won't hear it on phones and laptops.
- `warnings` must be empty or explained.

Fix what the numbers show, then hand it to the user. When they say "deeper", "less hiss",
"shorter", change that one thing (a new round of variants around their pick) instead of starting over.

## 7. Sounds that lead into another sound

A build-up (charge, riser, countdown) that hands over to a result sound must **release, not stop**:
- peak at the hand-over moment;
- then dip about 10 dB within 25–60 ms, so the result sits on top;
- close the filter, hold the pitch (a pitch that keeps rising clashes with the result) and stop the pulsing;
- fade over 0.4–0.6 s, a little reverb smooths it.

Make the file longer than the build, so the tail overlaps the next sound. Check that the tail ends before the build plays again.

Preview the mix before uploading:

`sfx overlay build.wav result.wav --at <hand-over s> --gain <result Volume x play volume> --base-gain <build Volume> --out PREFIX`

A hard cut shows as a vertical wall in the spectrogram. In testing, a build-up without a release was heard as "stops very abruptly".

## 8. Keep the game's sounds a family

- Look at the sounds already in the game before designing: match the key, timbre and loudness
  of related sounds (the reward sounds, the UI sounds).
- One file per sound; use runtime `pitch` for variations and combos.
- Respect any sounds the project has ruled out.
