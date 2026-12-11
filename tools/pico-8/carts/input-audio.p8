pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- Run 48 frames with button 0 held. Green means every assertion passed.
local frame=0
local failures=0
local function check(id,ok)
 if not ok then
  failures+=1
  printh("failed "..id.." at "..frame)
 end
end
function _init()
 -- One fast two-note loop, defined entirely in cartridge RAM.
 poke(0x3241,1,0,2)
 sfx(0,0)
 sfx(0,1)
 sfx(1,2)
 sfx(0,-2)
 check("stop by sound",stat(46)==-1 and stat(47)==-1 and stat(48)==1)
 sfx(-1)
 sfx(0,0)
 sfx(0,1)
end
function _update60()
 frame+=1
 check("repeat",btnp(0)==(frame==1 or frame==31 or frame==39 or frame==47))
 if frame==3 then sfx(-2,0) end
 if frame==24 then
  check("release one",stat(46)==-1 and stat(47)==0 and stat(17)==0)
  sfx(-2)
 end
 if frame==48 then
  check("release all",stat(47)==-1)
  printh("input-audio failures="..failures)
 end
end
function _draw()
 cls(failures==0 and 11 or 8)
end
