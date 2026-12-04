-- AUTO UPDATE. The game's code and assets are one archive, glyphdelve.love, that
-- every GitHub release carries. On launch a background thread asks GitHub for the
-- latest release; a newer build's archive is downloaded into the save directory,
-- and from then on the game starts from it: Up.boot() (first thing in main.lua)
-- mounts it over the built-in files and runs its main.lua instead.
--
--   update/glyphdelve.love   the downloaded archive
--   update/build.txt         its build number, written last (no number, no update)
--   update/trying            set while an update boots; still there on the next
--                            launch means it crashed, and the update is thrown away
--
-- Only packaged release builds update (buildinfo.lua says "build N"); a run from
-- source, a local build and the test modes never do. What this cannot replace is
-- the runtime around the archive (LÖVE itself, the Android app, its icon): those
-- still need a fresh install.
--
-- Fetching: LÖVE 11.5 has no HTTPS of its own, so the thread uses the `https`
-- module where the runtime has one and the system's `curl` otherwise (Windows 10+,
-- nearly every Linux, recent Android).
local Up = { state = "idle", build = nil }

local REPO = "JRufer/GLYPHDELVE"
local API = os.getenv("GD_UPDATE_API") or ("https://api.github.com/repos/" .. REPO .. "/releases/latest")
local DOWNLOAD = os.getenv("GD_UPDATE_URL") or ("https://github.com/" .. REPO .. "/releases/download/%s/glyphdelve.love")
local DIR, ARCHIVE, MARK, TRYING = "update", "update/glyphdelve.love", "update/build.txt", "update/trying"

local function testing() return os.getenv("GD_LOGIC") or os.getenv("GD_TEST") or os.getenv("GD_PORTRAIT") end

-- the running build's number: buildinfo.lua returns "build 200" in a release build
function Up.current()
  if os.getenv("GD_UPDATE_BUILD") then return tonumber(os.getenv("GD_UPDATE_BUILD")) end   -- testing
  local chunk = love.filesystem.load("buildinfo.lua")
  local ok, s = pcall(chunk or error)
  return ok and type(s) == "string" and tonumber(s:match("^build (%d+)$")) or nil
end

local function discard()
  love.filesystem.remove(MARK); love.filesystem.remove(ARCHIVE); love.filesystem.remove(TRYING)
end
local function pending()
  local s = love.filesystem.read(MARK)
  return s and tonumber((s:match("%d+")))
end

-- First thing in main.lua. True: a downloaded update took over and has run its own
-- main.lua, so the built-in one must stop there.
function Up.boot()
  if testing() then return false end
  local have, cur = pending(), Up.current()
  if not have then return false end
  if not cur or have <= cur or love.filesystem.getInfo(TRYING) or not love.filesystem.getInfo(ARCHIVE) then
    discard()   -- older than this install, or it crashed on its last start
    return false
  end
  io.stderr:write("update: starting build " .. have .. " over build " .. cur .. "\n")
  love.filesystem.write(TRYING, tostring(have))
  if not love.filesystem.mount(ARCHIVE, "", false) then discard(); return false end   -- searched before the built-in files
  package.loaded.updater = nil   -- the update's own modules from here on, this one included
  local chunk = love.filesystem.load("main.lua")
  local ok, err = pcall(chunk or error)
  if not ok then
    io.stderr:write("update: build " .. have .. " failed to start: " .. tostring(err) .. "\n")
    love.filesystem.unmount(ARCHIVE); discard()
    love.event.quit("restart")   -- half-run code is left behind: start clean on the built-in build
  end
  return true
end

-- the background check and download (a love.thread; everything it needs is passed in)
local THREAD = [[
local api, download, cur, saveDir, dir, archive, mark = ...
require "love.filesystem"; require "love.system"
local ch = love.thread.getChannel("gd_update")
local okH, https = pcall(require, "https")
local null = love.system.getOS() == "Windows" and "NUL" or "/dev/null"
local UA = "GLYPHDELVE-updater"
local function q(s) return '"' .. s:gsub('"', "") .. '"' end
local function getText(url)
  if okH then
    local code, body = https.request(url, { headers = { ["User-Agent"] = UA } })
    if code == 200 and body then return body end
  end
  local f = io.popen("curl -fsSL --max-time 30 -A " .. UA .. " " .. q(url) .. " 2>" .. null)
  if not f then return nil end
  local body = f:read("*a"); f:close()
  return body ~= "" and body or nil
end
local function getFile(url, name, size)
  love.filesystem.remove(name)
  if okH then
    local code, body = https.request(url, { headers = { ["User-Agent"] = UA } })
    if code == 200 and body and #body == size then return love.filesystem.write(name, body) end
  end
  local f = io.popen("curl -fsSL --max-time 900 -A " .. UA .. " -o " .. q(saveDir .. "/" .. name) .. " " .. q(url) .. " 2>" .. null)
  if f then f:read("*a"); f:close() end
  local info = love.filesystem.getInfo(name)
  return info ~= nil and info.size == size
end
local body = getText(api)
if not body then ch:push({ "offline" }) return end
local tag, n = body:match('"tag_name"%s*:%s*"([^"]-build%.(%d+))"')
local size = body:match('"name"%s*:%s*"glyphdelve%.love".-"size"%s*:%s*(%d+)')
n, size = tonumber(n), tonumber(size)
if not (tag and n and size) then ch:push({ "offline" }) return end
if n <= cur then ch:push({ "current", n }) return end
local have = love.filesystem.read(mark)
if have and tonumber((have:match("%d+"))) == n and love.filesystem.getInfo(archive) then ch:push({ "ready", n }) return end
ch:push({ "downloading", n })
love.filesystem.createDirectory(dir)
love.filesystem.remove(mark)
local ok = getFile(download:format(tag), archive, size)
-- it must open as an archive and hold a main.lua before it is trusted
if ok and love.filesystem.mount(archive, "gd_update_check") then
  ok = love.filesystem.getInfo("gd_update_check/main.lua") ~= nil
  love.filesystem.unmount(archive)
else ok = false end
if not ok then love.filesystem.remove(archive); ch:push({ "failed", n }) return end
love.filesystem.write(mark, tostring(n))
ch:push({ "ready", n })
]]

local started, age = false, 0
-- once the game is up: start the check (if the setting allows)
function Up.start(enabled)
  if started or not enabled or testing() then return end
  local cur = Up.current()
  if not cur then return end   -- not a release build
  started = true
  Up.state = "checking"
  love.filesystem.createDirectory(DIR)
  love.thread.newThread(THREAD):start(API, DOWNLOAD, cur, love.filesystem.getSaveDirectory(), DIR, ARCHIVE, MARK)
end

-- the running update has proved itself (it ran a while, or was quit cleanly): it stays
function Up.settle() love.filesystem.remove(TRYING) end
function Up.update(dt)
  age = age + dt
  if age > 5 and age - dt <= 5 then Up.settle() end
  local m = love.thread.getChannel("gd_update"):pop()
  if m then Up.state, Up.build = m[1], m[2] end
end

-- a line for the title screen, or nil when there is nothing to say
function Up.status()
  if Up.state == "downloading" then return "downloading build " .. Up.build end
  if Up.state == "ready" then return "build " .. Up.build .. " ready" end
end
function Up.ready() return Up.state == "ready" end
-- start again on the downloaded build
function Up.restart() love.event.quit("restart") end

return Up
