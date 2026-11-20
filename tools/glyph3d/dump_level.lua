package.path = (os.getenv("REPO") or ".") .. "/?.lua;" .. package.path
function love.load()
  love.math.setRandomSeed(tonumber(os.getenv("SEED") or "7"))
  local Gen = require "gen"
  local lvl, dep = tonumber(os.getenv("LV") or "1"), tonumber(os.getenv("DP") or "1")
  local m = Gen.make(dep, lvl)
  local out = {}
  for y = 1, m.h do local row = {}
    for x = 1, m.w do row[#row+1] = '"' .. Gen.get(m, x, y) .. '"' end
    out[#out+1] = "[" .. table.concat(row, ",") .. "]" end
  local f = io.open(os.getenv("OUT"), "w")
  f:write(string.format('{"w":%d,"h":%d,"biome":"%s","name":"%s","start":[%d,%d],"exit":[%d,%d],"tiles":[%s]}',
    m.w, m.h, m.biome, m.name, m.start.x, m.start.y, m.exit and m.exit.x or 0, m.exit and m.exit.y or 0, table.concat(out, ",")))
  f:close(); love.event.quit()
end
