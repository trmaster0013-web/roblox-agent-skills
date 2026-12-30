# Putting a finished sound into a Roblox game

## 1. Prepare

```sh
sh ~/.claude/skills/sound/scripts/sfx prepare CANDIDATE.wav --name Sound_Name --out <project>/audio/final
```

Trims silence at the start, fades the last 30 ms, matches loudness (about −16 dB RMS by default; use
`--rms -20` for quiet UI or ambience, `--rms -13` for a big reward), keeps peaks at −1 dB.

Name it like the game's existing sounds. If there is no pattern yet, `Category_What` works well
(`Coin_Collect`, `Reward_Epic`, `Shield_Hit`).

## 2. Upload

Uploading adds an asset to the user's Roblox account, so ask first. The user can upload the WAV in Studio
(Asset Manager) or on the Creator Dashboard. With the Roblox Studio MCP server, `open_cloud_invoke` does it:

```json
{ "method": "POST", "endpoint": "/assets/v1/assets",
  "body": "{\"request\":{\"assetType\":\"Audio\",\"displayName\":\"Sound Name\",\"description\":\"what it is\",\"creationContext\":{\"creator\":{\"userId\":\"YOUR_USER_ID\"}}}}",
  "files": [{ "name": "fileContent", "path": "<absolute path to the prepared WAV>", "contentType": "audio/wav" }],
  "scopes": ["asset:read", "asset:write"] }
```

Use the id of the account that owns the game (for a group game, `groupId` in place of `userId`). The answer holds an operation path.
Poll `GET /assets/v1/operations/<id>` (scope `asset:read`) until `done` is true; `response.assetId` is the ID.
A new sound plays in Studio even while moderation is still "Reviewing".

## 3. Add it to the game

- Create a `Sound` where the game keeps its sounds (a folder such as `SoundService.SFX` is common) with
  `SoundId = "rbxassetid://<id>"` and a starting `Volume` (0.35 to 0.75 suits most; match the related sounds).
- Play it the way the game already does. If it has no audio module, `sound:Play()` from a client script is enough.
  For a 3D sound, parent a copy to the part. Vary `PlaybackSpeed` for combos and repeats.
- Wire it only where the user asked. If they only asked for the sound, add it, tell them its name and ask where it should play.
- For a bed under something of varying length, make the file longer than the longest case, with its own fade at the
  end, and fade it out when the action ends or is cancelled.
- Find the real moment by logging sounds in a playtest before hooking a sound to a function: function names can mislead.

## 4. Test without ears

- During a playtest, log sounds as they are added or played, to prove it fires at the right moment and once.
- Check the console for "Failed to load sound" errors.
- Ask the user to judge how it sounds in the game.

## 5. Record it

- Note the name, asset ID, volume and recipe path in the project's docs, if it has any.
- Keep the recipe, so the sound can be re-made or tweaked later.

## Rules that apply to every sound

- When the user wants a sound removed or changed by describing it, don't guess which one: list the game's sounds and let them name it.
- Original sounds only: synthesised here, or layered from sounds whose licences allow it.
