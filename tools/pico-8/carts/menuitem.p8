pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- stage in data/p8 and load "menuitem".
-- wait for "menuitem gc ready", then use the game boy menu.
-- tuning: left/right report 1/2, relabel, and leave the menu open.
-- confirm reports 112 and keeps it open. confirm only ignores left/right
-- and closes on select. arrows only ignores select.
-- remove me removes itself. tuning creates an extra row at slot 5.
-- restart the cart to bring back slot 4 and clear slot 5.
-- switch carts to clear this cart's entries.

local frames, level, message=0,0,"wait for gc ready"

local function report(name,buttons)
 message=name.." "..buttons
 printh("menuitem "..message)
end

function _init()
 local calls=0
 menuitem(6,"invalid",function() assert(false,"bad menu index") end)
 menuitem(0x3102,"discard",function() assert(false,"old callback") end)
 menuitem(0x0302,"confirm only",function(buttons)
  assert(buttons==112,"confirm mask")
  report("confirm",buttons)
 end)
 menuitem(0x7003,"arrows only",function(buttons)
  assert(buttons==1 or buttons==2,"arrows mask")
  report("arrows",buttons)
  return false
 end)
 menuitem(4,"remove me",function(buttons)
  report("removed",buttons)
  menuitem(nil)
  return true
 end)
 local label="tuning: "..level
 menuitem(1,label,function(buttons)
  calls+=1
  if buttons&1!=0 then level-=1 end
  if buttons&2!=0 then level+=1 end
  assert(buttons==1 or buttons==2 or buttons==112,"tuning mask")
  menuitem(nil,"tuning: "..level)
  menuitem(5,"extra action",function(mask)
   report("extra",mask)
  end)
  report("tuning "..calls,buttons)
  return true
 end)
 -- A register reset keeps active Lua state and its menu.
 reset()
 printh("menuitem initialized")
end

function _update()
 frames+=1
 if frames<=120 then
  for i=1,48 do
   local garbage={i,"temporary "..i}
  end
  if frames==120 then
   message="gc ready"
   printh("menuitem gc ready")
  end
 end
end

function _draw()
 cls(1)
 print("menuitem fixture",6,6,7)
 print("level: "..level,6,22,7)
 print(message,6,34,11)
end
