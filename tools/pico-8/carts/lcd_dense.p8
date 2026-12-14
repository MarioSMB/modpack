pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- Stress the Game Boy LCD with 12,288 non-background rectangles.
-- Even rows alternate 1,2. Odd rows alternate 3,4.
-- The display palette changes colour 4 to extended colour 136.
function _init()
 pal(4,136,1)
 for y=0,127 do
  memset(0x6000+y*64,y%2==0 and 0x21 or 0x43,64)
 end
end
