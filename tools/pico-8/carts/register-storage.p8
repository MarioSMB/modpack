pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
function _init()
 local existing=cartdata("register_storage_test")
 local keep=0x7abc.1235
 if existing then assert(dget(63)==keep) end
 dset(63,0x7abc.1234)
 assert(peek4(0x5efc)==0x7abc.1234)
 poke(0x5efc,0x35)
 assert(dget(63)==keep)
 poke(0x4300,88)
 cls(2)
 camera(17,19)
 clip(60,60,2,2)
 fillp(0x5555)
 pal(2,132,1)
 poke(0x5f5e,0)
 cursor(7,91)
 reset()
 assert(peek(0x5f24)==7 and peek(0x5f26)==7 and peek(0x5f27)==91)
 assert(peek4(0x5f44)!=0 or peek4(0x5f48)!=0)
 assert(peek(0x5f12)==2 and peek(0x5f5e)==255)
 assert(pget(0,0)==2 and peek(0x4300)==88 and dget(63)==keep)
 pset(1,1)
 assert(pget(1,1)==6)
 printh("register-storage:ok existing="..tostr(existing))
end
