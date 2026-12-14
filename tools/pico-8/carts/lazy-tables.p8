pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- regression test for lazy compact empty tables (32x32x32+ grids, identity,
-- metatables, table keys, builtins, and gc reclamation)
local pass, fail = 0, 0
local function chk(name, cond)
 if cond then
  pass += 1
 else
  fail += 1
  printh("FAIL: "..name)
 end
end

function _init()
 -- 1. empty table read/builtin operations
 local e = {}
 chk("empty_len", #e == 0 and rawlen(e) == 0 and count(e) == 0)
 chk("empty_get", e.x == nil and e[1] == nil and rawget(e, "a") == nil)
 chk("empty_next", next(e) == nil)
 local pc = 0
 for k,v in pairs(e) do pc += 1 end
 for i,v in ipairs(e) do pc += 1 end
 for v in all(e) do pc += 1 end
 foreach(e, function() pc += 1 end)
 chk("empty_iters", pc == 0)
 chk("empty_del", del(e, 1) == nil and deli(e) == nil)
 chk("empty_unpack", unpack(e) == nil)
 chk("empty_rnd", rnd(e) == nil)
 chk("empty_meta", getmetatable(e) == nil)
 pal(e)
 rawset(e, "nope", nil)
 e.nope2 = nil
 chk("empty_set_nil_stays_empty", next(e) == nil and #e == 0)

 -- 2. identity before and after promotion
 local a, b = {}, {}
 local a_ref = a
 chk("id_empty", a == a_ref and a != b and rawequal(a, a_ref) and not rawequal(a, b))
 a.v = 99
 chk("id_after_promote", a == a_ref and a_ref.v == 99 and rawequal(a, a_ref) and a != b)

 -- 3. lazy table used as key before and after promotion
 local k1, k2 = {}, {}
 local map = {}
 map[k1] = "one"
 map[k2] = "two"
 chk("key_before_promote", map[k1] == "one" and map[k2] == "two")
 k1.tag = 7
 chk("key_after_promote", map[k1] == "one" and map[k2] == "two" and k1.tag == 7)

 -- 4. add() promotes lazy table cleanly
 local arr = {}
 local arr_ref = arr
 add(arr, 10)
 add(arr, 20)
 chk("add_promote", #arr == 2 and arr_ref[1] == 10 and arr_ref[2] == 20 and count(arr_ref) == 2)

 -- 5. metatables on lazy tables (including lazy metatable itself!)
 local t1, mt1 = {}, {}
 local mt_ref = mt1
 chk("setmeta_ret", setmetatable(t1, mt1) == t1)
 chk("getmeta_lazy_eq", getmetatable(t1) == mt_ref and rawequal(getmetatable(t1), mt_ref))
 mt1.__index = function(self, k) return (self == t1) and ("got_"..k) or "bad_self" end
 mt1.__len = function(self) return (self == t1) and 123 or -1 end
 mt1.__tostring = function(self) return (self == t1) and "lazy_ok" or "bad_self" end
 mt1.__call = function(self, x) return (self == t1) and (x + 5) or -1 end
 mt1.__eq = function(l, r) return l == t1 or r == t1 end
 chk("meta_index", t1.foo == "got_foo")
 chk("meta_len", #t1 == 123 and count(t1) == 123)
 chk("meta_tostr", tostr(t1) == "lazy_ok" and tostring(t1) == "lazy_ok")
 chk("meta_call", t1(7) == 12)

 -- 6. 32x32x32 sparse grid (33,825 live tables like isomine.p8)
 local grid = {}
 for x = 0, 31 do
  grid[x] = {}
  for y = 0, 31 do
   grid[x][y] = {}
   for z = 0, 31 do
    grid[x][y][z] = {}
   end
  end
 end
 grid[5][6][7].id = 42
 grid[31][31][31].id = 99
 chk("grid_32x32x32", grid[5][6][7].id == 42 and grid[31][31][31].id == 99 and grid[0][0][0].id == nil and grid[15][15][15].id == nil)
 grid = nil

 -- 7. chunked array (>=32) holding lazy/promoted tables survives GC
 local bag = {}
 for i = 1, 60 do
  local item = {}
  item.id = i * 3
  add(bag, item)
 end
 -- allocate enough garbage to trigger GC between frames
 for i = 1, 2000 do
  local tmp = {}
 end
 local bag_ok = (#bag == 60)
 for i = 1, 60 do
  if bag[i].id != i * 3 then bag_ok = false break end
 end
 chk("gc_chunk_tables_init", bag_ok)
 _bag = bag

 printh("LAZY_TABLES pass="..pass.." fail="..fail)
end

local _fr = 0
function _update()
 _fr += 1
 if _fr == 1 then
  -- force post-frame GC pressure and verify chunked array tables survived
  for i = 1, 3000 do
   local tmp = { x = i }
  end
 elseif _fr == 2 then
  local ok = (#_bag == 60)
  for i = 1, 60 do
   if _bag[i].id != i * 3 then ok = false break end
  end
  chk("gc_chunk_tables_postgc", ok)
  printh("LAZY_TABLES_F2 pass="..pass.." fail="..fail)
 end
end
function _draw()
 cls(fail == 0 and 11 or 8)
 print("lazy:"..pass.."/"..(pass+fail), 2, 2, 7)
end
