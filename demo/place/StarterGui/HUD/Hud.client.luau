local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local player = Players.LocalPlayer
local gui = script.Parent

local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 260, 0, 90)
panel.Position = UDim2.new(0, 12, 1, -102)
panel.BackgroundColor3 = Color3.fromRGB(20, 20, 28)
panel.BackgroundTransparency = 0.25
panel.Parent = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)
local layout = Instance.new("UIListLayout", panel)
layout.Padding = UDim.new(0, 4)
local pad = Instance.new("UIPadding", panel)
pad.PaddingLeft, pad.PaddingTop = UDim.new(0, 10), UDim.new(0, 8)

local function label(text, order)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, -10, 0, 22)
	l.BackgroundTransparency = 1
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextSize = 16
	l.Text = text
	l.LayoutOrder = order
	l.Parent = panel
	return l
end
local title = label("Roblox Luau on Godot", 1)
title.TextColor3 = Color3.fromRGB(120, 200, 255)
local speed = label("Speed: 0", 2)
local state = label("State: -", 3)

local button = Instance.new("TextButton")
button.Size = UDim2.new(0, 140, 0, 40)
button.Position = UDim2.new(1, -152, 1, -52)
button.Text = "Sprint: off"
button.TextSize = 18
button.BackgroundColor3 = Color3.fromRGB(60, 140, 255)
button.TextColor3 = Color3.new(1, 1, 1)
button.Parent = gui
Instance.new("UICorner", button)
local sprint = false
button.Activated:Connect(function()
	sprint = not sprint
	button.Text = sprint and "Sprint: on" or "Sprint: off"
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then hum.WalkSpeed = sprint and 32 or 16 end
end)

game:GetService("RunService").RenderStepped:Connect(function()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if root and hum then
		local v = root.AssemblyLinearVelocity
		speed.Text = string.format("Speed: %.1f", Vector3.new(v.X, 0, v.Z).Magnitude)
		state.Text = "State: " .. hum:GetState().Name
	end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.R then
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then hum.Health = 0 end
	end
end)
