--[[
CutscenePlayer  (from the /cutscene skill, v1.0)
A client ModuleScript that plays one cutscene definition: camera shots (authored keys or a camera baked
from Blender), timed events (animations, sounds, letterbox, fades, flashes, shake, subtitles, title cards,
moves, custom functions), player lock, HUD hiding, SKIP, and a guaranteed restore.

Put it in ReplicatedStorage (or StarterPlayerScripts) and require it from a LocalScript:

	local Cutscene = require(ReplicatedStorage.Cutscenes.CutscenePlayer)
	local handle, why = Cutscene.play(require(ReplicatedStorage.Cutscenes.Intro))
	if handle then local skipped, reason = handle:Wait() end

Rules this module enforces (lessons from real tests, see the skill's references):
  * Time runs on Heartbeat (os.clock), never on RenderStepped: RenderStepped stops when nothing is drawn
    (locked screen, hidden window), Heartbeat does not. Only the camera write is a render step.
  * Everything that can fail (setup, rig lookup, loading animations and sounds, streaming) runs BEFORE the
    player is locked. If it fails, nothing was changed.
  * Every exit (end, SKIP, death, an error in an event, Stop()) goes through one cleanup that restores the
    camera, FOV, HUD, CoreGui, billboards, movement, and destroys what the cutscene created.
  * Camera.Focus is set every frame so detail and streaming follow the shot, not the player.
  * GuiService.ReducedMotionEnabled turns off shake and handheld noise and softens flashes.

Definition (all fields optional unless marked):
	{
		name = "Intro",                         -- required; also the value of the player attribute CutscenePlaying
		anchor = CFrame | Vector3 | BasePart | Model | Attachment | function(ctx) -> one of these,
		                                        -- every Vector3 in shots/moves is in anchor space unless space="world"
		shots = { shot, ... },                  -- required (see below); played in order; may be filled in setup
		events = { { at = seconds, <one action> , essential = bool }, ... },
		duration = seconds,                     -- default: end of the last shot or event
		letterbox = 0.11,                       -- bar height as a fraction of the screen; false = none
		skippable = true, skipDelay = 0.6,      -- SKIP button appears after skipDelay
		lockMovement = true, hideGui = true, hideCoreGui = true, hideBillboards = true,
		exit = "cut" | { blend = 0.6, ease = "Sine" } | { flash = Color3 },   -- back to the player camera
		streamAround = { Vector3 (world) ... }, -- extra points to request streaming for (anchor is automatic)
		requireCharacter = true,                -- refuse to play while dead / no character
		setup = function(ctx) end,              -- before the lock: clone actors/props, ctx:keep(inst) to auto-destroy
		onEnd = function(ctx, skipped, reason) end,
		startServerTime = number,               -- sync: workspace:GetServerTimeNow() at which t = 0 (server fired it)
	}

Shot:
	{ start = s (default: previous shot's end), duration = s (required unless baked),
	  keys = { { pos = P, look = P, fov = 70, roll = 0, at = 0..1 }, ... },  -- 1 key = locked-off shot
	  ease = "Sine", easeDir = "InOut",       -- easing over the WHOLE shot (keys are passed through smoothly)
	  space = "anchor" | "world",
	  transition = "cut" | { blend = 0.5, ease = "Sine" },   -- from whatever the camera showed before
	  handheld = 0,                           -- 0..1 subtle noise for a hand-held feel
	  baked = <table from blender_camera_bake.py>, speed = 1 }  -- instead of keys
	P (a point) = Vector3 | BasePart | Model | Attachment | function(ctx) -> Vector3 (world)
	            | { target = Instance, offset = Vector3 (in the target's own space) }
	Keys may give cf = CFrame instead of pos/look (rotation is then slerped).

Event actions (one per event table):
	fn = function(ctx) end
	anim = { rig = Model | "player" | function(ctx)->Model, id = "rbxassetid://.." | Animation | KeyframeSequence,
	         fade = 0.15, speed = 1, weight = 1, looped = nil, priority = Enum.AnimationPriority.Action,
	         stopOnEnd = true, key = "name" }        -- key lets stopAnim find it
	stopAnim = { key = "name", fade = 0.2 }
	sound = "rbxassetid://.." | { id = .., volume = 1, speed = 1, looped = false, stopOnEnd = looped }
	shake = 0.6 | { amount = 0.6, decay = 1.2 }  -- trauma 0..1, decays per second
	flash = Color3 | { color = Color3, dur = 0.35 }
	fade = { to = 1 | 0, dur = 0.5, color = Color3 }   -- 1 = fully covered
	letterbox = true | false
	subtitle = { text = "..", dur = 2.5, speaker = "Name", color = Color3, typewriter = true }
	title = { text = "..", sub = "..", color = Color3, font = Enum.Font.., dur = 2 }
	move = { target = Model|BasePart, to = CFrame, dur = 1, ease = "Sine", easeDir = "InOut", space = "anchor" }
	essential = true  -> also runs (instantly, in order) when the cutscene is skipped or stopped early:
	                     use it for state the game needs afterwards (final positions, rewards, flags).
	An event reached more than 1 s late (startServerTime in the past, late join, long hitch) runs with
	instant = true: its end state is applied silently (no sound, subtitle, title, flash or shake).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
local ContentProvider = game:GetService("ContentProvider")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer

local M = {}
M.VERSION = "1.0"
M.ATTRIBUTE = "CutscenePlaying"

local CAM_STEP = "CutscenePlayer_Camera"
local LOCK_STEP = "CutscenePlayer_Lock"
local active = nil

------------------------------------------------------------------ small helpers
local function ease(a, style, dir)
	a = math.clamp(a, 0, 1)
	if style == nil or style == "Linear" then
		return a
	end
	return TweenService:GetValue(a, Enum.EasingStyle[style], Enum.EasingDirection[dir or "InOut"])
end

local function tween(o, t, props, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function reducedMotion()
	local ok, v = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	return ok and v == true
end

local function cframeOf(x)
	local t = typeof(x)
	if t == "CFrame" then
		return x
	elseif t == "Vector3" then
		return CFrame.new(x)
	elseif t == "Instance" then
		if x:IsA("BasePart") then
			return x.CFrame
		elseif x:IsA("Model") then
			return x:GetPivot()
		elseif x:IsA("Attachment") then
			return x.WorldCFrame
		end
	end
	error("CutscenePlayer: can't get a CFrame from " .. tostring(x))
end

local function pointOf(v, ctx, space)
	local t = typeof(v)
	if t == "Vector3" then
		return space == "world" and v or ctx.anchor * v
	elseif t == "Instance" then
		return cframeOf(v).Position
	elseif t == "function" then
		return v(ctx)
	elseif t == "table" then
		return cframeOf(v.target) * (v.offset or Vector3.zero)
	end
	error("CutscenePlayer: bad point " .. tostring(v))
end

-- centripetal Catmull-Rom (Barry-Goldman): passes through every key, no loops or overshoot cusps
local function catmull(p0, p1, p2, p3, u)
	local function knot(ti, a, b)
		return ti + math.max((b - a).Magnitude, 1e-4) ^ 0.5
	end
	local t0 = 0
	local t1 = knot(t0, p0, p1)
	local t2 = knot(t1, p1, p2)
	local t3 = knot(t2, p2, p3)
	local t = t1 + (t2 - t1) * u
	local a1 = p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
	local a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
	local a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
	local b1 = a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
	local b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
	return b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1))
end

-- key times 0..1: given "at" values, else by distance travelled (steady speed), else uniform
local function keyTimes(keys, positions)
	local n = #keys
	local times = table.create(n, 0)
	if n == 1 then
		times[1] = 0
		return times
	end
	if keys[1].at ~= nil then
		for i, k in keys do
			times[i] = k.at or (i - 1) / (n - 1)
		end
		return times
	end
	local total, acc = 0, { 0 }
	for i = 2, n do
		total += (positions[i] - positions[i - 1]).Magnitude
		acc[i] = total
	end
	for i = 1, n do
		times[i] = total > 1e-3 and acc[i] / total or (i - 1) / (n - 1)
	end
	return times
end

local function segment(times, s)
	local n = #times
	if n == 1 then
		return 1, 1, 0
	end
	for i = 1, n - 1 do
		if s <= times[i + 1] or i == n - 1 then
			local span = times[i + 1] - times[i]
			return i, i + 1, span > 0 and math.clamp((s - times[i]) / span, 0, 1) or 1
		end
	end
	return n, n, 0
end

local function spline(points, i, j, u)
	if i == j then
		return points[i]
	end
	local n = #points
	local p1, p2 = points[i], points[j]
	local p0 = i > 1 and points[i - 1] or p1 * 2 - p2
	local p3 = j < n and points[j + 1] or p2 * 2 - p1
	return catmull(p0, p1, p2, p3, u)
end

------------------------------------------------------------------ shot evaluation
local function evalKeys(shot, ctx, localT)
	local keys = shot.keys
	local dur = shot.duration or 0
	local s = ease(dur > 0 and localT / dur or 1, shot.ease or "Sine", shot.easeDir or "InOut")
	local space = shot.space
	local pos, looks, cfs = {}, {}, {}
	local useCf = keys[1].cf ~= nil
	for i, k in keys do
		if useCf then
			local c = space == "world" and k.cf or ctx.anchor * k.cf
			cfs[i] = c
			pos[i] = c.Position
		else
			pos[i] = pointOf(k.pos, ctx, space)
			looks[i] = pointOf(k.look, ctx, space)
		end
	end
	ctx._times = ctx._times or {}
	local times = ctx._times[shot]
	if not times then
		times = keyTimes(keys, pos)
		ctx._times[shot] = times
	end
	local i, j, u = segment(times, s)
	local p = spline(pos, i, j, u)
	local fovA, fovB = keys[i].fov or 70, keys[j].fov or keys[i].fov or 70
	local fov = fovA + (fovB - fovA) * u
	local rollA, rollB = keys[i].roll or 0, keys[j].roll or 0
	local roll = rollA + (rollB - rollA) * u
	local cf, look
	if useCf then
		local rot = cfs[i].Rotation:Lerp(cfs[j].Rotation, u)
		cf = CFrame.new(p) * rot
		look = p + cf.LookVector * 20
	else
		look = spline(looks, i, j, u)
		if (look - p).Magnitude < 1e-3 then
			look = p + Vector3.new(0, 0, -1)
		end
		cf = CFrame.lookAt(p, look)
	end
	if roll ~= 0 then
		cf *= CFrame.Angles(0, 0, math.rad(roll))
	end
	return cf, fov, look
end

local function evalBaked(shot, ctx, localT)
	local b = shot.baked
	local frames = b.frames
	local f = localT * (b.fps or 30) * (shot.speed or 1)
	local i = math.clamp(math.floor(f) + 1, 1, #frames)
	local j = math.min(i + 1, #frames)
	local u = math.clamp(f - (i - 1), 0, 1)
	if b._cutSet == nil then
		b._cutSet = {}
		for _, c in b.cuts or {} do
			b._cutSet[c] = true
		end
	end
	if b._cutSet[j] then
		u = 0 -- a camera cut between i and j: never interpolate across it
	end
	local a, c = frames[i], frames[j]
	local ca = CFrame.new(a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12])
	local cc = CFrame.new(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12])
	local world = (shot.space == "world") and ca:Lerp(cc, u) or ctx.anchor * ca:Lerp(cc, u)
	local fov = a[13] + (c[13] - a[13]) * u
	return world, fov, world.Position + world.LookVector * 20
end

local function shotDuration(shot)
	if shot.baked then
		return (#shot.baked.frames - 1) / (shot.baked.fps or 30) / (shot.speed or 1)
	end
	return shot.duration or 0
end

------------------------------------------------------------------ UI
local function makeUI()
	local gui = Instance.new("ScreenGui")
	gui.Name = "CutscenePlayer"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000
	gui.ScreenInsets = Enum.ScreenInsets.None
	local ui = { gui = gui }
	local function frame(name, z)
		local f = Instance.new("Frame")
		f.Name = name
		f.BorderSizePixel = 0
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.ZIndex = z
		f.Parent = gui
		return f
	end
	ui.top = frame("Top", 2)
	ui.top.AnchorPoint = Vector2.new(0, 1)
	ui.top.Position = UDim2.fromScale(0, 0)
	ui.bottom = frame("Bottom", 2)
	ui.bottom.Position = UDim2.fromScale(0, 1)
	ui.fade = frame("Fade", 8)
	ui.fade.Size = UDim2.fromScale(1, 1)
	ui.fade.BackgroundTransparency = 1
	ui.flash = frame("Flash", 9)
	ui.flash.Size = UDim2.fromScale(1, 1)
	ui.flash.BackgroundTransparency = 1

	local function label(name, parent, z)
		local l = Instance.new("TextLabel")
		l.Name = name
		l.BackgroundTransparency = 1
		l.TextColor3 = Color3.new(1, 1, 1)
		l.TextScaled = true
		l.Font = Enum.Font.GothamBold
		l.ZIndex = z
		l.Text = ""
		l.Parent = parent
		local s = Instance.new("UIStroke")
		s.Thickness = 2
		s.LineJoinMode = Enum.LineJoinMode.Round
		s.Parent = l
		return l
	end
	ui.subtitle = label("Subtitle", gui, 5)
	ui.subtitle.AnchorPoint = Vector2.new(0.5, 1)
	ui.subtitle.Size = UDim2.fromScale(0.7, 0.055)
	ui.subtitle.RichText = true
	ui.subtitle.Visible = false
	local tc = Instance.new("UITextSizeConstraint")
	tc.MaxTextSize = 34
	tc.Parent = ui.subtitle

	ui.title = Instance.new("Frame")
	ui.title.Name = "TitleCard"
	ui.title.BackgroundTransparency = 1
	ui.title.AnchorPoint = Vector2.new(0.5, 0.5)
	ui.title.Position = UDim2.fromScale(0.5, 0.72)
	ui.title.Size = UDim2.fromScale(0.7, 0.2)
	ui.title.ZIndex = 6
	ui.title.Visible = false
	ui.title.Parent = gui
	ui.titleScale = Instance.new("UIScale")
	ui.titleScale.Parent = ui.title
	ui.titleMain = label("Main", ui.title, 6)
	ui.titleMain.Size = UDim2.fromScale(1, 0.68)
	ui.titleSub = label("Sub", ui.title, 6)
	ui.titleSub.Position = UDim2.fromScale(0, 0.68)
	ui.titleSub.Size = UDim2.fromScale(1, 0.32)
	ui.titleMain.UIStroke.Thickness = 3

	ui.skip = Instance.new("TextButton")
	ui.skip.Name = "Skip"
	ui.skip.AnchorPoint = Vector2.new(1, 1)
	ui.skip.Position = UDim2.new(1, -20, 1, -16)
	ui.skip.Size = UDim2.fromOffset(104, 40)
	ui.skip.BackgroundColor3 = Color3.fromRGB(24, 22, 36)
	ui.skip.BackgroundTransparency = 0.15
	ui.skip.TextColor3 = Color3.new(1, 1, 1)
	ui.skip.Font = Enum.Font.GothamBold
	ui.skip.TextSize = 18
	ui.skip.Text = "SKIP  »"
	ui.skip.ZIndex = 10
	ui.skip.Visible = false
	ui.skip.Parent = gui
	Instance.new("UICorner", ui.skip).CornerRadius = UDim.new(0, 10)
	local st = Instance.new("UIStroke")
	st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	st.Color = Color3.new(1, 1, 1)
	st.Transparency = 0.6
	st.Thickness = 1.5
	st.Parent = ui.skip
	return ui
end

------------------------------------------------------------------ audio (Audio API: AudioPlayer -> Wire -> AudioDeviceOutput)
local function makeSound(spec, folder)
	if typeof(spec) == "string" then
		spec = { id = spec }
	end
	local ap = Instance.new("AudioPlayer")
	ap.Asset = spec.id
	ap.Volume = spec.volume or 1
	ap.PlaybackSpeed = spec.speed or 1
	ap.Looping = spec.looped == true
	ap.Parent = folder
	local out = Instance.new("AudioDeviceOutput")
	out.Parent = ap
	local w = Instance.new("Wire")
	w.SourceInstance = ap
	w.TargetInstance = out
	w.Parent = ap
	return ap, spec
end

------------------------------------------------------------------ public helpers for consistent framing
-- Distance at which a subject `height` studs tall fills `frac` of the frame height at vertical `fov` degrees.
function M.distanceFor(height, frac, fov)
	return (height / frac) / (2 * math.tan(math.rad(fov or 70) / 2))
end

-- Shot sizes as the fraction of the visible frame height the WHOLE subject would fill if fully shown, and where
-- the camera aims (fraction of subject height). Close shots crop the body, so the subject "overfills" the frame.
-- Calibrated for Roblox avatars (big heads: the head and hair are about a quarter to a third of the height),
-- not real human proportions: tested 2026-12-18, human-proportion values made "mediumClose" a face close-up.
M.SHOT_SIZES = {
	extremeWide = { fill = 0.12, aim = 0.5 },
	wide = { fill = 0.45, aim = 0.55 },
	full = { fill = 0.85, aim = 0.55 }, -- head to feet
	cowboy = { fill = 1.28, aim = 0.66 }, -- mid-thigh up
	medium = { fill = 1.6, aim = 0.73 }, -- waist up
	mediumClose = { fill = 2.0, aim = 0.78 }, -- chest up
	closeUp = { fill = 2.8, aim = 0.84 }, -- head and shoulders
	extremeCloseUp = { fill = 5.5, aim = 0.92 }, -- face / eyes
}

--[[ M.frame(subject, opts) -> { pos = Vector3, look = Vector3, fov = number } in WORLD space
	subject: Model | BasePart | { cf = CFrame (facing = LookVector), size = Vector3 }
	opts.size   = key of SHOT_SIZES (default "medium")
	opts.yaw    = degrees around the subject from its front (0 = facing camera, 90 = its left side seen, 180 = behind)
	opts.pitch  = degrees of camera height angle (positive = camera above looking down, negative = low angle looking up)
	opts.fov    = vertical FOV (default 40, a "50 mm"-ish cinematic lens)
	opts.thirds = "left" | "right" | nil  (puts the subject on that third; give lead room the way it faces)
	opts.aim    = override aim height fraction
	opts.letterbox = bar height used by the cutscene (default 0.11; pass false or 0 without bars): sizes are
	                 measured against the visible picture between the bars ]]
function M.frame(subject, opts)
	opts = opts or {}
	local cf, size
	if typeof(subject) == "Instance" then
		if subject:IsA("Model") then
			local bcf, s = subject:GetBoundingBox()
			cf, size = CFrame.new(bcf.Position) * subject:GetPivot().Rotation, s
		else
			cf, size = subject.CFrame, subject.Size
		end
	else
		cf, size = subject.cf, subject.size
	end
	local spec = M.SHOT_SIZES[opts.size or "medium"] or M.SHOT_SIZES.medium
	local fov = opts.fov or 40
	local h = math.max(size.Y, 0.5)
	local baseY = cf.Position.Y - h / 2
	local aimY = baseY + h * (opts.aim or spec.aim)
	local aim = Vector3.new(cf.Position.X, aimY, cf.Position.Z)
	local bars = opts.letterbox
	if bars == nil then
		bars = 0.11
	end
	local dist = M.distanceFor(h, spec.fill * (1 - 2 * (bars or 0)), fov)
	local yaw, pitch = math.rad(opts.yaw or 0), math.rad(opts.pitch or 0)
	local fwd = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	fwd = fwd.Magnitude > 1e-3 and fwd.Unit or Vector3.new(0, 0, -1)
	local dir = (CFrame.fromAxisAngle(Vector3.yAxis, yaw) * fwd) -- from subject toward camera
	local pos = aim + dir * dist * math.cos(pitch) + Vector3.new(0, dist * math.sin(pitch), 0)
	local look = aim
	if opts.thirds then
		local right = CFrame.lookAt(pos, aim).RightVector
		local halfW = dist * math.tan(math.rad(fov) / 2) * (16 / 9)
		local shift = halfW / 3 * (opts.thirds == "left" and 1 or -1)
		look = aim + right * shift
	end
	return { pos = pos, look = look, fov = fov }
end

-- Score candidate camera positions by clear sight lines to the subject's feet, middle and head.
-- Returns the best position and its score (0..1). Ignores characters and the subject itself.
function M.clearestView(subjectPos, subjectHeight, candidates, ignore)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = table.clone(ignore or {})
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(skip, p.Character)
		end
	end
	params.FilterDescendantsInstances = skip
	local best, bestScore = candidates[1], -1
	for _, c in candidates do
		local clear = 0
		for _, f in { 0.1, 0.5, 0.9 } do
			local from = subjectPos + Vector3.new(0, subjectHeight * f, 0)
			if not workspace:Raycast(from, c - from, params) then
				clear += 1
			end
		end
		local score = clear / 3
		if score > bestScore then
			best, bestScore = c, score
		end
		if score == 1 then
			break
		end
	end
	return best, bestScore
end

-- Keys for an orbit around `center` (world): from angle a0 to a1 (degrees, 0 = +X), radius r0->r1, height h0->h1.
function M.orbitKeys(center, look, a0, a1, r0, r1, h0, h1, fov0, fov1, steps)
	steps = steps or 4
	local keys = {}
	for i = 0, steps do
		local u = i / steps
		local a = math.rad(a0 + (a1 - a0) * u)
		local r = r0 + (r1 - r0) * u
		local pos = center + Vector3.new(math.cos(a) * r, h0 + (h1 - h0) * u, math.sin(a) * r)
		keys[i + 1] = { pos = pos, look = look, fov = (fov0 or 50) + ((fov1 or fov0 or 50) - (fov0 or 50)) * u, at = u }
	end
	return keys
end

function M.isPlaying()
	return active ~= nil
end

function M.current()
	return active
end

------------------------------------------------------------------ play
function M.play(def, opts)
	opts = opts or {}
	assert(type(def) == "table" and def.name and type(def.shots) == "table", "CutscenePlayer: def needs name and shots (shots may be filled in setup)")
	if active then
		if not opts.interrupt then
			return nil, "another cutscene is playing"
		end
		active:Stop("interrupted")
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if def.requireCharacter ~= false and (not hum or hum.Health <= 0) then
		return nil, "no living character"
	end

	local handle = { name = def.name, skipped = false, done = false }
	local doneEvent = Instance.new("BindableEvent")
	handle.Finished = doneEvent.Event
	active = handle

	local ctx = {
		def = def,
		player = player,
		character = char,
		humanoid = hum,
		camera = workspace.CurrentCamera,
		time = 0,
		reduced = reducedMotion(),
		_keep = {},
		_tracks = {},
		_sounds = {},
		_moves = {},
		trauma = 0,
		decay = 1.2,
	}
	function ctx:keep(inst)
		table.insert(self._keep, inst)
		return inst
	end
	function ctx:toWorld(v)
		return typeof(v) == "CFrame" and self.anchor * v or self.anchor * v
	end
	handle.ctx = ctx

	local conns = {}
	local hidden, hiddenBillboards, coreStates = {}, {}, {}
	local ui, folder
	local locked, cleaned = false, false
	local saved

	local function cleanup(skipped, reason)
		if cleaned then
			return
		end
		cleaned = true
		handle.done = true
		handle.skipped = skipped
		handle.reason = reason
		pcall(RunService.UnbindFromRenderStep, RunService, CAM_STEP)
		pcall(RunService.UnbindFromRenderStep, RunService, LOCK_STEP)
		for _, c in conns do
			c:Disconnect()
		end
		local cam = workspace.CurrentCamera
		if locked and saved then
			pcall(function()
				cam.CameraType = saved.type
				local subject = saved.subject
				if not (subject and subject:IsDescendantOf(game)) then
					local c = player.Character
					subject = c and c:FindFirstChildOfClass("Humanoid")
				end
				if subject then
					cam.CameraSubject = subject
				end
				cam.FieldOfView = saved.fov
				cam.CFrame = saved.cf
			end)
		end
		for _, g in hidden do
			if g.Parent then
				g.Enabled = true
			end
		end
		for _, b in hiddenBillboards do
			if b.Parent then
				b.Enabled = true
			end
		end
		for t, v in coreStates do
			pcall(StarterGui.SetCoreGuiEnabled, StarterGui, t, v)
		end
		for _, rec in ctx._tracks do
			if rec.stopOnEnd ~= false then
				pcall(rec.track.Stop, rec.track, rec.fade or 0.2)
			end
		end
		for _, rec in ctx._sounds do
			if rec.spec.stopOnEnd or rec.spec.looped then
				pcall(rec.ap.Stop, rec.ap)
			end
		end
		if ui then
			if def.exit and typeof(def.exit) == "table" and def.exit.flash and locked then
				ui.flash.BackgroundColor3 = def.exit.flash
				ui.flash.BackgroundTransparency = 0
				tween(ui.flash, 0.35, { BackgroundTransparency = 1 })
			end
			ui.skip.Visible = false
			ui.subtitle.Visible = false
			ui.title.Visible = false
			tween(ui.top, 0.3, { Position = UDim2.fromScale(0, 0) })
			tween(ui.bottom, 0.3, { Position = UDim2.fromScale(0, 1) })
			local g = ui.gui
			task.delay(0.4, function()
				g:Destroy()
			end)
		end
		for _, inst in ctx._keep do
			pcall(inst.Destroy, inst)
		end
		if folder then
			task.delay(skipped and 0 or 3, function()
				folder:Destroy()
			end)
		end
		pcall(player.SetAttribute, player, M.ATTRIBUTE, nil)
		if def.onEnd then
			local ok, err = pcall(def.onEnd, ctx, skipped, reason)
			if not ok then
				warn("CutscenePlayer onEnd:", err)
			end
		end
		if active == handle then
			active = nil
		end
		doneEvent:Fire(skipped, reason)
	end

	local function fail(stage, err)
		warn(("CutscenePlayer '%s' %s: %s"):format(def.name, stage, tostring(err)))
		if handle.Stop then
			handle:Stop("error") -- still runs the essential events, then cleans up
		else
			cleanup(true, "error")
		end
	end

	---------------------------------------------------------------- 1. prepare (nothing visible changes yet)
	local okPrep, prepErr = pcall(function()
		ctx.anchor = cframeOf(typeof(def.anchor) == "function" and def.anchor(ctx) or (def.anchor or CFrame.identity))
		folder = Instance.new("Folder")
		folder.Name = "Cutscene_" .. def.name
		folder.Parent = SoundService
		if def.setup then
			def.setup(ctx)
		end
		if #def.shots == 0 then
			error("no shots (fill def.shots, or ctx.def.shots in setup)")
		end
		-- streaming: ask for the area around the anchor and any extra points before the camera goes there
		if workspace.StreamingEnabled then
			local pts = { ctx.anchor.Position }
			for _, p in def.streamAround or {} do
				table.insert(pts, p)
			end
			for _, p in pts do
				pcall(player.RequestStreamAroundAsync, player, p, 2)
			end
		end
		-- animations and sounds are loaded now so the first frame of every cue is on time
		local preload = {}
		for _, ev in def.events or {} do
			if ev.anim then
				local a = ev.anim
				local rig = a.rig
				if rig == "player" then
					rig = char
				elseif type(rig) == "function" then
					rig = rig(ctx)
				end
				assert(typeof(rig) == "Instance", "anim.rig missing")
				local ctrl = rig:FindFirstChildOfClass("Humanoid") or rig:FindFirstChildOfClass("AnimationController")
				if not ctrl then
					ctrl = Instance.new("AnimationController")
					ctrl.Parent = rig
					ctx:keep(ctrl)
				end
				local animator = ctrl:FindFirstChildOfClass("Animator") or Instance.new("Animator", ctrl)
				local animation
				if typeof(a.id) == "Instance" and a.id:IsA("Animation") then
					animation = a.id
				else
					animation = Instance.new("Animation")
					if typeof(a.id) == "Instance" and a.id:IsA("KeyframeSequence") then
						-- Studio preview only: a temporary id that works in playtests, never in the live game
						animation.AnimationId = game:GetService("AnimationClipProvider"):RegisterAnimationClip(a.id)
					else
						animation.AnimationId = a.id
					end
				end
				local track = animator:LoadAnimation(animation)
				track.Priority = a.priority or Enum.AnimationPriority.Action
				if a.looped ~= nil then
					track.Looped = a.looped
				end
				ev._track = track
				ctx._tracks[a.key or (#ctx._tracks + 1)] = { track = track, stopOnEnd = a.stopOnEnd, fade = a.fade }
				table.insert(preload, animation)
			elseif ev.sound then
				local ap, spec = makeSound(ev.sound, folder)
				ev._ap = ap
				table.insert(ctx._sounds, { ap = ap, spec = spec })
			end
		end
		if #preload > 0 then
			ContentProvider:PreloadAsync(preload)
		end
		local deadline = os.clock() + 3
		for _, rec in ctx._sounds do
			while os.clock() < deadline and not select(2, pcall(function()
				return rec.ap.IsReady
			end)) do
				task.wait(0.05)
			end
		end
		-- timeline
		local cursor = 0
		for _, shot in def.shots do
			shot._start = shot.start or cursor
			shot._dur = shotDuration(shot)
			cursor = shot._start + shot._dur
		end
		local lastEvent = 0
		for _, ev in def.events or {} do
			lastEvent = math.max(lastEvent, ev.at or 0)
		end
		ctx.duration = def.duration or math.max(cursor, lastEvent)
		table.sort(def.events or {}, function(a, b)
			return (a.at or 0) < (b.at or 0)
		end)
	end)
	if not okPrep then
		fail("prepare", prepErr)
		return nil, "prepare failed: " .. tostring(prepErr)
	end
	if active ~= handle or (def.requireCharacter ~= false and (not hum.Parent or hum.Health <= 0)) then
		cleanup(true, "cancelled")
		return nil, "cancelled while preparing"
	end

	---------------------------------------------------------------- 2. take over the screen
	local cam = workspace.CurrentCamera
	saved = { cf = cam.CFrame, fov = cam.FieldOfView, type = cam.CameraType, subject = cam.CameraSubject }
	ui = makeUI()
	ui.gui.Parent = player:WaitForChild("PlayerGui")
	ctx.ui = ui
	locked = true
	player:SetAttribute(M.ATTRIBUTE, def.name)

	local pg = player.PlayerGui
	local function hideGui(g)
		if g ~= ui.gui and g:IsA("ScreenGui") and g.Enabled then
			g.Enabled = false
			table.insert(hidden, g)
			-- game HUD scripts often re-enable their ScreenGui (seen: a round timer); hold it hidden until cleanup
			table.insert(conns, g:GetPropertyChangedSignal("Enabled"):Connect(function()
				if g.Enabled and not cleaned then
					g.Enabled = false
				end
			end))
		end
	end
	if def.hideGui ~= false then
		for _, g in pg:GetChildren() do
			hideGui(g)
		end
		table.insert(conns, pg.ChildAdded:Connect(function(g)
			task.defer(hideGui, g)
		end))
	end
	if def.hideBillboards ~= false then
		for _, b in workspace:GetDescendants() do
			if b:IsA("BillboardGui") and b.Enabled then
				b.Enabled = false
				table.insert(hiddenBillboards, b)
			end
		end
		for _, b in pg:GetDescendants() do
			if b:IsA("BillboardGui") and b.Enabled then
				b.Enabled = false
				table.insert(hiddenBillboards, b)
			end
		end
	end
	if def.hideCoreGui ~= false then
		for _, t in Enum.CoreGuiType:GetEnumItems() do
			if t ~= Enum.CoreGuiType.All then
				local ok, v = pcall(StarterGui.GetCoreGuiEnabled, StarterGui, t)
				if ok and v then
					coreStates[t] = true
					pcall(StarterGui.SetCoreGuiEnabled, StarterGui, t, false)
				end
			end
		end
	end
	if def.lockMovement ~= false and hum then
		RunService:BindToRenderStep(LOCK_STEP, Enum.RenderPriority.Input.Value + 1, function()
			if hum.Parent then
				hum:Move(Vector3.zero, false)
				hum.Jump = false
			end
		end)
	end

	local box = def.letterbox
	if box == nil then
		box = 0.11
	end
	local function setLetterbox(on)
		local h = (on and box) and box or 0
		ui.top.Size = UDim2.fromScale(1, math.max(h, 0.001))
		ui.bottom.Size = UDim2.fromScale(1, math.max(h, 0.001))
		ui.top.AnchorPoint = Vector2.new(0, 1)
		tween(ui.top, 0.35, { Position = UDim2.fromScale(0, on and h or 0) })
		tween(ui.bottom, 0.35, { Position = UDim2.fromScale(0, on and (1 - h) or 1) })
		ui.subtitle.Position = UDim2.fromScale(0.5, (on and box) and (1 - h * 0.18) or 0.9)
	end
	setLetterbox(box ~= false)

	-- SKIP
	local skipRequested = false
	if def.skippable ~= false then
		task.delay(def.skipDelay or 0.6, function()
			if not cleaned then
				ui.skip.Visible = true
			end
		end)
		table.insert(conns, ui.skip.Activated:Connect(function()
			skipRequested = true
		end))
		table.insert(conns, UserInputService.InputBegan:Connect(function(input, processed)
			if processed or not ui.skip.Visible then
				return
			end
			if input.KeyCode == Enum.KeyCode.ButtonB or input.KeyCode == Enum.KeyCode.Backspace then
				skipRequested = true
			end
		end))
	end
	function handle:Skip()
		skipRequested = true
	end

	-- death / respawn ends it (camera goes back with the new character)
	if hum then
		table.insert(conns, hum.Died:Connect(function()
			handle:Stop("died")
		end))
	end
	table.insert(conns, player.CharacterRemoving:Connect(function()
		handle:Stop("character removed")
	end))

	---------------------------------------------------------------- 3. clock
	local t0 = os.clock()
	local function now()
		if def.startServerTime then
			return workspace:GetServerTimeNow() - def.startServerTime
		end
		return os.clock() - t0
	end

	---------------------------------------------------------------- 4. events
	local nextEvent = 1
	local events = def.events or {}

	local function runEvent(ev, instant)
		if ev.fn then
			ev.fn(ctx, instant)
		elseif ev.anim then
			local a = ev.anim
			ev._track:Play(instant and 0 or (a.fade or 0.15), a.weight or 1, a.speed or 1)
		elseif ev.stopAnim then
			local rec = ctx._tracks[ev.stopAnim.key]
			if rec then
				rec.track:Stop(instant and 0 or (ev.stopAnim.fade or 0.2))
			end
		elseif ev.sound then
			if not instant then
				ev._ap:Play()
			end
		elseif ev.shake then
			if not ctx.reduced and not instant then
				local s = type(ev.shake) == "table" and ev.shake or { amount = ev.shake }
				ctx.trauma = math.clamp(math.max(ctx.trauma, s.amount or 0.5), 0, 1)
				ctx.decay = s.decay or 1.2
			end
		elseif ev.flash then
			if not instant then
				local f = typeof(ev.flash) == "Color3" and { color = ev.flash } or ev.flash
				ui.flash.BackgroundColor3 = f.color or Color3.new(1, 1, 1)
				ui.flash.BackgroundTransparency = ctx.reduced and 0.6 or 0.05
				tween(ui.flash, f.dur or 0.35, { BackgroundTransparency = 1 })
			end
		elseif ev.fade then
			local f = ev.fade
			ui.fade.BackgroundColor3 = f.color or Color3.new(0, 0, 0)
			if instant then
				ui.fade.BackgroundTransparency = 1 - (f.to or 1)
			else
				tween(ui.fade, f.dur or 0.5, { BackgroundTransparency = 1 - (f.to or 1) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			end
		elseif ev.letterbox ~= nil then
			setLetterbox(ev.letterbox and box ~= false)
		elseif ev.subtitle then
			if not instant then
				local s = ev.subtitle
				local text = s.speaker and ("<b>" .. s.speaker .. ":</b> " .. s.text) or s.text
				ui.subtitle.Text = text
				ui.subtitle.TextColor3 = s.color or Color3.new(1, 1, 1)
				ui.subtitle.MaxVisibleGraphemes = (s.typewriter == false or ctx.reduced) and -1 or 0
				ui.subtitle.Visible = true
				local token = {}
				ctx._subToken = token
				task.spawn(function()
					if ui.subtitle.MaxVisibleGraphemes == 0 then
						local total = utf8.len(ui.subtitle.ContentText) or #s.text
						local start = os.clock()
						while ctx._subToken == token and not cleaned do
							local n = math.floor((os.clock() - start) * (s.cps or 45))
							ui.subtitle.MaxVisibleGraphemes = n >= total and -1 or n
							if n >= total then
								break
							end
							RunService.Heartbeat:Wait()
						end
					end
					local hold = (s.dur or math.max(1.5, #s.text / 15)) - 0.0
					local stop = os.clock() + hold
					while ctx._subToken == token and not cleaned and os.clock() < stop do
						RunService.Heartbeat:Wait()
					end
					if ctx._subToken == token and not cleaned then
						ui.subtitle.Visible = false
					end
				end)
			end
		elseif ev.title then
			if not instant then
				local tt = ev.title
				ui.titleMain.Text = tt.text or ""
				ui.titleSub.Text = tt.sub or ""
				ui.titleMain.Font = tt.font or Enum.Font.FredokaOne
				ui.titleSub.Font = tt.subFont or tt.font or Enum.Font.FredokaOne
				ui.titleMain.TextColor3 = tt.color or Color3.new(1, 1, 1)
				ui.titleSub.TextColor3 = tt.subColor or Color3.new(1, 1, 1)
				for _, l in { ui.titleMain, ui.titleSub } do
					l.TextTransparency = 0
					l.UIStroke.Transparency = 0
					l.UIStroke.Color = tt.stroke or Color3.new(0, 0, 0)
				end
				ui.title.Visible = true
				ui.titleScale.Scale = ctx.reduced and 1 or 1.6
				if not ctx.reduced then
					tween(ui.titleScale, 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
				end
				local token = {}
				ctx._titleToken = token
				task.delay(tt.dur or 2, function()
					if ctx._titleToken ~= token or cleaned then
						return
					end
					for _, l in { ui.titleMain, ui.titleSub } do
						tween(l, 0.25, { TextTransparency = 1 })
						tween(l.UIStroke, 0.25, { Transparency = 1 })
					end
					task.delay(0.3, function()
						if ctx._titleToken == token and not cleaned then
							ui.title.Visible = false
						end
					end)
				end)
			end
		elseif ev.move then
			local mv = ev.move
			local target = mv.target
			local to = mv.space == "world" and mv.to or ctx.anchor * mv.to
			if instant or (mv.dur or 0) <= 0 then
				if target:IsA("Model") then
					target:PivotTo(to)
				else
					target.CFrame = to
				end
			else
				table.insert(ctx._moves, { target = target, from = cframeOf(target), to = to, t0 = ctx.time, dur = mv.dur, ease = mv.ease or "Sine", dir = mv.easeDir or "InOut" })
			end
		end
	end

	function handle:Stop(reason)
		if cleaned then
			return
		end
		-- run the essential events that have not happened yet, instantly and in order
		for i = nextEvent, #events do
			local ev = events[i]
			if ev.essential then
				local ok, err = pcall(runEvent, ev, true)
				if not ok then
					warn("CutscenePlayer essential event:", err)
				end
			end
		end
		nextEvent = #events + 1
		for _, mv in ctx._moves do
			pcall(function()
				if mv.target:IsA("Model") then
					mv.target:PivotTo(mv.to)
				else
					mv.target.CFrame = mv.to
				end
			end)
		end
		cleanup(true, reason or "stopped")
	end

	---------------------------------------------------------------- 5. camera (render step: writes only)
	cam.CameraType = Enum.CameraType.Scriptable
	local lastCf, lastFov = saved.cf, saved.fov
	local currentShot, shotEnterCf, shotEnterFov = nil, saved.cf, saved.fov
	local lastRender = os.clock()
	RunService:BindToRenderStep(CAM_STEP, Enum.RenderPriority.Camera.Value + 1, function()
		local ok, err = pcall(function()
			local t = now()
			local dt = os.clock() - lastRender
			lastRender = os.clock()
			ctx.trauma = math.max(0, ctx.trauma - ctx.decay * dt)
			local shot
			for _, s in def.shots do
				if t >= s._start then
					shot = s
				end
			end
			shot = shot or def.shots[1]
			if shot ~= currentShot then
				currentShot = shot
				shotEnterCf, shotEnterFov = lastCf, lastFov
			end
			local localT = math.clamp(t - shot._start, 0, shot._dur)
			local cf, fov, look
			if shot.baked then
				cf, fov, look = evalBaked(shot, ctx, localT)
			else
				cf, fov, look = evalKeys(shot, ctx, localT)
			end
			local tr = shot.transition
			if typeof(tr) == "table" and tr.blend and localT < tr.blend then
				local a = ease(localT / tr.blend, tr.ease or "Sine", tr.easeDir or "InOut")
				cf = shotEnterCf:Lerp(cf, a)
				fov = shotEnterFov + (fov - shotEnterFov) * a
			end
			if not ctx.reduced then
				local n = t * 25
				local hh = shot.handheld or 0
				if hh > 0 then
					local k = t * 0.9
					cf *= CFrame.Angles(math.rad(math.noise(k, 1.3) * 0.8 * hh), math.rad(math.noise(k, 5.1) * 0.8 * hh), math.rad(math.noise(k, 9.7) * 0.4 * hh))
				end
				local s = ctx.trauma * ctx.trauma
				if s > 0 then
					cf *= CFrame.Angles(math.rad(math.noise(n, 0.5) * 3 * s), math.rad(math.noise(n, 7.5) * 3 * s), math.rad(math.noise(n, 13.5) * 2 * s))
				end
			end
			-- exit blend back toward the player's own view
			local ex = def.exit
			if typeof(ex) == "table" and ex.blend and t > ctx.duration - ex.blend then
				local a = ease((t - (ctx.duration - ex.blend)) / ex.blend, ex.ease or "Sine", "InOut")
				cf = cf:Lerp(saved.cf, a)
				fov = fov + (saved.fov - fov) * a
			end
			-- the default camera scripts put CameraType back to Custom (seen in tests), so assert it every frame
			if cam.CameraType ~= Enum.CameraType.Scriptable then
				cam.CameraType = Enum.CameraType.Scriptable
			end
			cam.CFrame = cf
			cam.FieldOfView = math.clamp(fov, 1, 120)
			cam.Focus = CFrame.new(look)
			lastCf, lastFov = cf, fov
		end)
		if not ok then
			task.defer(fail, "camera", err)
		end
	end)

	---------------------------------------------------------------- 6. main loop (Heartbeat: keeps going when nothing renders)
	table.insert(conns, RunService.Heartbeat:Connect(function()
		if cleaned then
			return
		end
		local t = now()
		ctx.time = t
		while nextEvent <= #events and (events[nextEvent].at or 0) <= t do
			local ev = events[nextEvent]
			nextEvent += 1
			-- more than 1 s overdue (late join / startServerTime in the past / long hitch):
			-- apply its state silently instead of replaying old subtitles, sounds and flashes
			local late = t - (ev.at or 0) > 1
			local ok, err = pcall(runEvent, ev, late)
			if not ok then
				fail("event at " .. tostring(ev.at), err)
				return
			end
		end
		for i = #ctx._moves, 1, -1 do
			local mv = ctx._moves[i]
			local a = ease((t - mv.t0) / mv.dur, mv.ease, mv.dir)
			local cf = mv.from:Lerp(mv.to, a)
			if mv.target:IsA("Model") then
				mv.target:PivotTo(cf)
			else
				mv.target.CFrame = cf
			end
			if a >= 1 then
				table.remove(ctx._moves, i)
			end
		end
		if skipRequested then
			handle.skipped = true
			handle:Stop("skipped")
			return
		end
		if t >= ctx.duration then
			cleanup(false, "finished")
		end
	end))

	function handle:Wait()
		if not handle.done then
			doneEvent.Event:Wait()
		end
		return handle.skipped, handle.reason
	end

	return handle
end

return M
