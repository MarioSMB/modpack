pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- Compare frames 1 through 4 with PICO-8 0.2.7 Education Edition.
local frame=0

local function radii()
 cls()
 for r=0,7 do
  local x=r*16
  rrect(x,0,16,16,r,7)
  rrectfill(x,16,16,16,r,8)
  rrect(x,32,15,16,r+9,10)
  rrectfill(x,48,16,15,r+9,11)
  rrect(x,64,r+1,r+2,15,12)
  rrectfill(x,80,r+2,r+1,15,13)
 end
 rrectfill(0.75,96.75,4.75,4.75,1.75,8)
 rrectfill(16,96,5,5,-2,9)
 rrectfill(32,96,0,5,0,10)
 rrect(48,96,-2,5,0,11)
 rrectfill(64,96,5,0,0,12)
 rrect(80,96,5,-2,0,13)
 rrectfill(96,96,5,5,nil,14)
 color(15)
 rrect(112,96,5,5)
 rrectfill(0,112,0,0,0,12)
 pset(8,112)
 rrect(16,112,0,0,0,13)
 pset(24,112)
 assert(pget(32,0)==0 and pget(34,0)==7 and pget(33,1)==7)
 assert(pget(32,96)==0 and pget(31,96)==0 and pget(8,112)==12 and pget(24,112)==13)
 assert(pget(4,97)==0 and pget(3,97)==8 and pget(112,96)==15)
end

local function clipped()
 cls(1)
 clip(3,5,108,105)
 camera(10,-8)
 fillp(0x33cc)
 pal(8,14)
 rrectfill(-13,-13,68,41,14,0x98)
 rrect(47,-3,64,43,17,0xa8)
 fillp(0xa5a5.8)
 rrectfill(60,49,68,60,23,0x87)
 rrect(-10,33,71,67,27,0xe9)
 camera()
 clip()
 pal()
 fillp()
 camera(-32768,0)
 rrectfill(32767,113,20,5,3,8)
 camera()
 assert(pget(1,15)==1 and pget(111,15)==1)
 assert(pget(0,113)==8 and pget(18,115)==8 and pget(19,115)==1)
end

local function packed_patterns()
 cls(1)
 clip(2,2,54,44)
 poke(0x5f34,3)
 rrectfill(-4,0,49,43,14,0x18a8.33cc)
 rrect(62,0,50,50,17,0x1897.a5a5)
 clip(62,2,62,53)
 rrect(62,0,50,50,17,0x1997.a5a5)
 clip(2,62,54,55)
 rrectfill(6,64,0,38,8,0x180c.0000)
 clip(62,62,62,55)
 pal(3,12)
 pal(12,0xe7,2)
 fillp(0xa5a5.2)
 rrectfill(66,64,54,48,22,3)
 poke(0x5f34,0)
 pal()
 fillp()
 clip()
 assert(pget(0,0)==1 and pget(3,64)==12 and pget(61,64)==1)
 assert(pget(90,90)==14 and pget(91,90)==7)
end

local function large_corners()
 cls()
 -- Place a rounding boundary of a much larger rectangle inside the clip.
 clip(6,3,112,110)
 rrectfill(-9566,-1456,32766,32766,16382,8)
 rrect(-9566,-1456,32766,32766,16382,7)
 clip()
end

function _update()
 frame=min(frame+1,4)
end

function _draw()
 if frame==1 then
  radii()
 elseif frame==2 then
  clipped()
 elseif frame==3 then
  packed_patterns()
 else
  large_corners()
 end
end
-- eof
