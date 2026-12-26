-- Estimación conservadora para una carga de escritorio. La memoria reservada
-- de una integrada no representa su potencia, por eso se consulta el reloj.
local profiles = {
  efficient = { rounding = 12, passes = 0, size = 0, shadow = 0 },
  balanced = { rounding = 17, passes = 2, size = 4, shadow = 26 },
  premium = { rounding = 20, passes = 3, size = 5, shadow = 32 },
}
local nvidia_vendor = 0x10de
local minimum_clock_mhz = 900
local dedicated_bytes = 4 * 1024 ^ 3

local function read(path)
  local file = io.open(path, "r")
  if not file then return nil end
  local value = file:read("*a")
  file:close()
  return value
end

local function graphics()
  -- No despertar una GPU secundaria suspendida en equipos híbridos.
  for i = 0, 15 do
    local card = "/sys/class/drm/card" .. i
    local device = card .. "/device/"
    if tonumber(read(device .. "boot_vga")) == 1 then
      local clock = tonumber(read(card .. "/gt_max_freq_mhz"))
      for frequency in (read(device .. "pp_dpm_sclk") or ""):gmatch("(%d+)%s*[Mm][Hh][Zz]") do
        clock = math.max(clock or 0, tonumber(frequency))
      end
      return {
        clock = clock,
        memory = tonumber(read(device .. "mem_info_vram_total")),
        vendor = tonumber(read(device .. "vendor")),
      }
    end
  end
  return {}
end

local function choose(request, software, hardware)
  if software then return "efficient" end
  if request and request ~= "auto" then
    assert(profiles[request], "Perfil de cristal inválido. Usá auto, efficient, balanced o premium")
    return request
  end
  local gpu = hardware or graphics()
  if gpu.clock and gpu.clock < minimum_clock_mhz then return "efficient" end
  if gpu.memory and gpu.memory >= dedicated_bytes then return "premium" end
  if gpu.clock or gpu.vendor == nvidia_vendor then return "balanced" end
  return "efficient"
end

return { choose = choose, profiles = profiles }
