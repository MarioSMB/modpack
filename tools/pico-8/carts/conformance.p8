pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- pico-8 0.2.6 conformance & sound test suite (43 checks)
local function chk(name, ok)
  add(results, {n=name, ok=ok and true or false})
  printh(name .. ":" .. (ok and "ok" or "fail"))
end

local function test_math()
  chk("band_hi", band(0x1234.5600, 0x0ff0.0f00) == 0x0230.0600)
  chk("band_lo", band(0x00ff.5678, 0x000f.0ff0) == 0x000f.0670)
  chk("bor_hi",  bor(0x1200.0000, 0x0056.7800) == 0x1256.7800)
  chk("bxor_hi", bxor(0x0f0f.f000, 0x00ff.0f00) == 0x0ff0.ff00)
  chk("shl_shr", shr(shl(0x0123.4500, 4), 4) == 0x0123.4500)
  chk("lshr",    lshr(0xffff.0000, 16) == 0x0000.ffff)
  chk("rot_not", rotl(0x8000.0100, 1) == 0x0000.0201 and rotl(bor(0x8000, 0x0.0001), 1) == 0x0000.0003 and bnot(0) == -0x0.0001)
  chk("math_op", (7 \ 2 == 3) and (-7 \ 2 == -4) and (-1 % 5 == 4) and flr(1.9) == 1 and ceil(1.1) == 2 and mid(10, 2, 5) == 5 and sgn(0) == 1 and sgn(-3) == -1)
end

local function test_mem()
  poke(0x4300, 0xab)
  poke(0x4300)
  chk("poke1_0", peek(0x4300) == 0)

  poke(0x4300, 10, 20, 30, 40)
  local p1, p2, p3, p4 = peek(0x4300, 4)
  chk("peek_n", p1 == 10 and p2 == 20 and p3 == 30 and p4 == 40 and @0x4301 == 20)

  poke2(0x4310, -1, -32768, 12345)
  local q1, q2, q3 = peek2(0x4310, 3)
  chk("peek2_s", q1 == -1 and q2 == -32768 and q3 == 12345 and %0x4310 == -1)

  poke4(0x4320, 1.5, -2.25)
  local r1, r2 = peek4(0x4320, 2)
  chk("peek4_n", r1 == 1.5 and r2 == -2.25 and $0x4320 == 1.5)

  memset(0x4340, 0x5a, 8)
  memcpy(0x4350, 0x4340, 8)
  chk("mem_ops", peek(0x4350) == 0x5a and peek(0x4357) == 0x5a)

  poke(0x8000, 0x77)
  poke(0xffff, 0x33)
  chk("ext_ram", peek(0x8000) == 0x77 and peek(0xffff) == 0x33)

  -- range reload: sprite 1 pixel (8,0) is 11 (0xb) in __gfx__, flag 1 is 0x05 in __gff__
  sset(8, 0, 2)
  fset(1, 0x00)
  poke(0x4360, 0x99)
  reload(0x0000, 0x0000, 64)
  reload(0x3000, 0x3000, 4)
  chk("rel_rng", sget(8, 0) == 11 and fget(1) == 5 and peek(0x4360) == 0x99)
end

local function test_draw()
  cls(0)
  local px, py = print("abc", 10, 20, 7)
  chk("prt_ret", px == 22 and py == 26)

  local nx, ny = print("ab\0", 10, 20, 7)
  chk("prt_nul", nx == 18 and ny == 20)

  clip(10, 20, 50, 40)
  local ox, oy, ow, oh = clip(20, 10, 20, 60, true)
  local cx, cy, cw, ch = clip()
  chk("clp_ret", ox == 10 and oy == 20 and ow == 50 and oh == 40 and cx == 20 and cy == 20 and cw == 20 and ch == 40)

  local dp1 = pal(7, 8)
  local dp2 = pal(7, 7)
  local sp1 = pal(1, 129, 1)
  local sp2 = pal(1, 1, 1)
  chk("pal_ret", dp1 == 7 and dp2 == 8 and sp1 == 1 and sp2 == 129)

  local pt1 = palt(3, true)
  local pt2 = palt(3, false)
  chk("plt_ret", pt1 == false and pt2 == true)

  fillp(0x5a5a.8)
  local fp1 = fillp(0)
  chk("flp_ret", fp1 == 0x5a5a.8 and peek(0x5f31) == 0 and peek(0x5f32) == 0 and peek(0x5f33) == 0)

  camera(12, -5)
  local camram = peek2(0x5f28)
  local cax, cay = camera(0, 0)
  cursor(4, 8)
  local cux, cuy = cursor(0, 0)
  local oldc = color(9)
  color(6)
  chk("cam_cur", camram == 12 and cax == 12 and cay == -5 and cux == 4 and cuy == 8 and oldc == 7)

  poke(0x5f36, 3)
  poke(0x5f38, 16, 16, 1, 2)
  local hw_ok = peek(0x5f36) == 3 and peek(0x5f38) == 16 and peek(0x5f39) == 16 and peek(0x5f3a) == 1 and peek(0x5f3b) == 2 and peek(0x5f56) == 32 and peek(0x5f57) == 128
  poke(0x5f36, 0)
  poke(0x5f38, 0, 0, 0, 0)
  chk("hw_regs", hw_ok)

  mset(0, 0, 1)
  cls(0)
  tline(4, 4, 11, 4, 0, 0, 0.125, 0)
  chk("tline", pget(4, 4) == 11 and pget(11, 4) == 11 and pget(3, 4) == 0)

  -- extended map RAM (0x5f56=0x80, 0x5f57=0 -> width 256 at 0x8000)
  poke(0x5f56, 0x80, 0)
  mset(200, 10, 42)
  local emv = mget(200, 10)
  local emp = peek(0x8000 + 10 * 256 + 200)
  poke(0x5f56, 0x20, 128)
  chk("ext_map", emv == 42 and emp == 42)
end

local function test_str()
  local s = "abcdef"
  chk("str_idx", s[1] == "a" and s[6] == "f" and s[-1] == "f" and s[9] == nil)

  local c1, c2, c3 = ord("xyz", 1, 3)
  chk("ord3", c1 == 120 and c2 == 121 and c3 == 122 and ord(nil) == nil)

  chk("sub_nil", sub("hello", 2, 4) == "ell" and sub("hello", -2) == "lo" and sub(nil) == nil)

  local bs = chr(65, 0, 66)
  chk("chr_bin", #bs == 3 and ord(bs, 1) == 65 and ord(bs, 2) == 0 and ord(bs, 3) == 66)

  local sp_a = split("1,2,a")
  local empty = split("")
  chk("spl_edg", split(nil) == nil and #empty == 1 and empty[1] == "" and #split(",") == 2 and sp_a[1] == 1 and sp_a[2] == 2 and sp_a[3] == "a")

  local sp_c = split("abcdef", 2, false)
  chk("spl_chk", #sp_c == 3 and sp_c[1] == "ab" and sp_c[3] == "ef")

  chk("tostr_f", tostr() == "" and tostr(nil) == "[nil]" and tostr(1.5, 1) == "0x0001.8000" and tostr(1, 2) == "65536" and tostr(1.5, 3) == "0x00018000")

  local mo = setmetatable({v=9}, {__tostring = function(x) return "v=" .. x.v end})
  chk("tostr_m", tostr(mo) == "v=9")

  chk("tonum_f", tonum(true) == 1 and tonum(false) == 0 and tonum("ff", 1) == 255 and tonum("65536", 2) == 1 and tonum("-65536", 2) == -1 and tonum("00018000", 3) == 1.5 and tonum("bad", 4) == 0)
  chk("tonum_b", tonum("0b101.1") == 5.5 and tonum("0x10.8") == 16.5)
end

local function test_lang()
  local tb = {10, 20, 30}
  add(tb, 40)
  del(tb, 20)
  local rd = deli(tb, 2)
  chk("tab_ops", count(tb) == 2 and rd == 30 and tb[2] == 40)

  local lt = {1, 2, 3, 4, 5}
  local sum_odd = 0
  for v in all(lt) do
    if v % 2 == 0 then del(lt, v) else sum_odd += v end
  end
  chk("all_del", sum_odd == 9 and #lt == 3)

  local mt = {
    __add = function(x, y) return setmetatable({v=x.v + y.v}, mt) end,
    __call = function(x, d) return x.v + d end,
    __len = function(x) return x.v end,
    __index = {tag="ok"}
  }
  local ma = setmetatable({v=10}, mt)
  local mb = setmetatable({v=32}, mt)
  chk("meta", (ma + mb).v == 42 and ma(5) == 15 and #ma == 10 and ma.tag == "ok")

  local function vf(...) return select("#", ...), select(2, ...) end
  local vn, va, vb = vf(10, 20, 30)
  chk("vararg", vn == 3 and va == 20 and vb == 30)

  local sv = 10
  if (sv == 10) sv += 5 else sv = 0
  sv *= 2
  sv -= 4
  sv \= 3
  local ss = "a"
  ss ..= "b"
  chk("ops_sh", sv == 8 and ss == "ab")

  -- trailing call after a compound assignment (published cart treasure_hunt: `x-=1, sfx(2)`)
  local tx, tcalls = 5, 0
  local function tick() tcalls += 1 end
  if (tx > 0) tx -= 1, tick()
  if (tx > 9) tx -= 9, tick()
  if (tx == 4) tx += 2, tick()
  chk("ops_tail", tx == 6 and tcalls == 2)

  _ENV["env_probe"] = 42
  cartdata("conformance_test")
  dset(0, 123.5)
  dset(7, -42.25)
  chk("env_dm", env_probe == 42 and dget(0) == 123.5 and dget(7) == -42.25)

  -- lexical local _ENV (Lua 5.2 / PICO-8)
  local box = setmetatable({val=10}, {__index=_ENV})
  do
    local _ENV = box
    val += 7
    out_v = max(val, 5)
  end
  chk("lex_env", box.val == 17 and box.out_v == 17 and out_v == nil)

  -- >64 locals per function (overflow frame slots + upvalue capture past slot 63)
  local function many_locals()
    local a01,a02,a03,a04,a05,a06,a07,a08,a09,a10=1,1,1,1,1,1,1,1,1,1
    local a11,a12,a13,a14,a15,a16,a17,a18,a19,a20=1,1,1,1,1,1,1,1,1,1
    local a21,a22,a23,a24,a25,a26,a27,a28,a29,a30=1,1,1,1,1,1,1,1,1,1
    local a31,a32,a33,a34,a35,a36,a37,a38,a39,a40=1,1,1,1,1,1,1,1,1,1
    local a41,a42,a43,a44,a45,a46,a47,a48,a49,a50=1,1,1,1,1,1,1,1,1,1
    local a51,a52,a53,a54,a55,a56,a57,a58,a59,a60=1,1,1,1,1,1,1,1,1,1
    local a61,a62,a63,a64,a65,a66,a67,a68,a69,a70=1,1,1,1,1,1,1,1,1,1
    local a71,a72,a73,a74,a75=2,3,4,5,6
    local function bump72(d) a72 += d return a72 end
    a75 += 10
    return a01 + a64 + a65 + a71 + bump72(7) + a75
  end
  chk("loc_200", many_locals() == 31)
end

local function test_co()
  local st_in = ""
  local co1 = cocreate(function(x)
    st_in = costatus(co1_ref)
    local y = yield(x + 1, x + 2)
    return y * 10
  end)
  co1_ref = co1
  local c_st0 = costatus(co1)
  local ok1, y1, y2 = coresume(co1, 5)
  local c_st1 = costatus(co1)
  local ok2, y3 = coresume(co1, 7)
  local c_st2 = costatus(co1)
  chk("co_base", type(co1) == "thread" and c_st0 == "suspended" and st_in == "running" and ok1 and y1 == 6 and y2 == 7 and c_st1 == "suspended" and ok2 and y3 == 70 and c_st2 == "dead")

  local co2 = cocreate(function()
    for i = 1, 3 do yield(i) end
    local w = 10
    while w < 12 do yield(w) w += 1 end
    local r = 20
    repeat yield(r) r += 1 until r > 20
    for v in all({30, 31}) do yield(v) end
    return 99
  end)
  local seq = {}
  while costatus(co2) != "dead" do
    local ok, val = coresume(co2)
    if ok then add(seq, val) end
  end
  chk("co_loop", #seq == 9 and seq[1] == 1 and seq[3] == 3 and seq[4] == 10 and seq[6] == 20 and seq[7] == 30 and seq[9] == 99)

  local function co_helper(a)
    local b = yield(a + 1)
    return b + a
  end
  local co3 = cocreate(function()
    local r = co_helper(10)
    return r * 2
  end)
  local ok3a, v3a = coresume(co3)
  local ok3b, v3b = coresume(co3, 5)
  chk("co_nest", ok3a and v3a == 11 and ok3b and v3b == 30)

  local function boom_fn()
    local z = nil
    return z + 1
  end
  local co4 = cocreate(function() return boom_fn() end)
  local ok4, err4 = coresume(co4)
  local ok4_dead, err4_dead = coresume(co4)
  chk("co_err", not ok4 and type(err4) == "string" and sub(err4,1,29) == "attempt to perform arithmetic"
    and not ok4_dead and err4_dead == "cannot resume dead coroutine" and costatus(co4) == "dead")
end

function _init()
  results = {}
  test_math()
  test_mem()
  test_draw()
  test_str()
  test_lang()
  test_co()
  sel_sfx = 0
  music_on = false
  music(0)
  music_on = true
  chk("stat_ok", stat(7) >= 30 and stat(80) >= 2020 and stat(30) == false and stat(31) == "" and stat(54) == 0)
end

function _update()
  if btnp(0) then sel_sfx = (sel_sfx + 3) % 4 end
  if btnp(1) then sel_sfx = (sel_sfx + 1) % 4 end
  if btnp(4) then sfx(sel_sfx) end
  if btnp(5) then
    music_on = not music_on
    music(music_on and 0 or -1)
  end
end

function _draw()
  cls(1)
  fillp(0x5a5a)
  rectfill(0, 0, 127, 13, 0x2c)
  fillp()
  print("\^wPICO-8 0.2.6", 16, 4, 7)

  local pass = 0
  local fails = {}
  for i = 1, #results do
    if results[i].ok then pass += 1 else add(fails, results[i].n) end
  end

  if #fails == 0 then
    for i = 1, min(24, #results) do
      local col = (i - 1) % 4
      local row = flr((i - 1) / 4)
      print(sub(results[i].n, 1, 7), 2 + col * 32, 17 + row * 7, 11)
    end
    print("ALL " .. pass .. "/" .. #results .. " SPEC CHECKS OK", 8, 62, 11)
  else
    print("FAILS (" .. #fails .. "):", 4, 17, 8)
    for i = 1, min(14, #fails) do
      local col = (i - 1) % 2
      local row = flr((i - 1) / 2)
      print(fails[i], 4 + col * 62, 25 + row * 7, 8)
    end
  end

  ovalfill(8, 72, 34, 88, 9)
  oval(8, 72, 34, 88, 10)
  for c = 0, 15 do
    rectfill(40 + c * 5, 74, 43 + c * 5, 86, c)
  end

  rectfill(4, 94, 123, 123, 0)
  rect(4, 94, 123, 123, 6)
  print("PASS: " .. pass .. "/" .. #results, 8, 98, pass == #results and 11 or 8)
  print("SFX:" .. sel_sfx .. "  O:PLAY  X:BGM", 8, 107, 10)
  print(music_on and "MUSIC: ON  (PAT 0)" or "MUSIC: OFF", 8, 115, music_on and 11 or 13)
end
__gfx__
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000bbbbbbbb0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
__gff__
00050000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
__sfx__
00080000183501c3501f3502435028350243401f33018320000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0006000024260202611c2511824114231102210c21500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00040000106750c665086550463502615000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00100000180501c0501f050240501f0501c050180501f0501a0501e0502105026050210501e0501a05021050180501c0501f0502405028050240501f0501c050180501f05024050280502b05028050240501f050
001000000c3400c30013340133000c3400c30013340133000e3400e30015340153000e3400e30015340153000c3400c3001334013300103401030017340173000c3400c300133401330018340183001334013300
__music__
03 03044243
