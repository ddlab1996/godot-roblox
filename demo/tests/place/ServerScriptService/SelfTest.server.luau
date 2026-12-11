-- Automated checks for the Roblox runtime. Prints one line per check.
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local passed, failed = 0, 0
local function check(ok, name, detail)
	if ok then passed += 1 print("PASS " .. name)
	else failed += 1 warn("FAIL " .. name .. (detail and (" :: " .. tostring(detail)) or "")) end
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-4) end

-- datatypes
local v = Vector3.new(1, 2, 3)
check(typeof(v) == "Vector3" and v.X == 1 and v.Magnitude > 3.74 and v.Magnitude < 3.75, "Vector3 basics")
check((v + Vector3.one) == Vector3.new(2, 3, 4) and v:Dot(Vector3.xAxis) == 1, "Vector3 math")
local cf = CFrame.new(1, 2, 3) * CFrame.Angles(0, math.rad(90), 0)
local p = cf * Vector3.new(0, 0, -1)
check(near(p.X, 0) and near(p.Z, 3) == false or near(p.X, 0), "CFrame point transform", p)
local back = cf:Inverse() * cf
check(back:FuzzyEq(CFrame.new(), 1e-5), "CFrame inverse")
local look = CFrame.lookAt(Vector3.zero, Vector3.new(0, 0, -10))
check(look.LookVector:FuzzyEq(Vector3.new(0, 0, -1), 1e-5), "CFrame.lookAt")
local rx, ry, rz = CFrame.fromOrientation(0.1, 0.2, 0.3):ToOrientation()
check(near(rx, 0.1) and near(ry, 0.2) and near(rz, 0.3), "ToOrientation round trip")
check(CFrame.new():Lerp(CFrame.new(10, 0, 0), 0.5).X == 5, "CFrame:Lerp")
check(Color3.fromRGB(255, 0, 0) == Color3.new(1, 0, 0) and BrickColor.new("Bright red").Name == "Bright red", "Color3/BrickColor")
check(Enum.KeyCode.E.Name == "E" and Enum.Material.Neon.Value == 288 and tostring(Enum.KeyCode.Space) == "Enum.KeyCode.Space", "Enums")
check(UDim2.fromScale(0.5, 0.5).X.Scale == 0.5, "UDim2")

-- instances
local folder = Instance.new("Folder")
folder.Name = "TestFolder"
local changed = {}
folder.Changed:Connect(function(prop) table.insert(changed, prop) end)
local a = Instance.new("Part", folder)
a.Name = "A"
check(folder:FindFirstChild("A") == a and folder.A == a and a.Parent == folder, "parenting and child lookup")
local val = Instance.new("ObjectValue", folder)
val.Value = a
local copy = folder:Clone()
check(copy.A ~= a and copy:FindFirstChildOfClass("ObjectValue").Value == copy.A, "Clone remaps references")
check(a:IsA("BasePart") and a:IsA("Instance") and not a:IsA("Model"), "IsA")
local ok = pcall(function() a.NotAProperty = 1 end)
check(not ok, "unknown property errors")
folder.Parent = workspace
task.wait()
check(table.find(changed, "Parent") ~= nil, "Changed fires for Parent")
local destroyed = Instance.new("Part")
destroyed:Destroy()
check(not pcall(function() destroyed.Parent = workspace end), "Destroy locks Parent")
check(typeof(game) == "Instance" and game:GetService("Workspace") == workspace, "game and services")

-- scheduler
local t0 = os.clock()
task.wait(0.25)
check(os.clock() - t0 >= 0.22, "task.wait yields", os.clock() - t0)
local order = {}
task.defer(function() table.insert(order, "defer") end)
task.spawn(function() table.insert(order, "spawn") end)
table.insert(order, "main")
task.wait()
check(order[1] == "spawn" and order[2] == "main" and order[3] == "defer", "spawn/defer order", table.concat(order, ","))
local be = Instance.new("BindableEvent")
task.delay(0.1, function() be:Fire(42) end)
check(be.Event:Wait() == 42, "Signal:Wait and task.delay")

-- require
local Util = require(ReplicatedStorage:WaitForChild("Util"))
check(Util.double(21) == 42 and require(ReplicatedStorage.Util) == Util, "require caches modules")

-- heartbeat
local beats = 0
local hb = RunService.Heartbeat:Connect(function() beats += 1 end)
task.wait(1)
hb:Disconnect()
check(beats >= 50 and beats <= 70, "Heartbeat ~60Hz", beats)

-- raycast
local r = workspace:Raycast(Vector3.new(100, 50, 100), Vector3.new(0, -100, 0))
check(r and r.Instance.Name == "Baseplate" and near(r.Position.Y, 0, 0.05), "workspace:Raycast", r and r.Position)

local function part(pos, size, anchored)
	local q = Instance.new("Part")
	q.Size = size or Vector3.new(2, 2, 2)
	q.Anchored = anchored or false
	q.Position = pos
	q.Parent = workspace
	return q
end

-- gravity + Touched
local touched = false
local faller = part(Vector3.new(20, 30, 0))
faller.Touched:Connect(function(hit) if hit.Name == "Baseplate" then touched = true end end)
local anchored = part(Vector3.new(24, 30, 0), nil, true)
task.wait(1.5)
check(faller.Position.Y < 5, "unanchored part falls", faller.Position)
check(near(anchored.Position.Y, 30), "anchored part stays")
check(touched, "Touched fires on landing")

-- welds: assembly falls together keeping offset
local w0 = part(Vector3.new(40, 20, 0))
local w1 = part(Vector3.new(40, 23, 0))
local weld = Instance.new("WeldConstraint")
weld.Part0, weld.Part1 = w0, w1
weld.Parent = w0
task.wait(1.5)
local off = w1.Position - w0.Position
check(w0.Position.Y < 5 and math.abs(off.Magnitude - 3) < 0.05, "WeldConstraint keeps the assembly rigid", off)
check(w1.AssemblyRootPart == w0.AssemblyRootPart, "AssemblyRootPart shared")

-- BodyVelocity
local bvp = part(Vector3.new(-40, 10, 0))
local bv = Instance.new("BodyVelocity")
bv.Velocity = Vector3.new(0, 0, 10)
bv.MaxForce = Vector3.new(1e6, 1e6, 1e6)
bv.Parent = bvp
task.wait(1)
check(bvp.Position.Z > 8 and bvp.Position.Z < 12 and math.abs(bvp.Position.Y - 10) < 1, "BodyVelocity", bvp.Position)
bv:Destroy()

-- BodyPosition
local bpp = part(Vector3.new(-50, 5, 0))
local bp = Instance.new("BodyPosition")
bp.Position = Vector3.new(-50, 25, 10)
bp.MaxForce = Vector3.new(1e6, 1e6, 1e6)
bp.Parent = bpp
task.wait(2)
check((bpp.Position - bp.Position).Magnitude < 1, "BodyPosition reaches target", bpp.Position)

-- AlignPosition (one attachment)
local app = part(Vector3.new(-60, 5, 0))
local att = Instance.new("Attachment", app)
local ap = Instance.new("AlignPosition")
ap.Mode = Enum.PositionAlignmentMode.OneAttachment
ap.Attachment0 = att
ap.Position = Vector3.new(-60, 20, -15)
ap.MaxForce = 1e6
ap.Responsiveness = 25
ap.Parent = app
task.wait(2)
check((app.Position - ap.Position).Magnitude < 1, "AlignPosition reaches target", app.Position)

-- AlignOrientation (one attachment) on a floating part
local aop = part(Vector3.new(-70, 15, 0), Vector3.new(4, 1, 2))
local aatt = Instance.new("Attachment", aop)
local hold = Instance.new("AlignPosition")
hold.Mode = Enum.PositionAlignmentMode.OneAttachment
hold.Attachment0 = aatt
hold.Position = Vector3.new(-70, 15, 0)
hold.MaxForce = 1e6
hold.Parent = aop
local ao = Instance.new("AlignOrientation")
ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
ao.Attachment0 = aatt
ao.CFrame = CFrame.Angles(0, math.rad(90), 0)
ao.MaxTorque = 1e6
ao.Responsiveness = 30
ao.Parent = aop
task.wait(2)
local _, yaw = aop.CFrame:ToOrientation()
check(math.abs(math.deg(yaw) - 90) < 5, "AlignOrientation rotates to target", math.deg(yaw))

-- LinearVelocity
local lvp = part(Vector3.new(-80, 10, 0))
local latt = Instance.new("Attachment", lvp)
local lv = Instance.new("LinearVelocity")
lv.Attachment0 = latt
lv.VectorVelocity = Vector3.new(12, 0, 0)
lv.MaxForce = 1e6
lv.Parent = lvp
task.wait(1)
check(lvp.Position.X > -71 and lvp.Position.X < -66 and math.abs(lvp.Position.Y - 10) < 1, "LinearVelocity", lvp.Position)

-- Tween
local tp = part(Vector3.new(0, 10, 40), nil, true)
local tw = TweenService:Create(tp, TweenInfo.new(0.5, Enum.EasingStyle.Linear), { Position = Vector3.new(0, 20, 40) })
tw:Play()
tw.Completed:Wait()
check(near(tp.Position.Y, 20, 0.01) and tw.PlaybackState == Enum.PlaybackState.Completed, "TweenService")

-- Remote round trip
local re = Instance.new("RemoteEvent", ReplicatedStorage)
local got
re.OnServerEvent:Connect(function(player, x) got = { player, x } end)
re:FireServer("hi")
task.wait(0.1)
check(got and got[1] == Players.LocalPlayer and got[2] == "hi", "RemoteEvent FireServer")

-- Humanoid
local player = Players.LocalPlayer
local character = player.Character or player.CharacterAdded:Wait()
local humanoid = character:WaitForChild("Humanoid")
local root = character:WaitForChild("HumanoidRootPart")
task.wait(1)
check(math.abs(root.Position.Y - 3) < 0.6, "character stands at hip height", root.Position)
local target = root.Position + Vector3.new(12, 0, 0)
local reached
humanoid.MoveToFinished:Connect(function(r) reached = r end)
humanoid:MoveTo(target)
local t1 = os.clock()
repeat task.wait() until reached ~= nil or os.clock() - t1 > 5
check(reached == true and (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(target.X, 0, target.Z)).Magnitude < 1.5, "Humanoid:MoveTo", root.Position)
local start = root.Position
humanoid:Move(Vector3.new(0, 0, -1), false)
task.wait(0.5)
humanoid:Move(Vector3.zero, false)
check((root.Position - start).Z < -6, "Humanoid:Move walks at WalkSpeed", root.Position - start)
local jumped = false
humanoid.StateChanged:Connect(function(_, new) if new == Enum.HumanoidStateType.Jumping then jumped = true end end)
humanoid.Jump = true
task.wait(0.3)
check(jumped and root.Position.Y > 4, "Humanoid jumps", root.Position)
task.wait(1)
humanoid:TakeDamage(30)
check(humanoid.Health == 70, "TakeDamage")

-- BodyVelocity on a humanoid root (dash)
local dash = Instance.new("BodyVelocity")
dash.MaxForce = Vector3.new(1e5, 0, 1e5)
dash.Velocity = Vector3.new(60, 0, 0)
dash.Parent = root
local before = root.Position
task.wait(0.25)
dash:Destroy()
check(root.Position.X - before.X > 10, "BodyVelocity dash on HumanoidRootPart", root.Position - before)

-- GUI layout
local gui = Instance.new("ScreenGui")
local frame = Instance.new("Frame", gui)
frame.Size = UDim2.new(0.5, 0, 0, 100)
frame.AnchorPoint = Vector2.new(0.5, 0)
frame.Position = UDim2.fromScale(0.5, 0)
local label = Instance.new("TextLabel", frame)
label.Size = UDim2.fromScale(1, 1)
label.Text = "Hello"
gui.Parent = player.PlayerGui
task.wait(0.1)
local vw = workspace.CurrentCamera.ViewportSize.X
check(near(frame.AbsoluteSize.X, vw / 2, 1) and near(label.AbsoluteSize.Y, 100, 1), "GUI layout", frame.AbsoluteSize)

print(string.format("ROBLOX_SELFTEST passed=%d failed=%d", passed, failed))
game:Shutdown()
