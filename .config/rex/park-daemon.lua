-- Background upkeep for retired and snoozed tabs (archive.lua). Runs until stopped:
--   rex do ~/.config/rex/park-daemon.lua --all
-- Not loaded by init.lua: the configuration file can't run timers.
--
-- Every few seconds it reopens snoozed tabs whose time is up and closes tabs
-- whose retire or snooze was held until their agent finished its turn.
-- Moves newly completed background tabs to the front of their session (server
-- events, which need --all).

package.path = os.getenv("HOME") .. "/.config/rex/?.lua;" .. package.path

local park = require("park")
local archive = require("archive")
local done_tabs = require("done-tabs")

local INTERVAL = 5
-- A resumed agent reports its own status as it starts, which would replace the
-- mark, so the mark is written once the agent has settled.
local MARK_DELAY = 8

local function attach(session_id)
  local _, err = rex.session.attach{ session_id = session_id }
  if err ~= nil then
    rex.log("warn", "park-daemon: attach failed: " .. tostring(err))
    return false
  end
  return true
end

archive.enter = function(session_id)
  if not attach(session_id) then error("cannot attach to " .. tostring(session_id), 0) end
end

local function stamp()
  return os.date("%m-%d %H:%M:%S ")
end

local function b64(text)
  local r = rex.exec({ "base64" }, { stdin = text })
  return (r and r.ok) and r.stdout:gsub("%s", "") or ""
end

local function wake()
  for _, w in ipairs(archive.wake_due()) do
    rex.log("info", stamp() .. "park-daemon: woke " .. tostring(w.entry.title) .. " as " .. w.window_id)
    rex.after(MARK_DELAY, function()
      park.write_status(w.session_id, w.block_id, "state=done:app=snooze:msg=" .. b64("Snooze ended"))
    end)
  end
end

local function close_pending()
  for _, block_id in ipairs(archive.close_pending()) do
    rex.log("info", stamp() .. "park-daemon: closed " .. block_id .. " after its turn ended")
  end
end

local function tick()
  local ok, err = pcall(close_pending)
  if not ok then rex.log("warn", "park-daemon: closing held tabs failed: " .. tostring(err)) end
  ok, err = pcall(wake)
  if not ok then rex.log("warn", "park-daemon: waking failed: " .. tostring(err)) end
end

rex.on("terminal.program_status_changed", function(ctx, ev)
  if not ev.record then return end

  local session_id = ctx.session_id
  if not attach(session_id) then return end
  local view = rex.call("session.view", { session_id = session_id })
  if not view or not view.active_window_id then return end
  local completed = park.window_for_block(view, ctx.block_id)
  if not completed then return end
  done_tabs.record(session_id, ctx.block_id, completed.window_id, ev.record.state)
  if ev.record.state ~= "done" or completed.window_id == view.active_window_id then return end

  local first_window = view.windows and view.windows[1]
  if not first_window or first_window.window_id == completed.window_id then return end
  local _, err = rex.call("session.move_window", {
    session_id = session_id,
    window_id = completed.window_id,
    before_window_id = first_window.window_id,
  })
  if err ~= nil then rex.log("warn", "park-daemon: couldn't move completed tab: " .. tostring(err)) end
end)

tick()
rex.every(INTERVAL, tick)
