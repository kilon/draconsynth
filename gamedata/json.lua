-- json.lua : small JSON encoder / decoder (pure Lua)
local json = {}

local function esc(s)
  return (s:gsub('[%c"\\]', function(c)
    local map = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
    return map[c] or string.format("\\u%04x", c:byte())
  end))
end

local function isArray(t)
  local n = 0
  for k in pairs(t) do
    if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then return false end
    n = n + 1
  end
  return n == #t
end

function json.encode(v)
  local t = type(v)
  if v == nil then return "null"
  elseif t == "boolean" then return v and "true" or "false"
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    if v % 1 == 0 and math.abs(v) < 1e15 then return string.format("%d", v) end
    return string.format("%.6g", v)
  elseif t == "string" then return '"' .. esc(v) .. '"'
  elseif t == "table" then
    local out = {}
    if next(v) ~= nil and isArray(v) then
      for i = 1, #v do out[i] = json.encode(v[i]) end
      return "[" .. table.concat(out, ",") .. "]"
    elseif next(v) == nil then
      return "{}"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local val = v[k]
      if val == nil then val = v[tonumber(k)] end
      out[#out + 1] = '"' .. esc(k) .. '":' .. json.encode(val)
    end
    return "{" .. table.concat(out, ",") .. "}"
  end
  error("cannot encode " .. t)
end

local function utf8char(cp)
  if cp < 0x80 then return string.char(cp)
  elseif cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
  else return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64) end
end

function json.decode(str)
  local pos = 1
  local function ws() pos = str:find("[^ \t\r\n]", pos) or (#str + 1) end
  local function err(m) error("json: " .. m .. " at " .. pos) end
  local value
  local function str_()
    pos = pos + 1
    local buf = {}
    while true do
      local c = str:sub(pos, pos)
      if c == "" then err("unterminated string") end
      if c == '"' then pos = pos + 1; break end
      if c == "\\" then
        local n = str:sub(pos + 1, pos + 1)
        local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
        if n == "u" then
          buf[#buf + 1] = utf8char(tonumber(str:sub(pos + 2, pos + 5), 16) or 63)
          pos = pos + 6
        else
          buf[#buf + 1] = map[n] or n
          pos = pos + 2
        end
      else
        local s, e = str:find('^[^"\\]+', pos)
        buf[#buf + 1] = str:sub(s, e)
        pos = e + 1
      end
    end
    return table.concat(buf)
  end
  function value()
    ws()
    local c = str:sub(pos, pos)
    if c == "{" then
      pos = pos + 1
      local t = {}
      ws()
      if str:sub(pos, pos) == "}" then pos = pos + 1; return t end
      while true do
        ws()
        if str:sub(pos, pos) ~= '"' then err("expected key") end
        local k = str_()
        ws()
        if str:sub(pos, pos) ~= ":" then err("expected :") end
        pos = pos + 1
        t[k] = value()
        ws()
        local d = str:sub(pos, pos)
        pos = pos + 1
        if d == "}" then return t end
        if d ~= "," then err("expected , or }") end
      end
    elseif c == "[" then
      pos = pos + 1
      local t = {}
      ws()
      if str:sub(pos, pos) == "]" then pos = pos + 1; return t end
      while true do
        t[#t + 1] = value()
        ws()
        local d = str:sub(pos, pos)
        pos = pos + 1
        if d == "]" then return t end
        if d ~= "," then err("expected , or ]") end
      end
    elseif c == '"' then return str_()
    elseif str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
    else
      local s, e = str:find("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      if not s then err("unexpected character") end
      pos = e + 1
      return tonumber(str:sub(s, e))
    end
  end
  local ok, res = pcall(value)
  if not ok then return nil, res end
  return res
end

return json
