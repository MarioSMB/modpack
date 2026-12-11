pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
local frame,segment=0,0
local function note(id,key,wave,mode)
 local a=0x3200+id*68
 poke2(a,key+((wave&7)<<6)+(7<<9)+((wave&8)<<12))
 poke(a+64,mode,32,0,1)
end
local function wave(id,shape)
 local a=0x3200+id*68
 for i=0,63 do
  poke(a+i,flr(95*shape(i/64))&255)
 end
 poke(a+66,128)
end
local function shaped(t)
 return 0.7*cos(t+0.125)+0.25*cos(t*3-0.125)+0.2*cos(t*9)
end
local function edited(t)
 return 0.45*cos(t*2)+0.5*cos(t*5+0.125)
end
local function play(label,id)
 printh("audio-waveforms "..label)
 sfx(id,0)
end
function _init()
 poke(0x3241,1)
end
function _update60()
 frame+=1
 if frame%36==1 then
  if segment<8 then
   note(8,24,segment,0)
   play("builtin-"..segment,8)
  elseif segment==8 then
   wave(0,shaped)
   note(8,24,8,0)
   play("wave-0",8)
  elseif segment==9 then
   wave(7,edited)
   note(8,36,15,0)
   play("wave-7",8)
  elseif segment==10 then
   wave(0,shaped)
   note(8,24,8,0)
   play("wave-edit",8)
  elseif segment==11 then
   note(1,36,8,0)
   note(8,24,9,0)
   play("nested-wave",8)
  elseif segment==12 then
   note(0,36,9,0)
   note(1,24,3,0)
   note(8,24,8,0)
   play("nested-sfx",8)
  elseif segment==13 then
   note(0,24,8,0)
   play("nested-cycle",8)
  elseif segment==14 then
   note(8,24,2,72)
   play("dampen-1",8)
  elseif segment==15 then
   note(8,24,2,144)
   play("dampen-2",8)
  elseif segment==16 then
   note(1,24,2,144)
   note(8,24,9,0)
   play("nested-dampen",8)
  elseif segment==17 then
   note(8,24,14,0)
   play("wavetable-rom",8)
  elseif segment==18 then
   wave(0,shaped)
   note(8,24,8,0)
   play("four-voices",8)
   for c=1,3 do sfx(8,c) end
  else
   printh("p8d done")
  end
  segment+=1
 elseif frame%36==16 and (segment==11 or segment==19) then
  printh("audio-waveforms ram-write")
  wave(0,edited)
 elseif frame%36==29 then
  sfx(-1)
 end
end
function _draw()
 cls(segment%16)
end
__sfx__
000100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0010800008105175551a5250c1043202217450038773df673f310024003cb2728f550df7333a5225a2228e7237e040af0515b3515f050df4407f340cb2520f763f3011f4523304338033320722a4422a07235073
