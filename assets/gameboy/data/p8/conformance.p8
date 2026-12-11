pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- pico-8 conformance & sound test cart
function _init()
  results = {}
  local function chk(name, ok)
    add(results, {n=name, ok=ok})
    printh(name .. ":" .. (ok and "ok" or "fail"))
  end

  -- 1. 16.16 fixed-point bitwise ops (full 24-bit precision across integer & fractional parts)
  chk("band_hi", band(0x1234.5600, 0x0ff0.0f00) == 0x0230.0600)
  chk("band_lo", band(0x00ff.5678, 0x000f.0ff0) == 0x000f.0670)
  chk("bor_hi",  bor(0x1200.0000, 0x0056.7800) == 0x1256.7800)
  chk("bxor_hi", bxor(0x0f0f.f000, 0x00ff.0f00) == 0x0ff0.ff00)
  chk("shl_shr", shr(shl(0x0123.4500, 4), 4) == 0x0123.4500)
  chk("lshr",    lshr(0xffff.0000, 16) == 0x0000.ffff)

  -- 2. string indexing, ord multi-return, tonum(bool), _ENV
  local s = "abcdef"
  chk("str_idx", s[1] == "a" and s[6] == "f" and s[-1] == "f" and s[9] == nil)
  local c1, c2, c3 = ord("xyz", 1, 3)
  chk("ord3", c1 == 120 and c2 == 121 and c3 == 122)
  chk("tonum_b", tonum(true) == 1 and tonum(false) == 0)
  _ENV["env_probe"] = 42
  chk("env", env_probe == 42)

  -- 3. cartdata / dget / dset
  cartdata("conformance_test")
  dset(0, 123.5)
  dset(7, -42.25)
  chk("dmem", dget(0) == 123.5 and dget(7) == -42.25)

  -- 4. metatables & closures
  local mt = { __add = function(a, b) return setmetatable({v=a.v+b.v}, mt) end }
  local a = setmetatable({v=10}, mt)
  local b = setmetatable({v=32}, mt)
  chk("meta", (a + b).v == 42)

  -- 5. camera RAM peek/poke
  camera(12, -5)
  local cx = peek(0x5f28) + peek(0x5f29) * 256
  camera(0, 0)
  chk("camram", cx == 12)

  -- 6. sfx / music state
  sel_sfx = 0
  music_on = false
  music(0)
  music_on = true
  chk("mus_st", stat(54) == 0)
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
  -- draw fillp dithered header
  fillp(0x5a5a)
  rectfill(0, 0, 127, 13, 0x2c)
  fillp()
  print("\^wPICO-8 TEST", 20, 4, 7)

  -- show test checklist
  local pass = 0
  for i = 1, #results do
    local r = results[i]
    if r.ok then pass += 1 end
    local col = (i - 1) % 2
    local row = flr((i - 1) / 2)
    print(r.n, 4 + col * 62, 18 + row * 8, r.ok and 11 or 8)
  end

  -- oval & color bar
  ovalfill(8, 72, 34, 88, 9)
  oval(8, 72, 34, 88, 10)
  for c = 0, 15 do
    rectfill(40 + c * 5, 74, 43 + c * 5, 86, c)
  end

  -- interactive audio pad
  rectfill(4, 94, 123, 123, 0)
  rect(4, 94, 123, 123, 6)
  print("PASS: " .. pass .. "/" .. #results, 8, 98, pass == #results and 11 or 8)
  print("SFX:" .. sel_sfx .. "  O:PLAY  X:BGM", 8, 107, 10)
  print(music_on and "MUSIC: ON  (PAT 0)" or "MUSIC: OFF", 8, 115, music_on and 11 or 13)
end
__gfx__
00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
__sfx__
00080000183501c3501f3502435028350243401f33018320000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0006000024260202611c2511824114231102210c21500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00040000106750c665086550463502615000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00100000180501c0501f050240501f0501c050180501f0501a0501e0502105026050210501e0501a05021050180501c0501f0502405028050240501f0501c050180501f05024050280502b05028050240501f050
001000000c3400c30013340133000c3400c30013340133000e3400e30015340153000e3400e30015340153000c3400c3001334013300103401030017340173000c3400c300133401330018340183001334013300
__music__
03 03044243
