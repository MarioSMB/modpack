pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- Copy both fixtures into data/p8. Load this one, then use
-- cl_cmd p8_bench 8 "0 1 0 8 0 2 0 0".
local param=stat(6)
assert(stat(100)==nil,"unexpected breadcrumb in a")

if param=="" then
 assert(not load("p8-dispatch-missing"),"missing cart loaded")
 assert(not load("../p8/p8-dispatch-b.p8"),"path accepted")
 assert(not load("#p8-dispatch-missing"),"missing bbs id accepted")
 assert(not load("@clip"),"clipboard accepted")
 assert(stat(6)=="" and stat(100)==nil,"failed load changed status")
 poke(0x4300,42)
 poke(0x8000,99)
 run("ready")
 assert(false,"run returned to old top-level code")
end

local ticks=0
function _init()
 assert((peek(0x4300)==42 or peek(0x4300)==23) and peek(0x8000)==99,"restart dropped warm ram")
 assert(param=="ready" or param=="bare","unexpected parameter in a")
 printh("dispatch-a "..param.." ram="..peek(0x4300))
end

function _update()
 ticks+=1
 if param=="ready" and ticks>=2 and btn(0) then
  local co=cocreate(function()
   load("p8-dispatch-b.P8","back to a","from a"..chr(0))
   assert(false,"load returned to old coroutine")
  end)
  coresume(co)
  assert(false,"load returned to old update")
 end
end
