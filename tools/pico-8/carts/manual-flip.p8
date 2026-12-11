pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- DarkPlaces: cl_cmd p8_bench 39 "1 1 0 1"
local frame=0
local started=t()
local present=flip

local function paint()
 assert(btn(0)==(frame!=2),"button sample")
 local edge=frame==0 or frame==3 or (frame>=18 and (frame-18)%4==0)
 assert(btnp(0)==edge,"button edge/repeat")
 assert(abs(t()-started-frame/30)<0.001,"manual frame clock")
 cls(frame%8+1)
 frame+=1
end

::again::
paint()
flip()
assert(t()>0,"top-level flip did not wait")
if frame<2 then goto again end

local view={}
function view:draw_frame(allocations)
 local before=t()
 local saved={frame}
 paint()
 -- Keep locals live while enough dead tables accumulate to trigger GC.
 for i=1,allocations or 600 do local garbage={i} end
 present()
 assert(t()>before and saved[1]==frame-1,"nested resume")
 return saved
end

while frame<35 do
 local prior,result={frame},view:draw_frame(frame==2 and 4300 or 600)
 assert(prior[1]==frame-1 and result[1]==prior[1],"local initializer resume")
end

local result={}
for value in all({1,2}) do
 result[{value}]=view:draw_frame(4300)
 local matched=false
 for key,saved in pairs(result) do
  if key[1]==value then matched=saved[1]==frame-1 end
 end
 assert(matched,"indexed assignment resume")
end

repeat
 view:draw_frame()
until frame==38

printh("manual-flip passed 38 resumes")
cls(11)
flip()
