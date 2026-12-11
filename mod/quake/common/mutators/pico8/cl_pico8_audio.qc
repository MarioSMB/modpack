#include "pico8.qh"

#ifdef CSQC
// PICO-8 4-channel chiptune SFX & Music sequencer driven by DarkPlaces sound7()
// Uses looped waveform WAVs sound/p8/w0.wav..w7.wav tuned to PICO-8 pitch 24 (C2 = 261.6256 Hz).

const string P8_WAVE_SND[8] = {
	"p8/w0.wav", "p8/w1.wav", "p8/w2.wav", "p8/w3.wav",
	"p8/w4.wav", "p8/w5.wav", "p8/w6.wav", "p8/w7.wav"
};
const float P8_SND_FORCELOOP = 2; // DarkPlaces CHANNELFLAG_FORCELOOP (1 << 1)

// 64 SFX slots: speed, loop start, loop end, and raw PICO-8 RAM (0x3200..0x42ff, 4352 bytes packed 2 bytes/float)
float p8_sfx_spd[64];
float p8_sfx_l0[64];
float p8_sfx_l1[64];
float p8_sfx_has[64];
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
float p8_ch_note[4];      // fractional note position (0..32)
float p8_ch_end[4];       // stop note index (usually 32)
float p8_ch_is_mus[4];    // 1 if owned by music sequencer
float p8_ch_prev_pitch[4];
float p8_ch_last_wave[4];
float p8_ch_last_speed[4];
float p8_ch_last_vol[4];
float p8_ch_playing[4];

// Music sequencer state
float p8_mus_pat;         // current pattern, -1 if stopped
float p8_mus_mask;        // channel mask bitfield
float p8_mus_loop_start;  // most recent loop-start pattern
float p8_mus_pat_count;   // patterns played
float p8_mus_ticks;       // ticks elapsed in current pattern
float p8_mus_fade_vol;    // 0..1 fade multiplier
float p8_mus_fade_rate;   // per-second fade delta (negative = fade out, positive = fade in)
float p8_mus_fade_stop;   // 1 if stopping once fade hits 0
float p8_audio_inited;
float p8_audio_clock;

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
	for (int i = 0; i < 8; ++i)
		precache_sound(P8_WAVE_SND[i]);
	precache_sound("weapons/gameboy_blip.wav");
	precache_sound("weapons/gameboy_poweron.wav");
	for (int ch = 0; ch < 4; ++ch)
	{
		p8_snd_ent[ch] = new_pure(p8_snd_ch);
		p8_ch_sfx[ch] = -1;
		p8_ch_last_wave[ch] = -1;
		p8_ch_playing[ch] = 0;
	}
	p8_mus_pat = -1;
	p8_mus_fade_vol = 1;
}

void p8_audio_stop_channel(int ch)
{
	if (p8_snd_ent[ch] && p8_ch_playing[ch])
		sound7(p8_snd_ent[ch], CH_TRIGGER_SINGLE, "misc/null.wav", 0, ATTN_NONE, 100, 0);
	p8_ch_sfx[ch] = -1;
	p8_ch_note[ch] = 0;
	p8_ch_end[ch] = 32;
	p8_ch_is_mus[ch] = 0;
	p8_ch_last_wave[ch] = -1;
	p8_ch_last_speed[ch] = 0;
	p8_ch_last_vol[ch] = 0;
	p8_ch_playing[ch] = 0;
}

void p8_audio_stop_all()
{
	if (!p8_audio_inited) return;
	for (int ch = 0; ch < 4; ++ch)
		p8_audio_stop_channel(ch);
	p8_mus_pat = -1;
	p8_mus_fade_rate = 0;
	p8_mus_fade_stop = 0;
	p8_mus_fade_vol = 1;
}

void p8_audio_reset()
{
	p8_audio_init();
	p8_audio_stop_all();
	for (int i = 0; i < 64; ++i)
	{
		p8_sfx_spd[i] = 16;
		p8_sfx_l0[i] = 0;
		p8_sfx_l1[i] = 0;
		p8_sfx_has[i] = 0;
		p8_mus_fl[i] = 0;
		for (int c = 0; c < 4; ++c)
			p8_mus_ch[i * 4 + c] = 64 + c; // disabled bit 0x40 set
	}
	for (int i = 0; i < 2176; ++i) { p8_sfx_ram[i] = 0; p8_sfx_rom[i] = 0; }
	for (int i = 0; i < 128; ++i) { p8_mus_ram[i] = 0; p8_mus_rom[i] = 0; }
	p8_mus_pat = -1;
	p8_mus_mask = 0;
	p8_mus_loop_start = 0;
	p8_mus_pat_count = 0;
	p8_mus_ticks = 0;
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
	if (idx & 1) p8_sfx_ram[wi] = (w & 255) + v * 256;
	else p8_sfx_ram[wi] = v + floor(w / 256) * 256;
	int sid = floor(idx / 68);
	int bo = idx - sid * 68;
	p8_sfx_has[sid] = 1;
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

void p8_audio_set_sfx(float id, string hex)
{
	int sid = floor(id);
	if (sid < 0 || sid >= 64) return;
	if (strlen(hex) < 168) return;
	p8_sfx_has[sid] = 1;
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
		int o = 8 + n * 5;
		float pitch = p8_hex2(hex, o) & 63;
		float wave = p8_digit(str2chr(hex, o + 2));
		float vol = p8_digit(str2chr(hex, o + 3));
		float fx = p8_digit(str2chr(hex, o + 4));
		if (wave < 0) wave = 0;
		if (vol < 0) vol = 0;
		if (fx < 0) fx = 0;
		float w = pitch + (wave & 7) * 64 + (vol & 7) * 512 + (fx & 7) * 4096 + ((wave >= 8) ? 32768 : 0);
		p8_sfx_ram[wbase + n] = w;
		p8_sfx_rom[wbase + n] = w;
	}
}

float p8_sfx_note_at(int sid, int n)
{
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

void p8_audio_start_pattern(int pat)
{
	if (pat < 0 || pat >= 64)
	{
		p8_mus_pat = -1;
		return;
	}
	p8_mus_pat = pat;
	p8_mus_ticks = 0;
	if (p8_mus_fl[pat] & 1)
		p8_mus_loop_start = pat;

	for (int ch = 0; ch < 4; ++ch)
	{
		float cid = p8_mus_ch[pat * 4 + ch];
		if (cid & 64)
		{
			if (p8_ch_is_mus[ch])
				p8_audio_stop_channel(ch);
			continue;
		}
		int sid = floor(cid) & 63;
		// Only take channel if idle or already playing music (or masked for music)
		if (p8_ch_sfx[ch] < 0 || p8_ch_is_mus[ch] || (p8_mus_mask & BIT(ch)))
		{
			p8_ch_sfx[ch] = sid;
			p8_ch_note[ch] = 0;
			p8_ch_end[ch] = 32;
			p8_ch_is_mus[ch] = 1;
			p8_ch_prev_pitch[ch] = 24;
			p8_ch_last_wave[ch] = -1;
		}
	}
}

void p8_sfx_play(float n, float ch, float ofs, float len)
{
	p8_audio_init();
	int sid = floor(n);
	int c = floor(ch);

	if (sid == -1)
	{
		if (c >= 0 && c < 4) p8_audio_stop_channel(c);
		else for (int i = 0; i < 4; ++i) p8_audio_stop_channel(i);
		return;
	}
	if (sid == -2)
	{
		// Release loop on channel(s)
		if (c >= 0 && c < 4) p8_ch_end[c] = 32;
		return;
	}
	if (sid < 0 || sid >= 64) return;

	if (c < 0 || c >= 4)
	{
		// Pick first free non-masked channel, else steal highest non-masked channel
		c = -1;
		for (int i = 3; i >= 0; --i)
		{
			if (p8_mus_pat >= 0 && (p8_mus_mask & BIT(i))) continue;
			if (p8_ch_sfx[i] < 0) { c = i; break; }
		}
		if (c < 0)
		{
			for (int i = 3; i >= 0; --i)
			{
				if (p8_mus_pat >= 0 && (p8_mus_mask & BIT(i))) continue;
				if (!p8_ch_is_mus[i]) { c = i; break; }
			}
		}
		if (c < 0) c = 3;
	}

	float start_note = bound(0, floor(ofs), 31);
	float end_note = ((len > 0) ? bound(start_note + 1, start_note + floor(len), 32) : 32);
	p8_ch_sfx[c] = sid;
	p8_ch_note[c] = start_note;
	p8_ch_end[c] = end_note;
	p8_ch_is_mus[c] = 0;
	p8_ch_prev_pitch[c] = 24;
	p8_ch_last_wave[c] = -1;
}

void p8_music_play(float n, float fade_ms, float mask)
{
	p8_audio_init();
	int pat = floor(n);
	p8_mus_mask = floor(mask) & 15;

	if (pat < 0)
	{
		if (fade_ms > 0 && p8_mus_pat >= 0)
		{
			p8_mus_fade_rate = -1000 / max(1, fade_ms);
			p8_mus_fade_stop = 1;
		}
		else
		{
			for (int ch = 0; ch < 4; ++ch)
				if (p8_ch_is_mus[ch]) p8_audio_stop_channel(ch);
			p8_mus_pat = -1;
			p8_mus_fade_rate = 0;
			p8_mus_fade_stop = 0;
			p8_mus_fade_vol = 1;
		}
		return;
	}
	if (pat >= 64) return;
	p8_mus_loop_start = pat;
	p8_mus_pat_count = 0;
	if (fade_ms > 0)
	{
		p8_mus_fade_vol = 0.01;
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

void p8_audio_tick(float dt, bool audible)
{
	if (!p8_audio_inited) return;
	if (dt <= 0) return;
	if (dt > 0.1) dt = 0.1;
	p8_audio_clock += dt;

	float master = ((audible && !autocvar_cl_p8_muted) ? bound(0, autocvar_cl_p8_volume, 1) : 0);

	// Update music fade envelope
	if (p8_mus_fade_rate != 0)
	{
		p8_mus_fade_vol = bound(0, p8_mus_fade_vol + p8_mus_fade_rate * dt, 1);
		if (p8_mus_fade_stop && p8_mus_fade_vol <= 0)
		{
			for (int ch = 0; ch < 4; ++ch)
				if (p8_ch_is_mus[ch]) p8_audio_stop_channel(ch);
			p8_mus_pat = -1;
			p8_mus_fade_rate = 0;
			p8_mus_fade_stop = 0;
			p8_mus_fade_vol = 1;
		}
		else if (!p8_mus_fade_stop && p8_mus_fade_vol >= 1)
			p8_mus_fade_rate = 0;
	}

	bool mus_advance = false;
	// Pick primary music channel (first non-looping channel, else first active music channel) to drive pattern end
	int mus_driver = -1;
	if (p8_mus_pat >= 0)
	{
		for (int ch = 0; ch < 4; ++ch)
		{
			if (!p8_ch_is_mus[ch] || p8_ch_sfx[ch] < 0) continue;
			int sid = p8_ch_sfx[ch];
			if (p8_sfx_l1[sid] <= p8_sfx_l0[sid]) { mus_driver = ch; break; }
			if (mus_driver < 0) mus_driver = ch;
		}
	}

	for (int ch = 0; ch < 4; ++ch)
	{
		int sid = p8_ch_sfx[ch];
		if (sid < 0 || !p8_sfx_has[sid])
		{
			if (p8_ch_playing[ch]) p8_audio_stop_channel(ch);
			continue;
		}

		float spd = max(1, p8_sfx_spd[sid]);
		// PICO-8 note duration: speed * (183 / 22050) seconds (~speed / 120.49)
		float note_dur = spd / 120.49;
		float prev_idx = floor(p8_ch_note[ch]);
		p8_ch_note[ch] += dt / note_dur;
		if (ch == mus_driver) p8_mus_ticks += dt / note_dur;

		float l0 = p8_sfx_l0[sid], l1 = p8_sfx_l1[sid];
		if (l1 > l0 && p8_ch_note[ch] >= l1 && (!p8_ch_is_mus[ch] || ch != mus_driver))
		{
			p8_ch_note[ch] = l0 + (p8_ch_note[ch] - l1);
		}
		else if (p8_ch_note[ch] >= p8_ch_end[ch])
		{
			if (p8_ch_is_mus[ch] && ch == mus_driver)
				mus_advance = true;
			p8_audio_stop_channel(ch);
			continue;
		}

		int idx = bound(0, floor(p8_ch_note[ch]), 31);
		float frac = p8_ch_note[ch] - idx;
		float packed = p8_sfx_note_at(sid, idx);
		float pitch = packed & 63;
		float wave = floor(packed / 64) & 15;
		float vol = floor(packed / 1024) & 7;
		float fx = floor(packed / 8192) & 7;

		if (idx != prev_idx && idx > 0)
		{
			float pp = p8_sfx_note_at(sid, idx - 1);
			p8_ch_prev_pitch[ch] = pp & 63;
		}

		// Apply PICO-8 note effects (headroom-scaled so 4 channels never clip)
		float eff_pitch = pitch;
		float eff_vol = (vol / 7.0) * 0.32 * master;
		if (p8_ch_is_mus[ch]) eff_vol *= p8_mus_fade_vol;

		if (fx == 1) // Slide from previous note
			eff_pitch = p8_ch_prev_pitch[ch] + (pitch - p8_ch_prev_pitch[ch]) * frac;
		else if (fx == 2) // Vibrato (~7.5 Hz, +-0.5 semitone)
			eff_pitch = pitch + 0.5 * sin(p8_audio_clock * 47.12);
		else if (fx == 3) // Drop
			eff_pitch = pitch * (1 - frac);
		else if (fx == 4) // Fade in
			eff_vol *= frac;
		else if (fx == 5) // Fade out
			eff_vol *= (1 - frac);
		else if (fx == 6 || fx == 7) // Fast / slow arpeggio across 4-note group
		{
			float grp = floor(idx / 4) * 4;
			float step = floor(p8_audio_clock * ((fx == 6) ? 30 : 15)) & 3;
			float ap = p8_sfx_note_at(sid, grp + step);
			eff_pitch = ap & 63;
		}

		if (eff_vol <= 0.004)
		{
			if (p8_ch_playing[ch] && p8_ch_last_vol[ch] > 0)
			{
				// Mute smoothly in-place on CH_TRIGGER_SINGLE without restarting or spawning overlapping voices
				sound7(p8_snd_ent[ch], CH_TRIGGER_SINGLE, "", 0, ATTN_NONE, max(20, p8_ch_last_speed[ch]), P8_SND_FORCELOOP);
				p8_ch_last_vol[ch] = 0;
			}
			continue;
		}

		int wi = floor(wave) & 7;
		// Base WAVs are tuned to pitch 24 (C2 = 261.6256 Hz)
		float speed_pct = bound(18, 100 * pow(2, (eff_pitch - 24) / 12), 980);
		if (wi == 6) // Noise scales more gently so drums stay punchy
			speed_pct = bound(20, 40 + eff_pitch * 4.5, 400);

		bool start_new_wave = (!p8_ch_playing[ch] || wi != p8_ch_last_wave[ch]);
		bool modulate_live = (!start_new_wave && (
			fabs(speed_pct - p8_ch_last_speed[ch]) > max(0.5, p8_ch_last_speed[ch] * 0.005)
			|| fabs(eff_vol - p8_ch_last_vol[ch]) > 0.015));

		if ((start_new_wave || modulate_live) && p8_snd_ent[ch])
		{
			setorigin(p8_snd_ent[ch], view_origin);
			if (start_new_wave)
			{
				// Start looped waveform ONCE on dedicated single channel (CH_TRIGGER_SINGLE)
				sound7(p8_snd_ent[ch], CH_TRIGGER_SINGLE, P8_WAVE_SND[wi], eff_vol, ATTN_NONE, speed_pct, P8_SND_FORCELOOP);
				p8_ch_playing[ch] = 1;
				p8_ch_last_wave[ch] = wi;
			}
			else
			{
				// DarkPlaces changevolume_sfx (""): updates volume & pitch in-place with ZERO buffer restarts or clicks!
				sound7(p8_snd_ent[ch], CH_TRIGGER_SINGLE, "", eff_vol, ATTN_NONE, speed_pct, P8_SND_FORCELOOP);
			}
			p8_ch_last_speed[ch] = speed_pct;
			p8_ch_last_vol[ch] = eff_vol;
		}
	}

	if (mus_advance && p8_mus_pat >= 0)
	{
		int cur = floor(p8_mus_pat);
		float fl = p8_mus_fl[cur];
		p8_mus_pat_count += 1;
		if (fl & 4) // Stop flag
		{
			p8_mus_pat = -1;
		}
		else if (fl & 2) // Loop back to loop start
		{
			p8_audio_start_pattern(floor(p8_mus_loop_start));
		}
		else if (cur + 1 < 64)
		{
			p8_audio_start_pattern(cur + 1);
		}
		else
		{
			p8_mus_pat = -1;
		}
	}
}

float p8_audio_stat(float s)
{
	if (s >= 46 && s <= 49) return p8_ch_sfx[floor(s - 46)];
	if (s >= 50 && s <= 53)
	{
		int ch = floor(s - 50);
		return ((p8_ch_sfx[ch] >= 0) ? floor(p8_ch_note[ch]) : -1);
	}
	if (s == 54) return p8_mus_pat;
	if (s == 55) return p8_mus_pat_count;
	if (s == 56) return floor(p8_mus_ticks);
	if (s == 57) return (p8_mus_pat >= 0);
	return 0;
}
#endif
