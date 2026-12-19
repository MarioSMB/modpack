pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- Loading this fixture directly also tests an unlabelled bare-name load
-- with cl_cmd p8_bench 3 "0 4 0".
local param=stat(6)
local ticks=0
function _init()
 if param=="from a"..chr(0) then
  assert(stat(100)=="back to a","missing breadcrumb in b")
  assert(not load("p8-dispatch-missing"),"missing cart loaded")
  assert(stat(6)==param and stat(100)=="back to a","failed load changed status")
  printh("dispatch-b loaded")
  poke(0x4300,23)
  run("restarted")
  assert(false,"run returned to old init")
 elseif param=="restarted" then
  assert(peek(0x4300)==23 and peek(0x8000)==99,"restart dropped warm ram")
  assert(stat(100)=="back to a","restart dropped breadcrumb")
  printh("dispatch-b restarted")
 else
  assert(param=="" and stat(100)==nil,"direct load kept prior status")
  printh("dispatch-b direct")
 end
end

function _update()
 ticks+=1
 if param=="restarted" and ticks>=2 and btn(3) then
  printh("dispatch-b run without parameter")
  run()
  assert(false,"run returned to old update")
 elseif param=="restarted" and btn(1) then
  extcmd("go_back")
  assert(false,"go_back returned to old update")
 elseif param=="" and btn(2) then
  load("p8-dispatch-a",nil,"bare")
  assert(false,"bare-name load returned to old update")
 end
end
