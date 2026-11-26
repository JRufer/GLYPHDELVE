-- Procedural level generation.
local D = require "data"
local Gen = {}
local rnd = love.math.random

Gen.W, Gen.H = 64, 44

Gen.walk = { floor=true, grass=true, dooropen=true, door=true, stairs=true, bush=true, web=true,
  trap=true, mushroom=true, rubble=true, water=true, lava=true, path=true, beach=true, surf=true,
  ice=true, mire=true, vent=true,
  ash=true, camp=true, plinth=true, vgate=true }
-- dunes, palms, pyramids, obelisks and statues block sight; open sea does not
Gen.opaque = { wall=true, torch=true, tree=true, door=true, bush=true, pillar=true, void=true,
  dune=true, palm=true, pyramid=true, obelisk=true, statue=true, crack=true, vsealed=true }
-- biomes built of sandstone (level 2): render.lua and game.lua dress them differently
Gen.sandy = D.sandy   -- from D.biomes

local function idx(m, x, y) return (y - 1) * m.w + x end
Gen.idx = idx

local function new(fill)
  local m = { w = Gen.W, h = Gen.H, t = {}, rooms = {} }
  for i = 1, m.w * m.h do m.t[i] = fill end
  return m
end
local function get(m, x, y)
  if x < 1 or y < 1 or x > m.w or y > m.h then return "void" end
  return m.t[idx(m, x, y)]
end
local function set(m, x, y, v)
  if x >= 1 and y >= 1 and x <= m.w and y <= m.h then m.t[idx(m, x, y)] = v end
end
Gen.get, Gen.set = get, set

-- BFS distances over walkable tiles
function Gen.bfs(m, sx, sy, avoidLava)
  local dist, q, head = {}, { idx(m, sx, sy) }, 1
  dist[q[1]] = 0
  while q[head] do
    local i = q[head]; head = head + 1
    local x, y = (i - 1) % m.w + 1, math.floor((i - 1) / m.w) + 1
    for dy = -1, 1 do for dx = -1, 1 do
      if dx ~= 0 or dy ~= 0 then
        local nx, ny = x + dx, y + dy
        -- a diagonal step needs one open side: no squeezing between two blocked tiles (game.lua Game.act)
        if nx >= 1 and ny >= 1 and nx <= m.w and ny <= m.h and (dx == 0 or dy == 0 or Gen.walk[get(m, nx, y)] or Gen.walk[get(m, x, ny)]) then
          local ni = idx(m, nx, ny)
          local t = m.t[ni]
          if dist[ni] == nil and Gen.walk[t] and not (avoidLava and t == "lava") then
            dist[ni] = dist[i] + 1; q[#q + 1] = ni
          end
        end
      end
    end end
  end
  return dist
end

local function keepLargest(m, solid)
  local seen, best, bestN = {}, nil, 0
  for i = 1, m.w * m.h do
    if Gen.walk[m.t[i]] and not seen[i] then
      local x, y = (i - 1) % m.w + 1, math.floor((i - 1) / m.w) + 1
      local d = Gen.bfs(m, x, y)
      local n = 0
      for k in pairs(d) do seen[k] = true; n = n + 1 end
      if n > bestN then best, bestN = d, n end
    end
  end
  for i = 1, m.w * m.h do
    if Gen.walk[m.t[i]] and not best[i] then m.t[i] = solid end
  end
  return bestN
end

local function cellular(m, solid, open, fillP, iters)
  for y = 1, m.h do for x = 1, m.w do
    local edge = x <= 2 or y <= 2 or x >= m.w - 1 or y >= m.h - 1
    set(m, x, y, (edge or rnd() < fillP) and solid or open)
  end end
  for _ = 1, iters do
    local nt = {}
    for y = 1, m.h do for x = 1, m.w do
      local n = 0
      for dy = -1, 1 do for dx = -1, 1 do
        local t = get(m, x + dx, y + dy)
        if t == solid or t == "void" then n = n + 1 end
      end end
      nt[idx(m, x, y)] = (n >= 5) and solid or open
    end end
    m.t = nt
  end
end

local function carveRoom(m, r, t)
  for y = r.y, r.y + r.h - 1 do for x = r.x, r.x + r.w - 1 do set(m, x, y, t or "floor") end end
end
local function corridor(m, x1, y1, x2, y2)
  local x, y = x1, y1
  local horizFirst = rnd() < 0.5
  local function stepX() while x ~= x2 do if get(m, x, y) == "wall" then set(m, x, y, "floor") end x = x + (x2 > x and 1 or -1) end end
  local function stepY() while y ~= y2 do if get(m, x, y) == "wall" then set(m, x, y, "floor") end y = y + (y2 > y and 1 or -1) end end
  if horizFirst then stepX() stepY() else stepY() stepX() end
  if get(m, x, y) == "wall" then set(m, x, y, "floor") end
end

local function genRooms(m, crypt)
  local tries = 0
  while #m.rooms < 13 and tries < 300 do
    tries = tries + 1
    local w, h = rnd(4, 10), rnd(4, 7)
    local r = { x = rnd(3, m.w - w - 2), y = rnd(3, m.h - h - 2), w = w, h = h }
    local ok = true
    for _, o in ipairs(m.rooms) do
      if r.x <= o.x + o.w + 1 and o.x <= r.x + r.w + 1 and r.y <= o.y + o.h + 1 and o.y <= r.y + r.h + 1 then ok = false break end
    end
    if ok then m.rooms[#m.rooms + 1] = r; carveRoom(m, r) end
  end
  table.sort(m.rooms, function(a, b) return a.x + a.y * 0.3 < b.x + b.y * 0.3 end)
  local function centre(r) return r.x + math.floor(r.w / 2), r.y + math.floor(r.h / 2) end
  for i = 2, #m.rooms do
    local ax, ay = centre(m.rooms[i - 1]); local bx, by = centre(m.rooms[i])
    corridor(m, ax, ay, bx, by)
  end
  for _ = 1, 3 do
    local a, b = m.rooms[rnd(#m.rooms)], m.rooms[rnd(#m.rooms)]
    if a ~= b then local ax, ay = centre(a); local bx, by = centre(b); corridor(m, ax, ay, bx, by) end
  end
  -- doors where corridors pierce a room's wall ring
  for _, r in ipairs(m.rooms) do
    for x = r.x - 1, r.x + r.w do for _, y in ipairs { r.y - 1, r.y + r.h } do
      if get(m, x, y) == "floor" and get(m, x - 1, y) == "wall" and get(m, x + 1, y) == "wall" and rnd() < 0.7 then set(m, x, y, "door") end
    end end
    for y = r.y - 1, r.y + r.h do for _, x in ipairs { r.x - 1, r.x + r.w } do
      if get(m, x, y) == "floor" and get(m, x, y - 1) == "wall" and get(m, x, y + 1) == "wall" and rnd() < 0.7 then set(m, x, y, "door") end
    end end
    -- room dressing
    local roll = rnd()
    if r.w >= 6 and r.h >= 5 and roll < 0.45 then
      for _, p in ipairs { { r.x + 1, r.y + 1 }, { r.x + r.w - 2, r.y + 1 }, { r.x + 1, r.y + r.h - 2 }, { r.x + r.w - 2, r.y + r.h - 2 } } do
        set(m, p[1], p[2], "pillar")
      end
    elseif roll < 0.6 then
      for _ = 1, rnd(2, 5) do
        local x, y = rnd(r.x, r.x + r.w - 1), rnd(r.y, r.y + r.h - 1)
        if get(m, x, y) == "floor" then set(m, x, y, "rubble") end
      end
    elseif crypt and roll < 0.85 then
      for x = r.x + 1, r.x + r.w - 2, 2 do
        if get(m, x, r.y + 1) == "floor" then set(m, x, r.y + 1, "coffin") end
      end
    elseif roll > 0.92 and r.w >= 5 and r.h >= 5 then
      local cx, cy = centre(r)
      for dy = -1, 0 do for dx = -1, 0 do set(m, cx + dx, cy + dy, "water") end end
    end
    if crypt then
      for _ = 1, rnd(0, 3) do
        local x, y = rnd(r.x, r.x + r.w - 1), rnd(r.y, r.y + r.h - 1)
        if get(m, x, y) == "floor" then set(m, x, y, "web") end
      end
    end
  end
end

local function genForest(m)
  cellular(m, "tree", "grass", 0.40, 3)
  -- ruined wall fragments
  for _ = 1, 7 do
    local x, y, len, horiz = rnd(6, m.w - 12), rnd(6, m.h - 10), rnd(3, 7), rnd() < 0.5
    for k = 0, len - 1 do
      if rnd() < 0.8 then
        local wx, wy = x + (horiz and k or 0), y + (horiz and 0 or k)
        set(m, wx, wy, "wall")
        if rnd() < 0.3 then set(m, wx + (horiz and 0 or 1), wy + (horiz and 1 or 0), "rubble") end
      end
    end
  end
  for y = 3, m.h - 2 do for x = 3, m.w - 2 do
    if get(m, x, y) == "grass" then
      local r = rnd()
      if r < 0.05 then set(m, x, y, "bush") elseif r < 0.075 then set(m, x, y, "rock") end
    end
  end end
end

local function genCave(m)
  cellular(m, "wall", "floor", 0.44, 4)
  for y = 3, m.h - 2 do for x = 3, m.w - 2 do
    if get(m, x, y) == "floor" then
      local r = rnd()
      if r < 0.03 then set(m, x, y, "mushroom") elseif r < 0.045 then set(m, x, y, "rock") end
    end
  end end
  for _ = 1, 5 do -- pools
    local cx, cy, rad = rnd(8, m.w - 8), rnd(8, m.h - 8), rnd(2, 4)
    for y = cy - rad, cy + rad do for x = cx - rad, cx + rad do
      if (x - cx) ^ 2 + (y - cy) ^ 2 <= rad * rad + rnd(-2, 1) and get(m, x, y) == "floor" then set(m, x, y, "water") end
    end end
  end
end

local function genVault(m)
  local cx, cy = math.floor(m.w / 2), math.floor(m.h / 2) - 2
  for y = 1, m.h do for x = 1, m.w do
    local e = ((x - cx) / 15) ^ 2 + ((y - cy) / 10) ^ 2
    if e < 1 then set(m, x, y, "floor") end
  end end
  for a = 0, 7 do
    local px, py = cx + math.floor(math.cos(a * math.pi / 4) * 9 + 0.5), cy + math.floor(math.sin(a * math.pi / 4) * 6 + 0.5)
    set(m, px, py, "pillar")
  end
  for _ = 1, 6 do
    local lx, ly = cx + rnd(-12, 12), cy + rnd(-8, 8)
    for dy = -1, 1 do for dx = -1, 1 do
      if rnd() < 0.7 and get(m, lx + dx, ly + dy) == "floor" and math.abs(lx + dx - cx) + math.abs(ly + dy - cy) > 3 then set(m, lx + dx, ly + dy, "lava") end
    end end
  end
  -- entry hall from the south
  for y = cy + 8, m.h - 4 do for x = cx - 1, cx + 1 do set(m, x, y, "floor") end end
  carveRoom(m, { x = cx - 3, y = m.h - 7, w = 7, h = 4 })
  m.start = { x = cx, y = m.h - 5 }
  m.boss = { x = cx, y = cy }
end

-- Level III preview generators
local function pools(m, tile, n, rmin, rmax)
  for _ = 1, n do
    local cx, cy, rad = rnd(8, m.w - 8), rnd(8, m.h - 8), rnd(rmin, rmax)
    for y = cy - rad, cy + rad do for x = cx - rad, cx + rad do
      local t = get(m, x, y)
      if (x - cx) ^ 2 + (y - cy) ^ 2 <= rad * rad + rnd(-2, 1) and (t == "floor" or t == "grass") then set(m, x, y, tile) end
    end end
  end
end
local function genFrost(m)   -- snowfield of pines, ice-block ruins and sheets of black ice
  genForest(m)
  pools(m, "ice", 6, 2, 4)
end
local function genFungal(m)  -- a cave choked with giant glowcaps and spore pools
  cellular(m, "wall", "floor", 0.44, 4)
  for y = 3, m.h - 2 do for x = 3, m.w - 2 do
    if get(m, x, y) == "floor" then
      local r = rnd()
      if r < 0.04 then set(m, x, y, "mushroom") elseif r < 0.065 then set(m, x, y, "puffball") end
    end
  end end
  pools(m, "water", 3, 2, 3)
  pools(m, "mire", 6, 1, 3)
end
local function genForge(m)   -- halls of basalt with lava channels, anvils and chimneys
  genRooms(m)
  for _, r in ipairs(m.rooms) do
    if rnd() < 0.8 and r.w >= 5 and r.h >= 4 then
      local x = r.x + rnd(1, r.w - 3)
      for y = r.y + 1, r.y + r.h - 2 do if rnd() < 0.85 then set(m, x, y, "lava") end end
    end
    if rnd() < 0.5 then set(m, r.x + rnd(0, r.w - 1), r.y + rnd(0, r.h - 1), "rock") end
    for _ = 1, rnd(1, 3) do   -- fire vents (game.lua ventTick)
      local vx, vy = r.x + rnd(0, r.w - 1), r.y + rnd(0, r.h - 1)
      if get(m, vx, vy) == "floor" then set(m, vx, vy, "vent") end
    end
  end
end
local function scatter(m, tile, chance, on)
  for y = 3, m.h - 2 do for x = 3, m.w - 2 do
    if get(m, x, y) == (on or "floor") and rnd() < chance then set(m, x, y, tile) end
  end end
end
local function genIceCave(m)   -- blue caverns: ice spires, sheets of black ice, a frozen pool or two
  cellular(m, "wall", "floor", 0.44, 4)
  scatter(m, "rock", 0.025)
  pools(m, "ice", 7, 2, 4)
  pools(m, "water", 2, 1, 2)
end
local function genFrostKeep(m)   -- the Jarl's halls: rooms of ice brick, iced-over floors
  genRooms(m)
  pools(m, "ice", 6, 1, 3)
end
local function genMireBog(m)   -- an underground swamp: wide mire, murky pools, glowcaps
  cellular(m, "wall", "floor", 0.40, 4)
  pools(m, "mire", 9, 2, 4)
  pools(m, "water", 4, 2, 3)
  scatter(m, "mushroom", 0.03)
  scatter(m, "puffball", 0.015)
end
local function genRootDeep(m)   -- tunnels through roots and soil
  cellular(m, "wall", "floor", 0.47, 4)
  scatter(m, "mushroom", 0.02)
  scatter(m, "puffball", 0.02)
  pools(m, "mire", 3, 1, 2)
end
local function genAshWaste(m)   -- burnt plains: charred trees, obsidian, lava pools, vents
  genForest(m)
  for y = 1, m.h do for x = 1, m.w do if get(m, x, y) == "grass" then set(m, x, y, "floor") end end end
  pools(m, "lava", 4, 1, 3)
  scatter(m, "vent", 0.008)
end
local function genMagmaDeep(m)   -- magma caverns: lava everywhere, vents, obsidian
  cellular(m, "wall", "floor", 0.43, 4)
  pools(m, "lava", 7, 2, 3)
  scatter(m, "vent", 0.015)
  scatter(m, "rock", 0.015)
end

-- a boss's lair: an oval hall ringed with pillars, pools of the biome's hazard, a hall in from the south
local function genLair(m, pool)
  local cx, cy = math.floor(m.w / 2), math.floor(m.h / 2) - 2
  for y = 1, m.h do for x = 1, m.w do
    local e = ((x - cx) / 15) ^ 2 + ((y - cy) / 10) ^ 2
    if e < 1 then set(m, x, y, "floor") end
  end end
  for a = 0, 7 do
    set(m, cx + math.floor(math.cos(a * math.pi / 4) * 9 + 0.5), cy + math.floor(math.sin(a * math.pi / 4) * 6 + 0.5), "pillar")
  end
  for _ = 1, 7 do
    local lx, ly = cx + rnd(-12, 12), cy + rnd(-8, 8)
    for dy = -1, 1 do for dx = -1, 1 do
      if rnd() < 0.7 and get(m, lx + dx, ly + dy) == "floor" and math.abs(lx + dx - cx) + math.abs(ly + dy - cy) > 3 then set(m, lx + dx, ly + dy, pool) end
    end end
  end
  local extra = pool == "lava" and "vent" or pool == "mire" and "puffball" or nil
  if extra then for _ = 1, 10 do
    local x, y = cx + rnd(-12, 12), cy + rnd(-8, 8)
    if get(m, x, y) == "floor" and math.abs(x - cx) + math.abs(y - cy) > 2 then set(m, x, y, extra) end
  end end
  for y = cy + 8, m.h - 4 do for x = cx - 1, cx + 1 do set(m, x, y, "floor") end end
  carveRoom(m, { x = cx - 3, y = m.h - 7, w = 7, h = 4 })
  m.start = { x = cx, y = m.h - 5 }
  m.boss = { x = cx, y = cy }
end

-- smooth value noise in 0..1: random values on a grid every `sx` x `sy` tiles,
-- blended with smoothstep. Each call makes a fresh field.
local function noise(m, sx, sy)
  local gw, gh = math.ceil(m.w / sx) + 2, math.ceil(m.h / sy) + 2
  local g = {}
  for i = 1, gw * gh do g[i] = rnd() end
  local function at(i, j) return g[j * gw + i + 1] end
  return function(x, y)
    local fx, fy = x / sx, y / sy
    local i, j = math.floor(fx), math.floor(fy)
    local tx, ty = fx - i, fy - j
    tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
    local a = at(i, j) + (at(i + 1, j) - at(i, j)) * tx
    local b = at(i, j + 1) + (at(i + 1, j + 1) - at(i, j + 1)) * tx
    return a + (b - a) * ty
  end
end

-- a stepped pyramid: m.ph holds each block's step (1 = outer ring)
local function pyramid(m, cx, cy, half)
  m.ph = m.ph or {}
  for y = cy - half, cy + half do for x = cx - half, cx + half do
    set(m, x, y, "pyramid")
    m.ph[idx(m, x, y)] = half + 1 - math.max(math.abs(x - cx), math.abs(y - cy))
  end end
end
local function areaIs(m, x0, y0, x1, y1, ok)
  for y = y0, y1 do for x = x0, x1 do if not ok[get(m, x, y)] then return false end end end
  return true
end
local LAND = { floor = true, dune = true }

-- Level 2 surface: an island ringed by beach and surf, sand ridges (dunes) that
-- cut sight lines, and the ruins of a desert kingdom: a great pyramid whose door
-- is the way down, smaller pyramids, obelisks, a ruined temple, sphinx statues,
-- oases with palms.
local function genDesert(m)
  local cx, cy = (m.w + 1) / 2, (m.h + 1) / 2
  local coast = noise(m, 9, 7)
  m.shore = {}  -- surf/sea: how far out from the beach, for the rolling waves
  for y = 1, m.h do for x = 1, m.w do
    local e = ((x - cx) / (m.w / 2 - 2)) ^ 2 + ((y - cy) / (m.h / 2 - 2)) ^ 2
    e = e + (coast(x, y) - 0.5) * 0.45
    local t = "sea"
    if x > 2 and y > 2 and x < m.w - 1 and y < m.h - 1 then
      if e < 0.55 then t = "floor" elseif e < 0.74 then t = "beach" elseif e < 0.93 then t = "surf" end
    end
    set(m, x, y, t)
    -- distance out from the waterline in ~tiles (negative up the beach): waves roll in along it
    if t ~= "floor" then m.shore[idx(m, x, y)] = (e - 0.74) / 0.06 end
  end end
  -- dune ridges: contour bands of a noise field stretched east-west
  local ridge, gaps = noise(m, 7, 4), noise(m, 5, 5)
  for y = 1, m.h do for x = 1, m.w do
    if get(m, x, y) == "floor" then
      local v = (ridge(x, y) * 5) % 1
      if v < 0.16 and gaps(x, y) < 0.66 then set(m, x, y, "dune") end
    end
  end end
  -- the great pyramid, its door facing south onto a little plaza
  local placed
  for _ = 1, 300 do
    local px, py = rnd(10, m.w - 10), rnd(8, m.h - 12)
    if areaIs(m, px - 5, py - 5, px + 5, py + 8, LAND) then
      pyramid(m, px, py, 4)
      for y = py + 5, py + 7 do for x = px - 2, px + 2 do set(m, x, y, "floor") end end
      set(m, px, py + 4, "stairs")
      m.exit = { x = px, y = py + 4 }
      set(m, px - 2, py + 6, "obelisk"); set(m, px + 2, py + 6, "obelisk")
      placed = true
      break
    end
  end
  if not placed then -- tiny island: a lone tomb door in the sand
    local c = { x = math.floor(cx), y = math.floor(cy) }
    set(m, c.x, c.y, "stairs"); m.exit = c
  end
  -- lesser pyramids
  for _ = 1, 2 do
    for _ = 1, 100 do
      local px, py = rnd(6, m.w - 6), rnd(6, m.h - 6)
      if areaIs(m, px - 3, py - 3, px + 3, py + 3, LAND) then pyramid(m, px, py, 2); break end
    end
  end
  -- a ruined temple: sandstone walls with gaps, two rows of columns, a statue at the back
  for _ = 1, 100 do
    local w, h = rnd(9, 12), rnd(7, 8)
    local tx, ty = rnd(4, m.w - w - 3), rnd(4, m.h - h - 3)
    if areaIs(m, tx - 1, ty - 1, tx + w, ty + h, LAND) then
      for y = ty, ty + h - 1 do for x = tx, tx + w - 1 do
        local edge = x == tx or y == ty or x == tx + w - 1 or y == ty + h - 1
        if edge then
          if rnd() < 0.72 then set(m, x, y, "wall") elseif rnd() < 0.5 then set(m, x, y, "rubble") else set(m, x, y, "floor") end
        else set(m, x, y, rnd() < 0.08 and "rubble" or "floor") end
      end end
      local mx = tx + math.floor(w / 2)
      for y = ty + h - 1, ty + h - 1 do for x = mx - 1, mx + 1 do set(m, x, y, "floor") end end  -- the gate
      for x = tx + 2, tx + w - 3, 2 do set(m, x, ty + 2, "pillar"); set(m, x, ty + h - 3, "pillar") end
      set(m, mx, ty + 1, "statue")
      break
    end
  end
  -- oases: a pool ringed by palms
  for _ = 1, 2 do
    for _ = 1, 100 do
      local ox, oy, r = rnd(6, m.w - 6), rnd(6, m.h - 6), rnd(2, 3)
      if areaIs(m, ox - r - 1, oy - r - 1, ox + r + 1, oy + r + 1, LAND) then
        for y = oy - r - 1, oy + r + 1 do for x = ox - r - 1, ox + r + 1 do
          local d = math.sqrt((x - ox) ^ 2 + (y - oy) ^ 2)
          if d <= r - 0.3 then set(m, x, y, "water")
          elseif d <= r + 1.2 then set(m, x, y, rnd() < 0.3 and "palm" or "floor") end
        end end
        break
      end
    end
  end
  -- scattered obelisks, sphinxes, boulders; palms along the beach
  for y = 3, m.h - 2 do for x = 3, m.w - 2 do
    local t = get(m, x, y)
    local r = rnd()
    if t == "floor" then
      if r < 0.006 then set(m, x, y, "obelisk") elseif r < 0.010 then set(m, x, y, "statue")
      elseif r < 0.02 then set(m, x, y, "rock") end
    elseif t == "beach" and r < 0.05 and get(m, x, y - 1) ~= "surf" then set(m, x, y, "palm") end
  end end
end

-- sandstone tomb halls: rooms and corridors (necropolis floors add sarcophagi),
-- with braziers, columns and statues of the old kings
local function genTomb(m, crypt)
  genRooms(m, crypt)
  for _, r in ipairs(m.rooms) do
    local roll = rnd()
    -- props stand against the room's wall, never where a corridor comes in
    local function quiet(x, y, ox, oy) return get(m, x, y) == "floor" and not Gen.walk[get(m, x + ox, y)] and not Gen.walk[get(m, x, y + oy)] end
    if roll < 0.35 and r.w >= 5 then
      if quiet(r.x, r.y, -1, -1) then set(m, r.x, r.y, "brazier") end
      if quiet(r.x + r.w - 1, r.y, 1, -1) then set(m, r.x + r.w - 1, r.y, "brazier") end
    elseif roll < 0.55 and r.w >= 5 then
      local sx = r.x + math.floor(r.w / 2)
      if get(m, sx, r.y) == "floor" and not Gen.walk[get(m, sx, r.y - 1)] then set(m, sx, r.y, "statue") end
    end
  end
end

-- carved caverns under the pyramid: sandstone, underground springs, braziers
local function genSandCave(m)
  cellular(m, "wall", "floor", 0.44, 4)
  for y = 3, m.h - 2 do for x = 3, m.w - 2 do
    if get(m, x, y) == "floor" then
      local r = rnd()
      if r < 0.012 then set(m, x, y, "rock") elseif r < 0.022 then set(m, x, y, "rubble")
      elseif r < 0.026 then set(m, x, y, "brazier") elseif r < 0.028 then set(m, x, y, "statue") end
    end
  end end
  for _ = 1, 4 do
    local cx, cy, rad = rnd(8, m.w - 8), rnd(8, m.h - 8), rnd(2, 3)
    for y = cy - rad, cy + rad do for x = cx - rad, cx + rad do
      if (x - cx) ^ 2 + (y - cy) ^ 2 <= rad * rad + rnd(-2, 1) and get(m, x, y) == "floor" then set(m, x, y, "water") end
    end end
  end
end

-- the Pharaoh's throne hall: an elliptical court of columns, statues and braziers
local function genSunVault(m)
  local cx, cy = math.floor(m.w / 2), math.floor(m.h / 2) - 2
  for y = 1, m.h do for x = 1, m.w do
    if ((x - cx) / 15) ^ 2 + ((y - cy) / 10) ^ 2 < 1 then set(m, x, y, "floor") end
  end end
  for a = 0, 7 do
    local px, py = cx + math.floor(math.cos(a * math.pi / 4) * 9 + 0.5), cy + math.floor(math.sin(a * math.pi / 4) * 6 + 0.5)
    set(m, px, py, "pillar")
    local bx, by = cx + math.floor(math.cos(a * math.pi / 4 + 0.39) * 12 + 0.5), cy + math.floor(math.sin(a * math.pi / 4 + 0.39) * 8 + 0.5)
    set(m, bx, by, a % 2 == 0 and "brazier" or "statue")
  end
  for _, d in ipairs { { -3, -3 }, { 3, -3 } } do set(m, cx + d[1], cy + d[2], "brazier") end
  for y = cy + 8, m.h - 4 do for x = cx - 1, cx + 1 do set(m, x, y, "floor") end end
  carveRoom(m, { x = cx - 3, y = m.h - 7, w = 7, h = 4 })
  set(m, cx - 2, m.h - 6, "statue"); set(m, cx + 2, m.h - 6, "statue")
  m.start = { x = cx, y = m.h - 5 }
  m.boss = { x = cx, y = cy }
end

local function addTorches(m, n)
  local placed, tries = 0, 0
  while placed < n and tries < 4000 do
    tries = tries + 1
    local x, y = rnd(2, m.w - 1), rnd(2, m.h - 1)
    if get(m, x, y) == "wall" then
      local open = Gen.walk[get(m, x, y + 1)] or Gen.walk[get(m, x, y - 1)] or Gen.walk[get(m, x + 1, y)] or Gen.walk[get(m, x - 1, y)]
      if open then set(m, x, y, "torch"); placed = placed + 1 end
    end
  end
end

-- list of plain open cells, shuffled
function Gen.freeCells(m)
  local list = {}
  for y = 1, m.h do for x = 1, m.w do
    local t = get(m, x, y)
    if t == "floor" or t == "grass" then list[#list + 1] = { x = x, y = y } end
  end end
  for i = #list, 2, -1 do local j = rnd(i); list[i], list[j] = list[j], list[i] end
  return list
end

-- SECRET ROOMS: a 3x3 room sealed in solid rock behind one cracked wall ("crack"),
-- off a floor tile. It holds a hoard (a gilded chest that needs no key), a shrine,
-- or a trove (coins on the floor, game.lua, with a trap among them).
Gen.SECRET_CHANCE, Gen.VAULT_CHANCE, Gen.ALTAR_CHANCE = 0.5, 0.5, 0.25
local function secretRoom(m)
  local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
  for _ = 1, 400 do
    local fx, fy = rnd(3, m.w - 2), rnd(3, m.h - 2)
    local d = dirs[rnd(4)]
    local wx, wy = fx + d[1], fy + d[2]
    if get(m, fx, fy) == "floor" and get(m, wx, wy) == "wall" then
      local px, py = -d[2], d[1]   -- across the corridor
      local cells, ok = {}, true
      for k = 1, 3 do for s = -1, 1 do cells[#cells + 1] = { x = wx + d[1] * k + px * s, y = wy + d[2] * k + py * s } end end
      for _, c in ipairs(cells) do
        if c.x < 3 or c.y < 3 or c.x > m.w - 2 or c.y > m.h - 2 then ok = false break end
        for dy = -1, 1 do for dx = -1, 1 do
          local x, y = c.x + dx, c.y + dy
          if not (x == wx and y == wy) and get(m, x, y) ~= "wall" then ok = false end
        end end
        if not ok then break end
      end
      if ok then
        for _, c in ipairs(cells) do set(m, c.x, c.y, "floor") end
        set(m, wx, wy, "crack")
        local mid = cells[5]
        local r = rnd()
        local kind = r < 0.45 and "hoard" or (r < 0.75 and "shrine" or "trove")
        if kind == "hoard" then set(m, mid.x, mid.y, "gchest"); m.unlocked = { [idx(m, mid.x, mid.y)] = true }
        elseif kind == "shrine" then set(m, mid.x, mid.y, "shrine")
        else local tc = cells[rnd(2) == 1 and 7 or 9]; set(m, tc.x, tc.y, "trap") end
        m.secret = { x = wx, y = wy, kind = kind, cells = cells }
        return true
      end
    end
  end
end

-- SEALED VAULTS: a room far from the start whose openings become gold-banded gates
-- ("vgate"), with a prize on a plinth in the middle (game.lua).
local function vaultRoom(m)
  local cands = {}
  for _, r in ipairs(m.rooms) do
    local function inside(c) return c and c.x >= r.x - 1 and c.x <= r.x + r.w and c.y >= r.y - 1 and c.y <= r.y + r.h end
    if r.w >= 5 and r.h >= 5 and not inside(m.start) and not inside(m.exit) then cands[#cands + 1] = r end
  end
  for i = #cands, 2, -1 do local j = rnd(i); cands[i], cands[j] = cands[j], cands[i] end
  for _, r in ipairs(cands) do
    local cx, cy = r.x + math.floor(r.w / 2), r.y + math.floor(r.h / 2)
    local d = m.dist0[idx(m, cx, cy)]
    if d and d >= 10 then
      local gates = {}
      for y = r.y - 1, r.y + r.h do for x = r.x - 1, r.x + r.w do
        if (x == r.x - 1 or x == r.x + r.w or y == r.y - 1 or y == r.y + r.h) and Gen.walk[get(m, x, y)] then gates[#gates + 1] = { x = x, y = y } end
      end end
      local bad = false
      for y = r.y, r.y + r.h - 1 do for x = r.x, r.x + r.w - 1 do if get(m, x, y) == "stairs" then bad = true end end end
      if #gates >= 1 and #gates <= 4 and not bad then
        for _, g in ipairs(gates) do set(m, g.x, g.y, "vgate") end
        set(m, cx, cy, "plinth")
        m.vault = { x = r.x, y = r.y, w = r.w, h = r.h, gates = gates, px = cx, py = cy }
        return true
      end
    end
  end
end

-- REACHABILITY ----------------------------------------------------------------
-- Every floor must be playable from where the hero starts: the exit (the stairs or the
-- tomb door; the boss on a boss floor), and everything there is to use or pick up.
-- Gen.audit lists what is cut off, walking the way the hero walks (Gen.bfs). Gen.repair
-- topples props in the way (to rubble) along the route that needs the fewest; if only a
-- wall stands in the way it fails, and the floor is built again (Gen.make, Game.enter).
-- A secret room is meant to be shut: its cracked wall must be reachable, not its insides.
Gen.PROP = { statue = true, brazier = true, pillar = true, rock = true, coffin = true, obelisk = true,
  palm = true, tree = true, dune = true, grave = true, stump = true }
Gen.BUMP = { chest = true, gchest = true, merchant = true, shrine = true, altar = true, tablet = true, crack = true }
Gen.STAND = { stairs = true, camp = true, plinth = true }
function Gen.targets(m, items)
  local hidden = {}
  if m.secret then for _, c in ipairs(m.secret.cells) do hidden[idx(m, c.x, c.y)] = true end end
  local out = {}
  local function add(i, what, adj)
    if not hidden[i] then out[#out + 1] = { x = (i - 1) % m.w + 1, y = math.floor((i - 1) / m.w) + 1, what = what, adj = adj } end
  end
  for i = 1, m.w * m.h do
    local t = m.t[i]
    if Gen.BUMP[t] then add(i, t, true) elseif Gen.STAND[t] then add(i, t) end
  end
  if m.exit then add(idx(m, m.exit.x, m.exit.y), "exit") end
  if m.boss then add(idx(m, m.boss.x, m.boss.y), "boss") end
  for i, it in pairs(items or {}) do add(i, "item " .. tostring(it.id)) end
  return out
end
local function reached(m, d, g)
  if not g.adj then return d[idx(m, g.x, g.y)] ~= nil end
  for dy = -1, 1 do for dx = -1, 1 do   -- bumped from any side, diagonals too
    if (dx ~= 0 or dy ~= 0) and d[idx(m, g.x + dx, g.y + dy)] and get(m, g.x + dx, g.y + dy) ~= "void" then return true end
  end end
  return false
end
-- what can't be reached from (sx, sy); an empty list means the floor is playable
function Gen.audit(m, sx, sy, items)
  local d = Gen.bfs(m, sx, sy)
  local cut = {}
  for _, g in ipairs(Gen.targets(m, items)) do if not reached(m, d, g) then cut[#cut + 1] = g end end
  return cut
end
-- clear the way to everything cut off; true when nothing is left cut off. cleared: a list
-- the toppled props are added to (tests, logging)
function Gen.repair(m, sx, sy, items, cleared)
  for _ = 1, 60 do
    local cut = Gen.audit(m, sx, sy, items)
    if #cut == 0 then return true end
    -- 0-1 BFS: open tiles cost nothing, a prop to topple costs 1, walls can't be crossed
    local start = idx(m, sx, sy)
    local cost, from = { [start] = 0 }, {}
    local dq, lo, hi = { [0] = start }, 0, 0
    while lo <= hi do
      local i = dq[lo]; dq[lo] = nil; lo = lo + 1
      local x, y = (i - 1) % m.w + 1, math.floor((i - 1) / m.w) + 1
      for dy = -1, 1 do for dx = -1, 1 do
        local nx, ny = x + dx, y + dy
        local t = get(m, nx, ny)
        if (dx ~= 0 or dy ~= 0) and (Gen.walk[t] or Gen.PROP[t])
          and (dx == 0 or dy == 0 or Gen.walk[get(m, nx, y)] or Gen.walk[get(m, x, ny)]) then
          local ni = idx(m, nx, ny)
          local c = cost[i] + (Gen.walk[t] and 0 or 1)
          if cost[ni] == nil or c < cost[ni] then
            cost[ni], from[ni] = c, i
            if Gen.walk[t] then lo = lo - 1; dq[lo] = ni else hi = hi + 1; dq[hi] = ni end
          end
        end
      end end
    end
    -- the cheapest way to the first thing cut off
    local g, goal, best = cut[1], nil, nil
    local function try(x, y)
      if get(m, x, y) == "void" then return end
      local i = idx(m, x, y)
      if cost[i] and (not best or cost[i] < best) then goal, best = i, cost[i] end
    end
    if g.adj then for dy = -1, 1 do for dx = -1, 1 do if dx ~= 0 or dy ~= 0 then try(g.x + dx, g.y + dy) end end end
    else try(g.x, g.y) end
    if not goal or best == 0 then return false end   -- only walls in the way (or nothing to topple)
    local i = goal
    while i and i ~= start do
      if Gen.PROP[m.t[i]] then
        m.t[i] = "rubble"
        if cleared then cleared[#cleared + 1] = { x = (i - 1) % m.w + 1, y = math.floor((i - 1) / m.w) + 1 } end
      end
      i = from[i]
    end
  end
  return #Gen.audit(m, sx, sy, items) == 0
end

local build
-- level: 1 the Thornwood (default), 2 the Isle of Sands (D.levels)
-- A floor big enough, and playable from the start (Gen.repair may topple a prop or two).
-- Game.enter audits it again once its own pieces (loot, graves, omens) are in place.
Gen.MAKE_TRIES = 60
function Gen.make(depth, level)
  local m
  for _ = 1, Gen.MAKE_TRIES do
    m = build(depth, level)
    local d = Gen.bfs(m, m.start.x, m.start.y)
    local n = 0
    for _ in pairs(d) do n = n + 1 end
    if n > 350 and (not m.exit or d[idx(m, m.exit.x, m.exit.y)]) and Gen.repair(m, m.start.x, m.start.y) then
      m.dist0 = Gen.bfs(m, m.start.x, m.start.y)
      return m
    end
  end
  return m
end

build = function(depth, level)
  local def = D.levels[level or 1].depths[depth]
  local b = def.biome
  local bd = assert(D.biomes[b], "no D.biomes row for biome " .. tostring(b))
  local gens = { forest = genForest, rooms = genRooms, cave = genCave, vault = genVault, desert = genDesert,
    tomb = genTomb, sandcave = genSandCave, sunvault = genSunVault,
    frost = genFrost, fungal = genFungal, forge = genForge, lair = genLair,
    icecave = genIceCave, frostkeep = genFrostKeep, mirebog = genMireBog, rootdeep = genRootDeep,
    ashwaste = genAshWaste, magmadeep = genMagmaDeep }
  local m = new(bd.fill)
  local gn = def.gen or bd.gen
  assert(gens[gn], "no generator " .. tostring(gn))(m, def.pool or bd.variant)
  if bd.solid then keepLargest(m, bd.solid) end
  local torches = def.torches or bd.torches
  if torches then addTorches(m, torches) end
  m.biome, m.depth = b, depth
  m.name = def.names[rnd(#def.names)]

  local free = Gen.freeCells(m)
  if not m.start and bd.shore and m.exit then
    -- wash ashore: start on the floor tile next to the beach that is farthest from the tomb door
    local de = Gen.bfs(m, m.exit.x, m.exit.y)
    local fd = -1
    for _, c in ipairs(free) do
      local d = de[idx(m, c.x, c.y)]
      local coast = false
      for dy = -1, 1 do for dx = -1, 1 do if get(m, c.x + dx, c.y + dy) == "beach" then coast = true end end end
      if d and coast and d > fd then m.start, fd = c, d end
    end
    if m.start then -- keep it first in the list so features avoid it
      for i, c in ipairs(free) do if c == m.start then table.remove(free, i); table.insert(free, 1, c) break end end
    end
  end
  if not m.start then m.start = free[1] end
  local dist = Gen.bfs(m, m.start.x, m.start.y)
  m.dist0 = dist
  if not m.boss and not m.exit then
    local far, fd = nil, -1
    for _, c in ipairs(free) do
      local d = dist[idx(m, c.x, c.y)]
      if d and d > fd then far, fd = c, d end
    end
    m.exit = far
    set(m, far.x, far.y, "stairs")
  end
  if not m.boss and bd.fill == "wall" and rnd() < Gen.SECRET_CHANCE then secretRoom(m) end
  if not m.boss and #m.rooms >= 4 and depth >= 2 and rnd() < Gen.VAULT_CHANCE then vaultRoom(m) end
  -- features
  local fi = 2
  local function place(tile, n, minDist)
    local c = 0
    while c < n and fi <= #free do
      local p = free[fi]; fi = fi + 1
      local d = dist[idx(m, p.x, p.y)]
      local t = get(m, p.x, p.y)
      local open = true
      if tile ~= "trap" then
        for dy = -1, 1 do for dx = -1, 1 do
          if not Gen.walk[get(m, p.x + dx, p.y + dy)] then open = false end
        end end
      end
      if open and d and d >= (minDist or 4) and (t == "floor" or t == "grass") then set(m, p.x, p.y, tile); c = c + 1 end
    end
  end
  if not m.boss then
    place("chest", rnd(2, 4), 6)
    place("gchest", 1, 12)
    place("trap", 3 + depth, 5)
    place("tablet", 1, 5)
    if rnd() < 0.7 then place("shrine", 1, 10) end
    if depth % 2 == 0 or rnd() < 0.3 then place("merchant", 1, 8) end
    if depth >= 2 and rnd() < Gen.ALTAR_CHANCE then place("altar", 1, 8) end
    if bd.outdoor then place("camp", 1, 8) end
  else
    place("chest", 2, 3)
  end
  return m
end

return Gen
