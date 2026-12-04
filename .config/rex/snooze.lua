-- Snooze agent tabs, T3 Code style (built on park.lua).
--
-- snooze: ask until when, clear the tab's program status, and park it in the
--         "snoozed" session, labelled with its wake time ("~17:45 title").
--         Snoozing a tab that is already snoozed changes its wake time.
--         Unpark it early with the unretire action.
-- wake:   snooze-daemon.lua calls M.wake_due every few seconds. A tab whose
--         time is up goes back to its session with its own label and a "done"
--         status, so it shows in Activity (and as a notification) again.

local park = require("park")

local M = {}

local BUCKET = "snoozed"

local function at(hour, days_ahead)
  local t = os.date("*t")
  t.day = t.day + (days_ahead or 0)
  t.hour, t.min, t.sec = hour, 0, 0
  return os.time(t)
end

-- Next Monday at 09:00; a week from today when today is Monday.
function M.next_monday()
  local wday = os.date("*t").wday -- 1 = Sunday, 2 = Monday
  local days = (2 - wday) % 7
  if days == 0 then days = 7 end
  return at(9, days)
end

local function day_start(time)
  local t = os.date("*t", time)
  t.hour, t.min, t.sec = 0, 0, 0
  return os.time(t)
end

-- "17:45", "내일 09:00" or "12/07 09:00".
function M.format(when)
  local days = math.floor((day_start(when) - day_start(os.time())) / 86400 + 0.5)
  if days == 0 then return os.date("%H:%M", when) end
  if days == 1 then return "내일 " .. os.date("%H:%M", when) end
  return os.date("%m/%d %H:%M", when)
end

local function label_for(when, name)
  return "~" .. M.format(when) .. " " .. name
end

-- Turn a pick result into an epoch time. The second result is true when a
-- typed HH:MM had already passed today and was moved to tomorrow.
local function resolve(choice)
  local now = os.time()
  if type(choice) == "table" then
    local text = (choice.text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    -- A bare number is minutes; otherwise number+unit pairs: 3h30m, 30s, 1d.
    if text:match("^%d+$") then return now + tonumber(text) * 60 end
    local compact = text:gsub("%s", "")
    if compact:match("^[%dhmsd]+$") and compact:match("%d[hmsd]") then
      local units = { d = 86400, h = 3600, m = 60, s = 1 }
      local total = 0
      local rest = compact:gsub("(%d+)([hmsd])", function(n, u)
        total = total + tonumber(n) * units[u]
        return ""
      end)
      if rest == "" and total > 0 then return now + total end
    end
    local h, m = text:match("^(%d%d?):(%d%d)$")
    if h then
      local t = os.date("*t")
      t.hour, t.min, t.sec = tonumber(h), tonumber(m), 0
      local when = os.time(t)
      if when <= now then return when + 86400, true end
      return when
    end
    return nil
  end
  if choice == "30m" then return now + 30 * 60 end
  if choice == "1h" then return now + 3600 end
  if choice == "3h" then return now + 3 * 3600 end
  if choice == "evening" then
    local when = at(18)
    if when <= now then when = at(18, 1) end
    return when
  end
  if choice == "tomorrow" then return at(9, 1) end
  if choice == "next_week" then return M.next_monday() end
end

local function ask()
  local choice, why = rex.ui.pick{
    title = "Snooze until…",
    placeholder = "20m, 3h30m, 30s, 1d or 14:30",
    allow_other = true,
    items = {
      { id = "30m", title = "30 minutes", detail = M.format(os.time() + 1800), icon = "clock" },
      { id = "1h", title = "1 hour", detail = M.format(os.time() + 3600), icon = "clock" },
      { id = "3h", title = "3 hours", detail = M.format(os.time() + 3 * 3600), icon = "clock" },
      { id = "evening", title = "This evening", detail = "18:00", icon = "clock" },
      { id = "tomorrow", title = "Tomorrow morning", detail = "내일 09:00", icon = "clock" },
      { id = "next_week", title = "Next week", subtitle = "Monday morning", detail = M.format(M.next_monday()), icon = "clock" },
    },
  }
  if choice == nil then return nil, why end
  local when, moved = resolve(choice)
  if not when then error("snooze: couldn't read that time; try 20m, 3h30m, 30s or 14:30", 0) end
  if moved then
    local ok = rex.ui.pick{
      title = os.date("%H:%M", when) .. " has already passed today",
      items = {
        { id = "yes", title = "Snooze until " .. M.format(when), icon = "clock" },
        { id = "no", title = "Cancel" },
      },
    }
    if ok ~= "yes" then return nil, "cancelled" end
  end
  return when
end

function M.snooze(session_id, block_id, when)
  local view, err = rex.call("session.view", { session_id = session_id })
  if err ~= nil then error(err, 0) end

  -- Already snoozed: change the wake time and label in place.
  if park.bucket_of(session_id, view.label) == BUCKET then
    local state = park.load_state()
    for _, w in ipairs(view.windows or {}) do
      for _, layer in ipairs(w.layers or {}) do
        for _, b in ipairs(layer.blocks or {}) do
          if b.block_id == block_id then
            local entry = state[w.window_id] or { bucket = BUCKET }
            if entry.label == nil then entry.label = w.label or "" end
            entry["until"] = when
            state[w.window_id] = entry
            park.save_state(state)
            local name = park.display_name(session_id, { label = entry.label, focused_block_id = w.focused_block_id, layers = w.layers })
            park.set_label(session_id, w.window_id, label_for(when, name))
            return { window_id = w.window_id, bucket_session_id = session_id, ["until"] = when }
          end
        end
      end
    end
    error("snooze: no tab holds the focused pane", 0)
  end

  local result = park.park(session_id, block_id, BUCKET, {
    clear = true,
    meta = { ["until"] = when },
    label = function(name) return label_for(when, name) end,
  })
  result["until"] = when
  return result
end

local function b64(text)
  local r = rex.exec({ "base64" }, { stdin = text })
  return (r and r.ok) and r.stdout:gsub("%s", "") or ""
end

-- Wake every snoozed tab whose time is up. Returns the windows it woke.
function M.wake_due(snoozed_session_id)
  local now = os.time()
  local woke = {}
  -- A snoozed tab closed by hand leaves its record behind; drop it instead of retrying forever.
  local view = rex.call("session.view", { session_id = snoozed_session_id })
  local present = {}
  for _, w in ipairs((view and view.windows) or {}) do present[w.window_id] = true end
  local state = park.load_state()
  local dropped = false
  for window_id, entry in pairs(state) do
    if entry.bucket == BUCKET and (entry["until"] or 0) <= now and not present[window_id] then
      state[window_id] = nil
      dropped = true
      rex.log("info", "snooze: dropped " .. window_id .. ", which was closed while snoozed")
    end
  end
  if dropped then park.save_state(state) end
  for window_id, entry in pairs(state) do
    if entry.bucket == BUCKET and (entry["until"] or 0) <= now then
      local ok, result = pcall(park.unpark_window, snoozed_session_id, window_id, false)
      if ok then
        local msg = b64("Snooze ended")
        for _, id in ipairs(result.blocks or {}) do
          park.write_status(result.session_id, id, "state=done:app=snooze:msg=" .. msg)
        end
        table.insert(woke, window_id)
      else
        rex.log("warn", "snooze: couldn't wake " .. window_id .. ": " .. tostring(result))
      end
    end
  end
  return woke
end

function M.register()
  rex.action{
    name = "snooze",
    title = "Snooze Tab…",
    description = "Hide the tab in the snoozed session until a chosen time",
    keywords = "later remind defer t3",
    args = {
      type = "object",
      properties = {
        at = { type = "string", description = "Wake time without the prompt: 20m, 3h30m, 1d, 14:30, evening, tomorrow or next_week" },
      },
    },
    -- An agent passes at=…; a person gets the prompt.
    run = function(ctx, args)
      local given = args and args.at
      local when
      if given then
        -- Preset ids resolve as strings; anything else is read like typed text. A passed
        -- HH:MM moves to tomorrow without asking.
        when = resolve(given) or resolve({ text = tostring(given) })
        if not when then error("snooze: cannot read the time " .. tostring(given) .. "; use 20m, 3h30m, 1d, 14:30, evening, tomorrow or next_week", 0) end
      else
        when = ask()
        if not when then return end
      end
      local result = M.snooze(ctx.session_id, ctx.block_id, when)
      return { window_id = result.window_id, ["until"] = os.date("%Y-%m-%d %H:%M", when) }
    end,
  }
end

M.resolve = resolve

return M
