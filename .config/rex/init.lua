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
rex.bind("`>p", "client.tab.previous")
rex.bind("`>n", "client.tab.next")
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
rex.bind("alt+shift+[KeyH]", "pane.resize", { direction = "left", amount = 5 })
rex.bind("alt+shift+[KeyJ]", "pane.resize", { direction = "down", amount = 5 })
rex.bind("alt+shift+[KeyK]", "pane.resize", { direction = "up", amount = 5 })
rex.bind("alt+shift+[KeyL]", "pane.resize", { direction = "right", amount = 5 })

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

-- Page scrolling actions for Rex's shortcut editor.
local function register_page_scroll(direction, title)
  local action = "scroll_active_pane_" .. direction

  rex.action {
    name = action,
    title = title,
    repeats = true,
    run = function()
      local modes = rex.block.call("com.superlogical.terminal", "modes")
      if modes and modes.screen == "alternate" then
        local key = direction == "up" and "pageup" or "pagedown"
        rex.client.queue("pane.send_key", { key = key })
      else
        rex.client.queue("client.scroll.page_" .. direction)
      end
    end,
  }
end

register_page_scroll("up", "Scroll Active Pane Up")
register_page_scroll("down", "Scroll Active Pane Down")

rex.bind("alt+[KeyH]", "client.tab.previous")
rex.bind("alt+[KeyL]", "client.tab.next")
rex.bind("alt+[KeyJ]", "scroll_active_pane_down")
rex.bind("alt+[KeyK]", "scroll_active_pane_up")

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

-- Retire / unretire agent tabs (retire.lua)
require("retire").register()
rex.bind("[Backquote]>[KeyA]", "retire")
rex.bind("[Backquote]>[KeyU]", "unretire")
rex.bind("cmd+[KeyW]", "close_or_retire")          -- retire instead of closing an agent's last pane
rex.bind("alt+cmd+[KeyW]", "close_tab_or_retire")  -- retire instead of closing a tab with an agent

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
rex.bind("[Backquote]>[KeyM]", "system_monitor")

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
