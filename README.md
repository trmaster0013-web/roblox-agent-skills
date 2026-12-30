# Roblox agent skills

Two skills for Claude Code and other agents that read `SKILL.md` files.

| Skill | What it does |
|---|---|
| [`cutscene`](skills/cutscene/SKILL.md) | Plans, builds and tests Roblox cutscenes. Includes a client runtime (`CutscenePlayer.luau`) that restores the camera and HUD on every exit, and a script that bakes a Blender camera into Roblox. |
| [`sound`](skills/sound/SKILL.md) | Designs original game sound effects in Python, renders variants to compare, and prepares the chosen one for Roblox. |

## Install

Copy the folders you want into `~/.claude/skills/`:

```sh
cp -R skills/cutscene skills/sound ~/.claude/skills/
```

## Requirements

- `cutscene`: Roblox Studio. Blender only if you animate the camera there. The test procedure uses the Roblox Studio MCP server.
- `sound`: [uv](https://docs.astral.sh/uv/), which fetches Python, numpy, scipy and matplotlib on first use. `sfx play` uses macOS's `afplay`.

These skills were made with help from Claude. Not affiliated with or endorsed by Roblox or the Blender Foundation.

License: [MIT](LICENSE)
