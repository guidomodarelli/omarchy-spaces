local glass = dofile("hypr/glass-profile.lua")
local choose = glass.choose
local fast = { memory = 8 * 1024 ^ 3, clock = 2100 }
assert(choose(nil, false, fast) == "premium")
assert(choose("auto", false, { clock = 2000, memory = 512 * 1024 ^ 2 }) == "balanced")
assert(choose("auto", false, { vendor = 0x10de }) == "balanced")
assert(choose(nil, false, { clock = 899 }) == "efficient")
assert(choose(nil, false, {}) == "efficient")
assert(choose("premium", true, fast) == "efficient")
assert(not pcall(choose, "otro", false, fast))
for name, passes in pairs({ efficient = 0, balanced = 2, premium = 3 }) do
  assert(glass.profiles[choose(name, false, {})].passes == passes)
end
