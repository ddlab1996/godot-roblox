-- Demo world: everything here is plain Roblox Luau.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Config)

local function part(props)
	local p = Instance.new(props.ClassName or "Part")
	p.Anchored = props.Anchored ~= false
	for k, v in props do
		if k ~= "ClassName" and k ~= "Parent" and k ~= "Anchored" then p[k] = v end
	end
	p.Parent = props.Parent or workspace
	return p
end

-- leaderstats
Players.PlayerAdded:Connect(function(player)
	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Parent = stats
	stats.Parent = player
end)

-- Heartbeat spinner
local spinner = part({ Name = "Spinner", Size = Vector3.new(14, 1, 2), Position = Vector3.new(-20, 2, -20), Color = Color3.fromRGB(255, 80, 80), Material = Enum.Material.Neon })
local angle = 0
RunService.Heartbeat:Connect(function(dt)
	angle += dt * 2
	spinner.CFrame = CFrame.new(-20, 2, -20) * CFrame.Angles(0, angle, 0)
end)

-- AlignPosition elevator
local lift = part({ Name = "Lift", Anchored = false, Size = Vector3.new(8, 1, 8), Position = Vector3.new(25, 1, -10), Color = Color3.fromRGB(240, 200, 60) })
local liftAtt = Instance.new("Attachment", lift)
local align = Instance.new("AlignPosition")
align.Mode = Enum.PositionAlignmentMode.OneAttachment
align.Attachment0 = liftAtt
align.MaxForce = 1e7
align.Responsiveness = 8
align.Position = lift.Position
align.Parent = lift
local orient = Instance.new("AlignOrientation")
orient.Mode = Enum.OrientationAlignmentMode.OneAttachment
orient.Attachment0 = liftAtt
orient.MaxTorque = 1e7
orient.Responsiveness = 40
orient.Parent = lift
part({ Name = "Ledge", Size = Vector3.new(16, 1, 16), Position = Vector3.new(25, 20, -24), Color = Color3.fromRGB(120, 200, 120) })
task.spawn(function()
	while true do
		align.Position = Vector3.new(25, 1, -10)
		task.wait(4)
		align.Position = Vector3.new(25, 20, -10)
		task.wait(4)
	end
end)

-- BodyVelocity launch pad
local pad = part({ Name = "LaunchPad", Size = Vector3.new(6, 0.4, 6), Position = Vector3.new(0, 0.2, 25), Color = Color3.fromRGB(80, 255, 120), Material = Enum.Material.Neon })
local cooldown = {}
pad.Touched:Connect(function(hit)
	local hum = hit.Parent:FindFirstChildOfClass("Humanoid")
	local root = hit.Parent:FindFirstChild("HumanoidRootPart")
	if not hum or not root or cooldown[hum] then return end
	cooldown[hum] = true
	local bv = Instance.new("BodyVelocity")
	bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
	bv.Velocity = Vector3.new(0, Config.LaunchSpeed, 40)
	bv.Parent = root
	game:GetService("Debris"):AddItem(bv, 0.25)
	task.wait(1)
	cooldown[hum] = nil
end)

-- Coins
local function coin(pos)
	local c = part({ Name = "Coin", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 2, 2), Position = pos, Color = Color3.fromRGB(255, 210, 40), Material = Enum.Material.Neon, CanCollide = false })
	c.Orientation = Vector3.new(0, 0, 90)
	c.Touched:Connect(function(hit)
		local player = Players:GetPlayerFromCharacter(hit.Parent)
		if player and c.Parent then
			player.leaderstats.Coins.Value += Config.CoinValue
			c:Destroy()
			task.delay(5, function() coin(pos) end)
		end
	end)
end
for i = 1, 8 do
	coin(Vector3.new(math.cos(i) * 18, 2, math.sin(i) * 18))
end

-- ProximityPrompt door
local door = part({ Name = "Door", Size = Vector3.new(6, 9, 1), Position = Vector3.new(-10, 4.5, -35), Color = Color3.fromRGB(140, 90, 60), Material = Enum.Material.Wood })
part({ Name = "Wall", Size = Vector3.new(30, 10, 1), Position = Vector3.new(-28, 5, -35), Color = Color3.fromRGB(200, 200, 210), Material = Enum.Material.Brick })
local prompt = Instance.new("ProximityPrompt")
prompt.ActionText = "Open"
prompt.ObjectText = "Door"
prompt.HoldDuration = 0.5
prompt.Parent = door
local open = false
prompt.Triggered:Connect(function()
	open = not open
	prompt.ActionText = open and "Close" or "Open"
	TweenService:Create(door, TweenInfo.new(0.6, Enum.EasingStyle.Quad), {
		CFrame = open and CFrame.new(-13, 4.5, -32) * CFrame.Angles(0, math.rad(90), 0) or CFrame.new(-10, 4.5, -35),
	}):Play()
end)

-- ClickDetector
local button = part({ Name = "Button", Size = Vector3.new(3, 3, 3), Position = Vector3.new(10, 1.5, -15), Color = Color3.fromRGB(80, 120, 255) })
local click = Instance.new("ClickDetector", button)
click.MouseClick:Connect(function()
	button.Color = Color3.fromHSV(math.random(), 0.8, 1)
	local e = Instance.new("Explosion")
	e.Position = button.Position + Vector3.new(0, 4, 0)
	e.BlastRadius = 6
	e.BlastPressure = 200000
	e.DestroyJointRadiusPercent = 0
	e.Parent = workspace
end)

-- A loose stack of crates for the explosion to scatter.
for x = 0, 2 do
	for y = 0, 2 do
		part({ Name = "Crate", Anchored = false, Size = Vector3.new(2, 2, 2), Position = Vector3.new(14 + x * 2.1, 1 + y * 2.05, -15), Color = Color3.fromRGB(160, 120, 70), Material = Enum.Material.WoodPlanks })
	end
end

-- NPC walking a patrol with MoveTo
local npc = workspace:FindFirstChild("NPC")
if not npc then
	npc = Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"))
	npc.Name = "NPC"
	npc:PivotTo(CFrame.new(-25, 4, 15))
	npc.Parent = workspace
end
local npcHum = npc:WaitForChild("Humanoid")
npcHum.WalkSpeed = Config.NpcSpeed
task.spawn(function()
	local points = { Vector3.new(-25, 3, 15), Vector3.new(-5, 3, 35), Vector3.new(-40, 3, 40) }
	local i = 1
	while npcHum.Health > 0 do
		npcHum:MoveTo(points[i])
		npcHum.MoveToFinished:Wait()
		i = i % #points + 1
		task.wait(0.5)
	end
end)

