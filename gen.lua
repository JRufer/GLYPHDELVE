-- Procedural level generation.
local D = require "data"
local Gen = {}
local rnd = love.math.random

Gen.W, Gen.H = 64, 44

Gen.walk = { floor=true, grass=true, dooropen=true, door=true, stairs=true, bush=true, web=true,
  trap=true, mushroom=true, rubble=true, water=true, lava=true, path=true }
Gen.opaque = { wall=true, torch=true, tree=true, door=true, bush=true, pillar=true, void=true }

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
        if nx >= 1 and ny >= 1 and nx <= m.w and ny <= m.h then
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

local build
function Gen.make(depth)
  for _ = 1, 20 do
    local m = build(depth)
    local d = Gen.bfs(m, m.start.x, m.start.y)
    local n = 0
    for _ in pairs(d) do n = n + 1 end
    if n > 350 and (not m.exit or d[idx(m, m.exit.x, m.exit.y)]) then return m end
  end
  return build(depth)
end

build = function(depth)
  local def = D.depths[depth]
  local b = def.biome
  local m
  if b == "forest" then m = new("tree"); genForest(m); keepLargest(m, "tree")
  elseif b == "cave" then m = new("wall"); genCave(m); keepLargest(m, "wall"); addTorches(m, 4)
  elseif b == "vault" then m = new("wall"); genVault(m); addTorches(m, 26)
  else m = new("wall"); genRooms(m, b == "crypt"); keepLargest(m, "wall"); addTorches(m, b == "crypt" and 10 or 16) end
  m.biome, m.depth = b, depth
  m.name = def.names[rnd(#def.names)]

  local free = Gen.freeCells(m)
  if not m.start then m.start = free[1] end
  local dist = Gen.bfs(m, m.start.x, m.start.y)
  m.dist0 = dist
  if b ~= "vault" then
    local far, fd = nil, -1
    for _, c in ipairs(free) do
      local d = dist[idx(m, c.x, c.y)]
      if d and d > fd then far, fd = c, d end
    end
    m.exit = far
    set(m, far.x, far.y, "stairs")
  end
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
  if b ~= "vault" then
    place("chest", rnd(2, 4), 6)
    place("gchest", 1, 12)
    place("trap", 3 + depth, 5)
    place("tablet", 1, 5)
    if rnd() < 0.7 then place("shrine", 1, 10) end
    if depth % 2 == 0 or rnd() < 0.3 then place("merchant", 1, 8) end
  else
    place("chest", 2, 3)
  end
  return m
end

return Gen
