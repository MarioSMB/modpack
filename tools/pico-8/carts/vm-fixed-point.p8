pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
local caption = [[
  __gfx__
__caption-v1__
]]

local function arithmetic()
  -- BigInt oracle over signed 16.16 operands, in order
  -- a, b, a+b, a-b, (a*b)>>16, trunc((a<<16)/b) with saturation,
  -- the integer part of that quotient, and a modulo abs(b).
  local vectors = {
    {0x7fff.0000, 0x0001.0001, 0x8000.0001, 0x7ffd.ffff, 0x7fff.7fff, 0x7ffe.8001, 0x7ffe.0000, 0x0000.8002},
    {0x8000.0000, 0x0000.0001, 0x8000.0001, 0x7fff.ffff, 0xffff.8000, 0x8000.0001, 0x8000.0000, 0x0000.0000},
    {0x0001.0001, 0x0001.0000, 0x0002.0001, 0x0000.0001, 0x0001.0001, 0x0001.0001, 0x0001.0000, 0x0000.0001},
    {0x5555.0001, 0x5555.0000, 0xaaaa.0001, 0x0000.0001, 0x8e39.5555, 0x0001.0000, 0x0001.0000, 0x0000.0001},
    {0x00ff.ffff, 0x0000.0002, 0x0100.0001, 0x00ff.fffd, 0x0000.01ff, 0x7fff.ffff, 0x7fff.0000, 0x0000.0001},
    {0x0100.0000, 0x0000.0001, 0x0100.0001, 0x00ff.ffff, 0x0000.0100, 0x7fff.ffff, 0x7fff.0000, 0x0000.0000},
    {0x7fff.ffff, 0xffff.0000, 0x7ffe.ffff, 0x8000.ffff, 0x8000.0001, 0x8000.0001, 0x8000.0000, 0x0000.ffff},
    {0x8000.0000, 0xffff.0000, 0x7fff.0000, 0x8001.0000, 0x8000.0000, 0x7fff.ffff, 0x7fff.0000, 0x0000.0000},
    {0x8000.0000, 0x0001.0000, 0x8001.0000, 0x7fff.0000, 0x8000.0000, 0x8000.0000, 0x8000.0000, 0x0000.0000},
    {0x8000.0000, 0x8000.0000, 0x0000.0000, 0x0000.0000, 0x0000.0000, 0x0001.0000, 0x0001.0000, 0x0000.0000},
    {0xffff.ffff, 0x8000.0000, 0x7fff.ffff, 0x7fff.ffff, 0x0000.8000, 0x0000.0000, 0x0000.0000, 0x7fff.ffff},
    {0x7fff.ffff, 0x8000.0000, 0xffff.ffff, 0xffff.ffff, 0x0000.8000, 0xffff.0001, 0xffff.0000, 0x7fff.ffff},
    {0x0000.0001, 0x8000.0000, 0x8000.0001, 0x8000.0001, 0xffff.8000, 0x0000.0000, 0x0000.0000, 0x0000.0001},
    {0x0001.0000, 0x0003.0000, 0x0004.0000, 0xfffe.0000, 0x0003.0000, 0x0000.5555, 0x0000.0000, 0x0001.0000},
    {0xffff.0000, 0x0003.0000, 0x0002.0000, 0xfffc.0000, 0xfffd.0000, 0xffff.aaab, 0xffff.0000, 0x0002.0000},
    {0x0001.0000, 0xfffd.0000, 0xfffe.0000, 0x0004.0000, 0xfffd.0000, 0xffff.aaab, 0xffff.0000, 0x0001.0000},
    {0x0000.0001, 0x0000.8000, 0x0000.8001, 0xffff.8001, 0x0000.0000, 0x0000.0002, 0x0000.0000, 0x0000.0001},
    {0xffff.ffff, 0x0000.8000, 0x0000.7fff, 0xffff.7fff, 0xffff.ffff, 0xffff.fffe, 0xffff.0000, 0x0000.7fff},
    {0x0000.0001, 0x0001.7777, 0x0001.7778, 0xfffe.888a, 0x0000.0001, 0x0000.0000, 0x0000.0000, 0x0000.0001},
    {0xffff.ffff, 0x0001.7777, 0x0001.7776, 0xfffe.8888, 0xffff.fffe, 0x0000.0000, 0x0000.0000, 0x0001.7776},
    {0x7fff.ffff, 0x0000.0001, 0x8000.0000, 0x7fff.fffe, 0x0000.7fff, 0x7fff.ffff, 0x7fff.0000, 0x0000.0000},
    {0x7fff.ffff, 0x0000.ffff, 0x8000.fffe, 0x7fff.0000, 0x7fff.7fff, 0x7fff.ffff, 0x7fff.0000, 0x0000.7fff},
    {0xdead.beef, 0x1234.5678, 0xf0e2.1567, 0xcc79.6877, 0x6776.5621, 0xfffe.2b6c, 0xfffe.0000, 0x0316.6bdf},
    {0x0000.ffff, 0x0000.ffff, 0x0001.fffe, 0x0000.0000, 0x0000.fffe, 0x0001.0000, 0x0001.0000, 0x0000.0000},
    {0x1234.5678, 0x0001.2345, 0x1235.79bd, 0x1233.3333, 0x14b6.6665, 0x1000.05af, 0x1000.0000, 0x0000.0678},
    {0x8765.4321, 0x0000.0000, 0x8765.4321, 0x8765.4321, 0x0000.0000, 0x8000.0001, 0x8000.0000, 0x0000.0000},
    {0x8765.4321, 0x0000.00ff, 0x8765.4420, 0x8765.4222, 0xff87.dddd, 0x8000.0001, 0x8000.0000, 0x0000.0050},
    {0x0000.0000, 0x0000.0000, 0x0000.0000, 0x0000.0000, 0x0000.0000, 0x7fff.ffff, 0x7fff.0000, 0x0000.0000},
    {0x6161.0000, 0x02a1.0000, 0x6402.0000, 0x5ec0.0000, 0x0001.0000, 0x0025.0aa6, 0x0025.0000, 0x001c.0000},
    {0x8000.0001, 0x7fff.fffe, 0xffff.ffff, 0x0000.0003, 0x0001.7fff, 0xffff.0000, 0xffff.0000, 0x7fff.fffd},
    {0x000b.ffff, 0xfffd.8001, 0x0009.8000, 0x000e.7ffe, 0xffe2.000e, 0xfffb.3332, 0xfffb.0000, 0x0002.0003},
    {0xfffe.ffff, 0x0001.0002, 0x0000.0001, 0xfffd.fffd, 0xfffe.fffc, 0xffff.0001, 0xffff.0000, 0x0000.0001},
    {0x00fe.fefe, 0xfeff.ffef, 0xfffe.feed, 0x01fe.ff0f, 0x0100.f111, 0xffff.0102, 0xffff.0000, 0x00fe.fefe},
    {0x1234.5678, 0x0002.0000, 0x1236.5678, 0x1232.5678, 0x2468.acf0, 0x091a.2b3c, 0x091a.0000, 0x0000.5678},
  }
  for i = 1, #vectors do
    local v = vectors[i]
    local a, b = v[1], v[2]
    assert(a+b == v[3], "add "..i)
    assert(a-b == v[4], "subtract "..i)
    assert(a*b == v[5], "multiply "..i)
    assert(a/b == v[6], "divide "..i)
    assert(a\b == v[7], "integer divide "..i)
    assert(a%b == v[8], "modulo "..i)
  end

  local tick = 0x0.0001
  assert((32767+tick)-32767 == tick, "unboxed cancellation")
  assert((32767+0x1.0001)+32768 == tick, "unboxed overflow")
  local a = 32767
  a += tick
  assert(a == 0x7fff.0001, "local compound add")
  a -= 32767
  assert(a == tick, "local compound subtract")
  local t = {n=32767}
  t.n += 0x1.0001
  assert(t.n == 0x8000.0001, "indexed compound add")
  t.n *= 0.5
  assert(t.n == 0xc000.0000, "indexed compound multiply")
  for i = 1, 2 do
    numeric_global = -32768
    numeric_global -= 0x0.0001
    assert(numeric_global == 0x7fff.ffff, "cached global compound subtract")
  end
  assert("0x5555.0001"-0x5555 == tick, "coerced string")
  assert(32767.99999 == 0x7fff.ffff, "decimal literal at signed limit")
  assert(-32767.99999 == 0x8000.0001, "negative decimal literal")
  assert(21845.0000152587890625-21845 == tick, "decimal literal low bit")
  assert(65536.000018 == tick, "overflowing decimal literal")
  assert(.1 == 0x0.1999 and -.1 == 0xffff.e667, "decimal truncation")
  assert(0x0.00018 == tick and -0x0.00018 == -tick, "hex truncation")
  assert(tonum("-.00001") == 0, "conversion truncation")

  local i = 0
  for x = 0x100.0000, 0x100.0003, tick do
    assert(x-256 == i, "numeric-for fraction")
    i += tick
  end
  assert(i == 0x0.0004, "numeric-for count")
  for x = 0x7fff.fff0, 0x7fff.fff2, tick do
    assert(x-0x7fff.fff0 == i-0x0.0004, "numeric-for upper range")
    i += tick
  end
  for x = 0x8000.0002, 0x8000.0000, -tick do
    assert(x-0x8000.0000 == 0x0.0009-i, "descending numeric-for")
    i += tick
  end
  assert(i == 0x0.000a, "numeric-for endpoint count")
  local count = 0
  for x = 0x7fff.fffe, 0x7fff.ffff, tick do
    assert(x == 0x7fff.fffe, "numeric-for maximum sentinel")
    count += 1
  end
  assert(count == 1, "numeric-for at signed maximum")
end

function _init()
  assert(caption == "  __gfx__\n__caption-v1__\n", "section markers")

  -- Like the packed fill patterns used by goat.p8, with meaningful low bits.
  local pattern = 0x5555.0001
  local particle = {}
  particle.pattern = 0b0101010101010101.0000000000000001
  assert(particle.pattern == pattern, "hex and binary literals")
  assert(tostr(0x5555.0001, 1) == "0x5555.0001", "literal argument")
  assert(band(particle.pattern, 0x0.ffff) == 0x0.0001, "mask bits")
  assert(flr(0x7fff.ffff) == 32767, "positive fixed-point limit")

  local below = 0x5555.0000
  assert(pattern > below and below < pattern and not rawequal(pattern, below), "exact comparisons")
  assert(tostr(-(pattern), 1) == "0xaaaa.ffff", "unary minus")
  assert(tostr(-0x5555.0001, 1) == "0xaaaa.ffff", "negative literal")
  assert(pattern - below == 0x0.0001, "subtract packed values")
  below += 0x5555.0001
  assert(tostr(below, 1) == "0xaaaa.0001", "compound assignment")
  assert(tostr(tonum(tonum("0x5555.0001")), 1) == "0x5555.0001", "numeric conversion")
  assert(split("0x5555.0001")[1] == pattern, "split conversion")
  arithmetic()
  printh("vm-fixed-point:ok")
end
__label__
11111111
