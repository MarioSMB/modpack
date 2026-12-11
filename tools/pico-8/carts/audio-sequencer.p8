pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
local frame, phase, since, last_tick, failures=0,0,0,0,0
local function check(id,ok)
 if not ok then
  failures+=1
  printh("audio-sequencer:failed "..id.." at "..frame)
 end
end
local function sound(id,speed,first,last)
 poke(0x3241+id*68,speed,first,last)
end
local function note(id,row,key,wave,vol,fx)
 poke2(0x3200+id*68+row*2,key+((wave&7)<<6)+(vol<<9)+(fx<<12)+((wave&8)<<12))
end
local function pattern(id,a,b,c,d)
 poke(0x3100+id*4,a,b,c,d)
end
local function next_phase()
 phase+=1
 since=frame
 last_tick=0
end
function _init()
 sound(8,1,1,3)
 sound(9,2,2,5)
 sound(10,3,4,0)
 sound(11,1,0,0)
 sound(12,8,2,0)
 for n=0,3 do
  note(8,n,24,3,7,0)
  note(12,n,24,3,7,0)
 end
 pattern(0,128+8,9,64,64)
 pattern(1,8,10,64,64)
 -- Pattern 2 is the first unused music slot.
 pattern(3,11,128+9,64,64)
 -- Two SFX instruments with the same rows but different loop settings.
 sound(0,8,0,0)
 sound(7,8,0,4)
 for n=0,7 do
  note(0,n,24+n*3,3,7-n%6,0)
  note(7,n,24+n*3,3,7-n%6,0)
 end
 for id=16,17 do
  local wave=id==16 and 8 or 15
  sound(id,16,0,0)
  note(id,0,24,wave,7,0)
  note(id,1,24,wave,7,0)
  note(id,2,24,wave,7,3)
  note(id,3,36,wave,7,0)
  note(id,4,36,wave,0,0)
  note(id,5,36,wave,7,0)
  note(id,6,24,wave,7,3)
  note(id,7,24,wave,7,0)
 end
 sound(18,16,0,0)
 note(18,0,24,3,2,0)
 note(18,1,36,3,7,1)
 note(18,2,36,3,7,2)
 note(18,3,36,3,7,3)
 note(18,4,24,3,7,4)
 note(18,5,24,3,7,5)
 for id=19,20 do
  sound(id,id==19 and 8 or 16,0,0)
  for row=0,3 do
   note(id,row,24+row*4,3,7,id==19 and 6 or 7)
  end
 end
 music(2)
 check("blank pattern",stat(54)==-1 and stat(55)==-1 and stat(56)==-1)
 music(0)
end
function _update60()
 frame+=1
 local pat=stat(54)
 if phase==0 then
  if pat==0 then
   last_tick=stat(56)
   if last_tick>=7 then
    check("both tracks loop",stat(50)>=1 and stat(50)<3 and stat(51)>=2 and stat(51)<5)
   end
  else
   check("all-loop duration",pat==1 and last_tick>=60 and last_tick<64)
   next_phase()
  end
 elseif phase==1 then
  if pat==1 then
   last_tick=stat(56)
  else
   check("leftmost nonloop length",pat==-1 and last_tick>=8 and last_tick<12)
   check("clear previous pattern voices",stat(46)==-1 and stat(47)==-1 and not stat(57))
   music(3)
   sfx(8,0,0,9)
   next_phase()
  end
 elseif phase==2 then
  if pat==3 then
   last_tick=stat(56)
   if last_tick>=12 then
    check("resume silent music track",stat(46)==11 and stat(50)>=10)
   end
  else
   check("loop-back searches earlier patterns",pat==0 and last_tick>=28 and last_tick<32)
   music(-1)
   sfx(8,0,4,5)
   next_phase()
  end
 elseif phase==3 then
  if stat(46)==8 then
   check("wrap offset into loop",stat(50)>=1 and stat(50)<3)
  else
   check("explicit count ends loop",frame-since<=10)
   sfx(12,2,1,3)
   check("length with offset",stat(52)==1)
   next_phase()
  end
 elseif phase==4 then
  if frame-since>=18 then
   check("stop at stored length",stat(48)==-1)
   sfx(13,3)
   next_phase()
  end
 elseif phase==5 and frame-since>=4 then
  check("empty standalone sound finishes",stat(49)==-1)
  next_phase()
  printh("audio-sequencer failures="..failures)
  printh("audio-sequencer capture custom=8")
  sfx(16,0)
 elseif phase>=6 and phase<=9 and stat(46)==-1 then
  -- Leave four frames of silence between capture segments.
  if last_tick==0 then last_tick=frame end
  if frame-last_tick>=4 then
   local label=({"custom=15","effects=1..5","arpeggio=fast","arpeggio=slow"})[phase-5]
   printh("audio-sequencer capture "..label)
   sfx(phase+11,0)
   next_phase()
  end
 elseif phase==10 and stat(46)==-1 then
  printh("audio-sequencer capture done")
  next_phase()
 end
 if frame==240 and phase<6 then
  check("sequencer finished",false)
  printh("audio-sequencer failures="..failures)
 end
end
function _draw()
 cls(failures==0 and 11 or 8)
end
