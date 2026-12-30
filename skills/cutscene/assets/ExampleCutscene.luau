--[[
ExampleCutscene  (template from the /cutscene skill; copy, rename, edit)
A 6-second "something powerful arrives" moment showing every common piece:
- an establishing wide shot with a slow push;
- a low-angle orbit with handheld;
- a hero mediumClose on a third;
- an impact (shake, flash, and your own sound) on the biggest beat only;
- subtitle and title;
- an essential event and an exit blend.

Usage from a LocalScript:
	local Cutscene = require(ReplicatedStorage.Cutscenes.CutscenePlayer)
	local def = require(ReplicatedStorage.Cutscenes.ExampleCutscene)({ anchor = somePart, template = ReplicatedStorage.Actors.Boss })
	local handle, why = Cutscene.play(def)

Shot list (cinematography.md):
| # | t   | dur | size                 | angle              | FOV   | move          | transition |
| 1 | 0.0 | 1.8 | wide -> full         | front-left 35, eye | 45    | push in       | cut        |
| 2 | 1.8 | 2.2 | full, orbit          | low (-12)          | 40->34 | orbit 70 deg | cut on impact |
| 3 | 4.0 | 2.0 | mediumClose, right third | low (-8), 20  | 30    | static, handheld 0.3 | cut  |
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Cutscene = require(script.Parent:WaitForChild("CutscenePlayer"))

return function(opts)
	opts = opts or {}
	local actor -- set in setup

	return {
		name = "ExampleArrival",
		anchor = opts.anchor, -- Part/Model/CFrame where the moment happens; actor stands here facing LookVector
		letterbox = 0.11,
		skippable = true,
		exit = { blend = 0.6, ease = "Sine" },

		setup = function(ctx)
			-- Runs BEFORE the player is locked: anything that errors here cancels the scene with no side effects.
			local template = opts.template or error("ExampleCutscene needs opts.template (an R15 or rigged Model)")
			actor = template:Clone()
			actor.Name = "CutsceneActor"
			for _, d in actor:GetDescendants() do
				if d:IsA("BasePart") then
					d.Anchored = d.Name == "HumanoidRootPart" or not actor:FindFirstChildWhichIsA("Humanoid")
				end
			end
			actor:PivotTo(ctx.anchor * CFrame.new(0, 3, 0))
			actor.Parent = workspace
			ctx:keep(actor) -- destroyed automatically on every exit

			-- Shots are built here because the framing helpers need the real actor (world space).
			local wideStart = Cutscene.frame(actor, { size = "wide", yaw = 35, pitch = 6, fov = 45 })
			local wideEnd = Cutscene.frame(actor, { size = "full", yaw = 30, pitch = 4, fov = 45 })
			local center = actor:GetPivot().Position
			local look = center + Vector3.new(0, 1.5, 0)
			local front = math.deg(math.atan2(ctx.anchor.LookVector.Z, ctx.anchor.LookVector.X))
			local hero = Cutscene.frame(actor, { size = "mediumClose", yaw = 20, pitch = -8, fov = 30, thirds = "right" })

			ctx.def.shots = {
				{ duration = 1.8, space = "world", ease = "Sine", keys = { wideStart, wideEnd } },
				{
					duration = 2.2,
					space = "world",
					ease = "Quad",
					handheld = 0.25,
					keys = Cutscene.orbitKeys(center, look, front - 50, front + 20, 15, 12, -1, 0.5, 40, 34),
				},
				{ duration = 2.0, space = "world", handheld = 0.3, keys = { hero } },
			}
		end,

		shots = {}, -- filled in setup (an empty list is fine until then)

		events = {
			-- { at = 0.0, sound = "rbxassetid://<your whoosh>" },
			{ at = 0.2, subtitle = { text = "Something is coming...", dur = 1.5, typewriter = true } },
			-- the actor's own clip (made on an R15 rig). Replace the id; "player" would use the local character instead.
			-- { at = 1.6, anim = { rig = function() return actor end, id = "rbxassetid://<clip>", fade = 0.1 } },
			-- { at = 1.8, sound = "rbxassetid://<your impact>" },
			{ at = 1.8, shake = 0.6 }, -- biggest beat only (0.3 heavy, 0.6-0.8 finisher)
			{ at = 1.8, flash = { color = Color3.new(1, 1, 1), dur = 0.08 } },
			{ at = 4.1, title = { text = "THE ARRIVAL", sub = "a new challenger", dur = 1.7 } },
			-- essential: game state the player must see afterwards, even after SKIP or death
			{
				at = 5.9,
				essential = true,
				fn = function(ctx, instant)
					-- e.g. mark as seen so it can be skipped next time
					game.Players.LocalPlayer:SetAttribute("SeenExampleArrival", true)
				end,
			},
		},

		onEnd = function(ctx, skipped, reason)
			-- runs after the camera and HUD are restored
		end,
	}
end
