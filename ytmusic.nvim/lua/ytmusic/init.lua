-- ytmusic.nvim: nghe nhạc YouTube ngay trong Neovim (mpv + yt-dlp, chỉ phát audio)
-- mpv chạy ngầm ở chế độ idle, Neovim điều khiển qua JSON IPC (named pipe trên Windows).
local M = {}
local uv = vim.uv or vim.loop

M.config = {
  mpv = nil, -- đường dẫn mpv.exe, nil = tự tìm
  ytdlp = nil, -- đường dẫn yt-dlp.exe, nil = tự tìm
  volume = 100, -- để 100%, chỉnh âm lượng bằng máy
  search_results = 15,
  shuffle = true, -- playlist phát ngẫu nhiên
  radio = true, -- bài lẻ: tự đẩy bài liên quan (Radio của YouTube Music)
  radio_size = 25, -- số bài lấy thêm mỗi lần
}

local state = {
  job = nil,
  pipe = nil,
  connected = false,
  req = 0,
  callbacks = {},
  pending = {},
  buf = "",
  title = nil,
  paused = false,
  idle = true,
  playlist = nil, -- bản sao hàng chờ hiện tại của mpv
  pos = 0,
  time = 0,
  resume = nil, -- { pos = n } khi đang khôi phục
  radio = false, -- đang ở chế độ tự đẩy bài
  extending = false,
}

local pipe_name = [[\\.\pipe\nvim-ytmusic-]] .. vim.fn.getpid()

-- mpv/watchdog.lua: mpv tự thoát nếu Neovim ngừng gửi heartbeat (đóng terminal, crash...)
local plugin_root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local watchdog_script = plugin_root .. "/mpv/watchdog.lua"
local heartbeat = nil
local ticks = 0

-- hàng chờ được lưu lại để nghe tiếp lần sau
local queue_file = vim.fn.stdpath("data") .. "/ytmusic-queue.json"

local function save_queue()
  local pl = state.playlist
  if not pl or #pl == 0 then return end
  local entries = {}
  for i, e in ipairs(pl) do
    local title = e.title
    if not title and (i - 1) == state.pos then title = state.title end
    table.insert(entries, { filename = e.filename, title = title })
  end
  local data = { entries = entries, pos = state.pos or 0, time = state.time or 0, radio = state.radio }
  pcall(vim.fn.writefile, { vim.json.encode(data) }, queue_file)
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "YTMusic" })
end

local function find_mpv()
  if M.config.mpv then return M.config.mpv end
  local p = vim.fn.exepath("mpv")
  if p ~= "" then return p end
  for _, c in ipairs({ "C:/Program Files/MPV Player/mpv.exe", "C:/Program Files/mpv/mpv.exe" }) do
    if uv.fs_stat(c) then return c end
  end
end

local function find_ytdlp()
  if M.config.ytdlp then return M.config.ytdlp end
  local p = vim.fn.exepath("yt-dlp")
  if p ~= "" then return p end
  local g = vim.fn.glob((vim.env.LOCALAPPDATA or "") .. "/Microsoft/WinGet/Packages/yt-dlp.yt-dlp*/yt-dlp.exe", false, true)
  return g[1]
end

local function fmt_time(s)
  s = math.floor(tonumber(s) or 0)
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

---------------------------------------------------------------- IPC

local function reset_pipe()
  if heartbeat then
    heartbeat:stop()
    heartbeat:close()
    heartbeat = nil
  end
  if state.pipe and not state.pipe:is_closing() then state.pipe:close() end
  state.pipe, state.connected, state.buf = nil, false, ""
  state.callbacks, state.pending = {}, {}
end

local function reset_all()
  reset_pipe()
  state.job, state.title, state.paused, state.idle = nil, nil, false, true
  state.playlist, state.pos, state.time, state.resume = nil, 0, 0, nil
  state.radio, state.extending = false, false
  pcall(vim.cmd.redrawstatus)
end

local send -- khai báo trước, định nghĩa bên dưới

---------------------------------------------------------------- Radio (tự đẩy bài)

local function id_of(url)
  return url and (url:match("[?&]v=([%w_-]+)") or url:match("youtu%.be/([%w_-]+)"))
end

local function write_m3u(entries, name)
  local lines = { "#EXTM3U" }
  for _, e in ipairs(entries) do
    if e.title then table.insert(lines, "#EXTINF:-1," .. e.title) end
    table.insert(lines, e.filename)
  end
  local path = vim.fn.stdpath("cache") .. "/" .. name
  vim.fn.writefile(lines, path)
  return path
end

-- Lấy Radio (các bài liên quan) của một bài, bỏ những bài đã có trong hàng chờ.
local function fetch_radio(id, cb)
  local ytdlp = find_ytdlp()
  if not ytdlp then return cb({}) end
  vim.system({
    ytdlp, "--flat-playlist", "--no-warnings", "--encoding", "utf-8",
    "-I", "1:" .. (M.config.radio_size + 1),
    "--print", "%(id)s\t%(title)s",
    "https://music.youtube.com/watch?v=" .. id .. "&list=RDAMVM" .. id,
  }, { text = true, env = { PYTHONIOENCODING = "utf-8", PYTHONUTF8 = "1" } }, function(res)
    vim.schedule(function()
      local seen = { [id] = true }
      for _, e in ipairs(state.playlist or {}) do
        local v = id_of(e.filename)
        if v then seen[v] = true end
      end
      local entries = {}
      for line in (res.stdout or ""):gmatch("[^\r\n]+") do
        local vid, title = line:match("^([^\t]+)\t(.*)$")
        if vid and #vid == 11 and not seen[vid] then
          seen[vid] = true
          table.insert(entries, { filename = "https://music.youtube.com/watch?v=" .. vid, title = title })
        end
      end
      cb(entries)
    end)
  end)
end

-- Gần hết hàng chờ ở chế độ radio -> lấy thêm bài liên quan với bài cuối cùng.
local function maybe_extend()
  if not state.radio or state.extending or not state.job then return end
  local pl = state.playlist
  if not pl or #pl == 0 or state.pos < #pl - 2 then return end
  local id = id_of(pl[#pl].filename)
  if not id then return end
  state.extending = true
  fetch_radio(id, function(entries)
    state.extending = false
    if #entries > 0 and state.job and state.radio then
      send({ "loadlist", write_m3u(entries, "ytmusic-radio.m3u"), "append-play" })
    end
  end)
end

local function on_message(msg)
  if msg.request_id and state.callbacks[msg.request_id] then
    local cb = state.callbacks[msg.request_id]
    state.callbacks[msg.request_id] = nil
    cb(msg)
    return
  end
  if msg.event == "property-change" then
    if msg.name == "media-title" and msg.data and not state.idle then
      -- bỏ qua tên tạm khi link chưa tải xong (vd "playlist?list=...", "watch?v=...")
      local placeholder = msg.data:find("list=", 1, true) or msg.data:find("watch?v=", 1, true)
        or msg.data:match("^https?://") or msg.data:match("^ytdl://")
      if not placeholder and msg.data ~= state.title then
        state.title = msg.data
        notify("♪ " .. msg.data)
      end
    elseif msg.name == "pause" then
      state.paused = msg.data == true
    elseif msg.name == "idle-active" then
      state.idle = msg.data == true
      if state.idle then state.title = nil end
    elseif msg.name == "playlist" then
      if type(msg.data) == "table" and #msg.data > 0 then state.playlist = msg.data end
      maybe_extend()
    elseif msg.name == "playlist-pos" then
      if type(msg.data) == "number" and msg.data >= 0 and msg.data ~= state.pos then
        state.pos = msg.data
        state.time = 0 -- bài mới, tránh lưu nhầm thời gian của bài cũ
      end
      maybe_extend()
    end
    pcall(vim.cmd.redrawstatus)
  elseif msg.event == "file-loaded" then
    -- đã vào đúng bài khi khôi phục -> bỏ tuỳ chọn "start" để các bài sau phát từ đầu
    if state.resume then
      state.resume = nil
      send({ "set_property", "start", "none" })
    end
  elseif msg.event == "end-file" and msg.reason == "error" then
    if state.resume then
      state.resume = nil
      send({ "set_property", "start", "none" })
    end
    notify("Không phát được bài này (thử cập nhật: winget upgrade yt-dlp.yt-dlp)", vim.log.levels.WARN)
  end
end

local function raw_send(cmd, cb)
  state.req = state.req + 1
  if cb then state.callbacks[state.req] = cb end
  state.pipe:write(vim.json.encode({ command = cmd, request_id = state.req }) .. "\n")
end

function send(cmd, cb)
  if state.connected then
    raw_send(cmd, cb)
  else
    table.insert(state.pending, { cmd, cb })
  end
end

local function connect(attempt)
  local pipe = uv.new_pipe(false)
  pipe:connect(pipe_name, function(err)
    if err then
      pipe:close()
      vim.schedule(function()
        if not state.job then return end
        if attempt < 50 then
          vim.defer_fn(function() connect(attempt + 1) end, 100)
        else
          notify("Không kết nối được tới mpv", vim.log.levels.ERROR)
        end
      end)
      return
    end
    vim.schedule(function()
      state.pipe, state.connected = pipe, true
      pipe:read_start(function(rerr, data)
        if rerr or not data then
          vim.schedule(reset_pipe)
          return
        end
        state.buf = state.buf .. data
        while true do
          local nl = state.buf:find("\n", 1, true)
          if not nl then break end
          local line = state.buf:sub(1, nl - 1)
          state.buf = state.buf:sub(nl + 1)
          if line ~= "" then
            vim.schedule(function()
              local ok, msg = pcall(vim.json.decode, line)
              if ok and type(msg) == "table" then on_message(msg) end
            end)
          end
        end
      end)
      heartbeat = uv.new_timer()
      heartbeat:start(0, 2000, function()
        if state.connected and state.pipe and not state.pipe:is_closing() then
          state.pipe:write('{"command":["script-message","ytmusic-ping"]}\n')
          vim.schedule(function()
            if not state.connected then return end
            send({ "get_property", "time-pos" }, function(m)
              if type(m.data) == "number" then state.time = m.data end
            end)
            ticks = ticks + 1
            if ticks % 5 == 0 then save_queue() end -- lưu mỗi ~10s
          end)
        end
      end)
      raw_send({ "observe_property", 1, "media-title" })
      raw_send({ "observe_property", 2, "pause" })
      raw_send({ "observe_property", 3, "idle-active" })
      raw_send({ "observe_property", 4, "playlist" })
      raw_send({ "observe_property", 5, "playlist-pos" })
      local pending = state.pending
      state.pending = {}
      for _, p in ipairs(pending) do raw_send(p[1], p[2]) end
    end)
  end)
end

local function ensure_running()
  if state.job then return true end
  local mpv, ytdlp = find_mpv(), find_ytdlp()
  if not mpv then
    notify("Không tìm thấy mpv (winget install shinchiro.mpv)", vim.log.levels.ERROR)
    return false
  end
  if not ytdlp then
    notify("Không tìm thấy yt-dlp (winget install yt-dlp.yt-dlp)", vim.log.levels.ERROR)
    return false
  end
  local args = {
    mpv,
    "--idle=yes",
    "--no-video",
    "--no-terminal",
    "--force-window=no",
    "--ytdl-format=bestaudio/best",
    "--volume=" .. M.config.volume,
    "--input-ipc-server=" .. pipe_name,
    "--script-opts=ytdl_hook-ytdl_path=" .. ytdlp .. ",ytmusic-timeout=20",
  }
  if uv.fs_stat(watchdog_script) then
    table.insert(args, "--script=" .. watchdog_script)
  end
  local job = vim.fn.jobstart(args, {
    on_exit = function(id)
      -- chỉ reset nếu đúng là mpv hiện tại thoát (không phải mpv cũ vừa bị tắt)
      if state.job == id then reset_all() end
    end,
  })
  if job <= 0 then
    notify("Không khởi động được mpv", vim.log.levels.ERROR)
    return false
  end
  state.job = job
  connect(1)
  return true
end

---------------------------------------------------------------- API

local function is_url(s)
  return s:match("^https?://") or s:match("^ytdl://")
end

--- Phát ngay (append=false) hoặc thêm vào hàng chờ (append=true).
local add_history -- khai báo trước, định nghĩa ở phần "Lịch sử playlist"

--- Link playlist: phát (ngẫu nhiên nếu bật shuffle). Link 1 bài: phát rồi tự đẩy bài liên quan.
function M.play(target, append, label)
  if not target or target == "" then return end
  if not ensure_running() then return end
  local url = is_url(target) and target or ("ytdl://ytsearch1:" .. target)
  local is_list = url:find("list=", 1, true) ~= nil
  if append then
    send({ "loadfile", url, "append-play" })
    notify("Đã thêm vào hàng chờ: " .. (label or target))
    return
  end
  state.radio = (not is_list) and M.config.radio
  if is_list then add_history(url) end
  send({ "set_property", "shuffle", is_list and M.config.shuffle or false })
  send({ "loadfile", url, "replace" })
  local mode = is_list and (M.config.shuffle and " (ngẫu nhiên)" or " (lần lượt)")
    or (state.radio and " (tự đẩy bài liên quan)" or "")
  notify("Đang tải: " .. (label or target) .. mode)
end

---------------------------------------------------------------- Lịch sử playlist

local history_file = vim.fn.stdpath("data") .. "/ytmusic-history.json"
local HISTORY_MAX = 30

local function load_history()
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(history_file), "\n"))
  end)
  return (ok and type(data) == "table") and data or {}
end

local function save_history(h)
  pcall(vim.fn.writefile, { vim.json.encode(h) }, history_file)
end

-- Ghi playlist vừa nghe lên đầu lịch sử (bỏ qua Radio/Mix tự tạo: list=RD...).
function add_history(url)
  local id = url:match("[?&]list=([%w_-]+)")
  if not id or id:match("^RD") then return end
  local h = load_history()
  local entry = { id = id, url = "https://music.youtube.com/playlist?list=" .. id }
  for i = #h, 1, -1 do
    if h[i].id == id then
      entry.title, entry.count = h[i].title, h[i].count
      table.remove(h, i)
    end
  end
  entry.last = os.time()
  table.insert(h, 1, entry)
  while #h > HISTORY_MAX do table.remove(h) end
  save_history(h)

  -- lấy tên playlist (chạy ngầm, ~3s)
  local ytdlp = find_ytdlp()
  if not ytdlp then return end
  vim.system({ ytdlp, "--flat-playlist", "--no-warnings", "--encoding", "utf-8", "-I", "1",
    "--print", "%(playlist_title)s\t%(playlist_count)s", entry.url },
    { text = true, env = { PYTHONIOENCODING = "utf-8", PYTHONUTF8 = "1" } }, function(res)
      vim.schedule(function()
        local title, count = (res.stdout or ""):match("^([^\t\r\n]+)\t(%d*)")
        if not title or title == "NA" then return end
        local hh = load_history()
        for _, e in ipairs(hh) do
          if e.id == id then e.title, e.count = title, tonumber(count) end
        end
        save_history(hh)
      end)
    end)
end

local function ago(t)
  local d = os.time() - (t or 0)
  if d < 3600 then return "vừa nghe" end
  if d < 86400 then return math.floor(d / 3600) .. " giờ trước" end
  return math.floor(d / 86400) .. " ngày trước"
end

--- <leader>yy: chọn "tìm/dán link mới" hoặc một playlist đã nghe.
function M.pick()
  local function ask_new()
    vim.ui.input({ prompt = "Dán link hoặc gõ tên bài: " }, function(q)
      if q and q ~= "" then M.open(q, false) end
    end)
  end
  local h = load_history()
  if #h == 0 then return ask_new() end
  local items = { { new = true } }
  for _, e in ipairs(h) do table.insert(items, e) end
  vim.ui.select(items, {
    prompt = "YouTube Music",
    format_item = function(e)
      if e.new then return "🔍 Tìm bài hoặc dán link mới…" end
      local info = e.count and (e.count .. " bài · ") or ""
      return "📃 " .. (e.title or e.id) .. "  (" .. info .. ago(e.last) .. ")"
    end,
  }, function(choice)
    if not choice then return end
    if choice.new then return ask_new() end
    M.play(choice.url, false, choice.title or choice.id)
  end)
end

--- Xoá một playlist khỏi lịch sử.
function M.forget()
  local h = load_history()
  if #h == 0 then return notify("Lịch sử playlist trống") end
  vim.ui.select(h, {
    prompt = "Xoá playlist khỏi lịch sử",
    format_item = function(e) return "📃 " .. (e.title or e.id) end,
  }, function(choice)
    if not choice then return end
    local nh = vim.tbl_filter(function(e) return e.id ~= choice.id end, h)
    save_history(nh)
    notify("Đã xoá: " .. (choice.title or choice.id))
  end)
end

--- Bật/tắt phát ngẫu nhiên cho playlist.
function M.shuffle()
  M.config.shuffle = not M.config.shuffle
  if state.job and not state.radio then
    send({ "set_property", "shuffle", M.config.shuffle })
    send({ M.config.shuffle and "playlist-shuffle" or "playlist-unshuffle" })
  end
  notify("Phát ngẫu nhiên: " .. (M.config.shuffle and "BẬT" or "TẮT"))
end

--- Tìm trên YouTube rồi chọn bài.
function M.search(query, append)
  if not query or query == "" then return end
  local ytdlp = find_ytdlp()
  if not ytdlp then
    notify("Không tìm thấy yt-dlp", vim.log.levels.ERROR)
    return
  end
  notify("Đang tìm: " .. query)
  vim.system({
    ytdlp,
    "ytsearch" .. M.config.search_results .. ":" .. query,
    "--flat-playlist",
    "--no-warnings",
    "--encoding", "utf-8",
    "--print", "%(id)s\t%(title)s\t%(duration_string)s\t%(channel)s",
  }, { text = true, env = { PYTHONIOENCODING = "utf-8", PYTHONUTF8 = "1" } }, function(res)
    vim.schedule(function()
      local items = {}
      for line in (res.stdout or ""):gmatch("[^\r\n]+") do
        local id, title, dur, ch = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t(.*)$")
        -- chỉ giữ video (ID 11 ký tự), bỏ kênh/playlist
        if id and #id == 11 then
          table.insert(items, { id = id, title = title, dur = dur, channel = ch })
        end
      end
      if #items == 0 then
        notify("Không tìm thấy kết quả", vim.log.levels.WARN)
        return
      end
      vim.ui.select(items, {
        prompt = append and "Thêm vào hàng chờ" or "Phát",
        format_item = function(i)
          local dur = (i.dur ~= "NA" and i.dur ~= "") and (" [" .. i.dur .. "]") or ""
          return i.title .. dur .. "  — " .. (i.channel ~= "NA" and i.channel or "")
        end,
      }, function(choice)
        if choice then
          M.play("https://www.youtube.com/watch?v=" .. choice.id, append, choice.title)
        end
      end)
    end)
  end)
end

--- Một ô nhập cho tất cả: link (bài/playlist) -> phát luôn, chữ thường -> tìm rồi chọn.
function M.open(input, append)
  input = vim.trim(input or "")
  if input == "" then return end
  if is_url(input) then
    M.play(input, append)
  else
    M.search(input, append)
  end
end

local function need_running()
  if not state.job then
    notify("Chưa phát nhạc. Dùng :YT search <tên bài>", vim.log.levels.WARN)
    return false
  end
  return true
end

--- Nghe tiếp hàng chờ đã lưu từ lần trước.
function M.resume()
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(queue_file), "\n"))
  end)
  if not ok or type(data) ~= "table" or type(data.entries) ~= "table" or #data.entries == 0 then
    notify("Chưa có hàng chờ nào được lưu. Dùng <leader>yy để dán link.", vim.log.levels.WARN)
    return
  end
  if not ensure_running() then return end

  local lines = { "#EXTM3U" }
  for _, e in ipairs(data.entries) do
    if e.title then table.insert(lines, "#EXTINF:-1," .. e.title) end
    table.insert(lines, e.filename)
  end
  local m3u = vim.fn.stdpath("cache") .. "/ytmusic-resume.m3u"
  vim.fn.writefile(lines, m3u)

  local pos = math.min(math.max(tonumber(data.pos) or 0, 0), #data.entries - 1)
  local t = math.floor(tonumber(data.time) or 0)
  state.radio = data.radio == true
  send({ "stop" })
  send({ "set_property", "shuffle", false }) -- giữ nguyên thứ tự đã lưu
  send({ "loadlist", m3u, "append" }) -- append khi đang idle: nạp nhưng chưa phát
  if t > 3 then
    state.resume = { pos = pos }
    send({ "set_property", "start", "+" .. t })
  end
  send({ "playlist-play-index", pos })
  local cur = data.entries[pos + 1]
  notify(string.format("Nghe tiếp: %s (bài %d/%d%s)", cur.title or cur.filename, pos + 1, #data.entries,
    t > 3 and (", từ " .. fmt_time(t)) or ""))
end

function M.toggle()
  -- chưa phát gì thì bấm phát = nghe tiếp hàng chờ lần trước
  if not state.job then return M.resume() end
  send({ "cycle", "pause" })
end

function M.next()
  if need_running() then send({ "playlist-next", "force" }) end
end

function M.prev()
  if need_running() then send({ "playlist-prev", "force" }) end
end

function M.stop()
  if need_running() then send({ "stop" }) end
end

function M.loop()
  if not need_running() then return end
  send({ "cycle-values", "loop-playlist", "inf", "no" })
  send({ "get_property", "loop-playlist" }, function(m)
    notify("Lặp hàng chờ: " .. ((m.data == "inf" or m.data == true) and "BẬT" or "TẮT"))
  end)
end

function M.now()
  if not need_running() then return end
  local r, n = {}, 0
  local function done()
    n = n + 1
    if n < 3 then return end
    if not r.title or state.idle then
      notify("Không có bài nào đang phát")
      return
    end
    notify(string.format("%s %s\n%s / %s", state.paused and "⏸" or "▶", r.title, fmt_time(r.pos), fmt_time(r.dur)))
  end
  send({ "get_property", "media-title" }, function(m) r.title = m.data; done() end)
  send({ "get_property", "time-pos" }, function(m) r.pos = m.data; done() end)
  send({ "get_property", "duration" }, function(m) r.dur = m.data; done() end)
end

function M.list()
  if not need_running() then return end
  send({ "get_property", "playlist" }, function(m)
    local pl = m.data or {}
    if #pl == 0 then
      notify("Hàng chờ trống")
      return
    end
    local items = {}
    for i, e in ipairs(pl) do
      table.insert(items, { idx = i - 1, label = (e.current and "▶ " or "  ") .. (e.title or e.filename) })
    end
    vim.ui.select(items, {
      prompt = "Hàng chờ",
      format_item = function(i) return i.label end,
    }, function(choice)
      if choice then send({ "playlist-play-index", choice.idx }) end
    end)
  end)
end

function M.quit()
  if state.job then
    save_queue()
    pcall(vim.fn.jobstop, state.job)
    reset_all()
    notify("Đã tắt nhạc (hàng chờ đã lưu, bấm <leader>yp để nghe tiếp)")
  end
end

function M.is_active()
  return state.job ~= nil and state.title ~= nil
end

function M.statusline()
  if not M.is_active() then return "" end
  local t = state.title
  if vim.fn.strchars(t) > 40 then t = vim.fn.strcharpart(t, 0, 39) .. "…" end
  return (state.paused and "⏸ " or "♪ ") .. t
end

---------------------------------------------------------------- setup

local function ask(prompt, fn)
  return function(arg)
    if arg and arg ~= "" then return fn(arg) end
    vim.ui.input({ prompt = prompt }, function(q)
      if q and q ~= "" then fn(q) end
    end)
  end
end

local subcommands = {
  play = function(arg)
    if arg and arg ~= "" then return M.open(arg, false) end
    M.pick()
  end,
  forget = function() M.forget() end,
  add = ask("Thêm vào hàng chờ (link hoặc tên bài): ", function(q) M.open(q, true) end),
  pause = M.toggle,
  resume = M.resume,
  shuffle = M.shuffle,
  next = M.next,
  prev = M.prev,
  stop = M.stop,
  now = M.now,
  list = M.list,
  loop = M.loop,
  quit = M.quit,
}

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})

  vim.api.nvim_create_user_command("YT", function(o)
    local sub, rest = o.args:match("^(%S*)%s*(.-)%s*$")
    if sub == "" then sub = "play" end
    local fn = subcommands[sub]
    if not fn then
      notify("Lệnh không hợp lệ: " .. sub, vim.log.levels.ERROR)
      return
    end
    fn(rest)
  end, {
    nargs = "*",
    desc = "YouTube Music",
    complete = function(lead, line)
      if line:match("^%s*%S+%s+%S*$") then
        return vim.tbl_filter(function(k) return k:find(lead, 1, true) == 1 end, vim.tbl_keys(subcommands))
      end
      return {}
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("ytmusic", { clear = true }),
    callback = function()
      if state.job then
        save_queue()
        pcall(vim.fn.jobstop, state.job)
      end
    end,
  })
end

return M
