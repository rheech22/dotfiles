-- Background upkeep for settle and snooze. Runs until stopped:
--   rex do ~/.config/rex/snooze-daemon.lua --all
-- Not loaded by init.lua: the configuration file can't run timers.
--
-- It keeps the "snoozed" and "settled" sessions last in the sidebar, in that
-- order, as soon as a session is created or moved (server events, which need
-- --all), with a check on every tick as a fallback. Every few seconds it also
-- wakes snoozed tabs whose time is up.

package.path = os.getenv("HOME") .. "/.config/rex/?.lua;" .. package.path

local park = require("park")
local snooze = require("snooze")

local INTERVAL = 5
local TAIL = { "snoozed", "settled" }

-- session.move only works on the session the script is attached to.
local function attach(session_id)
  local _, err = rex.session.attach{ session_id = session_id }
  if err ~= nil then
    rex.log("warn", "snooze-daemon: attach failed: " .. tostring(err))
    return false
  end
  return true
end

local function keep_buckets_last()
  local list = rex.call("session.list", {})
  local sessions = (list and list.sessions) or {}
  local tail = {}
  for _, label in ipairs(TAIL) do
    for _, s in ipairs(sessions) do
      if s.label == label then table.insert(tail, s.session_id) break end
    end
  end
  local offset = #sessions - #tail
  local in_place = true
  for i, id in ipairs(tail) do
    if not sessions[offset + i] or sessions[offset + i].session_id ~= id then in_place = false end
  end
  if in_place then return end
  for _, id in ipairs(tail) do
    if attach(id) then rex.call("session.move", { session_id = id }) end
  end
end

local function wake()
  local sid = park.bucket_session("snoozed", false)
  if not sid or not attach(sid) then return end
  local woke = snooze.wake_due(sid)
  if #woke > 0 then
    rex.log("info", "snooze-daemon: woke " .. table.concat(woke, ", "))
  end
end

local function tick()
  local ok, err = pcall(keep_buckets_last)
  if not ok then rex.log("warn", "snooze-daemon: ordering failed: " .. tostring(err)) end
  wake()
end

-- session_moved isn't in the events reference but the server sends it (Rex
-- 1.0.1). Our own moves trigger it too; keep_buckets_last then finds the order
-- in place and does nothing.
local function reorder()
  local ok, err = pcall(keep_buckets_last)
  if not ok then rex.log("warn", "snooze-daemon: ordering failed: " .. tostring(err)) end
end
rex.on("session_created", reorder)
rex.on("session_moved", reorder)

tick()
rex.every(INTERVAL, tick)
