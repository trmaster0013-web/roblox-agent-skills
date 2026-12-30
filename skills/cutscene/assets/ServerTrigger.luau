--[[
ServerTrigger  (from the /cutscene skill): start a cutscene from server game logic, for one player or for everyone in sync.

Rules it follows:
  * The server never waits on the cutscene. Apply game results at once; the client shows them (essential events).
  * Send plain data (def name, anchor CFrame, start time), never an Instance created this frame: it arrives as nil
    on clients that haven't streamed it in yet.
  * Shared scenes start on the server clock: startServerTime = GetServerTimeNow() + lead, so every client prepares
    (loads animations and sounds) and then starts together.

Setup: a RemoteEvent ReplicatedStorage.Cutscenes.PlayCutscene, the CutscenePlayer module, and one definition module per
cutscene in ReplicatedStorage.Cutscenes, each returning function(opts) -> def (like ExampleCutscene).
]]

---------------------------------------------------------------- SERVER (a Script in ServerScriptService)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local remote = ReplicatedStorage.Cutscenes.PlayCutscene

local CutsceneServer = {}

-- One player only (reward, unlock). Everyone else keeps playing.
function CutsceneServer.playFor(player, defName, anchorCFrame, extra)
	remote:FireClient(player, defName, anchorCFrame, nil, extra)
end

-- Everyone, in sync (boss intro). lead = seconds of prepare time before t = 0.
function CutsceneServer.playForAll(defName, anchorCFrame, extra, lead)
	local start = workspace:GetServerTimeNow() + (lead or 0.6)
	remote:FireAllClients(defName, anchorCFrame, start, extra)
end

return CutsceneServer

---------------------------------------------------------------- CLIENT (a LocalScript in StarterPlayerScripts)
--[[
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local folder = ReplicatedStorage:WaitForChild("Cutscenes")
local Cutscene = require(folder:WaitForChild("CutscenePlayer"))

folder:WaitForChild("PlayCutscene").OnClientEvent:Connect(function(defName, anchorCFrame, startServerTime, extra)
	local module = folder:FindFirstChild(defName)
	if not (module and module:IsA("ModuleScript")) then
		warn("no cutscene named", defName)
		return
	end
	local opts = table.clone(extra or {})
	opts.anchor = anchorCFrame
	local def = require(module)(opts)
	def.startServerTime = startServerTime   -- nil for one-player scenes (local clock)
	local handle, why = Cutscene.play(def)
	if not handle then
		warn("cutscene", defName, "not played:", why) -- dead, another scene playing, or setup failed: nothing changed
	end
end)
]]
