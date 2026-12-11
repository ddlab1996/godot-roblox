-- ParticleEmitter test: continuous emitter, burst, attachment emitter, property change, destroy.
local part = Instance.new("Part")
part.Anchored = true
part.Size = Vector3.new(2, 1, 2)
part.Position = Vector3.new(0, 5, 0)
part.Parent = workspace

local e = Instance.new("ParticleEmitter")
e.Rate = 30
e.Lifetime = NumberRange.new(1, 2)
e.Speed = NumberRange.new(3, 6)
e.SpreadAngle = Vector2.new(25, 25)
e.Color = ColorSequence.new(Color3.new(1, 0.8, 0.2), Color3.new(1, 0.2, 0.1))
e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.7, 0.2), NumberSequenceKeypoint.new(1, 1) })
e.Size = NumberSequence.new(0.5, 0)
e.Acceleration = Vector3.new(0, -10, 0)
e.LightEmission = 1
e.Parent = part
print("PARTICLES step=created")
task.wait(0.5)

e:Emit(25)
print("PARTICLES step=burst")
task.wait(0.3)

local att = Instance.new("Attachment")
att.Parent = part
local e2 = Instance.new("ParticleEmitter")
e2.Rate = 10
e2.Parent = att
print("PARTICLES step=attachment")
task.wait(0.3)

e.Rate = 100 -- more particles -> bigger amount
e.Enabled = false
print("PARTICLES step=changed")
task.wait(0.3)

e2:Destroy()
print("PARTICLES step=destroyed")
task.wait(3) -- burst finishes and frees itself
print("PARTICLES step=done")
