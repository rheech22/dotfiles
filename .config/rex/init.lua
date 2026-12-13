-- Rex config migrated from Herdr, WezTerm and iTerm2 (2026-12-04).

-- Herdr (~/.config/herdr/config.toml), prefix `
rex.bind("[Backquote]>[Backquote]", "pane.send_key", { key = "`" })
rex.bind("[Backquote]>[Digit1]", "client.tab.goto", { index = 1 })
rex.bind("[Backquote]>[Digit2]", "client.tab.goto", { index = 2 })
rex.bind("[Backquote]>[Digit3]", "client.tab.goto", { index = 3 })
rex.bind("[Backquote]>[Digit4]", "client.tab.goto", { index = 4 })
rex.bind("[Backquote]>[Digit5]", "client.tab.goto", { index = 5 })
rex.bind("[Backquote]>[Digit6]", "client.tab.goto", { index = 6 })
rex.bind("[Backquote]>[Digit7]", "client.tab.goto", { index = 7 })
rex.bind("[Backquote]>[Digit8]", "client.tab.goto", { index = 8 })
rex.bind("[Backquote]>[Digit9]", "client.tab.goto", { index = 9 })
rex.bind("[Backquote]>[KeyT]", "client.tab.new")
-- ` h/j/k/l swaps the pane with its neighbor; cmd+h/j/k/l moves focus.
rex.bind("[Backquote]>[KeyH]", "pane.move", { direction = "left" })
rex.bind("[Backquote]>[KeyJ]", "pane.move", { direction = "down" })
rex.bind("[Backquote]>[KeyK]", "pane.move", { direction = "up" })
rex.bind("[Backquote]>[KeyL]", "pane.move", { direction = "right" })
rex.bind("cmd+[KeyH]", "pane.focus.left")
rex.bind("cmd+[KeyJ]", "pane.focus.down")
rex.bind("cmd+[KeyK]", "pane.focus.up")
rex.bind("cmd+[KeyL]", "pane.focus.right")
rex.bind("[Backquote]>[KeyV]", "pane.split", { direction = "right" })
rex.bind("[Backquote]>[Minus]", "pane.split", { direction = "down" })
rex.bind("[Backquote]>[KeyX]", "pane.close")
rex.bind("alt+[KeyQ]", "pane.close")
rex.bind("[Backquote]>[KeyZ]", "pane.zoom")
rex.bind("[Backquote]>[KeyB]", "client.sidebar.toggle")
rex.bind("ctrl+alt+[KeyH]", "client.tab.move", { direction = "backward" })
rex.bind("ctrl+alt+[KeyL]", "client.tab.move", { direction = "forward" })

-- WezTerm (~/.config/wezterm/wezterm.lua)
rex.bind("shift+cmd+[KeyH]", "pane.split.left")
rex.bind("shift+cmd+[KeyV]", "pane.split", { direction = "down" })
-- Resize repeatedly with home-row keys; Esc returns to normal input.
rex.mode("resize", { exclusive = true })
rex.bind("[Backquote]>[KeyP]", "client.mode.enter", { name = "resize" })
rex.bind("resize/[KeyH]", "pane.resize", { direction = "left", amount = 5 })
rex.bind("resize/[KeyJ]", "pane.resize", { direction = "down", amount = 5 })
rex.bind("resize/[KeyK]", "pane.resize", { direction = "up", amount = 5 })
rex.bind("resize/[KeyL]", "pane.resize", { direction = "right", amount = 5 })
rex.bind("resize/escape", "client.mode.exit")

-- iTerm2 (GlobalKeyMap + default profile "Nord" Keyboard Map; the profile wins)
rex.bind("shift+cmd+left", "client.tab.move", { direction = "backward" })
rex.bind("cmd+left", "pane.send_key", { key = "ctrl+a" })
rex.bind("cmd+right", "pane.send_key", { key = "ctrl+e" })
rex.bind("cmd+backspace", "pane.send_key", { key = "ctrl+u" })
rex.bind("alt+backspace", "pane.send_key", { key = "alt+backspace" })
rex.bind("delete", "pane.send_key", { key = "ctrl+d" })
rex.bind("ctrl+[Digit2]", "pane.send_key", { key = "ctrl+space" })
rex.bind("ctrl+[Digit3]", "pane.send_key", { key = "esc" })
rex.bind("ctrl+[Digit4]", "pane.send_key", { key = "ctrl+\\" })
rex.bind("ctrl+[Digit5]", "pane.send_key", { key = "ctrl+]" })
rex.bind("ctrl+[Digit6]", "pane.send_key", { key = "ctrl+shift+6" })
rex.bind("ctrl+[Digit7]", "pane.send_key", { key = "ctrl+shift+-" })
rex.bind("ctrl+[Digit8]", "pane.send_key", { key = "backspace" })
rex.bind("ctrl+[Minus]", "pane.send_key", { key = "ctrl+shift+-" })

-- Full-screen mouse-aware apps receive wheel events; normal terminals scroll their history.
local function register_scroll(direction, page)
  local action = "scroll_active_pane_" .. (page and "page_" or "") .. direction
  rex.action {
    name = action,
    title = "Scroll Active Pane " .. (page and "Page " or "Line ") .. direction,
    repeats = true,
    run = function(ctx)
      local modes = rex.block.call("com.superlogical.terminal", "modes")
      if not page then
        local mouse_reporting = false
        for _, mode in ipairs((modes and modes.modes) or {}) do
          if mode.set and (mode.number == 1000 or mode.number == 1002 or mode.number == 1003) then
            mouse_reporting = true
          end
        end
        if modes and modes.screen == "alternate" and mouse_reporting then
          local size, size_error = rex.block.call("com.superlogical.terminal", "size")
          if size_error then error(size_error) end
          for _ = 1, 2 do
            local _, event_error = rex.call("block.event", {
              session_id = ctx.session_id,
              block_id = ctx.block_id,
              event = { type = "wheel", payload = {
                x = math.floor((size.columns - 1) / 2),
                y = math.floor((size.rows - 1) / 2),
                delta_y = direction == "up" and -1 or 1,
              } },
            })
            if event_error then error(event_error) end
          end
        else
          rex.client.queue("client.scroll.lines", { count = direction == "up" and -1 or 1 })
        end
        return
      end
      if modes and modes.screen == "alternate" then
        rex.client.queue("pane.send_key", { key = direction == "up" and "pageup" or "pagedown" })
      else
        rex.client.queue("client.scroll.page_" .. direction)
      end
    end,
  }
end

register_scroll("up", false)
register_scroll("down", false)
register_scroll("up", true)
register_scroll("down", true)

rex.bind("alt+[KeyH]", "client.tab.previous")
rex.bind("alt+[KeyL]", "client.tab.next")
rex.bind("alt+[KeyJ]", "scroll_active_pane_down")
rex.bind("alt+[KeyK]", "scroll_active_pane_up")
rex.bind("alt+shift+[KeyJ]", "scroll_active_pane_page_down")
rex.bind("alt+shift+[KeyK]", "scroll_active_pane_page_up")

-- Match app shortcut overrides by physical key in every input source.
rex.bind("shift+cmd+[KeyL]", "pane.split.right")
rex.bind("shift+cmd+[KeyK]", "pane.split.up")
rex.bind("shift+cmd+[KeyJ]", "pane.split.down")
rex.bind("cmd+[KeyE]", "session.switch")
rex.bind("cmd+[Semicolon]", "client.sidebar.activity.toggle")

require("done-tabs").register()
rex.bind("[Backquote]>[KeyD]", "visit_done_tab")
rex.bind("alt+[KeyN]", "visit_done_tab")
rex.bind("alt+[Comma]", "client.navigate.back")
rex.bind("alt+[Period]", "client.navigate.forward")

-- Retire agent tabs and reopen them from the list (retire.lua, archive.lua)
require("retire").register()
rex.bind("[Backquote]>[KeyA]", "retire")
rex.bind("[Backquote]>[KeyU]", "snoozed_tabs")
rex.bind("[Backquote]>[KeyO]", "retired_tabs")
rex.bind("cmd+[KeyW]", "close_or_retire")          -- an agent in the pane goes to the retired list first
rex.bind("alt+cmd+[KeyW]", "close_tab_or_retire")  -- agents in the tab go to the retired list first

-- Agent usage dashboard (harness agent-usage): toggle it in a floating pane over the window.
rex.action {
  name = "usage_dashboard",
  title = "Agent Usage Dashboard",
  description = "Show or hide token usage, cost and subscription limits of agent CLIs in a floating pane",
  keywords = "usage cost tokens limits claude codex antigravity",
  run = function(ctx)
    local exe = (os.getenv("HOME") or "") .. "/.local/bin/agent-usage"
    local r = rex.exec({ exe, "float", "--block", ctx.block_id })
    if not (r and r.ok) then error("agent-usage float failed: " .. tostring(r and (r.stderr or r.error)), 0) end
  end,
}
rex.bind("[Backquote]>[KeyQ]", "usage_dashboard")

local system_monitor_label = "System Monitor (macmon)"
rex.action {
  name = "system_monitor",
  title = "System Monitor",
  description = "Toggle the macmon CPU and memory dashboard in a floating pane",
  keywords = "macmon cpu memory ram swap pressure",
  run = function(ctx)
    local view, err = rex.call("session.view", { session_id = ctx.session_id })
    if err then error(err, 0) end

    for _, window in ipairs(view.windows or {}) do
      local is_target = false
      local monitor_id
      for _, layer in ipairs(window.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          if block.block_id == ctx.block_id then is_target = true end
          if layer.kind == "floating" and block.label == system_monitor_label then
            monitor_id = block.block_id
          end
        end
      end

      if is_target then
        local result, action_err
        if monitor_id then
          result, action_err = rex.call("block.close", {
            session_id = ctx.session_id,
            block_id = monitor_id,
          })
        else
          result, action_err = rex.call("session.new_layer", {
            session_id = ctx.session_id,
            window_id = window.window_id,
            bounds = { 0.05, 0.05, 0.9, 0.9 },
            focus = true,
            layout = { block = {
              flavor = "com.superlogical.terminal.shell",
              label = system_monitor_label,
              options = { shell = "none", command = { "/opt/homebrew/bin/macmon" } },
            } },
          })
        end
        if action_err then error(action_err, 0) end
        return result
      end
    end
    error("System Monitor needs a pane in a Rex tab", 0)
  end,
}
rex.bind("[Backquote]>[KeyI]", "system_monitor")

-- Quick Note: one nvim per session on the wiki's scratch.md, in a floating pane.
-- The key hides the pane with nvim still running; quick-note.nvim.lua keeps the
-- note and cursor on disk, so a closed pane reopens where it was left.
local quick_note_label = "Quick Note"
rex.action {
  name = "quick_note",
  title = "Quick Note",
  description = "Show or hide the wiki scratch note in a floating nvim pane",
  keywords = "note memo scratch wiki vimwiki nvim",
  run = function(ctx)
    local view, err = rex.call("session.view", { session_id = ctx.session_id })
    if err then error(err, 0) end

    local target_window, note
    for _, window in ipairs(view.windows or {}) do
      for _, layer in ipairs(window.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          if block.block_id == ctx.block_id then target_window = window.window_id end
          if layer.kind == "floating" and block.label == quick_note_label then
            note = { window_id = window.window_id, layer = layer, block_id = block.block_id }
          end
        end
      end
    end
    if not target_window then error("Quick Note needs a pane in a Rex tab", 0) end

    local result, action_err
    if note and note.window_id == target_window then
      local hide = note.block_id == ctx.block_id and note.layer.state ~= "minimized"
      result, action_err = rex.call("session.set_layer_state", {
        session_id = ctx.session_id,
        layer_id = note.layer.layer_id,
        state = hide and "minimized" or "normal",
        focus = not hide,
      })
    else
      -- A floating layer belongs to one tab, so the note follows the key press.
      if note then
        local _, close_err = rex.call("session.close_layer", {
          session_id = ctx.session_id,
          layer_id = note.layer.layer_id,
        })
        if close_err then error(close_err, 0) end
      end
      result, action_err = rex.call("session.new_layer", {
        session_id = ctx.session_id,
        window_id = target_window,
        bounds = { 0.74, 0.48, 0.24, 0.5 }, -- bottom right, 2% off the edges
        focus = true,
        layout = { block = {
          flavor = "com.superlogical.terminal.shell",
          label = quick_note_label,
          options = { command = {
            "nvim", "-S", (os.getenv("HOME") or "") .. "/.config/rex/quick-note.nvim.lua",
          } },
        } },
      })
    end
    if action_err then error(action_err, 0) end
    return result
  end,
}
rex.bind("cmd+[KeyO]", "quick_note")

-- Open url in a terminal-browser pane on the right of block_id.
local function open_browser_pane(block_id, label, url, action)
  local bin = (os.getenv("HOME") or "") .. "/.local/bin/"
  -- Actions run without rex on PATH, and ~/.local/bin/rex exists only where the
  -- CLI was linked there, so fall back to the binary the Rex app ships.
  local rex_bin = bin .. "rex"
  local linked = rex.exec({ "test", "-x", rex_bin })
  if not (linked and linked.ok) then
    rex_bin = (os.getenv("HOME") or "")
      .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
  end
  local r, exec_err = rex.exec({
    rex_bin, "split", "-b", block_id, "--split=right", "--label", label,
    "--", bin .. "terminal-browser", "open", url,
  })
  if not (r and r.ok) then error(action .. " failed: " .. tostring(r and (r.stderr or r.error) or exec_err), 0) end
end

-- Web apps in a terminal-browser pane on the right; a second call closes the pane.
local function register_web_app(app)
  rex.action {
    name = app.name,
    title = app.label,
    description = "Toggle " .. app.label .. " in a terminal-browser pane on the right of the current pane",
    keywords = app.keywords,
    args = app.accepts_url and {
      type = "object",
      properties = {
        url = { type = "string", description = "Page to open instead of " .. app.url },
      },
    } or nil,
    run = function(ctx, args)
      local url = app.accepts_url and args and args.url or app.url
      if not url:match("^https://") then error(app.name .. " needs an https:// url", 0) end
      local view, err = rex.call("session.view", { session_id = ctx.session_id })
      if err then error(err, 0) end

      for _, window in ipairs(view.windows or {}) do
        local is_target = false
        local open_id
        for _, layer in ipairs(window.layers or {}) do
          for _, block in ipairs(layer.blocks or {}) do
            if block.block_id == ctx.block_id then is_target = true end
            if block.label == app.label then open_id = block.block_id end
          end
        end

        if is_target then
          if open_id then
            local result, close_err = rex.call("block.close", {
              session_id = ctx.session_id,
              block_id = open_id,
            })
            if close_err then error(close_err, 0) end
            return result
          end
          open_browser_pane(ctx.block_id, app.label, url, app.name)
          return
        end
      end
      error(app.label .. " needs a pane in a Rex tab", 0)
    end,
  }
end

register_web_app {
  name = "open_notion", label = "Notion", url = "https://www.notion.so",
  keywords = "notion browser terminal-browser web notes",
}
rex.bind("[Backquote]>[KeyN]", "open_notion")
register_web_app {
  name = "open_gmail", label = "Gmail", url = "https://mail.google.com",
  keywords = "gmail mail email browser terminal-browser web",
}
rex.bind("[Backquote]>[KeyM]", "open_gmail")
register_web_app {
  name = "open_github", label = "GitHub", url = "https://github.com/riiid/socra-tutor-fe",
  keywords = "github git repo pull request pr browser terminal-browser web",
  accepts_url = true,
}
rex.bind("[Backquote]>[KeyG]", "open_github")

-- Any page in a terminal-browser pane on the right. Each call opens a new pane.
local function page_url(text)
  local url = (text or ""):match("^%s*(.-)%s*$")
  if url == "" or url:find("%s") then return nil end
  if not url:match("^https?://") then
    local host = url:match("^[^/:]+")
    url = ((host == "localhost" or host == "127.0.0.1") and "http://" or "https://") .. url
  end
  local host = url:match("^https?://([^/:?#]+)")
  if not host or not (host == "localhost" or host:find("%.")) then return nil end
  return url, host
end

rex.action {
  name = "open_url",
  title = "Open URL in Browser Pane…",
  description = "Open a web page in a terminal-browser pane on the right of the current pane",
  keywords = "browser terminal-browser web url address link site page",
  args = {
    type = "object",
    properties = {
      url = { type = "string", description = "Page to open without the prompt; https:// is added when the scheme is missing" },
    },
  },
  -- An agent passes url=…; a person types it in the palette.
  run = function(ctx, args)
    if not ctx.block_id then error("Open URL needs a pane in a Rex tab", 0) end
    local text = args and args.url
    if not text then
      local why
      text, why = rex.ui.pick {
        title = "Open URL…",
        placeholder = "github.com/owner/repo, localhost:3000 or https://…",
        allow_other = true,
        items = {},
      }
      if text == nil then return nil, why end
      -- Typed text comes back as { text = … }.
      if type(text) == "table" then text = text.text end
    end
    local url, host = page_url(text)
    if not url then error("open_url: couldn't read that address; try example.com or https://example.com/page", 0) end
    open_browser_pane(ctx.block_id, host, url, "open_url")
  end,
}
rex.bind("alt+[KeyU]", "open_url")

-- Mobile simulator / emulator pane (wobsoriano/rex-sim; installed via install-rex-sim.sh)
local rex_sim_init = (os.getenv("HOME") or "") .. "/.local/share/rex-sim/lua/rex-sim/init.lua"
local rex_sim_file = io.open(rex_sim_init, "r")
if rex_sim_file then
  rex_sim_file:close()
  dofile(rex_sim_init).setup({
    node = "/opt/homebrew/bin/node",
    placement = "split",
    width = 0.32,
    keys = {
      toggle = "alt+[KeyP]",
      devices = "alt+shift+[KeyP]",
    },
  })
end

-- Snooze agent tabs (snooze.lua); park-daemon.lua wakes them (launchd: dev.rex.park-daemon)
require("snooze").register()
rex.bind("[Backquote]>[KeyS]", "snooze")

-- Move focused pane to another tab or break out to a new tab (move-pane.lua)
require("move-pane").register()

-- Worktree GC (worktree-gc.py; daily launchd: dev.rex.worktree-gc)
rex.action {
  name = "worktree_gc",
  title = "Worktree GC (Run Safe Cleanup)",
  description = "Remove cold gitignored build caches and clean merged/gone worktrees and local branches",
  keywords = "worktree git gc clean branch cache disk",
  run = function()
    local script = (os.getenv("HOME") or "") .. "/.config/rex/worktree-gc.py"
    local r = rex.exec({ "/usr/bin/python3", script, "gc" })
    if not (r and r.ok) then error("worktree-gc failed: " .. tostring(r and (r.stderr or r.error)), 0) end
  end,
}

-- Program Resume (OSC 7577) trust rules for agy and codex.
-- Built-in codex rule omits launch flags (e.g. --dangerously-bypass-approvals-and-sandbox),
-- and agy has no built-in rule. Hook script report-resume.py emits OSC 7577 for both.
rex.set("resume.trust.agy", {
  command = { "agy", "--resume", rex.match.uuid },
  detect = true,
  except = {
    "acp", "agent", "agents", "changelog", "conversations", "help",
    "install", "mcp", "mic-serve", "models", "plugin", "plugins",
    "remote-control", "update", "usage",
  },
  flags = {
    ["--dangerously-skip-permissions"] = "keep",
    ["--model"] = { "keep", values = 1 },
    ["--mode"] = { "keep", values = 1 },
    ["--effort"] = { "keep", values = 1 },
    ["--project"] = { "keep", values = 1 },
    ["--sandbox"] = "keep",
    ["--settings"] = { "keep", values = 1 },
    ["--remote-control"] = "keep",
    ["--remote-agent"] = "keep",
    ["--resume"] = { "drop", values = 1 },
    ["-r"] = { "drop", values = 1 },
    ["--conversation"] = { "drop", values = 1 },
    ["--prompt-interactive"] = { "drop", values = 1 },
    ["-i"] = { "drop", values = 1 },
    ["--new-project"] = "drop",
  },
  env = {
    ANTIGRAVITY_DATA_DIR = "keep",
  },
})

rex.set("resume.trust.codex.flags", {
  ["--dangerously-bypass-approvals-and-sandbox"] = "keep",
  ["--dangerously-bypass-hook-trust"] = "keep",
  ["--yolo"] = "keep",
  ["--full-auto"] = "keep",
  ["--search"] = "keep",
  ["--no-alt-screen"] = "keep",
  ["--no-daemon"] = "keep",
  ["--model"] = { "keep", values = 1 },
  ["-m"] = { "keep", values = 1 },
  ["--profile"] = { "keep", values = 1 },
  ["-p"] = { "keep", values = 1 },
  ["--sandbox"] = { "keep", values = 1 },
  ["-s"] = { "keep", values = 1 },
  ["--ask-for-approval"] = { "keep", values = 1 },
  ["-a"] = { "keep", values = 1 },
  ["--config"] = { "keep", values = 1 },
  ["-c"] = { "keep", values = 1 },
  ["--add-dir"] = { "keep", values = 1 },
  ["--enable"] = { "keep", values = 1 },
  ["--disable"] = { "keep", values = 1 },
  ["--oss"] = "keep",
  ["--local-provider"] = { "keep", values = 1 },
  ["--cd"] = { "drop", values = 1 },
  ["-C"] = { "drop", values = 1 },
  ["--image"] = { "drop", values = 1 },
  ["-i"] = { "drop", values = 1 },
  ["--worktree"] = "drop",
  ["--last"] = "drop",
  ["--all"] = "drop",
})
rex.set("resume.trust.codex.detect", true)
