-- netthread.lua : HTTP requests for the Sampler screen.
-- Runs inside a love.thread (started with "thread") so downloads never freeze the tracker.
-- Also usable directly: require("netthread") returns the perform function (no threads).

local mode, reqName, resName = ...

-- HTTPS downloads (the online sample library): curl into r.saveTo (a ".part" file renamed when complete)
local function curl(r)
  local out = r.saveTo
  local tmp = out .. ".part"
  local cmd = string.format('curl -sSfL --connect-timeout 10 --max-time %d -A DraconSynth -o "%s" "%s"',
    r.timeout or 120, tmp, r.url)
  if package.config:sub(1, 1) == "\\" then cmd = '"' .. cmd .. '"' end   -- Windows cmd.exe quoting
  local rc = os.execute(cmd)
  local ok = rc == 0 or rc == true
  if ok then os.remove(out); ok = os.rename(tmp, out) and true or false else os.remove(tmp) end
  return { id = r.id, ok = ok, err = not ok and "download failed (no internet, or curl missing)" or nil }
end

local function perform(r)
  if r.curl then return curl(r) end
  local ok, http = pcall(require, "socket.http")
  local ok2, ltn12 = pcall(require, "ltn12")
  if not ok or not ok2 then return { id = r.id, ok = false, err = "no network library" } end
  http.TIMEOUT = r.timeout or 4
  local body = {}
  local sink, file
  if r.saveTo then
    file = io.open(r.saveTo, "wb")
    if not file then return { id = r.id, ok = false, err = "cannot write " .. r.saveTo } end
    sink = ltn12.sink.file(file)
  else
    sink = ltn12.sink.table(body)
  end
  local headers, source
  if r.body then
    headers = { ["content-type"] = "application/json", ["content-length"] = tostring(#r.body) }
    source = ltn12.source.string(r.body)
  end
  local res, code = http.request({ url = r.url, method = r.method or "GET", sink = sink, source = source, headers = headers })
  if res == nil then
    if r.saveTo then os.remove(r.saveTo) end
    return { id = r.id, ok = false, err = tostring(code) }
  end
  return { id = r.id, ok = code == 200, code = code, body = table.concat(body), err = code ~= 200 and ("HTTP " .. tostring(code)) or nil }
end

if mode == "thread" then
  local req = love.thread.getChannel(reqName or "dragon_net_req")
  local res = love.thread.getChannel(resName or "dragon_net_res")
  while true do
    local r = req:demand()
    if r == "quit" then break end
    local ok, out = pcall(perform, r)
    if not ok then out = { id = r.id, ok = false, err = tostring(out) } end
    res:push(out)
  end
end

return perform
