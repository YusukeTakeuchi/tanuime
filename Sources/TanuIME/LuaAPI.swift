let luaAPI = #"""
local script, date_string, set_timeout, directory, clipboard = ...
local ime, rows = {}, {}
local callbacks, providers, filters = {}, {}, {}
local loading, notified = true, false
local valid, numberType = utf8.len, math.type
-- Report API validation failures at the caller in init.lua or its module.
local getinfo, raise = debug.getinfo, error
local function assert(ok, message)
  if ok then return end
  local level = 2
  local frame = getinfo(level, "S")
  while frame and frame.source == "@TanuIME.lua" do
    level = level + 1
    frame = getinfo(level, "S")
  end
  raise(message or "invalid TanuIME argument or result", frame and level or 0)
end
local bytes = 0
local function emit(...)
  assert(#rows < 4096)
  local row = {...}
  for i = 1, select("#", ...) do
    local v = row[i]
    assert(type(v) == "string" and #v > 0 and #v <= 4096 and valid(v))
    bytes = bytes + #v
    assert(bytes <= 524288)
  end
  rows[#rows+1] = row
end
local function add(...)
  assert(loading)
  emit(...)
  -- Column zero keeps the call site separate from the positional arguments.
  local caller = getinfo(3, "Sl")
  if caller and caller.currentline > 0 then
    rows[#rows][0] = caller.short_src .. ":" .. caller.currentline .. ": "
  end
end
function ime.setup(options)
  for k,v in pairs(options) do
    assert(((k == "history" or k == "save_history" or k == "preview") and type(v) == "boolean") or
           (k == "history_limit" and numberType(v) == "integer" and v >= 1) or
           (k == "page_size" and numberType(v) == "integer" and v >= 1 and v <= 9), "invalid ime.setup option: " .. tostring(k))
    add(k, tostring(v))
  end
end
function ime.map(state,key,action)
  if type(action) == "function" then
    assert(loading)
    callbacks[#callbacks+1] = action
    add("callback",state,key,tostring(#callbacks))
  else
    add("map",state,key,action)
  end
end
function ime.candidates(fn)
  assert(loading and type(fn) == "function" and #providers < 32)
  providers[#providers+1] = fn
  add("provider")
end
function ime.filter(fn)
  assert(loading and type(fn) == "function" and #filters < 32)
  filters[#filters+1] = fn
  add("filter")
end
function ime.insert(text) return {kind="insert", text=text} end
function ime.commit(text) return {kind="commit", text=text} end
function ime.notify(message)
  if not notified then emit("notify", message) end
  notified = true
end
ime.date = date_string
ime.clipboard = clipboard
function ime.unmap(state,key) add("map",state,key,"pass") end
function ime.romaji(sequence,text) add("romaji",sequence,text) end
function ime.symbol(key,text) add("symbol",key,text) end
function ime.import_dictionary(path, options)
  options = options or {}
  for key in pairs(options) do assert(key == "format" or key == "encoding") end
  add("dictionary", path, options.format or "auto", options.encoding or "auto")
end
function ime.word(reading,text,pos)
  if pos == nil then add("word",reading,text)
  else add("word",reading,text,pos) end
end
function ime.demote(reading,text) add("demote",reading,text) end
function ime.pin(reading,text,rank)
  if rank == nil then rank = 1 end
  assert(numberType(rank) == "integer" and rank >= 1)
  add("pin",reading,text,tostring(rank))
end

function ime.set_timeout(options)
  assert(type(options) == "table" and next(options) ~= nil)
  for k,v in pairs(options) do
    assert(k == "load_ms" or k == "callback_ms", "unknown timeout option")
    assert(numberType(v) == "integer" and v >= 0 and v <= 2147483647, "invalid timeout")
  end
  set_timeout(options.load_ms, options.callback_ms)
end

package.loaded.tanuime = ime
package.path = directory .. "/?.lua;" .. directory .. "/?/init.lua;" .. package.path
package.cpath = directory .. "/?.so;" .. package.cpath
-- table.move can traverse an unbounded sparse range in native code.
local move = table.move
function table.move(t, first, last, dest, target)
  assert(numberType(first) == "integer" and numberType(last) == "integer")
  assert(last - first >= 0 and last - first < 65536 or last < first)
  return move(t, first, last, dest, target)
end
script()
loading = false

local function dispatch(id, ctx)
  rows, notified, bytes = {}, false, 0
  if id == -1 then
    local list, indices = ctx.candidates, {}
    ctx.candidates = nil
    for i,candidate in ipairs(list) do indices[candidate] = tostring(i) end
    for _,fn in ipairs(filters) do
      local result = fn(ctx, list)
      if result ~= nil then
        assert(type(result) == "table" and #result <= 4096, "invalid filter result")
        list = result
      end
    end
    for _,candidate in ipairs(list) do emit("index", indices[candidate]) end
  elseif id > 0 then
    local result = callbacks[id](ctx)
    if type(result) == "string" then
      emit("action", result)
    elseif result ~= nil then
      assert(result.kind == "commit" or result.kind == "insert")
      emit(result.kind, result.text)
    end
  else
    for _,fn in ipairs(providers) do
      local list = fn(ctx)
      if list ~= nil then
        assert(type(list) == "table" and #list <= 256, "invalid candidates result")
        for _,item in ipairs(list) do
          if type(item) == "string" then item = {text=item} end
          assert(type(item) == "table")
          emit("candidate", item.text, tostring(item.learn == true), item.annotation or " ")
        end
      end
    end
  end
  return rows
end
return rows, dispatch
"""#
