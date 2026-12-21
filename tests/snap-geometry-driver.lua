local geometry = dofile("hypr/window-geometry.lua")
local separator = string.char(31)
for line in io.lines() do
  local fields = {}
  for value in line:gmatch("[^" .. separator .. "]+") do table.insert(fields, tonumber(value) or value) end
  assert(#fields == 22 and fields[22] == ".")
  local function margins(index)
    return { left = fields[index], top = fields[index + 1], right = fields[index + 2], bottom = fields[index + 3] }
  end
  local area = geometry.usable_area({
    x = fields[1], y = fields[2], width = fields[3], height = fields[4], scale = fields[5], transform = fields[6],
    reserved = margins(7),
  })
  local box = geometry.tiled_box(area, fields[20], fields[21], { outer = margins(11), inner = margins(15), border = fields[19] })
  print(table.concat({ box.x, box.y, box.width, box.height, "." }, separator))
end
