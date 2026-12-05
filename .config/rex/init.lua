-- Rex config migrated from Herdr, WezTerm and iTerm2 (2026-12-04).

-- Herdr (~/.config/herdr/config.toml), prefix `
rex.bind("`>`", "pane.send_key", { key = "`" })
rex.bind("`>1", "client.tab.goto", { index = 1 })
rex.bind("`>2", "client.tab.goto", { index = 2 })
rex.bind("`>3", "client.tab.goto", { index = 3 })
rex.bind("`>4", "client.tab.goto", { index = 4 })
rex.bind("`>5", "client.tab.goto", { index = 5 })
rex.bind("`>6", "client.tab.goto", { index = 6 })
rex.bind("`>7", "client.tab.goto", { index = 7 })
rex.bind("`>8", "client.tab.goto", { index = 8 })
rex.bind("`>9", "client.tab.goto", { index = 9 })
rex.bind("`>t", "client.tab.new")
rex.bind("`>p", "client.tab.previous")
rex.bind("`>n", "client.tab.next")
-- ` h/j/k/l swaps the pane with its neighbor; cmd+h/j/k/l moves focus.
rex.bind("`>h", "pane.move", { direction = "left" })
rex.bind("`>j", "pane.move", { direction = "down" })
rex.bind("`>k", "pane.move", { direction = "up" })
rex.bind("`>l", "pane.move", { direction = "right" })
rex.bind("cmd+h", "pane.focus", { direction = "left" })
rex.bind("cmd+j", "pane.focus", { direction = "down" })
rex.bind("cmd+k", "pane.focus", { direction = "up" })
rex.bind("cmd+l", "pane.focus", { direction = "right" })
rex.bind("`>v", "pane.split", { direction = "right" })
rex.bind("`>-", "pane.split", { direction = "down" })
rex.bind("`>x", "pane.close")
rex.bind("alt+q", "pane.close")
rex.bind("`>z", "pane.zoom")
rex.bind("`>b", "client.sidebar.toggle")
rex.bind("ctrl+alt+h", "client.tab.move", { direction = "backward" })
rex.bind("ctrl+alt+l", "client.tab.move", { direction = "forward" })

-- WezTerm (~/.config/wezterm/wezterm.lua)
rex.bind("shift+cmd+h", "pane.split", { direction = "right" })
rex.bind("shift+cmd+v", "pane.split", { direction = "down" })
rex.bind("alt+shift+h", "pane.resize", { direction = "left", amount = 5 })
rex.bind("alt+shift+j", "pane.resize", { direction = "down", amount = 5 })
rex.bind("alt+shift+k", "pane.resize", { direction = "up", amount = 5 })
rex.bind("alt+shift+l", "pane.resize", { direction = "right", amount = 5 })

-- iTerm2 (GlobalKeyMap + default profile "Nord" Keyboard Map; the profile wins)
rex.bind("shift+cmd+left", "client.tab.move", { direction = "backward" })
rex.bind("cmd+left", "pane.send_key", { key = "ctrl+a" })
rex.bind("cmd+right", "pane.send_key", { key = "ctrl+e" })
rex.bind("cmd+backspace", "pane.send_key", { key = "ctrl+u" })
rex.bind("alt+backspace", "pane.send_key", { key = "alt+backspace" })
rex.bind("delete", "pane.send_key", { key = "ctrl+d" })
rex.bind("ctrl+2", "pane.send_key", { key = "ctrl+space" })
rex.bind("ctrl+3", "pane.send_key", { key = "esc" })
rex.bind("ctrl+4", "pane.send_key", { key = "ctrl+\\" })
rex.bind("ctrl+5", "pane.send_key", { key = "ctrl+]" })
rex.bind("ctrl+6", "pane.send_key", { key = "ctrl+shift+6" })
rex.bind("ctrl+7", "pane.send_key", { key = "ctrl+shift+-" })
rex.bind("ctrl+8", "pane.send_key", { key = "backspace" })
rex.bind("ctrl+-", "pane.send_key", { key = "ctrl+shift+-" })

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

-- Retire / unretire agent tabs (retire.lua)
require("retire").register()
rex.bind("`>a", "retire")
rex.bind("`>u", "unretire")
rex.bind("cmd+w", "close_or_retire")          -- retire instead of closing an agent's last pane
rex.bind("alt+cmd+w", "close_tab_or_retire")  -- retire instead of closing a tab with an agent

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
rex.bind("`>q", "usage_dashboard")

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
rex.bind("`>m", "system_monitor")

-- Snooze agent tabs (snooze.lua); park-daemon.lua wakes them (launchd: dev.rex.park-daemon)
require("snooze").register()
rex.bind("`>s", "snooze")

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
