--!strict
-- Runs the pure (no-Roblox) spec files outside the engine.
--
-- The validators are plain math: they only need Vector3 and the standard
-- library. This runner loads the validator and its spec as one combined
-- chunk, with a small Vector3 stand-in, and lets the spec's asserts run.
--
-- Usage: lune run tests/run-headless
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local VALIDATION_DIR = "src/BrickbattleWeapons/MainModule/VulcanServer/Validation"

-- Minimal Vector3 stand-in: only what the validation math touches.
local Vector3 = {}
Vector3.__index = function(self, key)
    if key == "Magnitude" then
        return math.sqrt(self.X ^ 2 + self.Y ^ 2 + self.Z ^ 2)
    elseif key == "Unit" then
        return self / self.Magnitude
    end
    return rawget(Vector3, key)
end
function Vector3.new(x: number, y: number, z: number)
    return setmetatable({ X = x, Y = y, Z = z }, Vector3)
end
function Vector3:Dot(other: any): number
    return self.X * other.X + self.Y * other.Y + self.Z * other.Z
end
local function v3(a: any): any
    assert(getmetatable(a) == Vector3, "Vector3 arithmetic with non-Vector3")
    return a
end
Vector3.__add = function(a, b)
    return Vector3.new(v3(a).X + v3(b).X, a.Y + b.Y, a.Z + b.Z)
end
Vector3.__sub = function(a, b)
    return Vector3.new(v3(a).X - v3(b).X, a.Y - b.Y, a.Z - b.Z)
end
Vector3.__mul = function(a, b)
    if type(a) == "number" then
        return Vector3.new(a * b.X, a * b.Y, a * b.Z)
    end
    return Vector3.new(a.X * b, a.Y * b, a.Z * b)
end
Vector3.__div = function(a, b)
    return Vector3.new(a.X / b, a.Y / b, a.Z / b)
end
Vector3.__unm = function(a)
    return Vector3.new(-a.X, -a.Y, -a.Z)
end

-- Load a validator and one of its test files as a single chunk:
--  * drop the module's final `return <Name>` so the tests can see the local
--  * drop the test file's `require(script.Parent...)` line
--  * replace the module-type aliases with `any` (types vanish at runtime)
-- kind is "spec" (hand-picked examples) or "fuzz" (generated properties).
local function runSpec(moduleName: string, kind: string?)
    kind = kind or "spec"
    local moduleSrc = fs.readFile(`{VALIDATION_DIR}/{moduleName}.luau`)
    local specSrc = fs.readFile(`{VALIDATION_DIR}/{moduleName}.{kind}.luau`)

    moduleSrc = moduleSrc:gsub(`return {moduleName}%s*$`, "")
    specSrc = specSrc:gsub(`local {moduleName} = require%(script%.Parent%.{moduleName}%)`, "")
    specSrc = specSrc:gsub(`type (%w+) = {moduleName}%.%w+`, "type %1 = any")

    local chunk = luau.load(moduleSrc .. "\n" .. specSrc, {
        injectGlobals = true,
        environment = { Vector3 = Vector3 },
    })
    chunk() -- a failing assert inside the tests errors here
    print(`PASS {moduleName}.{kind}.luau`)
end

runSpec("ArcValidator")
runSpec("ArcValidator", "fuzz")
