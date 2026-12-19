pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
function _init()
 for x=0,7 do
  for y=0,7 do
   sset(8+x,y,(x+y)%4==0 and 0 or 8+x%4)
  end
 end
 mset(0,0,1)
 fset(1,0,true)
end

function _draw()
 cls(1)
 for c=0,15 do
  rectfill(8*c,0,8*c+7,7,c)
 end
 pal(8,14)
 palt(9,true)
 spr(1,4,12)
 spr(1,16,12,1,1,true,true)
 sspr(8,0,8,8,28,12,16,12,true)
 map(0,0,48,12,1,1,1)
 pal()
 palt()

 clip(4,32,36,25)
 camera(3,2)
 rectfill(0,32,13,44,6)
 line(0,34,42,58,10)
 circ(28,46,10,11)
 clip()
 camera()
 circfill(54,43,6,12)
 oval(65,34,85,55,5)
 ovalfill(89,34,108,55,4)

 fillp(0xa5a5)
 rectfill(4,64,30,80,0x8a)
 fillp(0x5a5a.8)
 circfill(43,72,9,0x3b)
 fillp()
 print("pico-8",59,67,7)
 print("abc 123!?",59,76,6)
 print("\\142",59,85,11)
 pal(12,129,1)
end
