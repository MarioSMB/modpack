#include "pico8.qh"

#ifdef CSQC
// PICO-8 4-channel chiptune SFX & Music sequencer driven by DarkPlaces sound7()
// The built-in loops are tuned to PICO-8 pitch 24 (C2 = 261.6256 Hz).

const string P8_WAVE_SND[51] = {
	"p8/w0.wav", "p8/w1.wav", "p8/w2.wav", "p8/w3.wav",
	"p8/w4.wav", "p8/w5.wav", "p8/w6.wav", "p8/w7.wav",
	"p8/w0d1.wav", "p8/w1d1.wav", "p8/w2d1.wav", "p8/w3d1.wav",
	"p8/w4d1.wav", "p8/w5d1.wav", "p8/w6d1.wav", "p8/w7d1.wav",
	"p8/w0d2.wav", "p8/w1d2.wav", "p8/w2d2.wav", "p8/w3d2.wav",
	"p8/w4d2.wav", "p8/w5d2.wav", "p8/w6d2.wav", "p8/w7d2.wav",
	"p8/w0b.wav", "p8/w1b.wav", "p8/w2b.wav", "p8/w3b.wav",
	"p8/w4b.wav", "p8/w5b.wav", "p8/w6b.wav", "p8/w7b.wav",
	"p8/w0bd1.wav", "p8/w1bd1.wav", "p8/w2bd1.wav", "p8/w3bd1.wav",
	"p8/w4bd1.wav", "p8/w5bd1.wav", "p8/w6bd1.wav", "p8/w7bd1.wav",
	"p8/w0bd2.wav", "p8/w1bd2.wav", "p8/w2bd2.wav", "p8/w3bd2.wav",
	"p8/w4bd2.wav", "p8/w5bd2.wav", "p8/w6bd2.wav", "p8/w7bd2.wav",
	"p8/w6n.wav", "p8/w6nd1.wav", "p8/w6nd2.wav"
};
const float P8_SND_FORCELOOP = 2; // DarkPlaces CHANNELFLAG_FORCELOOP (1 << 1)
const int P8_REVERB_CHANNEL = 10; // 4 polyphonic reverb echo slots per voice (channels 10..13)
const int P8_REVERB_VOICES = 4;
const int P8_REVERB_SLOTS = 16;
const int P8_DETUNE_CHANNEL = 15;
const float P8_AUDIO_TICKS_PER_SECOND = 22050.0 / 183.0;

// 64 SFX slots: speed, loop start, loop end, and raw PICO-8 RAM (0x3200..0x42ff, 4352 bytes packed 2 bytes/float)
float p8_sfx_spd[64];
float p8_sfx_l0[64];
float p8_sfx_l1[64];
float p8_sfx_ram[2176];
float p8_sfx_rom[2176];

// 64 Music patterns: flags (bit 0=loop start, bit 1=loop end, bit 2=stop) + 4 channel SFX IDs + raw RAM (0x3100..0x31ff, 256 bytes packed 2 bytes/float)
float p8_mus_fl[64];
float p8_mus_ch[256];
float p8_mus_ram[128];
float p8_mus_rom[128];

// 4 playback channels
entity p8_snd_ent[4];
float p8_ch_sfx[4];       // active SFX id, -1 if idle
float p8_ch_elapsed[4];   // note time since launch, independent of loop position
float p8_ch_length[4];    // explicit sfx() note count, or zero
float p8_ch_released[4];  // SFX(-2) lets this voice continue past its loop end
float p8_ch_is_mus[4];    // 1 if owned by music sequencer
float p8_ch_instrument[4]; // custom SFX slot, -1 for built-in instruments
// The first four cursors play channel notes and the next four play their custom instruments.
float p8_voice_note[8];
float p8_voice_prev[8];    // packed previous row, used by slide and retrigger
float p8_ch_last_wave[4];
float p8_ch_last_speed[4];
float p8_ch_last_vol[4];
float p8_ch_last_detune[4];
float p8_ch_playing[4];
// 4-voice polyphonic feedback reverb ring buffer per PICO-8 channel (reverb1 = 16.6 ms, reverb2 = 33.2 ms)
float p8_rev_feed[4];
float p8_rev_s_active[16];
float p8_rev_s_wave[16];
float p8_rev_s_speed[16];
float p8_rev_s_vol[16];
float p8_rev_s_delay[16];
float p8_rev_s_age[16];
float p8_rev_s_dur[16];
float p8_rev_s_playing[16];
float p8_rev_s_last_wave[16];
float p8_rev_s_last_speed[16];
float p8_rev_s_last_vol[16];

#include "cl_pico8_wavetable.qh"

// Music sequencer state
float p8_mus_pat;         // current pattern, -1 if stopped
float p8_mus_mask;        // channel mask bitfield
float p8_mus_resume[4];   // music SFX to resume after a standalone SFX, or -1
float p8_mus_pat_count;   // patterns played
float p8_mus_ticks;       // ticks elapsed in current pattern
float p8_mus_length;      // pattern duration in ticks
float p8_mus_fade_vol;    // 0..1 fade multiplier
float p8_mus_fade_rate;   // per-second fade delta (negative = fade out, positive = fade in)
float p8_mus_fade_stop;   // 1 if stopping once fade hits 0
float p8_audio_inited;

float p8_hex2(string s, float pos)
{
	float a = p8_digit(str2chr(s, pos));
	float b = p8_digit(str2chr(s, pos + 1));
	if (a < 0) a = 0;
	if (b < 0) b = 0;
	return a * 16 + b;
}

void p8_audio_init()
{
	if (p8_audio_inited) return;
	p8_audio_inited = 1;
	for (int i = 0; i < 51; ++i)
		precache_sound(P8_WAVE_SND[i]);
	p8_wavetable_init();
	precache_sound("weapons/gameboy_blip.wav");
	precache_sound("weapons/gameboy_poweron.wav");
	for (int ch = 0; ch < 4; ++ch)
	{
		p8_snd_ent[ch] = new_pure(p8_snd_ch);
		p8_ch_sfx[ch] = -1;
		p8_mus_resume[ch] = -1;
		p8_ch_last_wave[ch] = -1;
		p8_ch_playing[ch] = 0;
		p8_rev_feed[ch] = -1;
		for (int v = 0; v < P8_REVERB_VOICES; ++v)
		{
			int s = ch * P8_REVERB_VOICES + v;
			p8_rev_s_active[s] = 0;
			p8_rev_s_wave[s] = -999;
			p8_rev_s_last_wave[s] = -999;
			p8_rev_s_playing[s] = 0;
		}
	}
	p8_mus_pat = -1;
	p8_mus_pat_count = -1;
	p8_mus_ticks = -1;
	p8_mus_fade_vol = 1;
}

string p8_audio_rev_snd(int w)
{
	return ((w >= 0) ? P8_WAVE_SND[w] : P8_BASIS_SND[-(w + 1)]);
}

bool p8_audio_reverb_active(int ch)
{
	int base = ch * P8_REVERB_VOICES;
	for (int v = 0; v < P8_REVERB_VOICES; ++v)
		if (p8_rev_s_active[base + v] || p8_rev_s_playing[base + v]) return true;
	return false;
}

void p8_audio_stop_reverb(int ch)
{
	int base = ch * P8_REVERB_VOICES;
	p8_rev_feed[ch] = -1;
	for (int v = 0; v < P8_REVERB_VOICES; ++v)
	{
		int s = base + v;
		if (p8_snd_ent[ch] && p8_rev_s_playing[s])
			sound7(p8_snd_ent[ch], P8_REVERB_CHANNEL + v, "misc/null.wav", 0, ATTN_NONE, 100, 0);
		p8_rev_s_active[s] = 0;
		p8_rev_s_wave[s] = -999;
		p8_rev_s_speed[s] = 0;
		p8_rev_s_vol[s] = 0;
		p8_rev_s_delay[s] = 0;
		p8_rev_s_age[s] = 0;
		p8_rev_s_dur[s] = 0;
		p8_rev_s_playing[s] = 0;
		p8_rev_s_last_wave[s] = -999;
		p8_rev_s_last_speed[s] = 0;
		p8_rev_s_last_vol[s] = 0;
	}
}

void p8_audio_stop_output(int ch)
{
	p8_wavetable_stop(ch);
	if (p8_snd_ent[ch] && p8_ch_last_detune[ch])
		sound7(p8_snd_ent[ch], P8_DETUNE_CHANNEL, "misc/null.wav", 0, ATTN_NONE, 100, 0);
	if (p8_snd_ent[ch] && p8_ch_playing[ch])
		sound7(p8_snd_ent[ch], CH_TRIGGER_SINGLE, "misc/null.wav", 0, ATTN_NONE, 100, 0);
	p8_ch_last_wave[ch] = -1;
	p8_ch_last_speed[ch] = 0;
	p8_ch_last_vol[ch] = 0;
	p8_ch_last_detune[ch] = 0;
	p8_ch_playing[ch] = 0;
}

void p8_audio_stop_channel(int ch)
{
	p8_audio_stop_output(ch);
	p8_ch_sfx[ch] = -1;
	p8_voice_note[ch] = 0;
	p8_ch_instrument[ch] = -1;
	p8_ch_is_mus[ch] = 0;
}

void p8_audio_stop_music()
{
	for (int ch = 0; ch < 4; ++ch)
	{
		if (p8_ch_is_mus[ch]) { p8_audio_stop_channel(ch); p8_audio_stop_reverb(ch); }
		p8_mus_resume[ch] = -1;
	}
	p8_mus_pat = -1;
	p8_mus_mask = 0;
	p8_mus_pat_count = -1;
	p8_mus_ticks = -1;
	p8_mus_length = 0;
	p8_mus_fade_rate = 0;
	p8_mus_fade_stop = 0;
	p8_mus_fade_vol = 1;
}

void p8_audio_stop_all()
{
	if (!p8_audio_inited) return;
	for (int ch = 0; ch < 4; ++ch)
	{
		p8_audio_stop_channel(ch);
		p8_audio_stop_reverb(ch);
	}
	p8_audio_stop_music();
}

void p8_audio_reset()
{
	p8_audio_init();
	p8_audio_stop_all();
	for (int i = 0; i < 8; ++i) p8_wavetable_dirty[i] = 1;
	for (int i = 0; i < 2176; ++i) { p8_sfx_ram[i] = 0; p8_sfx_rom[i] = 0; }
	for (int i = 0; i < 64; ++i)
	{
		float speed = ((i == 0) ? 1 : 16);
		p8_sfx_spd[i] = speed;
		p8_sfx_l0[i] = 0;
		p8_sfx_l1[i] = 0;
		p8_sfx_ram[i * 34 + 32] = speed * 256;
		p8_sfx_rom[i * 34 + 32] = speed * 256;
		p8_mus_fl[i] = 0;
		for (int c = 0; c < 4; ++c)
			p8_mus_ch[i * 4 + c] = 65 + c; // disabled bit 0x40 set
		p8_mus_ram[i * 2] = 65 + 66 * 256;
		p8_mus_rom[i * 2] = 65 + 66 * 256;
		p8_mus_ram[i * 2 + 1] = 67 + 68 * 256;
		p8_mus_rom[i * 2 + 1] = 67 + 68 * 256;
	}
}

float p8_audio_peek_sfx(float off)
{
	int idx = floor(off);
	if (idx < 0 || idx >= 4352) return 0;
	float w = p8_sfx_ram[idx >> 1];
	return ((idx & 1) ? floor(w / 256) : (w & 255));
}

void p8_audio_poke_sfx(float off, float v)
{
	int idx = floor(off);
	if (idx < 0 || idx >= 4352) return;
	v = floor(v) & 255;
	int wi = idx >> 1;
	float w = p8_sfx_ram[wi];
	if (v == ((idx & 1) ? floor(w / 256) : (w & 255))) return;
	if (idx & 1) p8_sfx_ram[wi] = (w & 255) + v * 256;
	else p8_sfx_ram[wi] = v + floor(w / 256) * 256;
	int sid = floor(idx / 68);
	int bo = idx - sid * 68;
	if (sid < 8) p8_wavetable_dirty[sid] = 1;
	if (bo == 65) p8_sfx_spd[sid] = max(1, v);
	else if (bo == 66) p8_sfx_l0[sid] = v;
	else if (bo == 67) p8_sfx_l1[sid] = v;
}

float p8_audio_peek_music(float off)
{
	int idx = floor(off);
	if (idx < 0 || idx >= 256) return 0;
	float w = p8_mus_ram[idx >> 1];
	return ((idx & 1) ? floor(w / 256) : (w & 255));
}

float p8_audio_rom_music(float off)
{
	int idx = floor(off);
	if (idx < 0 || idx >= 256) return 0;
	float w = p8_mus_rom[idx >> 1];
	return ((idx & 1) ? floor(w / 256) : (w & 255));
}

float p8_audio_rom_sfx(float off)
{
	int idx = floor(off);
	if (idx < 0 || idx >= 4352) return 0;
	float w = p8_sfx_rom[idx >> 1];
	return ((idx & 1) ? floor(w / 256) : (w & 255));
}

void p8_audio_poke_music(float off, float v)
{
	int idx = floor(off);
	if (idx < 0 || idx >= 256) return;
	v = floor(v) & 255;
	int wi = idx >> 1;
	float w = p8_mus_ram[wi];
	if (idx & 1) p8_mus_ram[wi] = (w & 255) + v * 256;
	else p8_mus_ram[wi] = v + floor(w / 256) * 256;
	int pid = idx >> 2;
	int ch = idx & 3;
	p8_mus_ch[idx] = v & 127;
	float bit = pow(2, ch);
	float fl = p8_mus_fl[pid];
	if (v & 128) p8_mus_fl[pid] = fl | bit;
	else p8_mus_fl[pid] = fl - (fl & bit);
}

void p8_audio_reload()
{
	for (int i = 0; i < 8; ++i) p8_wavetable_dirty[i] = 1;
	for (int i = 0; i < 2176; ++i) p8_sfx_ram[i] = p8_sfx_rom[i];
	for (int i = 0; i < 128; ++i) p8_mus_ram[i] = p8_mus_rom[i];
	for (int sid = 0; sid < 64; ++sid)
	{
		int base = sid * 68;
		float spd = p8_audio_peek_sfx(base + 65);
		p8_sfx_spd[sid] = max(1, spd);
		p8_sfx_l0[sid] = p8_audio_peek_sfx(base + 66);
		p8_sfx_l1[sid] = p8_audio_peek_sfx(base + 67);
	}
	for (int pid = 0; pid < 64; ++pid)
	{
		float b0 = p8_audio_peek_music(pid * 4 + 0);
		float b1 = p8_audio_peek_music(pid * 4 + 1);
		float b2 = p8_audio_peek_music(pid * 4 + 2);
		float b3 = p8_audio_peek_music(pid * 4 + 3);
		p8_mus_ch[pid * 4 + 0] = b0 & 127;
		p8_mus_ch[pid * 4 + 1] = b1 & 127;
		p8_mus_ch[pid * 4 + 2] = b2 & 127;
		p8_mus_ch[pid * 4 + 3] = b3 & 127;
		p8_mus_fl[pid] = ((b0 >= 128) ? 1 : 0) + ((b1 >= 128) ? 2 : 0) + ((b2 >= 128) ? 4 : 0) + ((b3 >= 128) ? 8 : 0);
	}
}

float p8_audio_sfx_word(string hex, float note)
{
	int o = 8 + note * 5;
	float pitch = p8_hex2(hex, o) & 63;
	float wave = max(0, p8_digit(str2chr(hex, o + 2)));
	float vol = max(0, p8_digit(str2chr(hex, o + 3)));
	float fx = max(0, p8_digit(str2chr(hex, o + 4)));
	return pitch + (wave & 7) * 64 + (vol & 7) * 512 + (fx & 7) * 4096 + ((wave >= 8) ? 32768 : 0);
}

void p8_audio_set_sfx(float id, string hex)
{
	int sid = floor(id);
	if (sid < 0 || sid >= 64) return;
	if (strlen(hex) < 168) return;
	if (sid < 8) p8_wavetable_dirty[sid] = 1;
	int base = sid * 68;
	float mode = p8_hex2(hex, 0);
	float spd = p8_hex2(hex, 2);
	float l0 = p8_hex2(hex, 4);
	float l1 = p8_hex2(hex, 6);
	p8_sfx_spd[sid] = max(1, spd);
	p8_sfx_l0[sid] = l0;
	p8_sfx_l1[sid] = l1;
	int wbase = base >> 1;
	p8_sfx_ram[wbase + 32] = mode + spd * 256;
	p8_sfx_rom[wbase + 32] = mode + spd * 256;
	p8_sfx_ram[wbase + 33] = l0 + l1 * 256;
	p8_sfx_rom[wbase + 33] = l0 + l1 * 256;
	for (int n = 0; n < 32; ++n)
	{
		float w = p8_audio_sfx_word(hex, n);
		p8_sfx_ram[wbase + n] = w;
		p8_sfx_rom[wbase + n] = w;
	}
}

float p8_sfx_note_at(int sid, int n)
{
	if (n >= 32) return 0;
	float w = p8_sfx_ram[sid * 34 + n];
	float pitch = w & 63;
	float wave = (floor(w / 64) & 7) + ((w >= 32768) ? 8 : 0);
	float vol = floor(w / 512) & 7;
	float fx = floor(w / 4096) & 7;
	return pitch + wave * 64 + vol * 1024 + fx * 8192;
}

void p8_audio_set_music(float id, float flags, float c0, float c1, float c2, float c3)
{
	int pid = floor(id);
	if (pid < 0 || pid >= 64) return;
	p8_mus_fl[pid] = flags;
	p8_mus_ch[pid * 4 + 0] = c0 & 127;
	p8_mus_ch[pid * 4 + 1] = c1 & 127;
	p8_mus_ch[pid * 4 + 2] = c2 & 127;
	p8_mus_ch[pid * 4 + 3] = c3 & 127;
	float b0 = (c0 & 127) + ((flags & 1) ? 128 : 0);
	float b1 = (c1 & 127) + ((flags & 2) ? 128 : 0);
	float b2 = (c2 & 127) + ((flags & 4) ? 128 : 0);
	float b3 = (c3 & 127) + ((flags & 8) ? 128 : 0);
	int wbase = pid * 2;
	p8_mus_ram[wbase] = b0 + b1 * 256;
	p8_mus_rom[wbase] = b0 + b1 * 256;
	p8_mus_ram[wbase + 1] = b2 + b3 * 256;
	p8_mus_rom[wbase + 1] = b2 + b3 * 256;
}

bool p8_audio_has_loop(int sid)
{
	return p8_sfx_l1[sid] > p8_sfx_l0[sid] && p8_sfx_l1[sid] <= 32;
}

bool p8_audio_is_wavetable(int sid)
{
	return sid < 8 && p8_sfx_l0[sid] >= 128;
}

int p8_audio_dampen(int sid)
{
	return floor((p8_sfx_ram[sid * 34 + 32] & 255) / 72) % 3;
}

int p8_audio_detune(int sid)
{
	return floor((p8_sfx_ram[sid * 34 + 32] & 255) / 8) % 3;
}

int p8_audio_reverb(int sid)
{
	return floor((p8_sfx_ram[sid * 34 + 32] & 255) / 24) % 3;
}

bool p8_audio_noiz(int sid)
{
	return ((p8_sfx_ram[sid * 34 + 32] & 255) & 2) != 0;
}

bool p8_audio_buzz(int sid)
{
	return ((p8_sfx_ram[sid * 34 + 32] & 255) & 4) != 0;
}

float p8_audio_note_limit(int sid)
{
	if (p8_sfx_l1[sid] == 0 && p8_sfx_l0[sid] > 0)
		return min(32, p8_sfx_l0[sid]);
	return 32;
}

float p8_audio_wrap_note(int sid, float note)
{
	float start = p8_sfx_l0[sid];
	float span = p8_sfx_l1[sid] - start;
	return note - floor((note - start) / span) * span;
}

float p8_audio_sfx_end(int sid)
{
	if (p8_audio_has_loop(sid)) return 32;
	int end = p8_audio_note_limit(sid);
	while (end > 0 && !(p8_sfx_ram[sid * 34 + end - 1] & 3584))
		--end;
	return end;
}

void p8_audio_launch(int ch, int sid, float note, float length, bool music)
{
	p8_wavetable_stop(ch);
	p8_ch_sfx[ch] = sid;
	p8_voice_note[ch] = note;
	p8_voice_prev[ch] = 24;
	p8_ch_elapsed[ch] = 0;
	p8_ch_length[ch] = length;
	p8_ch_released[ch] = 0;
	p8_ch_is_mus[ch] = music;
	p8_ch_instrument[ch] = -1;
	p8_ch_last_wave[ch] = -1;
}

void p8_audio_start_pattern(int pat)
{
	if (pat < 0 || pat >= 64)
	{
		p8_audio_stop_music();
		return;
	}

	float duration = 0;
	for (int ch = 0; ch < 4; ++ch)
	{
		int sid = p8_mus_ch[pat * 4 + ch];
		if (sid & 64) continue;
		float speed = p8_sfx_spd[sid];
		if (!p8_audio_has_loop(sid))
		{
			duration = speed * p8_audio_note_limit(sid);
			break;
		}
		duration = max(duration, speed * 32);
	}
	if (duration <= 0)
	{
		p8_audio_stop_music();
		return;
	}

	p8_mus_pat = pat;
	p8_mus_length = duration;
	p8_mus_ticks = 0;
	for (int ch = 0; ch < 4; ++ch)
	{
		int sid = p8_mus_ch[pat * 4 + ch];
		p8_mus_resume[ch] = -1;
		if (sid & 64)
		{
			if (p8_ch_is_mus[ch]) p8_audio_stop_channel(ch);
		}
		else if (p8_ch_sfx[ch] < 0 || p8_ch_is_mus[ch])
			p8_audio_launch(ch, sid, 0, 0, true);
		else
			p8_mus_resume[ch] = sid;
	}
}

float p8_audio_inline_slot()
{
	for (int sid = 63; sid >= 60; --sid)
	{
		bool active = false;
		for (int ch = 0; ch < 4; ++ch)
			if (p8_ch_sfx[ch] == sid) active = true;
		if (!active) return sid;
	}
	return 63;
}

bool p8_audio_channel_masked(int ch)
{
	return p8_mus_pat >= 0 && (p8_mus_mask & BIT(ch));
}

float p8_audio_remaining_ticks(int ch)
{
	int sid = p8_ch_sfx[ch];
	if (sid < 0) return -1;
	if (!p8_ch_released[ch] && p8_audio_has_loop(sid) && p8_ch_length[ch] <= 0)
		return 1000000000;
	float rem_notes = max(0, p8_audio_sfx_end(sid) - p8_voice_note[ch]);
	if (p8_ch_length[ch] > 0)
		rem_notes = min(rem_notes, max(0, p8_ch_length[ch] - p8_ch_elapsed[ch]));
	return rem_notes * p8_sfx_spd[sid];
}

int p8_audio_sfx_channel(bool low_first)
{
	// 1. Lowest unmasked idle channel (0..3)
	for (int ch = 0; ch < 4; ++ch)
	{
		if (p8_audio_channel_masked(ch)) continue;
		if (p8_ch_sfx[ch] < 0) return ch;
	}
	// 2. Lowest unmasked music channel (0..3)
	if (!low_first)
	{
		for (int ch = 0; ch < 4; ++ch)
		{
			if (p8_audio_channel_masked(ch)) continue;
			if (p8_ch_is_mus[ch]) return ch;
		}
	}
	// 3. Unmasked channel with shortest remaining duration (ties break to highest channel)
	int best = -1;
	float best_rem = 2000000000;
	for (int ch = 3; ch >= 0; --ch)
	{
		if (p8_audio_channel_masked(ch)) continue;
		if (low_first && p8_ch_is_mus[ch]) continue;
		float rem = p8_audio_remaining_ticks(ch);
		if (rem < best_rem) { best_rem = rem; best = ch; }
	}
	return best;
}

void p8_audio_play_inline(float sid)
{
	int ch = p8_audio_sfx_channel(true);
	if (ch >= 0) p8_sfx_play(sid, ch, 0, 0);
}

void p8_sfx_play(float n, float ch, float ofs, float len)
{
	p8_audio_init();
	int sid = floor(n);
	int c = floor(ch);
	if (c < -2 || c > 3) return;

	if (sid == -1)
	{
		if (c >= 0 && c < 4) { p8_audio_stop_channel(c); p8_audio_stop_reverb(c); }
		else for (int i = 0; i < 4; ++i) { p8_audio_stop_channel(i); p8_audio_stop_reverb(i); }
		return;
	}
	if (sid == -2)
	{
		for (int i = 0; i < 4; ++i)
			if (c < 0 || c == i) p8_ch_released[i] = 1;
		return;
	}
	if (sid < 0 || sid >= 64) return;
	if (c == -2)
	{
		for (int i = 0; i < 4; ++i)
			if (p8_ch_sfx[i] == sid) p8_audio_stop_channel(i);
		return;
	}

	if (ofs >= 32) return;

	if (c < 0 || c >= 4)
	{
		// PICO-8 plays each SFX ID on at most one channel at a time.
		// If it is already playing on a masked music channel, keep it there.
		for (int i = 0; i < 4; ++i)
		{
			if (p8_ch_sfx[i] == sid)
			{
				if (p8_audio_channel_masked(i)) return;
				p8_audio_stop_channel(i);
			}
		}
		c = p8_audio_sfx_channel(false);
		if (c < 0) return;
	}
	else
	{
		for (int i = 0; i < 4; ++i)
			if (i != c && p8_ch_sfx[i] == sid) p8_audio_stop_channel(i);
	}

	if (p8_ch_is_mus[c]) p8_mus_resume[c] = p8_ch_sfx[c];
	p8_audio_launch(c, sid, max(0, floor(ofs)), max(0, floor(len)), false);
}

void p8_music_play(float n, float fade_ms, float mask)
{
	p8_audio_init();
	int pat = floor(n);
	if (pat < 0)
	{
		if (fade_ms > 0 && p8_mus_pat >= 0)
		{
			p8_mus_fade_rate = -1000 / max(1, fade_ms);
			p8_mus_fade_stop = 1;
		}
		else p8_audio_stop_music();
		return;
	}
	if (pat >= 64) return;
	p8_mus_mask = floor(mask) & 15;
	p8_mus_pat_count = 0;
	if (fade_ms > 0)
	{
		p8_mus_fade_vol = 0;
		p8_mus_fade_rate = 1000 / max(1, fade_ms);
		p8_mus_fade_stop = 0;
	}
	else
	{
		p8_mus_fade_vol = 1;
		p8_mus_fade_rate = 0;
		p8_mus_fade_stop = 0;
	}
	p8_audio_start_pattern(pat);
}

float p8_audio_pitch_ratio(float key)
{
	return pow(2, (key - 24) / 12);
}

// Resolve one row to frequency relative to C2, volume, and instrument.
vector p8_audio_voice(int voice, int sid, float packed)
{
	float offset = p8_voice_note[voice];
	int row = floor(offset);
	float frac = offset - row;
	float ratio = p8_audio_pitch_ratio(packed & 63);
	float vol = (floor(packed / 1024) & 7) / 7.0;
	float wave = floor(packed / 64) & 15;
	int fx = floor(packed / 8192);
	float speed = p8_sfx_spd[sid];

	if (fx == 1)
	{
		float prev = p8_voice_prev[voice];
		float prev_ratio = p8_audio_pitch_ratio(prev & 63);
		float prev_vol = (floor(prev / 1024) & 7) / 7.0;
		ratio = prev_ratio + (ratio - prev_ratio) * frac;
		if (prev_vol > 0) vol = prev_vol + (vol - prev_vol) * frac;
	}
	else if (fx == 2)
	{
		float phase = 7.5 * offset * speed / P8_AUDIO_TICKS_PER_SECOND;
		ratio *= 1 + 0.059463094 * (fabs(phase - floor(phase) - 0.5) - 0.25);
	}
	else if (fx == 3 && wave < 8)
		ratio *= 1 - frac;
	else if (fx == 4)
		vol *= frac;
	else if (fx == 5)
		vol *= 1 - frac;
	else if (fx >= 6)
	{
		float arp_ticks = ((fx == 6) ? 4 : 8);
		if (speed <= 8) arp_ticks *= 0.5;
		int arp_row = (row & 28) + (floor(offset * speed / arp_ticks) & 3);
		ratio = p8_audio_pitch_ratio(p8_sfx_note_at(sid, arp_row) & 63);
	}
	vector sample;
	sample.x = ratio;
	sample.y = vol;
	sample.z = wave;
	return sample;
}

void p8_audio_advance_instrument(int ch, float packed, float ticks, bool new_row)
{
	int voice = ch + 4;
	float prev = p8_voice_prev[ch];
	int instrument = (floor(packed / 64) & 15) - 8;
	if (instrument < 0 || p8_audio_is_wavetable(instrument))
	{
		p8_ch_instrument[ch] = -1;
		return;
	}
	float end = p8_audio_sfx_end(instrument);
	bool loop = p8_audio_has_loop(instrument);
	// A parent row starting exactly as the instrument ends stays silent.
	bool finished = !loop && p8_voice_note[voice] > end + 0.0001;
	bool changed = p8_ch_instrument[ch] != instrument || (prev & 63) != (packed & 63);
	bool retrigger = changed || finished || p8_voice_note[ch] == 0;
	if (new_row && floor(packed / 8192) == 3) retrigger = !retrigger;
	if (p8_ch_instrument[ch] != instrument || (new_row && retrigger))
	{
		p8_ch_instrument[ch] = instrument;
		p8_voice_note[voice] = 0;
		p8_voice_prev[voice] = 24;
	}
	float note = p8_voice_note[voice];
	float next = note + ticks / p8_sfx_spd[instrument];
	if (loop && next >= p8_sfx_l1[instrument])
	{
		next = p8_audio_wrap_note(instrument, next);
		int prev_row = ((floor(next) == p8_sfx_l0[instrument]) ? p8_sfx_l1[instrument] - 1 : floor(next) - 1);
		p8_voice_prev[voice] = p8_sfx_note_at(instrument, prev_row);
	}
	else if (floor(next) > floor(note))
		p8_voice_prev[voice] = p8_sfx_note_at(instrument, floor(next) - 1);
	p8_voice_note[voice] = next;
}

void p8_audio_advance_channel(int ch, float ticks)
{
	int sid = p8_ch_sfx[ch];
	if (sid < 0) return;
	float speed = p8_sfx_spd[sid];
	float notes = ticks / speed;
	float note = p8_voice_note[ch];
	bool loop = !p8_ch_released[ch] && p8_audio_has_loop(sid);
	float end = ((p8_ch_is_mus[ch]) ? 1000000000 : p8_audio_sfx_end(sid));
	float remaining = ((p8_ch_length[ch] > 0) ? p8_ch_length[ch] - p8_ch_elapsed[ch] : 1000000000);
	float advance = min(notes, remaining);
	if (loop && note >= p8_sfx_l1[sid])
		note = p8_audio_wrap_note(sid, note);

	// Walk row boundaries even when a render frame spans several tracker rows.
	// A custom instrument must advance through each of its parent notes.
	while (advance > 0 && note < min(end, 32))
	{
		int row = floor(note);
		float next = row + 1;
		float step = min(advance, next - note);
		float packed = p8_sfx_note_at(sid, row);
		p8_voice_note[ch] = note;
		p8_audio_advance_instrument(ch, packed, step * speed, note == row);
		advance -= step;
		note += step;
		if (note >= next)
		{
			p8_voice_prev[ch] = packed;
			if (loop && next == p8_sfx_l1[sid]) note = p8_sfx_l0[sid];
		}
	}
	p8_ch_elapsed[ch] += notes;
	p8_voice_note[ch] = note + advance;
	if (p8_voice_note[ch] >= end || notes >= remaining)
	{
		p8_audio_stop_channel(ch);
		int resume = p8_mus_resume[ch];
		p8_mus_resume[ch] = -1;
		if (resume >= 0)
		{
			float pos = (p8_mus_ticks + ticks) / p8_sfx_spd[resume];
			if (p8_audio_has_loop(resume) && pos >= p8_sfx_l1[resume])
				pos = p8_audio_wrap_note(resume, pos);
			p8_audio_launch(ch, resume, pos, 0, true);
		}
	}
	else if (p8_voice_note[ch] < 32 && p8_voice_note[ch] == floor(p8_voice_note[ch]))
	{
		// Initialize the next instrument before rendering its first sample.
		p8_audio_advance_instrument(ch, p8_sfx_note_at(sid, p8_voice_note[ch]), 0, true);
	}
}

void p8_audio_tick_reverb(int ch, float dt, float master, int reverb, int dry_wave, float dry_speed, float dry_vol)
{
	if (master <= 0) { p8_audio_stop_reverb(ch); return; }
	int base = ch * P8_REVERB_VOICES;
	for (int v = 0; v < P8_REVERB_VOICES; ++v)
		if (p8_rev_s_active[base + v]) p8_rev_s_age[base + v] += dt;

	// Education 0.2.7 measured reverb tap delays: reverb1 = 2 ticks (16.6 ms), reverb2 = 4 ticks (33.2 ms), 0.5x feedback per tap.
	bool has_dry = (reverb > 0 && dry_wave != -999 && dry_vol > 0.001);
	float delay = ((reverb == 2) ? (732.0 / 22050.0) : (366.0 / 22050.0));

	if (p8_rev_feed[ch] >= 0)
	{
		int fslot = base + p8_rev_feed[ch];
		bool same = has_dry && p8_rev_s_active[fslot] && p8_rev_s_wave[fslot] == dry_wave
			&& fabs(p8_rev_s_delay[fslot] - delay) < 0.001
			&& fabs(dry_speed - p8_rev_s_speed[fslot]) <= max(0.5, p8_rev_s_speed[fslot] * 0.02);
		if (same)
		{
			p8_rev_s_vol[fslot] = max(dry_vol, p8_rev_s_vol[fslot] * pow(0.5, dt / delay));
			p8_rev_s_speed[fslot] = dry_speed;
		}
		else
		{
			if (p8_rev_s_active[fslot]) p8_rev_s_dur[fslot] = max(p8_rev_s_age[fslot], 0.012);
			p8_rev_feed[ch] = -1;
		}
	}

	if (has_dry && p8_rev_feed[ch] < 0)
	{
		int pick = -1;
		float weakest = 1000000;
		for (int v = 0; v < P8_REVERB_VOICES; ++v)
		{
			int s = base + v;
			if (!p8_rev_s_active[s]) { pick = v; break; }
			float taps = floor(p8_rev_s_age[s] / max(0.005, p8_rev_s_delay[s]));
			float est = p8_rev_s_vol[s] * pow(0.5, taps);
			if (est < weakest) { weakest = est; pick = v; }
		}
		int nslot = base + pick;
		p8_rev_s_active[nslot] = 1;
		p8_rev_s_wave[nslot] = dry_wave;
		p8_rev_s_speed[nslot] = dry_speed;
		p8_rev_s_vol[nslot] = dry_vol;
		p8_rev_s_delay[nslot] = delay;
		p8_rev_s_age[nslot] = 0;
		p8_rev_s_dur[nslot] = -1;
		p8_rev_feed[ch] = pick;
	}

	for (int v = 0; v < P8_REVERB_VOICES; ++v)
	{
		int s = base + v;
		if (!p8_rev_s_active[s] && !p8_rev_s_playing[s]) continue;
		float sd = max(0.005, p8_rev_s_delay[s]);
		float age = p8_rev_s_age[s];
		float dur = p8_rev_s_dur[s];
		float v0 = p8_rev_s_vol[s];
		float wet = 0;
		bool alive = p8_rev_s_active[s] != 0;
		if (alive && age >= sd)
		{
			if (dur < 0)
				wet = v0 * 0.5;
			else if (dur < sd)
			{
				// Fast note shorter than the delay line: pulse each tap k for dur seconds at 0.5^k gain.
				float k = floor(age / sd);
				float peak = v0 * pow(0.5, k);
				if (peak <= 0.0015) alive = false;
				else if (age - k * sd < dur) wet = peak;
			}
			else if (age < dur)
				wet = v0 * 0.5;
			else
			{
				wet = v0 * 0.5 * pow(0.5, (age - dur) / sd);
				if (wet <= 0.0015) { alive = false; wet = 0; }
			}
		}

		if (!alive)
		{
			if (p8_snd_ent[ch] && p8_rev_s_playing[s])
				sound7(p8_snd_ent[ch], P8_REVERB_CHANNEL + v, "misc/null.wav", 0, ATTN_NONE, 100, 0);
			p8_rev_s_active[s] = 0;
			p8_rev_s_playing[s] = 0;
			p8_rev_s_last_wave[s] = -999;
			p8_rev_s_last_vol[s] = 0;
			if (p8_rev_feed[ch] == v) p8_rev_feed[ch] = -1;
			continue;
		}
		if (wet <= 0.0015)
		{
			if (p8_snd_ent[ch] && p8_rev_s_playing[s] && p8_rev_s_last_vol[s] > 0)
			{
				sound7(p8_snd_ent[ch], P8_REVERB_CHANNEL + v, "", 0, ATTN_NONE, p8_rev_s_last_speed[s], P8_SND_FORCELOOP);
				p8_rev_s_last_vol[s] = 0;
			}
			continue;
		}
		int rw = p8_rev_s_wave[s];
		float rspd = p8_rev_s_speed[s] * (1 + (v + 1) * 0.000001);
		bool rrestart = !p8_rev_s_playing[s] || rw != p8_rev_s_last_wave[s];
		if (p8_snd_ent[ch] && (rrestart || fabs(rspd - p8_rev_s_last_speed[s]) > 0.1 || fabs(wet - p8_rev_s_last_vol[s]) > 0.001))
		{
			setorigin(p8_snd_ent[ch], view_origin);
			sound7(p8_snd_ent[ch], P8_REVERB_CHANNEL + v, ((rrestart) ? p8_audio_rev_snd(rw) : ""),
				wet, ATTN_NONE, rspd, P8_SND_FORCELOOP);
			p8_rev_s_playing[s] = 1;
			p8_rev_s_last_wave[s] = rw;
			p8_rev_s_last_speed[s] = rspd;
			p8_rev_s_last_vol[s] = wet;
		}
	}
}

void p8_audio_render_channel(int ch, float master, float dt)
{
	int sid = p8_ch_sfx[ch];
	if (sid < 0)
	{
		if (p8_audio_reverb_active(ch))
			p8_audio_tick_reverb(ch, dt, master, 0, -999, 0, 0);
		return;
	}
	if (master <= 0)
	{
		p8_audio_stop_output(ch);
		p8_audio_stop_reverb(ch);
		return;
	}
	float packed = p8_sfx_note_at(sid, floor(p8_voice_note[ch]));
	int dampen = p8_audio_dampen(sid);
	int detune = p8_audio_detune(sid);
	int reverb = p8_audio_reverb(sid);
	bool noiz = p8_audio_noiz(sid);
	bool buzz = p8_audio_buzz(sid);
	// Hardware audio effect registers 0x5f40..0x5f43 (verified on Education 0.2.7):
	// low nibble (bit ch) = strong/rate effect, high nibble (bit ch+4) = lighter/pitch effect.
	float ch_lo = BIT(ch);
	float ch_hi = BIT(ch + 4);
	int hw_rev = ((p8_hw_ram[0x41] & ch_lo) ? 2 : ((p8_hw_ram[0x41] & ch_hi) ? 1 : 0));
	int hw_dist = ((p8_hw_ram[0x42] & ch_lo) ? 2 : ((p8_hw_ram[0x42] & ch_hi) ? 1 : 0));
	int hw_damp = ((p8_hw_ram[0x43] & ch_lo) ? 2 : ((p8_hw_ram[0x43] & ch_hi) ? 1 : 0));
	reverb = max(reverb, hw_rev);
	dampen = max(dampen, hw_damp);
	vector sample = '0 0 0';
	if (packed & 7168) sample = p8_audio_voice(ch, sid, packed);
	if (p8_hw_ram[0x40] & ch_lo) sample.x *= 0.5;
	if (p8_hw_ram[0x40] & ch_hi) sample.x *= 0.5;
	if (sample.z >= 8 && !p8_audio_is_wavetable(sample.z - 8))
	{
		int instrument = sample.z - 8;
		int voice = ch + 4;
		float inner = p8_sfx_note_at(instrument, floor(p8_voice_note[voice]));
		if (p8_ch_instrument[ch] != instrument
			|| p8_voice_note[voice] >= p8_audio_sfx_end(instrument) || !(inner & 7168))
			sample.y = 0;
		else
		{
			int inner_wave = floor(inner / 64) & 15;
			// A sequenced instrument may select a waveform table. Education
			// treats a further sequenced reference as its built-in wave index.
			if (inner_wave >= 8 && !p8_audio_is_wavetable(inner_wave - 8)) inner -= 512;
			vector custom = p8_audio_voice(voice, instrument, inner);
			sample.x *= custom.x;
			sample.y *= custom.y;
			sample.z = custom.z;
			dampen = max(dampen, p8_audio_dampen(instrument));
			detune = max(detune, p8_audio_detune(instrument));
			reverb = max(reverb, p8_audio_reverb(instrument));
			if (p8_audio_noiz(instrument)) noiz = true;
			if (p8_audio_buzz(instrument)) buzz = true;
		}
	}
	float vol = sample.y * 0.32 * master;
	if (p8_ch_is_mus[ch]) vol *= p8_mus_fade_vol;

	if (vol <= 0.001)
	{
		if (p8_ch_table[ch] >= 0 && p8_ch_last_vol[ch] > 0)
			p8_wavetable_play(ch, p8_ch_table[ch], p8_ch_last_speed[ch], 0, p8_ch_table_dampen[ch], p8_ch_table_detune[ch], p8_ch_table_distort[ch]);
		if (p8_ch_playing[ch] && p8_ch_last_vol[ch] > 0)
		{
			sound7(p8_snd_ent[ch], CH_TRIGGER_SINGLE, "", 0, ATTN_NONE, p8_ch_last_speed[ch], P8_SND_FORCELOOP);
			if (p8_ch_last_detune[ch])
				sound7(p8_snd_ent[ch], P8_DETUNE_CHANNEL, "", 0, ATTN_NONE, p8_ch_last_speed[ch], P8_SND_FORCELOOP);
			p8_ch_last_vol[ch] = 0;
		}
		if (reverb > 0 || p8_audio_reverb_active(ch))
			p8_audio_tick_reverb(ch, dt, master, 0, -999, 0, 0);
		return;
	}

	int base_wave = sample.z;
	if (base_wave >= 8)
	{
		if (p8_ch_playing[ch]) p8_audio_stop_output(ch);
		int wt_sid = base_wave - 8;
		int wt_dampen = max(dampen, p8_audio_dampen(wt_sid));
		int wt_detune = max(detune, p8_audio_detune(wt_sid));
		int wt_reverb = max(reverb, p8_audio_reverb(wt_sid));
		p8_wavetable_play(ch, wt_sid, sample.x, vol, wt_dampen, wt_detune, hw_dist);
		if (wt_reverb > 0 || p8_audio_reverb_active(ch))
		{
			vector rf = ((wt_reverb > 0) ? p8_wavetable_reverb_feed(ch, wt_sid, sample.x, vol, wt_dampen) : '-999 0 0');
			p8_audio_tick_reverb(ch, dt, master, wt_reverb, rf.x, rf.y, rf.z);
		}
		return;
	}
	if (p8_ch_table[ch] >= 0) p8_wavetable_stop(ch);
	if (hw_dist > 0)
	{
		buzz = true;
		if (hw_dist == 2) vol *= 0.85;
	}
	float speed = bound(1, sample.x * 100, 980);
	int wave;
	if (base_wave == 6 && noiz)
	{
		// PICO-8 noiz switches instrument 6 to pitched sample-and-hold white noise (linear pitch rate).
		wave = 48 + dampen;
	}
	else
	{
		if (base_wave == 6) // Ordinary noise uses a gentler pitch-rate curve.
			speed = bound(20, 148 + 54 * log(sample.x) / log(2), 400);
		wave = base_wave + 8 * dampen + ((buzz) ? 24 : 0);
	}
	bool restart = !p8_ch_playing[ch] || wave != p8_ch_last_wave[ch];
	bool detune_changed = (detune != p8_ch_last_detune[ch]);
	if (p8_snd_ent[ch] && (restart || detune_changed || fabs(speed - p8_ch_last_speed[ch]) > 0.1
		|| fabs(vol - p8_ch_last_vol[ch]) > 0.001))
	{
		setorigin(p8_snd_ent[ch], view_origin);
		float main_vol = ((detune > 0 && base_wave != 7) ? vol * (5.0 / 6.0) : vol);
		sound7(p8_snd_ent[ch], CH_TRIGGER_SINGLE, ((restart) ? P8_WAVE_SND[wave] : ""),
			main_vol, ATTN_NONE, speed, P8_SND_FORCELOOP);
		if (detune > 0)
		{
			// Measured on Education 0.2.7:
			// triangle: 0.75x (detune1) / 1.5x (detune2); phaser: 0.975x / 1.9815x;
			// other built-in waveforms: 0.99485x (detune1) / octave-up 1.9897x (detune2).
			float dratio;
			if (base_wave == 0) dratio = ((detune == 1) ? 0.75 : 1.5);
			else if (base_wave == 7) dratio = ((detune == 1) ? 0.975 : 1.9815);
			else dratio = ((detune == 1) ? 0.99485 : 1.9897);
			float dspeed = bound(1, speed * dratio, 980);
			float det_vol = ((base_wave == 7) ? vol * 0.5 : vol * (5.0 / 12.0));
			bool drestart = restart || !p8_ch_last_detune[ch];
			sound7(p8_snd_ent[ch], P8_DETUNE_CHANNEL, ((drestart) ? P8_WAVE_SND[wave] : ""),
				det_vol, ATTN_NONE, dspeed, P8_SND_FORCELOOP);
		}
		else if (p8_ch_last_detune[ch])
			sound7(p8_snd_ent[ch], P8_DETUNE_CHANNEL, "misc/null.wav", 0, ATTN_NONE, 100, 0);
		p8_ch_playing[ch] = 1;
		p8_ch_last_wave[ch] = wave;
		p8_ch_last_speed[ch] = speed;
		p8_ch_last_vol[ch] = vol;
		p8_ch_last_detune[ch] = detune;
	}
	if (reverb > 0 || p8_audio_reverb_active(ch))
		p8_audio_tick_reverb(ch, dt, master, reverb, wave, speed, vol);
}

void p8_audio_tick(float dt, bool audible)
{
	if (!p8_audio_inited || dt <= 0) return;
	// 0x5f2f == 1 pauses audio playback and sequencing without losing channel positions.
	if (p8_hw_ram[0x2f] == 1)
	{
		for (int ch = 0; ch < 4; ++ch)
		{
			p8_audio_stop_output(ch);
			p8_audio_stop_reverb(ch);
		}
		return;
	}
	dt = min(dt, 0.1);
	float ticks = dt * P8_AUDIO_TICKS_PER_SECOND;
	float master = ((audible && !autocvar_cl_p8_muted) ? bound(0, autocvar_cl_p8_volume, 1) : 0);
	float hw_half_clock = p8_hw_ram[0x40];
	float mticks = ((hw_half_clock & 1) ? ticks * 0.5 : ticks);

	if (p8_mus_fade_rate != 0)
	{
		p8_mus_fade_vol = bound(0, p8_mus_fade_vol + p8_mus_fade_rate * dt, 1);
		if (p8_mus_fade_stop && p8_mus_fade_vol <= 0) p8_audio_stop_music();
		else if (!p8_mus_fade_stop && p8_mus_fade_vol >= 1) p8_mus_fade_rate = 0;
	}

	while (p8_mus_pat >= 0 && mticks >= p8_mus_length - p8_mus_ticks)
	{
		float until_end = p8_mus_length - p8_mus_ticks;
		float raw_until = ((hw_half_clock & 1) ? until_end * 2 : until_end);
		for (int ch = 0; ch < 4; ++ch)
			p8_audio_advance_channel(ch, ((hw_half_clock & BIT(ch)) ? raw_until * 0.5 : raw_until));
		mticks -= until_end;
		ticks = max(0, ticks - raw_until);
		int next = p8_mus_pat + 1;
		int flags = p8_mus_fl[p8_mus_pat];
		if (flags & 4) next = -1;
		else if (flags & 2)
			while (--next > 0 && !(p8_mus_fl[next] & 1)) {}
		++p8_mus_pat_count;
		p8_audio_start_pattern(next);
	}
	for (int ch = 0; ch < 4; ++ch)
	{
		p8_audio_advance_channel(ch, ((hw_half_clock & BIT(ch)) ? ticks * 0.5 : ticks));
		p8_audio_render_channel(ch, master, dt);
	}
	if (p8_mus_pat >= 0) p8_mus_ticks += mticks;
}

float p8_audio_stat(float s)
{
	if (s >= 46 && s <= 49) return p8_ch_sfx[floor(s - 46)];
	if (s >= 50 && s <= 53)
	{
		int ch = floor(s - 50);
		return ((p8_ch_sfx[ch] >= 0) ? floor(p8_voice_note[ch]) : -1);
	}
	if (s == 54) return p8_mus_pat;
	if (s == 55) return p8_mus_pat_count;
	if (s == 56) return floor(p8_mus_ticks);
	if (s == 57) return (p8_mus_pat >= 0);
	return 0;
}
#endif
