-- Capas permanentes o decorativas que no capturan la interacción del selector.
local passive = {
  ["omarchy-spaces-divider"] = true,
  ["omarchy-dock"] = true,
  ["omarchy-bar"] = true,
  ["omarchy-bar-mist"] = true,
  ["omarchy-background"] = true,
  ["omarchy-notifications"] = true,
}

return function(layers)
  for _, layer in ipairs(layers) do
    local name = layer.namespace
    if layer.mapped and name and name:match("^omarchy%-") and not passive[name] then return true end
  end
  return false
end
