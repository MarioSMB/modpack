pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- DarkPlaces: cl_cmd p8_bench 7
local count=0

local function present(color,rate)
 local before=time()
 cls(color)
 flip()
 assert(abs(time()-before-1/rate)<0.0001,"callback frame clock")
end

function _init()
 present(1,30)
 local before=time()
 for i=1,10000 do count+=1 end
 assert(count==10000 and time()==before,"init work budget advanced a frame")
 present(2,30)
end

function _update60()
 assert(count==10000,"update before init finished")
 present(3,60)
 count+=1
 _update60=nil
end

function _draw()
 if count==10001 then
  present(4,60)
  count+=1
 end
end

function _update()
 assert(count==10002,"update started before draw resumed")
 present(5,30)
 cls(11)
 printh("callback flips passed")
end
