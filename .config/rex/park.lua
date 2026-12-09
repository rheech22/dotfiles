-- Helpers shared by the Rex configuration's Lua files: state files, looking up
-- tabs and panes, and writing a pane's program status.
--
-- Rex has no API to set another terminal's program status, so write_status
-- writes an OSC 7501 report straight to the pane's tty. Replace it if Rex adds one.

local M = {}

local TERMINAL = "com.superlogical.terminal"
M.STATE_DIR = (os.getenv("HOME") or "") .. "/.local/state/rex"

function M.read_json(path)
  local f = io.open(path, "r")
  if not f then return {} end
  local text = f:read("*a")
  f:close()
  local ok, value = pcall(rex.json.decode, text)
  if ok and type(value) == "table" then return value end
  return {}
end

-- Write to a temporary file in the same directory, then rename over the target,
-- so a reader never sees a half-written file and a failed write keeps the old one.
function M.write_json(path, value)
  rex.exec({ "mkdir", "-p", M.STATE_DIR })
  -- A table's address differs between processes, so concurrent writers (the daemon
  -- and an action) never share a temporary file even when the clock and an
  -- unseeded math.random agree.
  local unique = tostring({}):match("0x%x+") or tostring(math.random(1, 1e9))
  local tmp = string.format("%s.%d.%s.tmp", path, os.time(), unique)
  local f, err = io.open(tmp, "w")
  if not f then error("cannot write " .. path .. ": " .. tostring(err), 0) end
  local ok, write_err = f:write(rex.json.encode(value))
  f:close()
  if not ok then
    os.remove(tmp)
    error("cannot write " .. path .. ": " .. tostring(write_err), 0)
  end
  local renamed, rename_err = os.rename(tmp, path)
  if not renamed then
    os.remove(tmp)
    error("cannot replace " .. path .. ": " .. tostring(rename_err), 0)
  end
end

function M.window_for_block(view, block_id)
  for _, w in ipairs(view.windows or {}) do
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then return w end
      end
    end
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

-- Uses block.method with an explicit session: rex.block.call only reaches the
-- script's own session, which a launchd-run script doesn't have.
function M.block_method(session_id, block_id, method)
  return rex.call("block.method", {
    session_id = session_id, block_id = block_id, method = method, args = {},
  })
end

-- Write an OSC 7501 report, such as "state=clear", to a terminal's tty.
function M.write_status(session_id, block_id, body)
  local p = M.block_method(session_id, block_id, "process")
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

return M
