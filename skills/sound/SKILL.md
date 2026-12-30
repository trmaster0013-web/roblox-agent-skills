---
name: sound
description: Make a new, original game sound effect from a description and put it into a Roblox game. Claude designs the sound as layered synthesis in code (free, no licence questions), renders 2-4 variants, checks them by measurement and spectrogram (it can't hear), lets the user listen and pick, then trims, loudness-matches, uploads it through Open Cloud and adds it to the game. Use it when the user says /sound, or asks for a new sound effect, SFX, a sound for a button, pickup, reward, hit, whoosh, ability, UI or anything in the game, or wants an existing sound remade or tweaked ("make it deeper", "less hiss"), even if they don't say "skill".
---

# /sound: from "I want a sound that…" to a sound playing in the game

The user describes a sound in words. Claude turns the words into a sound-design brief, writes a
short Python **recipe** that builds it from layers (transient → body → tail) with the `sfxkit`
toolkit, renders a few variants, checks them with numbers and spectrograms, and lets the user
listen and choose. The chosen one is prepared, uploaded to Roblox and added to the game.

**Claude cannot hear.** Every pick is a proposal; the user's ears decide. Describe variants by what
they're made of and how they move ("rising swoop into two bell notes, short sparkle tail"), never as
"sounds great".

## Files

| File | Read it when |
|---|---|
| `references/design.md` | Always, before writing a recipe: word → parameter table, layering, starting points for 25 kinds of game sound, how to check without ears |
| `scripts/sfxkit.py` | Writing a recipe: the module docstring lists every building block (oscillators, noise, FM, modal bells, filters and filter sweeps, envelopes, reverb, grains, drive…) |
| `assets/example_recipe.py` | Starting a new recipe: copy it |
| `references/roblox.md` | Preparing, uploading and adding the chosen sound to the game |

Command (prints JSON; numpy/scipy/matplotlib come from `uv`, nothing to install):

```sh
sh ~/.claude/skills/sound/scripts/sfx render RECIPE.py --out DIR [--open]
sh ~/.claude/skills/sound/scripts/sfx prepare IN.wav --name Name --out DIR [--rms -16]
sh ~/.claude/skills/sound/scripts/sfx analyze FILE.wav ...
sh ~/.claude/skills/sound/scripts/sfx play FILE.wav ...      # plays on the Mac's speakers
sh ~/.claude/skills/sound/scripts/sfx overlay A.wav B.wav --at 0.94 --gain 0.45 --out PREFIX   # preview two sounds mixed
```

## Workflow

1. **Context.** Read the project's audio notes, if it has any, and list the sounds already in the game. If the
   sound belongs with others (a reward tier, a set of UI clicks), match their key, timbre and loudness.
2. **Brief.** Fill in the brief from `references/design.md` §1 using the user's own words. Ask one
   short question only if something that changes the sound a lot is unclear (usually where it plays or
   how long). Otherwise make sensible choices and say what you chose.
3. **Recipe.** Write `<project>/audio/recipes/<Name>.py` (copy `assets/example_recipe.py`):
   `SOUND = {name, brief (quote the user), use}` and 2–4 variants that each differ in one clear
   way, each with a one-line docstring. Use the word table and starting points in `design.md`.
4. **Render.** `sfx render <project>/audio/recipes/<Name>.py --out <project>/audio/candidates/<Name>`.
5. **Check by eye and numbers.** Open `sheet.png` with the Read tool and read the JSON (design.md §6):
   attack where intended, pitch and brightness moving the right way, clean tail, no clicks (thin
   vertical lines across the spectrogram where nothing should start), `warnings` empty. Fix and re-render
   before showing anything. Two or three silent rounds are normal.
6. **User listens.** Run `sfx render ... --open` (or `open -g .../audition.html`) so the audition page
   opens in their default browser, where the audio plays. (The Claude browser pane does not play
   `file://` audio.) In your message, list
   the variants with a one-line description each and ask which one, or what to change.
7. **Iterate on their words.** "Deeper", "shorter", "less hiss", "more sparkle": change that one thing
   around the variant they liked and render a new round. Don't start over unless they ask.
8. **Into the game.** When they pick, follow `references/roblox.md`: `sfx prepare`, ask before uploading,
   upload with Open Cloud, add the Sound to the game, wire it where they asked, and playtest to prove it fires.
9. **Record and tidy.** Note the asset id and recipe in the project's docs, keep the recipe and the chosen WAV,
   and delete the other candidate renders you made. Tell the user the sound's name, where it plays and its volume, and that they should judge it in game.

## Hard rules

- Synthesis is free; don't use a paid sound service unless the user asks for one.
- Original sounds only. Library sounds may be layered in only where their licence allows. Don't imitate a recognisable sound from another game or show.
- Follow the game's art direction and age rating.
- Every layer gets an envelope; nothing ends in a click; no silence at the start of a sound that
  answers an action.
- Most energy above ~120 Hz, so phones and laptops can play it.
- A sound that leads into another sound releases under it instead of stopping (design.md §7); preview with `sfx overlay`.
- Upload only after `prepare` has finished (never in the same parallel batch).
- Don't claim a sound works in game until a playtest showed it firing.
