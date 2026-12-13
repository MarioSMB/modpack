pico-8 cartridge // http://www.pico-8.com
version 43
__lua__
-- Permanent SFX filter, polyphonic reverb, wavetable detune, and 0x5f40..0x5f43/0x5f2f
-- live-PCM verification fixture for both Education 0.2.7 and DarkPlaces Game Boy audio.
local function set_sfx(id, filters, speed, l0, l1, notes)
  local base = 0x3200 + id * 68
  memset(base, 0, 68)
  poke(base + 64, filters)
  poke(base + 65, speed)
  poke(base + 66, l0)
  poke(base + 67, l1)
  for i = 0, #notes - 1 do
    local n = notes[i + 1]
    local key, wave, vol, fx = n[1], n[2], n[3], n[4] or 0
    local custom = wave >= 8 and 32768 or 0
    local w = (key & 63) + ((wave & 7) * 64) + ((vol & 7) * 512) + ((fx & 7) * 4096) + custom
    poke2(base + i * 2, w)
  end
end

-- SFX 0: Custom wavetable (l0=128, speed=2 => C2 = 261.6 Hz): fundamental + 35% 3rd harmonic
memset(0x3200, 0, 68)
for i = 0, 63 do
  local a = i / 64
  local v = sin(a) * 0.7 + sin(a * 3) * 0.28
  local b = flr(mid(-127, v * 110, 127)) & 255
  poke(0x3200 + i, b)
end
poke(0x3240, 0)   -- filters
poke(0x3241, 2)   -- speed 2 => normal pitch (C2 = 261.6 Hz)
poke(0x3242, 128) -- wavetable flag
poke(0x3243, 0)

-- SFX 1: Clean triangle C2 (w0), loop 0..1
set_sfx(1, 0, 16, 0, 1, {{24, 0, 7}})
-- SFX 2: Buzzed triangle C2 (w0, buzz=4), loop 0..1
set_sfx(2, 4, 16, 0, 1, {{24, 0, 7}})
-- SFX 3: Metallic noiz C2 (w6, noiz=2), loop 0..1
set_sfx(3, 2, 16, 0, 1, {{24, 6, 7}})
-- SFX 4: Detune2 saw C2 (w2, detune2=16), loop 0..1
set_sfx(4, 16, 16, 0, 1, {{24, 2, 7}})
-- SFX 5: Custom wavetable (wave=8 => SFX 0) + detune2 (filters=16), loop 0..1
set_sfx(5, 16, 16, 0, 1, {{24, 8, 7}})
-- SFX 6: 4-note rapid arpeggio with reverb2 (filters=48, speed=4 => ~33ms/note, then silent)
set_sfx(6, 48, 4, 0, 0, {{24, 0, 7}, {28, 0, 7}, {31, 0, 7}, {36, 0, 7}})
-- SFX 7: Clean pulse C2 (w2, filters=0), loop 0..1 (used for 0x5f40, 0x5f43, 0x5f2f tests)
set_sfx(7, 0, 16, 0, 1, {{24, 2, 7}})

-- Each active phase plays for active_frames followed by 6 silent separator frames (200 ms)
-- so every phase has an unambiguous acoustic onset in both Education and live DarkPlaces PCM.
local phases = {
  {"silence",       12, 0},
  {"w0_clean",      15, 6},
  {"w0_buzz",       15, 6},
  {"w6_noiz",       15, 6},
  {"w2_detune2",    15, 6},
  {"wt_detune2",    15, 6},
  {"reverb2_arp",   20, 6},
  {"hw_half_pitch", 15, 6},
  {"hw_dampen2",    15, 6},
  {"hw_pause_5f2f", 15, 3},
}
local f = 0
local cur_p = 1
local p_start = 0

function _update()
  if cur_p > #phases then
    sfx(-1)
    poke(0x5f40, 0, 0, 0, 0)
    poke(0x5f2f, 0)
    printh("AUDIO_FILTERS_DONE")
    printh("p8d done")
    stop()
    return
  end
  local pdef = phases[cur_p]
  local pf = f - p_start
  if pf == 0 then
    poke(0x5f40, 0, 0, 0, 0)
    poke(0x5f2f, 0)
    sfx(-1)
    printh("AF_PHASE " .. (cur_p - 1) .. " " .. pdef[1])
    if cur_p == 2 then sfx(1, 0)
    elseif cur_p == 3 then sfx(2, 0)
    elseif cur_p == 4 then sfx(3, 0)
    elseif cur_p == 5 then sfx(4, 0)
    elseif cur_p == 6 then sfx(5, 0)
    elseif cur_p == 7 then sfx(6, 0)
    elseif cur_p == 8 then poke(0x5f40, 0x10) sfx(7, 0)
    elseif cur_p == 9 then poke(0x5f43, 0x01) sfx(7, 0)
    elseif cur_p == 10 then sfx(7, 0) poke(0x5f2f, 1)
    end
  elseif pf == pdef[2] and pdef[3] > 0 then
    poke(0x5f40, 0, 0, 0, 0)
    poke(0x5f2f, 0)
    sfx(-1)
  end
  if cur_p == 10 and pf == 10 then
    printh("AF_PAUSE_STAT sfx=" .. stat(46) .. " note=" .. stat(50))
  end
  f += 1
  if pf + 1 >= pdef[2] + pdef[3] then
    p_start = f
    cur_p += 1
  end
end

function _draw()
  cls(1)
  print("audio filters fixture", 8, 8, 7)
  print("phase " .. (cur_p - 1), 8, 18, 11)
end
