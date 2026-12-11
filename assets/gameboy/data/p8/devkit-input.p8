pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
local flags,off=1,0
local x,y,buttons,edges,wheel,dx,dy=0,0,0,0,0,0,0
local text={}
local last_wheel,last_dx,last_dy=0,0,0

function _init()
 poke(0x5f2d,flags)
 -- Keep the middle button available to the test on native PICO-8.
 poke(0x5f30,1)
end

function _update60()
 x,y,buttons=stat(32),stat(33),stat(34)
 edges=btnp()
 wheel,dx,dy=stat(36),stat(38),stat(39)
 if wheel!=0 then last_wheel=wheel end
 if dx!=0 or dy!=0 then last_dx,last_dy=dx,dy end
 while stat(30) do
  local key=stat(31)
  add(text,tostr(ord(key)))
  if #text>6 then deli(text,1) end
  if key=="m" then flags=bxor(flags,2) end
  if key=="l" then flags=bxor(flags,4) end
  if key=="d" then off=120 end
  if key=="i" then
   printh("devkit "..x..","..y.." buttons="..buttons.." btn="..btn())
  end
 end
 if off>0 then off-=1 end
 poke(0x5f2d,off>0 and 0 or flags)
end

function _draw()
 cls(1)
 rect(0,0,127,127,5)
 line(x-4,y,x+4,y,8+buttons)
 line(x,y-4,x,y+4,8+buttons)
 rectfill(1,1,126,51,1)
 rectfill(1,111,126,126,1)
 print("devkit input  flags:"..peek(0x5f2d),3,3,12)
 print("lcd x:"..x.." y:"..y,3,11,7)
 print("mouse:"..buttons.." btn:"..btn().." edge:"..edges,3,19,7)
 print("wheel:"..last_wheel,3,27,7)
 print("dx:"..last_dx.." dy:"..last_dy,3,35,7)
 print("keys:",3,43,11)
 for i=1,#text do print(text[i],24+(i-1)*17,43,11) end
 print("m map   l lock   d off 2s",3,114,6)
 print("i log position",3,121,6)
end
