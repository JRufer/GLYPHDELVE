-- The title-screen logo: GLYPHDELVE in stacked stone letters between copper
-- bars. It is built like everything else in the game: font glyphs stacked in
-- layers that fan out from a camera below the word, so the letters read as
-- carved blocks seen from above. The word's top face is tiled with small 石
-- ("stone") and ∴ glyphs; the bars are squashed ■ glyphs with ◀ end caps and
-- ● / ・ rivets. Drawn after R.finish at full screen resolution, with no
-- backdrop of its own, and it leans with phone tilt and the camera's idle sway.
local R = require "render"
local Logo = {}

local WORD = "GLYPHDELVE"
local STONE = "fonts/logo-stone.ttf"   -- Metamorphous (OFL), renamed: see fonts/LICENSE-Metamorphous.txt
local CJK, SYM = "fonts/glyphs-cjk.otf", "fonts/glyphs-sym.ttf"

local function hex(h) return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255 } end
local SIDES = { "#16130f", "#1f1b17", "#29241f", "#332e28", "#3e3831", "#4a433b", "#565047", "#625b51", "#6e675c" }
for i, h in ipairs(SIDES) do SIDES[i] = hex(h) end
local CAP, TEX, TEX2 = hex("#b3ab9c"), hex("#8b8477"), hex("#9a9385")
local COPPER = { hex("#4a1f0e"), hex("#8a3f1f"), hex("#c46a3e") }
local COPPER_HI = hex("#efa073")
local RIVET = { hex("#5a2410"), hex("#b8643a"), hex("#ffc29a") }
local BLACK = { 0, 0, 0 }

-- Geometry, in ems of the letter font, measured from the word's baseline.
local WIDTH_EM = 7.12            -- the word's width
local CAPH = 0.747               -- cap height of the letter font
local CAMZ, CAMY = 5.3, 3.3      -- camera height, and how far below the letters' middle it sits
local ZTOP = 0.24                -- height of the word's top face
local LEAN = 0.9                 -- ems the top face slides per tile of lean
local RAIL_X = 3.64              -- half a bar's length
local TOP_RAIL, TOP_T = -1.12, 0.07   -- bar centre (negative = above the baseline) and thickness
local BOT_RAIL, BOT_T = 0.42, 0.14
local TEX_CELL = 0.167           -- spacing of the 石 texture on the top face
local HEIGHT_EM = 1.78           -- top bar to the bottom of the rivets, for layout

-- Ink box of each glyph: centre x (from the pen), centre y (above the baseline)
-- and size, as fractions of an em (measured from the font files with fontTools).
local INK = {
  ["■"] = { 0.5, 0.38, 0.8 }, ["●"] = { 0.5, 0.38, 0.9 }, ["◀"] = { 0.471, 0.377, 0.814 },
  ["・"] = { 0.5, 0.38, 0.256 }, ["石"] = { 0.478, 0.345, 0.93 }, ["∴"] = { 0.348, 0.363, 0.577 },
}
local FONT_OF = { ["∴"] = SYM }

local fonts = {}
local function font(path, size)
  local key = path .. ":" .. size
  if not fonts[key] then fonts[key] = love.graphics.newFont(path, size) end
  return fonts[key]
end

-- one glyph with its ink box w x h centred on x, y (a negative w mirrors it)
local GS = 64
local function glyph(g, x, y, w, h, col, a)
  local f, ink = font(FONT_OF[g] or CJK, GS), INK[g]
  love.graphics.setColor(col[1], col[2], col[3], a or 1)
  love.graphics.print(g, f, x, y, 0, w / (ink[3] * GS), h / (ink[3] * GS), ink[1] * GS, f:getBaseline() - ink[2] * GS)
end

-- the camera for this frame: a point below the word, pushed by tilt and sway
local cam = { x = 0, y = 0, h = 1, lx = 0, ly = 0 }
local function kOf(z) return cam.h / (cam.h - z) end
local function proj(x, y, z)
  local k = kOf(z)
  return cam.x + (x - cam.x) * k - cam.lx * (k - 1), cam.y + (y - cam.y) * k - cam.ly * (k - 1), k
end
local function pglyph(g, x, y, z, w, h, col, a)
  local px, py, k = proj(x, y, z)
  glyph(g, px, py, w * k, h * k, col, a)
end

-- the discard shader lets a glyph's ink, and not its whole box, mark the stencil
local inkOnly
local function stencilWord(f, x, y, sx)
  return function()
    love.graphics.setShader(inkOnly)
    love.graphics.print(WORD, f, x, y, 0, sx, 1)
    love.graphics.setShader()
  end
end

-- The top face (cap colour with the 石 texture clipped to the letters) is
-- drawn once per size into a canvas, then placed at the top of the stack.
local top = { F = 0 }
local function topFace(f, F, sx)
  if top.F == F then return top end
  if top.cv then top.cv:release() end
  inkOnly = inkOnly or love.graphics.newShader([[
    vec4 effect(vec4 c, Image t, vec2 tc, vec2 sc) {
      vec4 p = Texel(t, tc);
      if (p.a < 0.5) discard;
      return vec4(1.0);
    }]])
  local pad = math.ceil(F * 0.3)
  local w, h = math.ceil(WIDTH_EM * F + 2 * pad), math.ceil(f:getHeight() + 2 * pad)
  local cv = love.graphics.newCanvas(w, h)
  love.graphics.push("all")
  love.graphics.origin()
  love.graphics.setCanvas({ cv, stencil = true })
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setColor(CAP[1], CAP[2], CAP[3], 1)
  love.graphics.print(WORD, f, pad, pad, 0, sx, 1)
  love.graphics.stencil(stencilWord(f, pad, pad, sx), "replace", 1)
  love.graphics.setStencilTest("greater", 0)
  local cell = TEX_CELL * F
  for gy = -cell, h + cell, cell do
    for gx = -cell, w + cell, cell do
      glyph("石", gx, gy, 0.106 * F, 0.106 * F, TEX)
      glyph("∴", gx + cell / 2, gy + cell / 2, 0.04 * F, 0.04 * F, TEX2)
    end
  end
  love.graphics.setStencilTest()
  love.graphics.pop()
  top.cv, top.F, top.pad = cv, F, pad
  return top
end

-- a copper bar: squashed ■ blocks in three rising layers, a lit edge, ◀ ▶ caps
local function bar(cx, cy, half, t, F, shadow)
  local seg = t * 2.2
  local n = math.max(2, math.ceil(2 * half / seg))
  local step = 2 * half / n
  local layers = shadow and { { 0, BLACK, 0.55 } } or { { 0, COPPER[1] }, { 0.02 * F, COPPER[2] }, { 0.04 * F, COPPER[3] } }
  for _, L in ipairs(layers) do
    local so = shadow and 0.05 * F or 0
    for i = 0, n - 1 do
      pglyph("■", cx - half + (i + 0.5) * step + so, cy + so, L[1], step * 1.08, t, L[2], L[3])
    end
    pglyph("◀", cx - half - t * 0.55 + so, cy + so, L[1], t * 1.4, t * 2, L[2], L[3])
    pglyph("◀", cx + half + t * 0.55 + so, cy + so, L[1], -t * 1.4, t * 2, L[2], L[3])
  end
  if not shadow then
    for i = 0, n - 1 do
      pglyph("■", cx - half + (i + 0.5) * step, cy - t * 0.22, 0.05 * F, step * 1.08, t * 0.3, COPPER_HI, 0.85)
    end
  end
end

local function rivet(x, y, F)
  pglyph("●", x + 0.03 * F, y + 0.05 * F, 0, 0.2 * F, 0.2 * F, BLACK, 0.55)
  pglyph("●", x, y, 0.06 * F, 0.2 * F, 0.2 * F, RIVET[1])
  pglyph("●", x, y, 0.075 * F, 0.15 * F, 0.15 * F, RIVET[2])
  love.graphics.setBlendMode("add")
  pglyph("●", x - 0.03 * F, y - 0.03 * F, 0.08 * F, 0.12 * F, 0.12 * F, RIVET[3], 0.35)
  love.graphics.setBlendMode("alpha")
  pglyph("・", x - 0.03 * F, y - 0.03 * F, 0.08 * F, 0.06 * F, 0.06 * F, RIVET[3])
end

-- the word's stack transform at height z
local function atHeight(z)
  local k = kOf(z)
  love.graphics.translate(cam.x - cam.lx * (k - 1), cam.y - cam.ly * (k - 1))
  love.graphics.scale(k)
  love.graphics.translate(-cam.x, -cam.y)
end

-- Height of the logo for a given width, in the same units (UI units).
function Logo.height(width) return width / 7.75 * HEIGHT_EM end
-- Width of the logo for a given height.
function Logo.width(height) return height / HEIGHT_EM * 7.75 end

-- Draw the logo centred on UI x cx with its top bar at UI y topY, width UI
-- units wide. Call after R.finish (window space), so it renders at full resolution.
function Logo.draw(cx, topY, width)
  local us = R.ui.s
  local F = math.max(8, math.floor(width * us / 7.75 + 0.5))
  local f = font(STONE, F)
  local sx = WIDTH_EM * F / f:getWidth(WORD)
  local X = cx * us
  local by = topY * us + (-TOP_RAIL + TOP_T) * F   -- baseline
  local x0, ytop = X - WIDTH_EM * F / 2, by - f:getBaseline()
  local sway = math.sin(R.time * 0.35) * 0.25
  cam.x, cam.y, cam.h = X, by - CAPH / 2 * F + CAMY * F, CAMZ * F
  cam.lx, cam.ly = (R.lean.x + sway) * LEAN * F, (R.lean.y + sway * 0.4) * LEAN * F

  love.graphics.push("all")
  -- shadows on whatever lies beneath
  bar(X, by + TOP_RAIL * F, RAIL_X * F, TOP_T * F, F, true)
  bar(X, by + BOT_RAIL * F, RAIL_X * F, BOT_T * F, F, true)
  for i, o in ipairs({ 0.03, 0.06, 0.1 }) do
    love.graphics.push()
    love.graphics.translate(o * F, o * 1.6 * F)
    love.graphics.setColor(0, 0, 0, 0.3 - i * 0.06)
    love.graphics.print(WORD, f, x0, ytop, 0, sx, 1)
    love.graphics.pop()
  end
  -- copper bars and a rivet under each letter
  bar(X, by + TOP_RAIL * F, RAIL_X * F, TOP_T * F, F)
  bar(X, by + BOT_RAIL * F, RAIL_X * F, BOT_T * F, F)
  for i = 1, #WORD do
    local mid = f:getWidth(WORD:sub(1, i - 1)) + f:getWidth(WORD:sub(i, i)) / 2
    rivet(x0 + mid * sx, by + BOT_RAIL * F, F)
  end
  -- the stone stack: dark sides rising to the textured top face
  for i, col in ipairs(SIDES) do
    love.graphics.push()
    atHeight(ZTOP * F * (i - 1) / #SIDES)
    love.graphics.setColor(col[1], col[2], col[3], 1)
    love.graphics.print(WORD, f, x0, ytop, 0, sx, 1)
    love.graphics.pop()
  end
  local tf = topFace(f, F, sx)
  love.graphics.push()
  atHeight(ZTOP * F)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(tf.cv, x0 - tf.pad, ytop - tf.pad)
  love.graphics.pop()
  love.graphics.pop()
end

return Logo
