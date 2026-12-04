-- Park tabs in holding sessions and bring them back.
--
-- A bucket is a session named after it ("settled", "snoozed") that sits at the
-- bottom of the sidebar. Parking moves a tab there, still running, and records
-- where it came from in ~/.local/state/rex/park.json. Unparking moves it back.
-- settle.lua and snooze.lua are built on this.
--
-- Rex has no API to clear another terminal's program status, so clear_status
-- writes an OSC 7501 clear straight to the pane's tty. Replace it if Rex adds one.

local M = {}

local TERMINAL = "com.superlogical.terminal"
local LEGACY_MARK = "✓ " -- label prefix the first version of settle added
local STATE_DIR = (os.getenv("HOME") or "") .. "/.local/state/rex"
local STATE_PATH = STATE_DIR .. "/park.json"

local function must(result, err)
  if err ~= nil then error(err, 0) end
  return result
end

function M.load_state()
  local f = io.open(STATE_PATH, "r")
  if not f then return {} end
  local text = f:read("*a")
  f:close()
  local ok, value = pcall(rex.json.decode, text)
  if ok and type(value) == "table" then return value end
  return {}
end

function M.save_state(state)
  rex.exec({ "mkdir", "-p", STATE_DIR })
  local f, err = io.open(STATE_PATH, "w")
  if not f then error("park: cannot write state: " .. tostring(err), 0) end
  f:write(rex.json.encode(state))
  f:close()
end

local function find_window(view, pred)
  for _, w in ipairs(view.windows or {}) do
    if pred(w) then return w end
  end
end

local function holds_block(block_id)
  return function(w)
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then return true end
      end
    end
    return false
  end
end

function M.terminal_blocks(window)
  local ids = {}
  for _, layer in ipairs(window.layers or {}) do
    for _, b in ipairs(layer.blocks or {}) do
      if b.creator_name == TERMINAL then table.insert(ids, b.block_id) end
    end
  end
  return ids
end

-- Write an OSC 7501 report, such as "state=clear", to a terminal's tty.
-- Uses block.method with an explicit session: rex.block.call only reaches the
-- script's own session, which a launchd-run script doesn't have.
function M.write_status(session_id, block_id, body)
  local p = rex.call("block.method", {
    session_id = session_id, block_id = block_id, method = "process", args = {},
  })
  local pid = p and ((p.child and p.child.pid) or (p.foreground and p.foreground.pid))
  if not pid then return false end
  local r = rex.exec({ "ps", "-o", "tty=", "-p", tostring(pid) })
  local tty = r and r.ok and r.stdout:match("%S+")
  if not tty or tty == "??" then return false end
  local f = io.open("/dev/" .. tty, "w")
  if not f then return false end
  f:write("\27]7501;" .. body .. "\27\\")
  f:close()
  return true
end

function M.block_method(session_id, block_id, method)
  return rex.call("block.method", {
    session_id = session_id, block_id = block_id, method = method, args = {},
  })
end

-- What the sidebar shows for a tab: its label if set, else the program's
-- title, else the pane's label, else the foreground process and directory.
function M.display_name(session_id, window)
  local label = window.label or ""
  if label ~= "" and not label:match("^Window %x+$") then return label end
  local id = window.focused_block_id
  if not id then return label end
  local t = M.block_method(session_id, id, "title")
  if t and t.title and t.title ~= "" then return t.title end
  for _, layer in ipairs(window.layers or {}) do
    for _, b in ipairs(layer.blocks or {}) do
      if b.block_id == id and b.label and b.label ~= "" then return b.label end
    end
  end
  local p = M.block_method(session_id, id, "process")
  local fg = p and p.foreground
  if fg and fg.name then
    local home = os.getenv("HOME") or ""
    local cwd = fg.cwd or ""
    if home ~= "" and cwd:sub(1, #home) == home then cwd = "~" .. cwd:sub(#home + 1) end
    return cwd ~= "" and (fg.name .. " " .. cwd) or fg.name
  end
  return label
end

-- Set a window's label; a default "Window <hex>" label restores the default.
function M.set_label(session_id, window_id, label)
  if label == nil or label:match("^Window %x+$") then label = "" end
  rex.call("session.set_window_label", { session_id = session_id, window_id = window_id, label = label })
end

local function sessions()
  return must(rex.call("session.list", {})).sessions or {}
end

-- The session for a bucket, created at the bottom of the sidebar if missing.
function M.bucket_session(bucket, create)
  for _, s in ipairs(sessions()) do
    if s.label == bucket then return s.session_id end
  end
  if not create then return nil end
  local created = must(rex.call("session.create", { label = bucket }))
  rex.call("session.move", { session_id = created.session_id })
  return created.session_id
end

-- Move the tab holding block_id into bucket.
-- opts.clear clears the tab's program status; opts.meta is stored with it.
-- opts.label(name) returns a label to show while parked; the original label
-- comes back on unpark.
function M.park(session_id, block_id, bucket, opts)
  opts = opts or {}
  local view = must(rex.call("session.view", { session_id = session_id }))
  local window = find_window(view, holds_block(block_id))
  if not window then error("park: no tab holds the focused pane", 0) end

  local target = M.bucket_session(bucket, true)
  if target == session_id then error("park: this tab is already " .. bucket, 0) end

  if opts.clear then
    for _, id in ipairs(M.terminal_blocks(window)) do M.write_status(session_id, id, "state=clear") end
  end

  local state = M.load_state()
  local entry = { bucket = bucket, from = session_id, from_label = view.label }
  for k, v in pairs(opts.meta or {}) do entry[k] = v end
  if opts.label then
    entry.label = window.label or ""
    M.set_label(session_id, window.window_id, opts.label(M.display_name(session_id, window)))
  end
  state[window.window_id] = entry
  M.save_state(state)

  must(rex.call("session.transfer_window", {
    session_id = session_id, window_id = window.window_id, to_session_id = target,
  }))
  return { window_id = window.window_id, bucket_session_id = target }
end

-- Move a parked window back to the session it came from.
function M.unpark_window(session_id, window_id, focus)
  local view = must(rex.call("session.view", { session_id = session_id }))
  local window = find_window(view, function(w) return w.window_id == window_id end)
  if not window then error("unpark: the tab isn't in this session", 0) end

  local state = M.load_state()
  local entry = state[window_id]
  if not entry then
    -- A tab in a bucket with no record, e.g. opened there by hand.
    if view.label ~= "settled" and view.label ~= "snoozed" then
      error("unpark: this tab isn't parked", 0)
    end
    entry = { bucket = view.label }
  end

  -- Rex destroys a session when its last tab leaves, so the original session
  -- may be gone; bring it back under its old label.
  local dest = nil
  for _, s in ipairs(sessions()) do
    if s.session_id == entry.from then dest = s.session_id end
  end
  if not dest and entry.from_label then
    for _, s in ipairs(sessions()) do
      if s.label == entry.from_label then dest = s.session_id end
    end
    if not dest then
      dest = must(rex.call("session.create", { label = entry.from_label })).session_id
    end
  end
  if not dest then
    for _, s in ipairs(sessions()) do
      if s.session_id ~= session_id and s.label ~= "settled" and s.label ~= "snoozed" then
        dest = s.session_id
        break
      end
    end
  end
  if not dest then dest = must(rex.call("session.create", {})).session_id end

  local current = window.label or ""
  if entry.label ~= nil then
    M.set_label(session_id, window_id, entry.label)
  elseif current:sub(1, #LEGACY_MARK) == LEGACY_MARK then
    M.set_label(session_id, window_id, "")
  end

  must(rex.call("session.transfer_window", {
    session_id = session_id, window_id = window_id, to_session_id = dest, focus = focus or false,
  }))
  state[window_id] = nil
  M.save_state(state)
  return { window_id = window_id, session_id = dest, entry = entry, blocks = M.terminal_blocks(window) }
end

-- Unpark the tab holding block_id.
function M.unpark(session_id, block_id, focus)
  local view = must(rex.call("session.view", { session_id = session_id }))
  local window = find_window(view, holds_block(block_id))
  if not window then error("unpark: no tab holds the focused pane", 0) end
  return M.unpark_window(session_id, window.window_id, focus)
end

return M
