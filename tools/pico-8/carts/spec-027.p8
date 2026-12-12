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
local function fails(fn)
 local c = cocreate(fn)
 local res = coresume(c)
 return not res
end

-- 1. 16.16 power edge cases
ok("pow_neg_zero", 0^(-1) == 0x7fff.ffff and 0^(-2) == 0xffff.0000 and 0^(-0.5) == 0x00b5.04f3)
ok("pow_wrap_neg", 2^16 == 0 and (-2)^15 == -32768 and (-2)^16 == 0 and (-4)^0.5 == 0 and 0^0 == 1)

-- 2. Shift/rotate/idiv metamethods (LHS, RHS, both) and unary ~ error on table
local mm_names = {"__idiv", "__shl", "__shr", "__lshr", "__rotl", "__rotr"}
local bmt = {}
for n in all(mm_names) do
 bmt[n] = function(a, b)
  return (type(a) == "table" and a.v or a) + (type(b) == "table" and b.v or b)
 end
end
local oa, ob = setmetatable({v = 10}, bmt), setmetatable({v = 20}, bmt)
ok("mm_shift_idiv",
 (oa \ 5) == 15 and (5 \ ob) == 25 and (oa \ ob) == 30 and
 (oa << 5) == 15 and (5 << ob) == 25 and (oa << ob) == 30 and
 (oa >> 5) == 15 and (5 >> ob) == 25 and (oa >> ob) == 30 and
 (oa >>> 5) == 15 and (5 >>> ob) == 25 and (oa >>> ob) == 30 and
 (oa <<> 5) == 15 and (5 <<> ob) == 25 and (oa <<> ob) == 30 and
 (oa >>< 5) == 15 and (5 >>< ob) == 25 and (oa >>< ob) == 30)
ok("bnot_tbl_err", fails(function() return ~{} end) and fails(function() return ~oa end))

-- 3. tonum flags (0x1 hex nibbles, 0x2 int32>>16, 0x3 hex int32>>16, 0x4 default 0)
ok("tonum_f1", tonum("10.8", 1) == 0x1008 and tonum("-10", 1) == 0x0010 and tonum("1g2", 1) == 0x0102 and tonum("", 1) == 0)
ok("tonum_f2", tonum("65536", 2) == 1 and tonum("-1", 2) == 0xffff.ffff and tonum("12.9", 2) == 0x0000.000c and tonum("abc", 2) == 0)
ok("tonum_f3", tonum("00010000", 3) == 1 and tonum("1.8", 3) == 0x0000.0108)
ok("tonum_f4", tonum("bad", 4) == 0 and tonum("", 4) == 0 and tonum(nil, 4) == nil)

-- 4. sub() argument types
ok("sub_types",
 sub("abcdef", 3, 4) == "cd" and
 sub("abcdef", "3", 4) == "cd" and
 sub("abcdef", 3, "4") == "cdef" and
 sub("abcdef", 3, true) == "cdef" and
 sub("abcdef", 3, false) == "cdef" and
 sub("abcdef", true, 4) == "abcd" and
 sub("abcdef", false, 4) == "abcd" and
 sub("abcdef", nil, 4) == "abcd")

-- 5. split() first-char separator, boolean sep, non-positive chunk size
local sp1 = split("a::b::c", "::", false)
local sp2 = split("axbycz", "xy", false)
local sp3 = split("1,2,3", false)
local sp4 = split("abc", 0, false)
ok("split_edges",
 #sp1 == 5 and sp1[1] == "a" and sp1[2] == "" and sp1[3] == "b" and sp1[5] == "c" and
 #sp2 == 2 and sp2[1] == "a" and sp2[2] == "bycz" and
 #sp3 == 3 and sp3[1] == 1 and sp3[3] == 3 and
 #sp4 == 3 and sp4[1] == "a" and sp4[3] == "c")

-- 6. Tables: holes in #t / all() / count(t, nil), count(nil), count(__len), add() bounds
local th = {1, nil, 2, nil, 3}
local ah = ""
for v in all(th) do ah ..= v .. "," end
ok("table_holes", #th == 5 and ah == "1,2,3," and count(th) == 5 and count(th, 1) == 1 and count(th, nil) == 2 and count(nil) == nil)
local lt = setmetatable({1, 2}, {__len = function() return 42 end})
ok("count_len_mm", #lt == 42 and count(lt) == 42 and rawlen(lt) == 2)
local ta = {10, 20}
ok("add_bounds", add(ta, 30, 3) == 30 and fails(function() add(ta, 99, 0) end) and fails(function() add(ta, 99, 5) end))

-- 7. __metatable protection
local pm = {__metatable = "locked", __len = function() return 99 end}
local pt = setmetatable({1, 2, 3}, pm)
ok("metatable_prot", getmetatable(pt) == "locked" and fails(function() setmetatable(pt, {}) end) and #pt == 99)

-- 8. __tostring in print() and tostr()
local smt = {__tostring = function(t) return "META_" .. t.v end}
local so = setmetatable({v = 7}, smt)
cls(0)
local rx, ry = print(so, 0, 0, 7)
ok("tostring_print", tostr(so) == "META_7" and rx == 24 and ry == 6)

-- 9. palt() 0-arg and 1-arg return previous 16-bit mask
palt()
local pm0 = palt()
palt(0, false)
palt(1, true)
palt(15, true)
local pm1 = palt(0b1000000000000001)
local pm2 = palt(0)
palt()
ok("palt_mask_ret", pm0 == 0x8000 and pm1 == 0x4001 and pm2 == 0x8001)

-- 10. stat(5), stat(9), stat(101)
ok("stat_027", stat(5) == 43 and stat(9) >= 30 and stat(101) == nil)

-- 11. Lua 5.2 call across newline
local function add1(x) return x + 1 end
local nl_v = add1
(41)
ok("call_newline", nl_v == 42)

-- 12. pairs(nil) empty iterator & select() out-of-range error
local pn_cnt = 0
for k, v in pairs(nil) do pn_cnt += 1 end
ok("pairs_nil", pn_cnt == 0)
ok("select_bounds", fails(function() return select(0, 1, 2) end) and fails(function() return select(-3, 1, 2) end) and select(-2, 10, 20) == 10)

printh("spec-027 passed=" .. passed .. " failed=" .. failed)
printh("p8d done")
