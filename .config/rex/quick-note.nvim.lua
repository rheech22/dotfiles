-- Sourced by `nvim -S` in the Quick Note floating pane (init.lua: quick_note).
-- Closing the pane kills nvim without running exit autocommands, so the note
-- and the cursor position are saved while editing, not on exit.

local wiki_dir = vim.fn.expand(os.getenv("HOME_WIKI_PATH") or "~/temp-wiki")
local cursor_file = vim.fn.stdpath("state") .. "/rex-quick-note-cursor"

vim.cmd.edit(vim.fn.fnameescape(wiki_dir .. "/scratch.md"))
local buf = vim.api.nvim_get_current_buf()
local group = vim.api.nvim_create_augroup("RexQuickNote", { clear = true })

local function minimal_ui()
  vim.o.laststatus = 0
  vim.o.showtabline = 0
  vim.o.ruler = false
  vim.o.showcmd = false
  vim.o.cmdheight = 1
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = "no"
  vim.wo.foldcolumn = "0"
  vim.wo.statuscolumn = ""
  vim.wo.colorcolumn = ""
  vim.wo.cursorline = false
end
minimal_ui()
vim.api.nvim_create_autocmd("BufWinEnter", { group = group, buffer = buf, callback = minimal_ui })
-- lualine.setup runs again after every colorscheme change and turns the
-- statusline back on, later than anything scheduled from here.
vim.api.nvim_create_autocmd("OptionSet", {
  group = group,
  pattern = "laststatus",
  callback = function()
    if vim.o.laststatus ~= 0 then vim.o.laststatus = 0 end
  end,
})
-- OptionSet does not fire while another autocommand is running, so a
-- lualine.setup called from one would leave the statusline on.
local has_lualine, lualine = pcall(require, "lualine")
if has_lualine then
  local setup = lualine.setup
  lualine.setup = function(...)
    setup(...)
    vim.o.laststatus = 0
  end
end

vim.api.nvim_create_autocmd({ "InsertLeave", "TextChanged", "FocusLost", "BufLeave" }, {
  group = group,
  buffer = buf,
  callback = function()
    if vim.bo[buf].modified then vim.cmd("silent! update") end
  end,
})

local saved = vim.fn.filereadable(cursor_file) == 1 and vim.fn.readfile(cursor_file)[1] or ""
local line, col = saved:match("^(%d+) (%d+)$")
if line then
  line = math.min(tonumber(line), vim.api.nvim_buf_line_count(buf))
  pcall(vim.api.nvim_win_set_cursor, 0, { line, tonumber(col) })
  vim.cmd("normal! zz")
end

-- The note keeps its own colorscheme, whatever the shared theme state says.
-- applied_colorscheme is put back so the config's FocusGained sync does not
-- see a mismatch and repaint the shared theme on every focus.
local note_theme = "seoul256-light"
local function apply_note_theme()
  if vim.g.colors_name == note_theme then return minimal_ui() end
  local shared = vim.g.applied_colorscheme
  require("concerns.appearance.setup.theme").apply_theme(note_theme, { broadcast = false })
  vim.g.applied_colorscheme = shared
  minimal_ui()
end
apply_note_theme()
vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = vim.schedule_wrap(apply_note_theme) })

local timer = assert(vim.uv.new_timer())
local function save_cursor()
  if vim.api.nvim_get_current_buf() ~= buf then return end
  local pos = vim.api.nvim_win_get_cursor(0)
  vim.fn.writefile({ pos[1] .. " " .. pos[2] }, cursor_file)
end
vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
  group = group,
  buffer = buf,
  callback = function()
    timer:stop()
    timer:start(300, 0, vim.schedule_wrap(save_cursor))
  end,
})
vim.api.nvim_create_autocmd({ "FocusLost", "VimLeavePre" }, { group = group, callback = save_cursor })
