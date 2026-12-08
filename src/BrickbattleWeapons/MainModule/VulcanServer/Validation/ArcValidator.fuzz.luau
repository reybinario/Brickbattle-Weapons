--!strict
-- Fuzz tests: hundreds of generated inputs checking properties that must hold
-- for EVERY input, where the spec file checks hand-picked examples. Run it the
-- same way (Studio command bar, or `lune run tests/run-headless`).
--
-- The generator uses a fixed seed, so every run produces the same inputs and a
-- failure always reproduces.
local ArcValidator = require(script.Parent.ArcValidator)
type Launch = ArcValidator.Launch
type Segment = ArcValidator.Segment

local RUNS = 500 -- inputs per property; keep the file fast enough to run by hand

-- Deterministic generator: a linear congruential generator, the same one from
-- "Numerical Recipes". No math.random, so the sequence is identical everywhere.
local seed = 20261207
local function random(): number -- uniform in [0, 1)
    seed = (seed * 48271) % 2147483647
    return seed / 2147483647
end
local function range(lo: number, hi: number): number -- uniform in [lo, hi)
    return lo + (hi - lo) * random()
end

local function randomUnit(): Vector3
    while true do
        local v = Vector3.new(range(-1, 1), range(-1, 1), range(-1, 1))
        if v.Magnitude > 0.1 then
            return v.Unit
        end
    end
end

-- A launch built the way the game builds one: the ball spawns along the aim
-- and leaves along the aim at the configured speed.
local function honestLaunch(): Launch
    local aim = randomUnit()
    local spawnDistance = range(1, 10)
    local speed = range(10, 300)
    local reloadTime = range(0.1, 3)
    local data: Launch = {
        position = Vector3.new(range(-100, 100), range(0, 100), range(-100, 100)),
        velocity = aim * speed,
        firingPosition = Vector3.new(range(-100, 100), range(0, 100), range(-100, 100)),
        aimDirection = aim,
        elapsedSinceLastShot = reloadTime + range(0, 5),
        reloadTime = reloadTime,
        spawnDistance = spawnDistance,
        speed = speed,
    }
    data.position = data.firingPosition + aim * spawnDistance
    return data
end

-- A segment whose end position comes from the same motion formula the
-- validator integrates: the honest trajectory every accepted packet follows.
-- Ranges stay inside the provisional energy tolerance (g^2 * step * t < 800).
local function honestSegment(): Segment
    local gravity = range(50, 300)
    local duration = range(ArcValidator.MIN_SEGMENT_SECONDS, 0.5)
    local velocity = randomUnit() * range(10, 300)
    local start = Vector3.new(range(-100, 100), range(0, 100), range(-100, 100))
    local gravityVector = Vector3.new(0, -gravity, 0)
    local data: Segment = {
        launchPosition = start,
        launchVelocity = velocity,
        startPosition = start,
        startVelocity = velocity,
        endPosition = start
            + velocity * duration
            + gravityVector * (duration * duration + ArcValidator.STEP_SECONDS * duration) / 2,
        duration = duration,
        gravity = gravity,
        age = duration,
        bounceCount = 0,
    }
    return data
end

-- 1. Honest traffic is always accepted, and the recovered velocity matches the
--    true one. (No packet rounding simulated here; the spec covers tolerance.)
for _ = 1, RUNS do
    local data = honestSegment()
    local valid, reason, recovered = ArcValidator.validateSegment(data)
    assert(valid, `honest segment rejected: {reason}`)
    assert(recovered ~= nil and (recovered - data.startVelocity).Magnitude < 0.01, "recovered velocity drifted")
    assert(ArcValidator.validateLaunch(honestLaunch()))
end

-- 2. Teleports are always rejected: any end position farther from the start
--    than speed * time + gravity * time^2 (plus a margin) is unreachable.
for _ = 1, RUNS do
    local data = honestSegment()
    local reach = data.startVelocity.Magnitude * data.duration + data.gravity * data.duration * data.duration + 5
    data.endPosition = data.startPosition + randomUnit() * (reach + range(5, 50))
    assert(not ArcValidator.validateSegment(data), "teleport accepted")
end

-- 3. NaN or infinity anywhere is always rejected.
local poisons = { 0 / 0, math.huge, -math.huge }
for _ = 1, RUNS do
    local data = honestSegment()
    local poison = poisons[1 + math.floor(random() * 3)]
    local choice = math.floor(random() * 6)
    if choice == 0 then
        data.duration = poison
    elseif choice == 1 then
        data.gravity = poison
    elseif choice == 2 then
        data.age = poison
    elseif choice == 3 then
        data.bounceCount = poison
    elseif choice == 4 then
        data.startPosition = Vector3.new(poison, 0, 0)
    else
        data.endPosition = Vector3.new(0, poison, 0)
    end
    assert(not ArcValidator.validateSegment(data), "non-finite segment accepted")

    local launch = honestLaunch()
    launch.position = Vector3.new(poison, 10, 0)
    assert(not ArcValidator.validateLaunch(launch), "non-finite launch accepted")
end

-- 4. Durations outside [MIN_SEGMENT_SECONDS, MAX_SEGMENT_SECONDS] are always
--    rejected: too short is ill-conditioned, too long lets error accumulate.
for _ = 1, RUNS do
    local tooShort = honestSegment()
    tooShort.duration = range(0.0001, ArcValidator.MIN_SEGMENT_SECONDS - 0.0001)
    assert(not ArcValidator.validateSegment(tooShort), "short duration accepted")
    local tooLong = honestSegment()
    tooLong.duration = range(ArcValidator.MAX_SEGMENT_SECONDS + 0.01, 5)
    assert(not ArcValidator.validateSegment(tooLong), "long duration accepted")
end

-- 5. Aims that point the wrong way are always rejected: spawn offset or
--    velocity outside the 20-degree cone around the aim direction.
for _ = 1, RUNS do
    local backwards = honestLaunch()
    backwards.velocity = -backwards.velocity
    assert(not ArcValidator.validateLaunch(backwards), "backwards velocity accepted")
    local wrongSide = honestLaunch()
    wrongSide.position = wrongSide.firingPosition - wrongSide.aimDirection * wrongSide.spawnDistance
    assert(not ArcValidator.validateLaunch(wrongSide), "backwards spawn accepted")
end

-- 6. Firing again before the reload finishes is always rejected.
for _ = 1, RUNS do
    local data = honestLaunch()
    data.elapsedSinceLastShot = range(0, data.reloadTime - 0.001)
    assert(not ArcValidator.validateLaunch(data), "fire rate violation accepted")
end

return true
