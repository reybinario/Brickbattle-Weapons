--!strict
--[[
BallisticStepper: a deterministic stand-in for engine physics.

Roblox's Open Cloud Luau execution sessions do not step physics (no players
join, so the world never simulates), which means a dropped ball just hangs
in the air there. To keep the physics tests running in CI we simulate the
flight ourselves, the same way the engine does it:

    velocity first:  v = v - g*dt
    then position:   p = p + v*dt

This "velocity-first" (semi-implicit) Euler step is why a real ball falls a
touch FARTHER than g*t^2/2, and it is exactly the correction inside
ArcValidator.recoverVelocity (the STEP_SECONDS term). Simulating at the
engine's physics rate therefore produces the arcs an honest client would
report: close to the closed form, but not identical to it.
]]

local BallisticStepper = {}

-- Roblox steps physics 240 times per second by default.
-- Keep in sync with ArcValidator.STEP_SECONDS.
BallisticStepper.STEP_SECONDS = 1 / 240

export type Sample = { time: number, position: Vector3 }

-- Steps the whole flight and returns every sample, in the same shape
-- recordFreeFlight produces: { { time = t, position = Vector3 }, ... }.
function BallisticStepper.fly(origin: Vector3, velocity: Vector3, gravity: number, seconds: number): { Sample }
    local samples = {}
    local position = origin
    local currentVelocity = velocity
    local elapsed = 0
    local steps = math.round(seconds / BallisticStepper.STEP_SECONDS)
    for _ = 1, steps do
        currentVelocity += Vector3.new(0, -gravity * BallisticStepper.STEP_SECONDS, 0)
        position += currentVelocity * BallisticStepper.STEP_SECONDS
        elapsed += BallisticStepper.STEP_SECONDS
        table.insert(samples, { time = elapsed, position = position })
    end
    return samples
end

-- Position after flying for the given seconds: the last sample of fly().
function BallisticStepper.positionAfter(origin: Vector3, velocity: Vector3, gravity: number, seconds: number): Vector3
    local samples = BallisticStepper.fly(origin, velocity, gravity, seconds)
    return samples[#samples].position
end

return BallisticStepper
