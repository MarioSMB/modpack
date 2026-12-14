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
local function pack(...)
 return {n = select("#", ...), ...}
end

-- 1. Nil-argument parity (verified against PICO-8 0.2.7; fixes Willo fget(tile, nil))
fset(10, 5)
fset(2, 0)
ok("fget_nil", fget() == nil and fget(10) == 5 and fget(10, nil) == true and fget(2, nil) == false)
fset(10, 0, nil)
local f_after_clear = fget(10)
fset(10, nil)
local f_after_zero = fget(10)
ok("fset_nil", f_after_clear == 4 and f_after_zero == 0)

ok("btn_nil", btn() == 0 and btn(nil) == false and btnp() == 0 and btnp(nil) == false)

poke(0x4300, 11, 22, 33, 44)
local pk1 = pack(peek(0x4300, nil))
local pk2 = pack(peek2(0x4300, nil))
local pk4 = pack(peek4(0x4300, nil))
ok("peek_nil", pk1.n == 0 and pk2.n == 0 and pk4.n == 0)

local o1 = pack(ord("ab", nil))
local o2 = pack(ord("ab", 1, nil))
ok("ord_nil", ord("ab") == 97 and o1.n == 1 and o1[1] == nil and o2.n == 0)

local sp_a = split("1,2", nil)
local sp_b = split("1,2", nil, nil)
local sp_c = split("1,2", ",", nil)
ok("split_nil",
 sp_a[1] == 1 and sp_a[2] == 2 and
 sp_b[1] == "1" and sp_b[2] == "2" and
 sp_c[1] == "1" and sp_c[2] == "2")

local dt = {10, 20, 30}
local dr = pack(deli(dt, nil))
ok("deli_nil", dr.n == 0 and #dt == 3 and dt[3] == 30)

ok("count_nil", count({1, nil, 2}) == 3 and count({1, nil, 2}, nil) == 1)

local pcnt = 0
for k, v in pairs(nil) do pcnt += 1 end
ok("pairs_nil", pcnt == 0)

-- Drawing/state builtins with explicit nil color arg -> 0 (not kept pen)
cls(5)
color(7)
pset(1, 1, nil)
local c_pset = pget(1, 1)
rectfill(2, 2, 3, 3, nil)
local c_rect = pget(2, 2)
circfill(6, 6, 1, nil)
local c_circ = pget(6, 6)
line(8, 8, 9, 8, nil)
local c_line = pget(8, 8)
color(7)
color(nil)
pset(10, 10)
local c_col = pget(10, 10)
color(7)
cursor(0, 0, nil)
pset(11, 11)
local c_cur = pget(11, 11)
color(7)
print("x", 0, 20, nil)
local c_prn = peek(0x5f25)
ok("draw_nil_col",
 c_pset == 0 and c_rect == 0 and c_circ == 0 and c_line == 0 and
 c_col == 0 and c_cur == 0 and c_prn == 0)

-- 2. Deep recursion & trampoline (fixes X-Zero stack overflow)
local function rec_sum(n)
 if n <= 0 then return 0 end
 return n + rec_sum(n - 1)
end
ok("rec_160", rec_sum(160) == 12880)

local step_a, step_b
local m_acc = 0
function step_a(n)
 if n <= 0 then return 0 end
 m_acc += flr(rnd(2))
 return 1 + step_b(n - 1)
end
function step_b(n)
 if n <= 0 then return 0 end
 m_acc += flr(rnd(2))
 return 1 + step_a(n - 1)
end
ok("mutual_rec_150", step_a(150) == 150)

-- Deep recursion + yield inside coroutine
local function co_rec(n)
 if n == 0 then
  local v = yield("deep")
  return v + 1
 end
 return 1 + co_rec(n - 1)
end
local cr = cocreate(function() return co_rec(60) end)
local r1, v1 = coresume(cr)
local r2, v2 = coresume(cr, 100)
ok("co_deep_yield", r1 == true and v1 == "deep" and r2 == true and v2 == 161)

-- Deep elseif chain (25 branches)
local function pick_branch(k)
 if k == 1 then return 1
 elseif k == 2 then return 2
 elseif k == 3 then return 3
 elseif k == 4 then return 4
 elseif k == 5 then return 5
 elseif k == 6 then return 6
 elseif k == 7 then return 7
 elseif k == 8 then return 8
 elseif k == 9 then return 9
 elseif k == 10 then return 10
 elseif k == 11 then return 11
 elseif k == 12 then return 12
 elseif k == 13 then return 13
 elseif k == 14 then return 14
 elseif k == 15 then return 15
 elseif k == 16 then return 16
 elseif k == 17 then return 17
 elseif k == 18 then return 18
 elseif k == 19 then return 19
 elseif k == 20 then return 20
 elseif k == 21 then return 21
 elseif k == 22 then return 22
 elseif k == 23 then return 23
 elseif k == 24 then return 24
 else return 25 end
end
ok("elseif_chain", pick_branch(1) == 1 and pick_branch(24) == 24 and pick_branch(99) == 25)

-- Deep recursion up to 160 frames succeeds; Education's Lua stack grows until 2MB OOM while QC caps at 200.

-- 3. Chunked/binary long strings & O(1) ord (fixes Scrap Boy runaway loop)
local chunk64 = "0123456789abcdef\000123456789abcdef\001123456789abcdef\255123456789abcdef"
local big = ""
for i = 1, 70 do big ..= chunk64 end -- 4480 bytes with NUL, 0x01, 0xff
local ord_sum = 0
for i = 1, #big do
 ord_sum += ord(big, i)
end
local expected_chunk_sum = 0
for i = 1, 64 do expected_chunk_sum += ord(chunk64, i) end
ok("big_bin_ord", #big == 4480 and ord_sum == expected_chunk_sum * 70)

local sub_mid = sub(big, 65, 128)
ok("big_bin_sub_eq", #sub_mid == 64 and sub_mid == chunk64 and rawequal(sub_mid, chunk64) and ord(big[17]) == 0 and ord(big[33]) == 1 and ord(big[49]) == 255)

-- Plain long string (> 4096 bytes without NUL)
local plain64 = "abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ,."
local big_plain = ""
for i = 1, 70 do big_plain ..= plain64 end -- 4480 bytes, no NUL
local bp_parts = split(big_plain, ",", false)
ok("big_plain_split", #big_plain == 4480 and #bp_parts == 71 and bp_parts[1] == sub(plain64, 1, 62) and bp_parts[71] == ".")

-- Table key isolation: chunked/binary strings must never collide with ""
local kt = {[""] = 7, [chunk64] = 13, [big] = 99, [big_plain] = 123}
ok("sbuf_table_keys", kt[""] == 7 and kt[chunk64] == 13 and kt[big] == 99 and kt[big_plain] == 123 and kt[sub(big, 1, 4479)] == nil)

-- Splitting a plain string by NUL must not infinite-loop
local sn = split("hello,world", "\000", false)
ok("split_by_nul", #sn == 1 and sn[1] == "hello,world")

-- 4. Parser fixes (Linecraft multiline ?, Hexdie/Amazon short-if + else, Nereus/Bobobepubi paren short-if, \z wrapping)
cls(0)
local qx = ?[[ab
cd]], 0, 0, 7
ok("quest_multiline", qx == 8)

local sf1, sf2 = 0, 0
if (true) sf_s = [[x
y]] sf1 = 1 else sf1 = 2
if (false) sf_s2 = [[x
y]] sf2 = 1 else sf2 = 2
ok("short_if_multiline_else", sf1 == 1 and sf2 == 2 and sf_s == "x\ny")

local function test_paren_short(v, flag)
 local r = 0
 if (v) < 0 r = 10
 if (v == 1) and flag r = 20
 return r
end
ok("short_if_paren_expr", test_paren_short(-3, false) == 10 and test_paren_short(1, true) == 20 and test_paren_short(1, false) == 0)

local zstr = "hello\z
 \0320world"
ok("z_escape_wrap", zstr == "hello 0world")

local function ゛(x) return x + 1 end
local function ゜(x) return x * 2 end
ok("glyph_0x10_ident", ゛(゜(5)) == 11)

-- 5. serial(0x808) PCM queue advances stat(108) (fixes impossible-2.p8.png infinite loop)
local s108_0 = stat(108)
local sw1 = serial(0x808, 0x4300, 256)
local sw2 = serial(0x808, 0x4300, 256)
ok("serial_pcm_queue", s108_0 == 0 and sw1 == 256 and sw2 == 256 and stat(108) == 512 and stat(109) == 256)

-- 6. Fast deli(t, 1) across inline/chunk boundaries (POOM LZ77 256-byte sliding window)
local dq = {}
for i = 1, 260 do add(dq, i) end
local dv1 = deli(dq, 1)
local dv2 = deli(dq, 1)
local dq_sp = {}
for i = 1, 40 do dq_sp[i] = i end
dq_sp[50] = 999
local dv_sp = deli(dq_sp, 1)
ok("deli_front_chunks", dv1 == 1 and dv2 == 2 and #dq == 258 and dq[1] == 3 and dq[31] == 33 and dq[32] == 34 and dq[95] == 97 and dq[96] == 98 and dq[258] == 260 and dv_sp == 1 and dq_sp[39] == 40 and dq_sp[40] == nil and dq_sp[50] == 999)

printh("game-fixes-regression passed=" .. passed .. " failed=" .. failed)
printh("p8d done")
