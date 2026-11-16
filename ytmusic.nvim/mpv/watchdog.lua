-- Script chạy bên trong mpv: tự thoát nếu Neovim không còn gửi tín hiệu (bị đóng/crash).
local timeout = tonumber(mp.get_opt("ytmusic-timeout")) or 20
local last = mp.get_time()

mp.register_script_message("ytmusic-ping", function()
  last = mp.get_time()
end)

mp.add_periodic_timer(2, function()
  if mp.get_time() - last > timeout then
    mp.command("quit")
  end
end)
