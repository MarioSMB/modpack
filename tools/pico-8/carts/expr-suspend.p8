pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
local passed, failed = 0, 0
local function ok(name, cond)
 if cond then
  passed += 1
 else
  failed += 1
  printh("FAIL " .. name)
 end
end

local function fl(v) flip() return v end
local function pr(v) print("\^1") return v end
local function churn()
 for i = 1, 120 do local g = {a = "s" .. i, b = {i, i + 1}} end
end
local function flgc(v) churn() flip() churn() return v end

-- 1. flip in arithmetic, unary, logic, concat, table, call args, callee, method
local t0 = t()
local r1 = 10 + fl(20) + fl(30)
ok("flip_arith", r1 == 60 and t() > t0)

local r2 = -fl(5) + #(fl("abc"))
ok("flip_unary", r2 == -2)

local r3 = (fl(true) and fl(7)) or fl(9)
ok("flip_logic", r3 == 7)

local r4 = fl("hi") .. fl("!")
ok("flip_concat", r4 == "hi!")

local tbl = {fl(1), [fl("k")] = fl(2), fl(3)}
ok("flip_table", tbl[1] == 1 and tbl.k == 2 and tbl[2] == 3)

local function sum3(a, b, c) return a + b + c end
local function getsum() flip() return sum3 end
ok("flip_call", getsum()(fl(1), fl(2), fl(3)) == 6)

local obj = {v = 10, add = function(self, x) flip() return self.v + x end}
local function getobj() flip() return obj end
ok("flip_method", getobj():add(fl(5)) == 15)

-- 2. flip in statements: if, while, repeat, numfor bounds, return, multi-assign, opset
local if_ok = false
if fl(true) then if_ok = true end
ok("flip_if", if_ok)

local wc = 0
while fl(wc < 2) do wc += 1 end
ok("flip_while", wc == 2)

local rc = 0
repeat rc += 1 until fl(rc >= 2)
ok("flip_repeat", rc == 2)

local ns = 0
for i = fl(1), fl(3), fl(1) do ns += i end
ok("flip_numfor_bounds", ns == 6)

local function retf() return fl(4), fl(5) end
local ra, rb = retf()
ok("flip_return", ra == 4 and rb == 5)

local at = {0, 0}
at[fl(1)], at[fl(2)] = fl(11), fl(22)
ok("flip_assign", at[1] == 11 and at[2] == 22)

local dup = 0
dup, dup = fl(1), fl(2)
ok("assign_rtl", dup == 1)

at[fl(1)] += fl(9)
ok("flip_opset", at[1] == 20)

-- 3. flip in foreach and generic for iterator
local fs = 0
foreach({1, 2, 3}, function(v) flip() fs += v end)
ok("flip_foreach", fs == 6)

local function myit(s, i)
 flip()
 i += 1
 if i <= s then return i, i * 10 end
end
local gs = 0
for k, v in myit, 3, 0 do gs += v end
ok("flip_genfor_iter", gs == 60)

-- 4. flip in metamethods (including <= fallback via __lt)
local mt = {
 __index = function(t, k) flip() return k .. "!" end,
 __newindex = function(t, k, v) flip() rawset(t, k, v + 1) end,
 __add = function(a, b) flip() return a.x + b.x end,
 __lt = function(a, b) flip() return a.x < b.x end,
 __eq = function(a, b) flip() return a.x == b.x end,
 __unm = function(a) flip() return -a.x end,
 __len = function(a) flip() return a.x * 2 end,
 __concat = function(a, b) flip() return a.x .. ":" .. b.x end,
 __call = function(a, y) flip() return a.x + y end,
}
local m1 = setmetatable({x = 3}, mt)
local m2 = setmetatable({x = 5}, mt)
ok("flip_mm_index", m1.foo == "foo!")
m1.bar = 10
ok("flip_mm_newindex", m1.bar == 11)
ok("flip_mm_add", (m1 + m2) == 8)
ok("flip_mm_lt", (m1 < m2) == true)
ok("flip_mm_le_fallback", (m1 <= m2) == true and (m2 <= m1) == false and (m1 <= setmetatable({x = 3}, mt)) == true)
ok("flip_mm_eq", (m1 == setmetatable({x = 3}, mt)) == true)
ok("flip_mm_unm", (-m1) == -3)
ok("flip_mm_len", (#m1) == 6)
ok("flip_mm_concat", (m1 .. m2) == "3:5")
ok("flip_mm_call", m1(4) == 7)

-- 5. flip inside a coroutine + yield inside expressions/tables
local co_t0 = t()
local co1 = cocreate(function()
 flip()
 local y = 10 + yield(1) + yield(2)
 local tb = {[yield(3)] = yield(4)}
 return y, tb.a
end)
local c1, v1 = coresume(co1)
local co_dt = t() - co_t0
local c2, v2 = coresume(co1, 20)
local c3, v3 = coresume(co1, 30)
local c4, v4 = coresume(co1, "a")
local c5, r_y, r_a = coresume(co1, 99)
ok("co_flip_advances_t", c1 and v1 == 1 and co_dt > 0)
ok("co_yield_expr_tbl", c2 and v2 == 2 and c3 and v3 == 3 and c4 and v4 == 4 and c5 and r_y == 60 and r_a == 99)

-- 6. yield inside metamethods and foreach
local ymt = {
 __index = function(t, k) return yield("idx:" .. k) end,
 __add = function(a, b) return yield("add") + a.x + b.x end,
 __call = function(a, v) return yield("call") + v end,
}
local co2 = cocreate(function()
 local o = setmetatable({x = 2}, ymt)
 local a = o.hi
 local b = o + o
 local c = o(5)
 local s = 0
 foreach({1, 2}, function(x) s += x + yield("fe:" .. x) end)
 return a, b, c, s
end)
local ok1, y1 = coresume(co2)
local ok2, y2 = coresume(co2, 10)
local ok3, y3 = coresume(co2, 20)
local ok4, y4 = coresume(co2, 30)
local ok5, y5 = coresume(co2, 40)
local ok6, a, b, c, s = coresume(co2, 50)
ok("co_yield_mm_fe", ok1 and y1 == "idx:hi" and y2 == "add" and y3 == "call" and y4 == "fe:1" and y5 == "fe:2" and ok6 and a == 10 and b == 24 and c == 35 and s == 93)

-- 7. timed print inside expressions
local pt0 = t()
local psum = 1 + (pr(2) or 2)
ok("print_expr", psum == 3 and t() > pt0)

-- 8. GC survival across nested coroutine flip, partial table, __newindex, __ipairs, __pairs, multi-return fastpath
local outer_co = cocreate(function(prefix)
 local t_outer = {msg = prefix .. "_outer"}
 local inner_co = cocreate(function(tag)
  local t_inner = {msg = tag .. "_inner"}
  churn() flip() churn()
  local v = yield(t_inner.msg)
  return v .. ":" .. t_inner.msg
 end)
 local ca, cb = coresume(inner_co, "in")
 churn() flip()
 local cc, cd = coresume(inner_co, t_outer.msg)
 return ca and cc and (cb .. "|" .. cd)
end)
local nr1, nr2 = coresume(outer_co, "top")
ok("nested_co_flip_gc", nr1 and nr2 == "in_inner|top_outer:in_inner")

local t1 = {
 ["k" .. flgc("1")] = {v = flgc("val1")},
 flgc({v = "arr1"}),
 flgc({v = "arr2"}),
}
ok("table_gc", t1.k1.v == "val1" and t1[1].v == "arr1" and t1[2].v == "arr2")

local log = ""
local gmt = {
 __newindex = function(t, k, v)
  churn() flip() churn()
  log ..= k .. "=" .. v .. ";"
  rawset(t, k, v)
 end,
 __ipairs = function(t)
  churn() flip() churn()
  return function(st, i)
   churn() flip() churn()
   i += 1
   if i <= 3 then return i, "item" .. i end
  end, t, 0
 end,
 __pairs = function(t)
  churn() flip() churn()
  return function(st, k)
   churn() flip() churn()
   if k == nil then return "pk", 77 end
  end, t, nil
 end,
}
local ta, tb = setmetatable({}, gmt), setmetatable({}, gmt)
ta[flgc("x")], tb[flgc("y")] = flgc("A"), flgc("B")
ok("assign_newindex_gc", ta.x == "A" and tb.y == "B" and log == "y=B;x=A;")

local ip_out = ""
for i, v in ipairs(setmetatable({}, gmt)) do ip_out ..= i .. ":" .. v .. "," end
ok("ipairs_meta_gc", ip_out == "1:item1,2:item2,3:item3,")

local p_out = ""
for k, v in pairs(setmetatable({}, gmt)) do p_out ..= k .. ":" .. v .. "," end
ok("pairs_meta_gc", p_out == "pk:77,")

local function addr_val() flip() return 0x4300, 0x5a end
poke(addr_val())
ok("fastpath_multi", peek(0x4300) == 0x5a and flr(fl(3.9)) == 3 and mid(fl(10), fl(3), fl(7)) == 7)

for i = 1, 8 do
 local c = cocreate(function() local u = {1, 2, 3} return 1 + yield("drop") end)
 coresume(c)
end
churn() flip() churn()
ok("abandoned_co", true)

-- 9. Heavy (>50k step) loops must slice cleanly across host ticks without error or spurious clock/input drift
local function step_fn(v) return v + 1 end
local ht0, hsum = t(), 0
for i = 1, 260 do
 for j = 1, 260 do
  hsum = (hsum + step_fn(j)) % 1000
 end
end
ok("heavy_top_slice", hsum == 400)

local cb_u, cb_d, cb_done = 0, 0, false
function _update()
 if cb_done then return end
 cb_u += 1
 local s = 0
 for i = 1, 260 do
  for j = 1, 260 do
   s = (s + step_fn(j)) % 1000
  end
 end
 ok("heavy_update_slice", s == 400 and cb_u == 1)
end

function _draw()
 if cb_done then return end
 cb_d += 1
 local s = 0
 for x = 0, 127 do
  for y = 0, 127 do
   if y < 2 then pset(x, y, (x + y) % 16) s += pget(x, y) end
  end
 end
 -- Verify >50k steps inside _draw() via second nested loop
 local n = 0
 for i = 1, 250 do
  for j = 1, 250 do
   if j == 250 then n += 1 end
  end
 end
 ok("heavy_draw_slice", s == 1920 and n == 250 and cb_d == 1)
 cb_done = true
 printh("expr-suspend passed=" .. passed .. " failed=" .. failed)
 printh("p8d done")
 stop()
end
