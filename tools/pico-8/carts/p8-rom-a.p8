pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- Run normally with a fresh profile to write the persistent data.
-- Bench with mask 1 to write different data and transfer to p8-rom-b.
function _update()
 if done then return end
 done=true
 local bench=btn(0)
 local patch=bench and 0xef or 0xab

 assert(reload(0x4300,0,2,"P8-ROM-B.P8")==2,"peer graphics")
 local base=peek(0x4300)
 assert(base==0x21 or (not bench and base==0xab),"peer base")
 assert(peek(0x4301)==0x43,"peer adjacent byte")
 assert(reload(0x4300,0x2000,1,"p8-rom-b")==1 and peek(0x4300)==0x5e,"peer map")
 assert(reload(0x4300,0x3000,1,"p8-rom-b")==1 and peek(0x4300)==0x81,"peer flags")
 assert(reload(0x4300,0x3100,4,"p8-rom-b")==4 and peek(0x4300)==0x81 and peek(0x4303)==0x44,"peer music")
 assert(reload(0x4300,0x3200,2,"p8-rom-b")==2 and peek(0x4300)==0xd9 and peek(0x4301)==0x08,"peer sound")

 poke(0x8000,patch)
 assert(cstore(0,0x8000,1,"p8-rom-b.p8")==1,"peer store")
 assert(reload(0x4300,0,2,"p8-rom-b")==2 and peek(0x4300)==patch and peek(0x4301)==0x43,"peer overlay")
 assert(peek(0)==0x65 or peek(0)==0x55,"peer store changed current cart")

 assert(cstore(63,0x8000,1,"room patch.p8")==1,"virtual store")
 poke(0x8001,0x5a,0x6b)
 assert(cstore(64,0x8001,2,"ROOM PATCH")==2,"virtual partial store")
 assert(reload(0xfffe,63,3,"room patch.p8")==3,"virtual reload")
 assert(peek(0xfffe)==patch and peek(0xffff)==0x5a and peek(0)==0x6b,"RAM wraps")
 assert(reload(0x4300,62,1,"room patch")==1 and peek(0x4300)==0,"virtual default")
 assert(reload(0x4300,0,1,"missing rom fixture.p8")==0,"missing ROM")
 assert(cstore(0,0,1,"../escape.p8")==0,"unsafe store")
 assert(reload(0,0,1,"#remote")==0,"BBS reload")
 assert(cstore(0,0,1,"foo"..chr(0).."bar")==0,"binary filename")

 poke(0x4300,patch,0x55)
 assert(cstore(0x42ff,0x4300,2)==2,"protected store count")
 assert(reload(0x4310,0x42ff,2)==2 and peek(0x4310)==patch and peek(0x4311)==0,"protected ROM")
 assert(cstore(0xffff,0x4300,2)==2,"ROM wraps on store")
 assert(reload(0x4310,0xffff,2)==2 and peek(0x4310)==0 and peek(0x4311)==0x55,"ROM wraps on reload")
 assert(reload()==0x4300 and peek(0)==0x55,"current reload")
 poke(1,patch)
 assert(cstore()==0x4300,"current full store")
 poke(1,0)
 assert(reload(1)==0x4300 and peek(1)==patch,"current default source")

 cls(11)
 printh("rom writer ok "..tostr(patch))
 if bench then load("p8-rom-b.p8") end
end
__gfx__
5678
