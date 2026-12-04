-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

-- Tự reload file khi Claude Code sửa trên đĩa (kể cả lúc đang focus terminal Claude,
-- nơi FocusGained/CursorHold không kích hoạt) -> tránh lưu đè mất bản sửa của Claude
vim.api.nvim_create_autocmd({ "BufEnter", "CursorHold", "CursorHoldI" }, {
  group = vim.api.nvim_create_augroup("user_claude_checktime", { clear = true }),
  callback = function()
    if vim.o.buftype == "" and vim.fn.getcmdwintype() == "" then
      vim.cmd("silent! checktime")
    end
  end,
})
local claude_reload_timer = vim.uv.new_timer()
claude_reload_timer:start(1500, 1500, vim.schedule_wrap(function()
  local mode = vim.api.nvim_get_mode().mode
  if mode:sub(1, 1) ~= "c" and vim.fn.getcmdwintype() == "" then
    vim.cmd("silent! checktime")
  end
end))

-- Tắt kiểm tra chính tả mà LazyVim bật mặc định (giữ lại wrap)
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("user_no_spell", { clear = true }),
  pattern = { "text", "plaintex", "typst", "gitcommit", "markdown" },
  callback = function()
    vim.opt_local.spell = false
  end,
})

-- Tự lưu file khi rời Insert mode, khi Neovim mất focus hoặc khi chuyển buffer
vim.api.nvim_create_autocmd({ "InsertLeave", "FocusLost", "BufLeave" }, {
  group = vim.api.nvim_create_augroup("user_autosave", { clear = true }),
  callback = function(args)
    local bo = vim.bo[args.buf]
    if bo.modified and bo.modifiable and not bo.readonly and bo.buftype == ""
      and vim.api.nvim_buf_get_name(args.buf) ~= "" then
      vim.api.nvim_buf_call(args.buf, function()
        vim.cmd("silent! update")
      end)
    end
  end,
})
