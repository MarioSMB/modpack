pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- On a fresh profile this reports 33,0. After a normal run of p8-rom-a
-- it reports 171,171. Its benchmark transfer reports 239,239.
function _init()
 local gfx=peek(0)
 from_bench=gfx==0xef
 local n=reload(0x4300,63,1,"room patch.p8")
 assert(reload(0x4301,0,1,"p8-rom-a.p8")==1,"writer ROM")
 assert(peek(0x4301)==0x65 or peek(0x4301)==0x55,"writer current store")
 assert(peek(1)==0x43,"untouched data")
 cls(11)
 printh("rom reader "..tostr(gfx)..","..tostr(n==1 and peek(0x4300) or 0))
end

function _update()
 if from_bench and t()>0.2 then
  assert(cstore(0,0,1,"rom bench continuation.p8")==1,"resumed benchmark store")
  assert(reload(0x4300,0,1,"rom bench continuation.p8")==1 and peek(0x4300)==0xef,"resumed benchmark reload")
  from_bench=false
  printh("rom benchmark VM resumed")
 end
end
__gfx__
1234
__gff__
8
1
__map__
5e
__sfx__
0010010219340
__music__
01 01424344
