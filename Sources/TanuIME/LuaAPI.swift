// The user chunk only sees this environment. Registration records stay private.
let luaAPI = #"""
local script = ...
local ime, rows = {}, {}
local function add(...)
  assert(#rows < 4096)
  local row = {...}
  for i = 1, select("#", ...) do
    local v = row[i]
    assert(type(v) == "string" and #v > 0 and #v <= 4096 and utf8.len(v))
  end
  rows[#rows+1] = row
end
function ime.setup(options)
  for k,v in pairs(options) do
    assert((k == "history" and type(v) == "boolean") or
           (k == "page_size" and math.type(v) == "integer" and v >= 1 and v <= 9))
    add(k, tostring(v))
  end
end
function ime.map(state,key,action) add("map",state,key,action) end
function ime.unmap(state,key) add("map",state,key,"pass") end
function ime.symbol(key,text) add("symbol",key,text) end
function ime.word(reading,text) add("word",reading,text) end

local env = {
  require = function(name) assert(name == "tanuime") return ime end,
  pairs=pairs, ipairs=ipairs, next=next, type=type, tostring=tostring,
  tonumber=tonumber, assert=assert, error=error, select=select,
  table=table, math=math, utf8=utf8, string=string, _VERSION=_VERSION
}
string.dump = nil
bind(script, env)
script()
return rows
"""#
