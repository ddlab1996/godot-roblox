local tool = script.Parent
local player = game:GetService("Players").LocalPlayer
local mouse = player:GetMouse()

tool.Activated:Connect(function()
	local handle = tool:FindFirstChild("Handle")
	if not handle then return end
	local rocket = Instance.new("Part")
	rocket.Size = Vector3.new(0.6, 0.6, 2)
	rocket.Color = Color3.fromRGB(255, 90, 40)
	rocket.Material = Enum.Material.Neon
	rocket.CanCollide = false
	rocket.CFrame = CFrame.lookAt(handle.Position, mouse.Hit.Position)
	local att = Instance.new("Attachment", rocket)
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.MaxForce = math.huge
	lv.VectorVelocity = rocket.CFrame.LookVector * 90
	lv.Parent = rocket
	rocket.Parent = workspace
	rocket.Touched:Connect(function(hit)
		if hit:IsDescendantOf(player.Character) or not rocket.Parent then return end
		local e = Instance.new("Explosion")
		e.Position = rocket.Position
		e.BlastRadius = 8
		e.DestroyJointRadiusPercent = 0
		e.Parent = workspace
		rocket:Destroy()
	end)
	game:GetService("Debris"):AddItem(rocket, 4)
end)
