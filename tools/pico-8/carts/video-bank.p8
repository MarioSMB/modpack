pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
function _draw()
 -- Leave a distinct picture in the ordinary display bank.
 poke(0x5f55,0x60)
 cls(2)
 -- Draw into an extended 8 KiB bank. The physical display stays colour 2.
 poke(0x5f55,0xa0)
 cls(8)
 poke(0x6000,0x31)
 poke(0xbfff,0x46)
 pal(8,136,1)
end
