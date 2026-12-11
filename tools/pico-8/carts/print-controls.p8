pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- 13 presentations with player-zero masks 0 0 0 0 16 0 4.
local phase=0
local function near(a,b)
 return abs(a-b)<0.0001
end

local function intro()
 local before=t()
 local keep,x,y=7,print("\^d1\*2a\^2\^d0b",8,8,7)
 assert(keep==7 and x==nil and y==nil,"timed print result")
 assert(near(t()-before,4/30),"main print clock")
 assert(btn()==16 and btnp()==16,"buttons after main print")
end

cls(1)
intro()

function _init()
 local voice=0x3200+12*68
 local scratch=0x3200+63*68
 print("\a \ad \ae \af ",8,24,7)
 assert(peek2(scratch)==0x0a2e and peek(scratch+65)==16,"beep")
 assert(peek2(scratch-68)==0x0b66 and peek2(scratch-136)==0x0b68 and
        peek2(scratch-204)==0x0b69,"four inline voices")
 sfx(-1)
 print("\a12s4l13i2v3x5c1e-g.>a< ",8,24,7)
 assert(peek(voice+65)==4 and peek(voice+66)==1 and peek(voice+67)==3,"score header")
 assert(peek2(voice)==0x568c and peek2(voice+2)==0x568f and
        peek2(voice+4)==0x5693 and peek2(voice+6)==0 and peek2(voice+8)==0x5895,"score notes")
 sfx(-1)
 local x,y=print("\a12 ready",8,24,7)
 assert(x==28 and y==30 and peek2(voice)==0x568c,"existing sfx")
 local before=t()
 print("\^1")
 assert(near(t()-before,1/30),"init print clock")
end

local emit=print
function _update60()
 if phase!=0 then return end
 phase=1
 local before=t()
 local word="go"
 emit("\^d2"..word,8,40,10)
 assert(t()==before and phase==1,"update resumed with frozen clock")
 assert(btn()==0 and btnp()==0,"input frozen during update")
 phase=2
end

function _draw()
 if phase!=2 then return end
 phase=3
 local before=t()
 print("\^d1!\^2\^d0?",8,56,11)
 assert(phase==3 and t()==before,"draw resumed with frozen clock")
 assert(btn()==4 and btnp()==0,"live buttons during draw")
 pset(0,0,8)
 printh("print controls passed")
end
