pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
function _init()
 assert(sin(0x0.0001)==0 and sin(0x0.0002)==-0x0.0019)
 assert(cos(0x0.4002)==-0x0.0019 and cos(0x0.c002)==0x0.0019)
 assert(sin(0x7fff.0002)==-0x0.0019 and cos(0x7000.4002)==-0x0.0019)
 assert(sin(0x8000.c000)==1 and cos(0xffff.ffff)==1)
 printh("trig golden vectors passed")
end
