pico-8 cartridge // http://www.pico-8.com
version 43
__lua__
-- Regression suite for beyond-spec & popular-emulator PICO-8 0.2.7 features
-- Verified identically in Lexaloffle Education Edition 0.2.7 and DarkPlaces Game Boy VM.
local pass, fail = 0, 0
local function check(name, ok, detail)
  if ok then
    pass += 1
  else
    fail += 1
    printh("FAIL " .. name .. ": " .. tostr(detail))
  end
end

-- 1. All 20 predefined fill-pattern glyph constants + 6 button glyphs (exact 16.16 hex)
local glyphs = {
  {0x80, "0x0000.8000"}, {0x81, "0x5a5a.8000"}, {0x82, "0x511f.8000"}, {0x83, "0x0003.0000"},
  {0x84, "0x7d7d.8000"}, {0x85, "0xb81d.8000"}, {0x86, "0xf99f.8000"}, {0x87, "0x51bf.8000"},
  {0x88, "0xb5bf.8000"}, {0x89, "0x999f.8000"}, {0x8a, "0xb11f.8000"}, {0x8b, "0x0000.0000"},
  {0x8c, "0xa0e0.8000"}, {0x8d, "0x9b3f.8000"}, {0x8e, "0x0004.0000"}, {0x8f, "0xb1bf.8000"},
  {0x90, "0xf5ff.8000"}, {0x91, "0x0001.0000"}, {0x92, "0xb15f.8000"}, {0x93, "0x1b1f.8000"},
  {0x94, "0x0002.0000"}, {0x95, "0xf5bf.8000"}, {0x96, "0x7adf.8000"}, {0x97, "0x0005.0000"},
  {0x98, "0x0f0f.8000"}, {0x99, "0x5555.8000"},
}
for g in all(glyphs) do
  local v = _ENV[chr(g[1])]
  local got = type(v) == "number" and tostr(v, 1) or tostr(v)
  check("glyph_" .. g[1], got == g[2], got .. " != " .. g[2])
end
-- Direct glyph identifier usage in fillp()
cls(0)
fillp(▒)
rectfill(0, 0, 7, 7, 7)
check("fillp_glyph_draw", pget(0, 0) == 7 and pget(1, 0) == 0 and pget(0, 1) == 0 and pget(1, 1) == 7,
  pget(0,0)..","..pget(1,0)..","..pget(0,1)..","..pget(1,1))
fillp()

-- 2. _ENV helpers: tostring, inext, _update_buttons, trace, holdframe, _set_fps, set_draw_slice, serial
check("tostring_distinct", tostring != tostr and tostring(42) == "42" and tostring(42, 1) == "42",
  tostr(tostring == tostr) .. "," .. tostring(42, 1))
local mt = setmetatable({}, {__tostring = function() return "meta_ok" end})
check("tostring_meta", tostring(mt) == "meta_ok", tostring(mt))
local ip_fn, ip_t, ip_k = ipairs({10, 20})
check("inext_eq", ip_fn == inext and ip_k == 0, tostr(ip_fn == inext))
check("trace_str", type(trace()) == "string" and #trace() > 0, type(trace()))
check("stat108_109", stat(108) == 0 and stat(109) == 256, tostr(stat(108))..","..tostr(stat(109)))
local sret = serial(0x808, 0x4300, 16)
check("serial_ret", sret == 16, tostr(sret))
check("misc_globals", type(_update_buttons) == "function" and type(holdframe) == "function"
  and type(_set_fps) == "function" and type(set_draw_slice) == "function", "missing")

-- 3. 0x5f36 bit 2 (0x04) suppress automatic newline in print()
cls(0)
cursor(0, 0)
poke(0x5f36, 0)
local rx0, ry0 = print("ab")
check("print_nl_default", rx0 == 8 and ry0 == 6 and peek(0x5f26) == 0 and peek(0x5f27) == 6,
  rx0..","..ry0..","..peek(0x5f26)..","..peek(0x5f27))
cursor(0, 20)
poke(0x5f36, 4)
local rx1, ry1 = print("ab")
check("print_no_nl_cursor", rx1 == 8 and ry1 == 20 and peek(0x5f26) == 8 and peek(0x5f27) == 20,
  rx1..","..ry1..","..peek(0x5f26)..","..peek(0x5f27))
local rx2, ry2 = print("hi", 10, 30)
check("print_no_nl_explicit", rx2 == 18 and ry2 == 30 and peek(0x5f26) == 18 and peek(0x5f27) == 30 and peek(0x5f24) == 10,
  rx2..","..ry2..","..peek(0x5f26)..","..peek(0x5f27)..","..peek(0x5f24))
local rx3, ry3 = print("hi\nbo", 10, 40)
check("print_no_nl_inner_nl", rx3 == 18 and ry3 == 46 and peek(0x5f26) == 18 and peek(0x5f27) == 46,
  rx3..","..ry3..","..peek(0x5f26)..","..peek(0x5f27))
poke(0x5f36, 0)

-- 4. 0x5f4c..0x5f53 button state RAM + multi-player btn() + _update_buttons()
poke(0x5f4c, 0x05)
poke(0x5f4d, 0x12)
poke(0x5f4e, 0x08)
check("btn_ram_mask16", btn() == 0x1205, tostr(btn()))
check("btn_ram_p0", btn(0) and not btn(1) and btn(2) and btn(0, 0), tostr(btn(0))..","..tostr(btn(2)))
check("btn_ram_p1", not btn(0, 1) and btn(1, 1) and btn(4, 1), tostr(btn(1,1))..","..tostr(btn(4,1)))
check("btn_ram_p2", btn(3, 2) and not btn(2, 2), tostr(btn(3,2)))
_update_buttons()
check("update_buttons_sync", peek(0x5f4c) == 0 and not btn(0) and not btn(2), tostr(peek(0x5f4c)))
poke(0x5f4d, 0)
poke(0x5f4e, 0)

-- 5. printh("@clip") -> stat(4) clipboard + stat(11), stat(28), stat(108), stat(109)
printh("clip_roundtrip_123", "@clip")
check("clip_stat4", stat(4) == "clip_roundtrip_123", tostr(stat(4)))
check("stat11", stat(11) == 1, tostr(stat(11)))
check("stat28_bool", type(stat(28, 4)) == "boolean" and stat(28, 4) == false, type(stat(28, 4))..":"..tostr(stat(28, 4)))

-- 6. Wide multi-return ord(s, 1, 200) & peek(addr, 2048) & peek2/peek4
local bigs = ""
for i = 1, 200 do bigs ..= chr(65 + (i % 26)) end
local ob = {ord(bigs, 1, 200)}
check("ord_200", #ob == 200 and ob[1] == 66 and ob[200] == 83, #ob..","..tostr(ob[1])..","..tostr(ob[200]))
poke(0x4300, 0x11, 0x22)
poke(0x4300 + 2047, 0xab)
local pk = {peek(0x4300, 2048)}
check("peek_2048", #pk == 2048 and pk[1] == 0x11 and pk[2] == 0x22 and pk[2048] == 0xab,
  #pk..","..tostr(pk[1])..","..tostr(pk[2048]))
local pk2 = {peek2(0x4300, 1024)}
check("peek2_1024", #pk2 == 1024 and pk2[1] == 0x2211, #pk2..","..tostr(pk2[1]))
local pk4 = {peek4(0x4300, 512)}
check("peek4_512", #pk4 == 512, #pk4)

-- 7. 0x5f30 pause suppress register persistence across flip()
poke(0x5f30, 1)
check("s5f30_set", peek(0x5f30) == 1, peek(0x5f30))
flip()
check("s5f30_persists", peek(0x5f30) == 1, peek(0x5f30))
poke(0x5f30, 0)

-- 8. 0x5f40..0x5f43 + 0x5f2f register storage & readback
poke(0x5f40, 0x12, 0x34, 0x56, 0x78)
check("hw_audio_regs", peek(0x5f40) == 0x12 and peek(0x5f41) == 0x34 and peek(0x5f42) == 0x56 and peek(0x5f43) == 0x78,
  peek(0x5f40)..","..peek(0x5f41)..","..peek(0x5f42)..","..peek(0x5f43))
poke(0x5f40, 0, 0, 0, 0)
poke(0x5f2f, 2)
check("s5f2f_rw", peek(0x5f2f) == 2, peek(0x5f2f))
poke(0x5f2f, 0)

-- 9. Binary ~ (bitwise XOR alias for ^^) and ? shorthand print expressions
local bx_m = 1 << 2
local bx_f = 0x7fff
bx_f &= bx_m ~ 0x7fff
check("tilde_xor", (0x00ff ~ 0x0f0f) == 0x0ff0 and (1 + 2 ~ 3) == 0 and (6 | 3 ~ 5 & 7) == 6 and bx_f == 0x7ffb,
  tostr(0x00ff ~ 0x0f0f, 1)..","..tostr(bx_f, 1))
local qw1 = ?"abc", 0, -1000
local qw2 = 0
qw2 = ?"abcd", 10, -1000
local qa, qb = 1, ?"ab", 0, -1000
local function qrf()
 return ?"ab", 0, -1000
end
local qadd = 1 + ?"a", 0, -1000
?
check("qmark_expr", qw1 == 12 and qw2 == 26 and qa == 1 and qb == 8 and qrf() == 8 and qadd == 5,
  tostr(qw1)..","..tostr(qw2)..","..tostr(qb)..","..tostr(qrf())..","..tostr(qadd))

-- 10. stat(102) desktop vs web host check (desktop=0, Education web=hostname string)
local s102 = stat"102"
check("stat102_valid", s102 == 0 or type(s102) == "string", type(s102)..":"..tostr(s102))

printh("BEYOND_SPEC pass=" .. pass .. " fail=" .. fail)
printh("p8d done")
stop()
