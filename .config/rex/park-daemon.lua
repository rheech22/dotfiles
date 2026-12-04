-- Background upkeep for retired and snoozed tabs (park.lua). Runs until stopped:
--   rex do ~/.config/rex/park-daemon.lua --all
-- Not loaded by init.lua: the configuration file can't run timers.
--
-- It keeps the "snoozed" and "retired" sessions last in the sidebar, in that
-- order, as soon as a session is created or moved (server events, which need
-- --all), with a check on every tick as a fallback. Every few seconds it also
-- restores their labels if renamed, wakes snoozed tabs whose time is up, and
-- brings a parked tab back when its agent starts a new turn.

package.path = os.getenv("HOME") .. "/.config/rex/?.lua;" .. package.path

local park = require("park")
local snooze = require("snooze")

local INTERVAL = 5
local TAIL = { "snoozed", "retired" }

-- session.move only works on the session the script is attached to.
local function attach(session_id)
  local _, err = rex.session.attach{ session_id = session_id }
  if err ~= nil then
    rex.log("warn", "park-daemon: attach failed: " .. tostring(err))
    return false
  end
  return true
end

local function keep_buckets_last()
  local list = rex.call("session.list", {})
  local sessions = (list and list.sessions) or {}
  local tail = {}
  -- Buckets are found by recorded ID, so a renamed one still sorts last.
  for _, bucket in ipairs(TAIL) do
    local id = park.bucket_session(bucket, false)
    if id then table.insert(tail, id) end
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

-- An agent in a parked tab can rename the bucket session. session.set_label,
-- like session.move, only works on the session the script is attached to.
local function restore_labels()
  local list = rex.call("session.list", {})
  for _, bucket in ipairs(TAIL) do
    local id = park.bucket_session(bucket, false)
    for _, s in ipairs((list and list.sessions) or {}) do
      if id and s.session_id == id and s.label ~= bucket and attach(id) then
        local _, err = rex.call("session.set_label", { session_id = id, label = bucket })
        if err ~= nil then rex.log("warn", "park-daemon: relabel failed: " .. tostring(err))
        else rex.log("info", "park-daemon: restored label " .. bucket) end
      end
    end
  end
end

local function wake()
  local sid = park.bucket_session("snoozed", false)
  if not sid or not attach(sid) then return end
  local woke = snooze.wake_due(sid)
  if #woke > 0 then
    rex.log("info", "park-daemon: woke " .. table.concat(woke, ", "))
  end
end

-- A retired or snoozed tab whose agent starts a new turn goes back to its session.
local function return_active()
  for _, bucket in ipairs(TAIL) do
    local sid = park.bucket_session(bucket, false)
    if sid and attach(sid) then
      local moved = park.return_active(bucket, sid)
      if #moved > 0 then rex.log("info", "park-daemon: brought back from " .. bucket .. ": " .. table.concat(moved, ", ")) end
    end
  end
end

local function tick()
  local ok, err = pcall(keep_buckets_last)
  if not ok then rex.log("warn", "park-daemon: ordering failed: " .. tostring(err)) end
  ok, err = pcall(restore_labels)
  if not ok then rex.log("warn", "park-daemon: relabel failed: " .. tostring(err)) end
  ok, err = pcall(return_active)
  if not ok then rex.log("warn", "park-daemon: bringing back failed: " .. tostring(err)) end
  wake()
end

-- session_moved isn't in the events reference but the server sends it (Rex
-- 1.0.1). Our own moves trigger it too; keep_buckets_last then finds the order
-- in place and does nothing.
local function reorder()
  local ok, err = pcall(keep_buckets_last)
  if not ok then rex.log("warn", "park-daemon: ordering failed: " .. tostring(err)) end
end
rex.on("session_created", reorder)
rex.on("session_moved", reorder)

tick()
rex.every(INTERVAL, tick)
