-- Plugin nghe nhạc YouTube tự viết, nằm ngay trong repo config: ./ytmusic.nvim
-- Cần cài thêm: winget install shinchiro.mpv yt-dlp.yt-dlp
return {
  {
    dir = vim.fn.stdpath("config") .. "/ytmusic.nvim",
    name = "ytmusic.nvim",
    cmd = "YT",
    opts = {
      search_results = 15,
    },
    keys = {
      { "<leader>yy", "<cmd>YT play<cr>", desc = "Phát: tìm / dán link / playlist đã nghe" },
      { "<leader>yd", "<cmd>YT forget<cr>", desc = "Xoá playlist khỏi lịch sử" },
      { "<leader>ya", "<cmd>YT add<cr>", desc = "Thêm vào hàng chờ: link hoặc tên bài" },
      { "<leader>yp", "<cmd>YT pause<cr>", desc = "Phát / Tạm dừng (nghe tiếp lần trước)" },
      { "<leader>yc", "<cmd>YT resume<cr>", desc = "Nghe tiếp hàng chờ đã lưu" },
      { "<leader>yn", "<cmd>YT next<cr>", desc = "Bài tiếp" },
      { "<leader>yb", "<cmd>YT prev<cr>", desc = "Bài trước" },
      { "<leader>yi", "<cmd>YT now<cr>", desc = "Đang phát gì" },
      { "<leader>yl", "<cmd>YT list<cr>", desc = "Hàng chờ" },
      { "<leader>yr", "<cmd>YT loop<cr>", desc = "Lặp hàng chờ" },
      { "<leader>ys", "<cmd>YT shuffle<cr>", desc = "Bật/tắt phát ngẫu nhiên" },
      { "<leader>yq", "<cmd>YT quit<cr>", desc = "Tắt nhạc" },
    },
  },
  {
    "folke/which-key.nvim",
    optional = true,
    opts = { spec = { { "<leader>y", group = "music", icon = "♪" } } },
  },
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      opts.sections = opts.sections or {}
      opts.sections.lualine_x = opts.sections.lualine_x or {}
      table.insert(opts.sections.lualine_x, 1, {
        function()
          local m = package.loaded["ytmusic"]
          return m and m.statusline() or ""
        end,
        cond = function()
          local m = package.loaded["ytmusic"]
          return m ~= nil and m.is_active()
        end,
      })
    end,
  },
}
