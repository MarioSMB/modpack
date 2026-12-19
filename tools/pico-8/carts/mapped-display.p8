pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
function _init()
 assert(stat(3)==0 and not _map_display(2))
 poke(0x5f36,1)
 for i=0,3 do
  assert(_map_display(i) and stat(3)==i)
  cls(i+1)
 end
 for i=3,0,-1 do
  _map_display(i)
  assert(pget(0,0)==i+1 and peek(0x6000)==(i+1)*17)
 end
 _map_display(2)
 reset()
 assert(stat(3)==2 and pget(0,0)==3 and not _map_display(2))
 assert(_map_display(-1) and stat(3)==0)
 cls(8)
 poke(0x5f36,1)
 assert(_map_display(9) and stat(3)==3)
 cls(11)
 printh("mapped display passed")
end
function _draw()
 -- The host maps display zero for _draw. Selecting a scratch display still
 -- leaves the single physical LCD red.
 assert(stat(3)==0 and pget(0,0)==8)
 assert(_map_display(3) and pget(0,0)==11)
end
__gfx__
00
