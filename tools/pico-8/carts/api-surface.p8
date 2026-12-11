pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- Probe the runtime bindings and console commands by name without calling them.
function _init()
 local names=[[_map_display abs add all assert atan2 band bnot bor btn btnp bxor camera cartdata cd ceil
chr circ circfill clip cls cocreate color coresume cos costatus count cstore cursor del
deli dget dir dset error extcmd fget fillp flip flr folder foreach fset getmetatable help
info ipairs line load ls lshr map mapdraw max memcpy memset menuitem mget mid min mkdir
mset music next ord oval ovalfill pack pairs pal palt pcall peek peek2 peek4 pget poke
poke2 poke4 print printh pset rawequal rawget rawlen rawset reboot rect rectfill reload
reset resume rnd rotl rotr rrect rrectfill run save select serial setmetatable sfx sget
sgn shl shr sin split splore spr sqrt srand sset sspr stat stop sub t time tline tonum
tostr type unpack xpcall yield]]
 for row in all(split(names,"\n",false)) do
  for name in all(split(row," ",false)) do
   printh("api "..name.." "..type(_ENV[name]))
  end
 end
end
