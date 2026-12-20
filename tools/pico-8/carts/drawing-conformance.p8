pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- Pixel expectations captured from PICO-8 0.2.6.
local failures=0

local function check(name,ok)
 if not ok then failures+=1 end
 printh(name..": "..(ok and "ok" or "fail"))
end

local function pixels(x0,y,w)
 local s=""
 for x=x0,x0+w-1 do
  local color=pget(x,y)+1
  s..=sub("0123456789abcdef",color,color)
 end
 return s
end

local function primitives()
 cls(3)
 clip(20,20,4,4)
 check("pget_clip",pget(0,0)==0 and pget(20,20)==3)
 cls(1)
 pset(0,0,7)
 check("cls_resets_clip",pixels(0,0,2)=="71")
 clip(10,12,20,20)
 clip(50,60,4,4,true)
 check("clip_disjoint",peek(0x5f20)==30 and peek(0x5f21)==32
  and peek(0x5f22)==30 and peek(0x5f23)==32)

 cls()
 line(-1000,0,127,0,8)
 check("long_line",pget(0,0)==8 and pget(127,0)==8)
 line(3,7,0,13,7)
 line(0,13,3,7,7)
 check("reverse_line_ties",pixels(0,8,5)=="00070"
  and pixels(0,10,5)=="00700" and pixels(0,12,5)=="07000")
 line(8,5,19,23,7)
 check("line_fixed_slope",pget(13,14)==7 and pget(14,14)==0)
 cls()
 line(534,-956,-1104,2005,7)
 check("clipped_diagonal",pget(4,3)==7 and pget(3,3)==0)
 cls()
 line(10)
 line(1,15)
 check("line_anchor",pixels(0,15,4)=="0000"
  and peek(0x5f25)==10 and peek(0x5f3c)==1)
 line(4,15)
 check("line_continuation",pixels(0,15,5)=="0aaaa")

 cls()
 oval(0,0,11,7,7)
 ovalfill(0,10,8,14,8)
 circfill(20,10,4,9)
 check("oval_outline",pixels(0,0,12)=="000777777000"
  and pixels(0,1,12)=="077000000770"
  and pixels(0,7,12)=="000777777000")
 check("oval_and_circle_fill",pixels(0,10,9)=="008888800"
  and pixels(0,12,9)=="888888888" and pixels(17,6,7)=="0099900")
end

local function patterns()
 cls()
 camera(1,1)
 fillp(0x8000)
 pset(1,1,0x87)
 pset(2,1)
 camera()
 check("pset_fillp_screen_phase",pixels(0,0,2)=="87")
 poke(0x5f34,1)
 pset(4,0,0x1087.4000)
 pset(5,0)
 check("inline_fillp",pixels(4,0,2)=="78"
  and peek(0x5f32)==64 and peek(0x5f25)==0x87)

 fillp()
 cls()
 poke(0x5f34,2)
 clip(1,1,5,5)
 rectfill(2,2,4,4,0x1807)
 clip()
 check("invert_rect_clip",pixels(0,1,7)=="0777770"
  and pixels(0,2,7)=="0700070")
 cls()
 clip(1,1,5,5)
 circfill(3,3,1,0x1807)
 clip()
 check("invert_circle_clip",pixels(0,2,7)=="0770770"
  and pixels(0,3,7)=="0700070")
 poke(0x5f34,0)
end

local function sprites_and_map()
 cls()
 for j=0,7 do
  for i=0,7 do sset(8+i,j,i+1) end
 end
 sset(0,0,6)
 sset(16,0,9)
 sspr(8,0,5,1,0,0,3,1)
 sspr(8,0,5,1,5,1,-3,1)
 sspr(8,0,4,1,0,2,3,1)
 check("sspr_centered_samples",pixels(0,0,3)=="135"
  and pixels(2,1,3)=="531" and pixels(0,2,3)=="124")
 sset(126,0,8)
 sset(127,0,9)
 sspr(126,0,4,1,0,3,8,1,true)
 check("sspr_source_edge",pixels(0,3,8)=="99880000")

 mset(0,0,0) mset(1,0,1) mset(2,0,2)
 fset(1,1) fset(2,2)
 map(0,0,0,8,3,1,3)
 check("map_any_layer",pget(0,8)==0 and pget(8,8)==1 and pget(16,8)==9)
 poke(0x5f36,8)
 map(-1,0,0,16,2,1)
 check("map_tile_zero",pget(0,16)==6 and pget(8,16)==6)
 poke(0x5f36,0)

 pal(1,12)
 pal(12,0x87,2)
 pal(1,0x97,2)
 fillp(0x8000.4)
 spr(1,0,24)
 sspr(8,0,8,1,0,32)
 map(1,0,0,40,1,1)
 tline(0,48,1,48,1,0,0,0)
 check("sprite_fillp",pixels(0,24,4)=="8234"
  and pixels(0,32,4)=="8234" and pixels(0,40,4)=="8234"
  and pixels(0,48,2)=="97")
 fillp(0x8000.2)
 pset(0,52,1)
 pset(1,52)
 check("shape_secondary_palette",pixels(0,52,2)=="87" and fillp()==0x8000)
 pal()
end

local function textured_lines()
 cls()
 mset(0,0,1) mset(1,0,1) mset(2,0,1)
 tline(-5,-1,8,3,0,0)
 check("tline_clip_keeps_phase",pixels(0,1,4)=="6781"
  and pixels(4,2,3)=="234" and pixels(7,3,2)=="56")
 tline(-1001,4,8,4,0,0,0,0)
 check("long_tline",pixels(0,4,10)=="1111111110")
 tline(16)
 tline(0,8,7,8,1,0,1,0)
 check("tline_pixel_precision",pixels(0,8,8)=="23456781")
 tline(13)
 poke(0x5f38,3)
 tline(0,12,8,12,0,0,0.5,0)
 check("tline_bitmask",pixels(0,12,9)=="151515151")
 poke(0x5f38,0)
 tline(0,16,2,16,0,0,1,0,3)
 check("tline_any_layer",pixels(0,16,3)=="111")
 poke(0x5f38,1,1)
 tline(9,20,0,20,0,0,-0.0625,0)
 check("tline_reverse_half_step",pixels(0,20,10)=="4556677881")
 for j=0,7 do sset(8,j,j+1) end
 tline(119,21,130,21,0,0,0,-0.125)
 check("tline_wrap_y_clip_right",pixels(119,21,9)=="187654321")
 poke(0x5f38,0,0)
end

local function palette_arguments()
 pal(14,12,1)
 check("palette_reset_arity",select("#",pal(0))==0 and peek(0x5f1e)==12)
 local previous=pal(14,nil,1)
 check("palette_nil_color",previous==12 and peek(0x5f1e)==0)
 previous=pal(nil,7,1)
 check("palette_nil_index",previous==0 and peek(0x5f10)==7 and peek(0x5f1e)==0)
 pal(nil)
 check("palette_nil_reset",peek(0x5f10)==0 and peek(0x5f1e)==14)
end

function _init()
 primitives()
 patterns()
 sprites_and_map()
 textured_lines()
 palette_arguments()
 printh("drawing failures: "..failures)
end
