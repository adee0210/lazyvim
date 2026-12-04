return {
  "sphamba/smear-cursor.nvim",
  event = "VeryLazy",
  opts = {
    -- vệt ngắn, dừng nhanh -> ít khung hình redraw hơn (đỡ lag)
    stiffness = 0.8,
    trailing_stiffness = 0.6,
    distance_stop_animating = 0.5,
    smear_insert_mode = false,
  },
}
