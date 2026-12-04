-- Wakes snoozed tabs when their time is up. Runs until stopped:
--   rex do ~/.config/rex/snooze-daemon.lua
-- Not loaded by init.lua: the configuration file can't run timers.

package.path = os.getenv("HOME") .. "/.config/rex/?.lua;" .. package.path

local park = require("park")
local snooze = require("snooze")

local INTERVAL = 5

local function tick()
  local sid = park.bucket_session("snoozed", false)
  if not sid then return end
  local _, err = rex.session.attach{ session_id = sid }
  if err ~= nil then
    rex.log("warn", "snooze-daemon: attach failed: " .. tostring(err))
    return
  end
  local woke = snooze.wake_due(sid)
  if #woke > 0 then
    rex.log("info", "snooze-daemon: woke " .. table.concat(woke, ", "))
  end
end

tick()
rex.every(INTERVAL, tick)
