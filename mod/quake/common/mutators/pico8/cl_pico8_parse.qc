// Native PICO-8 (.p8) lexer, parser, and scope/capture compiler in Client-Side QuakeC (CSQC).
// Direct port of tools/pico-8/pico-8.js so plain-text data/p8/*.p8 cartridges load directly
// into the cl_pico8.qc runtime with zero pre-compilation step.
//
// Loading state phases (extending cl_pico8.qc's p8_loading):
//   10 = reading .p8 lines & asset sections (__gfx__/__map__/__gff__/__sfx__/__music__/__lua__)
//   11 = incremental lexing of __lua__ lines into token string buffers (0 edicts)
//   12 = incremental recursive-descent parsing of top-level statements directly into p8_node entities
//   13 = in-place lexical capture analysis & local/upvalue slot assignment
//   14 = incremental node finalization (p8_k, p8_multi, slot fields, argument positions) -> boot!

// DarkPlaces DP_QC_STRINGBUFFERS_EXT_WIP builtin #535 (declared in dpextensions.qc/menudefs.qc, omitted from csprogsdefs.qc)
float(string filename, float bufhandle) p8_buf_loadfile = #535;

// ---- P8SCII Unicode glyph mapping
// 179 entries for U+3041..U+30F3 (Hiragana/Katakana + dakuten/handakuten), 2 hex chars each
const string P8P_KANA =
	"009a009b009c009d009e9f00a000a100a200a300a400a500a600a700a800a900aa00c8ab00ac00ad"
	"00aeafb0b1b2b30000b40000b50000b60000b70000b8b9babbbcc9bdcabecbbfc0c1c2c3c400c500"
	"00c6c7000000000000001e1f0000000000cc00cd00ce00cf00d0d100d200d300d400d500d600d700"
	"d800d900da00db00dc00fadd00de00df00e0e1e2e3e4e50000e60000e70000e80000e90000eaebec"
	"edeefbeffcf0fdf1f2f3f4f5f600f70000f8f9";

float p8p_glyph_code(float cp)
{
	if (cp == 65039) return -1; // U+FE0F variation selector-16 (skip)
	if (cp == 165) return 26;   // ¥
	if (cp >= 12353 && cp <= 12531)
	{
		float idx = (cp - 12353) * 2;
		float v = p8_digit(str2chr(P8P_KANA, idx)) * 16 + p8_digit(str2chr(P8P_KANA, idx + 1));
		if (v > 0) return v;
	}
	switch (cp)
	{
		case 9646: return 16;   // ▮
		case 9632: return 17;   // ■
		case 9633: return 18;   // □
		case 8281: return 19;   // ⁙
		case 8280: return 20;   // ⁘
		case 8214: return 21;   // ‖
		case 9664: return 22;   // ◀
		case 9654: return 23;   // ▶
		case 12300: return 24;  // 「
		case 12301: return 25;  // 」
		case 8226: return 27;   // •
		case 12289: return 28;  // 、
		case 12290: return 29;  // 。
		case 9675: return 127;  // ○
		case 9608: return 128;  // █
		case 9618: return 129;  // ▒
		case 128049: return 130;// 🐱
		case 11015: return 131; // ⬇️
		case 9617: return 132;  // ░
		case 10045: return 133; // ✽
		case 9679: return 134;  // ●
		case 9829: return 135;  // ♥
		case 9737: return 136;  // ☉
		case 50883: return 137; // 웃
		case 8962: return 138;  // ⌂
		case 11013: return 139; // ⬅️
		case 128528: return 140;// 😐
		case 9834: return 141;  // ♪
		case 127358: return 142;// 🅾️
		case 9670: return 143;  // ◆
		case 8230: return 144;  // …
		case 10145: return 145; // ➡️
		case 9733: return 146;  // ★
		case 10711: return 147; // ⧗
		case 11014: return 148; // ⬆️
		case 711: return 149;   // ˇ
		case 8743: return 150;  // ∧
		case 10062: return 151; // ❎
		case 9636: return 152;  // ▤
		case 9637: return 153;  // ▥
		case 9692: return 254;  // ◜
		case 9693: return 255;  // ◝
	}
	if (cp < 256) return cp;
	return 63; // '?'
}

// ---- token kinds
const float TK_EOF = 0;
const float TK_NAME = 1, TK_NUM = 2, TK_STR = 3;
// keywords (10..31)
const float TK_AND = 10, TK_BREAK = 11, TK_DO = 12, TK_ELSE = 13, TK_ELSEIF = 14, TK_END = 15;
const float TK_FALSE = 16, TK_FOR = 17, TK_FUNCTION = 18, TK_GOTO = 19, TK_IF = 20, TK_IN = 21;
const float TK_LOCAL = 22, TK_NIL = 23, TK_NOT = 24, TK_OR = 25, TK_REPEAT = 26, TK_RETURN = 27;
const float TK_THEN = 28, TK_TRUE = 29, TK_UNTIL = 30, TK_WHILE = 31;
// binary / unary operators (40..69)
const float TK_PLUS = 40, TK_MINUS = 41, TK_STAR = 42, TK_SLASH = 43, TK_IDIV = 44, TK_MOD = 45, TK_POW = 46;
const float TK_CAT = 47, TK_EQ = 48, TK_NE = 49, TK_LT = 50, TK_LE = 51, TK_GT = 52, TK_GE = 53;
const float TK_BAND = 54, TK_BOR = 55, TK_BXOR = 56, TK_SHL = 57, TK_SHR = 58, TK_LSHR = 59, TK_ROTL = 60, TK_ROTR = 61;
const float TK_HASH = 62, TK_TILDE = 63, TK_AT = 64, TK_DOLLAR = 65;
// compound assignments (70..86)
const float TK_ADD_EQ = 70, TK_SUB_EQ = 71, TK_MUL_EQ = 72, TK_DIV_EQ = 73, TK_IDIV_EQ = 74, TK_MOD_EQ = 75;
const float TK_POW_EQ = 76, TK_CAT_EQ = 77, TK_BOR_EQ = 78, TK_BAND_EQ = 79, TK_BXOR_EQ = 80;
const float TK_SHL_EQ = 81, TK_SHR_EQ = 82, TK_LSHR_EQ = 83, TK_ROTL_EQ = 84, TK_ROTR_EQ = 85;
// punctuation (90..109)
const float TK_ASSIGN = 90, TK_LPAREN = 91, TK_RPAREN = 92, TK_LBRACE = 93, TK_RBRACE = 94;
const float TK_LBRACK = 95, TK_RBRACK = 96, TK_SEMI = 97, TK_COLON = 98, TK_DCOLON = 99;
const float TK_COMMA = 100, TK_DOT = 101, TK_DOTS = 102, TK_QUEST = 103;

// ---- parser temporary buffers & state (all freed on finish or error)
float p8p_lines_buf = -1;
float p8p_lua_buf = -1;
float p8p_tk_buf = -1;
float p8p_tl_buf = -1;
float p8p_te_buf = -1;
float p8p_tv_buf = -1;
float p8p_tb_buf = -1;
float p8p_sc_name = -1;
float p8p_sc_decl = -1;
float p8p_sc_fn = -1;
float p8p_up_buf = -1;

float p8p_err, p8p_utf8;
float p8p_nlines, p8p_sec_idx, p8p_sec_kind, p8p_sec_any, p8p_gfx_r, p8p_map_r, p8p_sfx_r, p8p_mus_r;
string p8p_gff_acc;
float p8p_nlua, p8p_lex_row, p8p_lex_col, p8p_ntoks, p8p_inc_lb;
float p8p_pos, p8p_parse_depth, p8p_short_line, p8p_last_short_end;
entity p8p_main_proto, p8p_main_head, p8p_main_tail;
entity p8p_sh[256]; // string constant interning hash buckets (uses p8_hnx while compiling)

// Scope / capture / slot stacks (max 32 nested functions)
float p8p_sc_top;
float p8p_next_fn_id;
float p8p_fn_free[32];
float p8p_fn_max[32];
float p8p_fn_upcnt[32];
entity p8p_fn_uphead[32];
entity p8p_fn_uptail[32];

void p8p_cleanup()
{
	// Free any unconsumed chunked-string buffers owned by lexer tokens before deleting token buffers.
	if (p8p_tb_buf >= 0 && p8p_tv_buf >= 0)
	{
		for (float tk_i = 0; tk_i < p8p_ntoks; ++tk_i)
		{
			if (stof(bufstr_get(p8p_tb_buf, tk_i)) > 0)
			{
				float sb = stof(bufstr_get(p8p_tv_buf, tk_i));
				if (sb >= 0) buf_del(sb);
			}
		}
	}
	p8p_ntoks = 0;
	if (p8p_lines_buf >= 0) { buf_del(p8p_lines_buf); p8p_lines_buf = -1; }
	if (p8p_lua_buf >= 0) { buf_del(p8p_lua_buf); p8p_lua_buf = -1; }
	if (p8p_tk_buf >= 0) { buf_del(p8p_tk_buf); p8p_tk_buf = -1; }
	if (p8p_tl_buf >= 0) { buf_del(p8p_tl_buf); p8p_tl_buf = -1; }
	if (p8p_te_buf >= 0) { buf_del(p8p_te_buf); p8p_te_buf = -1; }
	if (p8p_tv_buf >= 0) { buf_del(p8p_tv_buf); p8p_tv_buf = -1; }
	if (p8p_tb_buf >= 0) { buf_del(p8p_tb_buf); p8p_tb_buf = -1; }
	if (p8p_sc_name >= 0) { buf_del(p8p_sc_name); p8p_sc_name = -1; }
	if (p8p_sc_decl >= 0) { buf_del(p8p_sc_decl); p8p_sc_decl = -1; }
	if (p8p_sc_fn >= 0) { buf_del(p8p_sc_fn); p8p_sc_fn = -1; }
	if (p8p_up_buf >= 0) { buf_del(p8p_up_buf); p8p_up_buf = -1; }
	for (float i = 0; i < 256; ++i) p8p_sh[i] = NULL;
	strcpy(p8p_gff_acc, "");
	p8p_main_proto = p8p_main_head = p8p_main_tail = NULL;
}

void p8p_fail(string msg, float line)
{
	if (p8p_err) return;
	p8p_err = 1;
	p8_loading = 0;
	if (line > 0) strcpy(p8_why, strcat("line ", ftos(line), ": ", msg));
	else strcpy(p8_why, msg);
	LOG_INFOF("p8 parse error: %s", p8_why);
	p8p_cleanup();
}

// ---- character reading with on-the-fly UTF-8 / P8SCII glyph decoding
float p8p_ch_start; // output: index where decoded non-skipped char started
float p8p_ch_next; // output: index after decoded char
float p8p_read_cp(string s, float pos, float slen)
{
	if (pos >= slen) { p8p_ch_next = pos; return -2; }
	float c = str2chr(s, pos);
	p8p_ch_next = pos + 1;
	if (c < 128) return c;
	if (!p8p_utf8 && c >= 192 && c <= 247)
	{
		if (c < 224 && pos + 1 < slen)
		{
			float b1 = str2chr(s, pos + 1);
			if (b1 >= 128 && b1 < 192) { p8p_ch_next = pos + 2; c = (c - 192) * 64 + (b1 - 128); }
		}
		else if (c < 240 && pos + 2 < slen)
		{
			float b1 = str2chr(s, pos + 1), b2 = str2chr(s, pos + 2);
			if (b1 >= 128 && b1 < 192 && b2 >= 128 && b2 < 192) { p8p_ch_next = pos + 3; c = (c - 224) * 4096 + (b1 - 128) * 64 + (b2 - 128); }
		}
		else if (pos + 3 < slen)
		{
			float b1 = str2chr(s, pos + 1), b2 = str2chr(s, pos + 2), b3 = str2chr(s, pos + 3);
			if (b1 >= 128 && b1 < 192 && b2 >= 128 && b2 < 192 && b3 >= 128 && b3 < 192)
			{
				p8p_ch_next = pos + 4;
				c = (c - 240) * 262144 + (b1 - 128) * 4096 + (b2 - 128) * 64 + (b3 - 128);
			}
		}
	}
	return p8p_glyph_code(c);
}

// Read next non-skipped P8SCII byte (0..255) at or after pos, skipping U+FE0F
float p8p_next_ch(string s, float pos, float slen)
{
	while (pos < slen)
	{
		p8p_ch_start = pos;
		float c = p8p_read_cp(s, pos, slen);
		pos = p8p_ch_next;
		if (c >= 0) return c;
	}
	p8p_ch_start = slen;
	p8p_ch_next = slen;
	return -2;
}

float p8p_is_id_start(float c)
{
	return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || (c >= 16 && c <= 31) || (c >= 128 && c <= 255);
}
float p8p_is_id_cont(float c)
{
	return p8p_is_id_start(c) || (c >= 48 && c <= 57);
}
float p8p_is_digit(float c) { return c >= 48 && c <= 57; }
float p8p_is_hex(float c) { return (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102); }
float p8p_is_space(float c) { return c == 32 || c == 9 || c == 13 || c == 10 || c == 11 || c == 12; }

string p8p_trim(string s)
{
	float n = strlen(s), a = 0, b = n;
	while (a < b && p8p_is_space(str2chr(s, a))) a += 1;
	while (b > a && p8p_is_space(str2chr(s, b - 1))) b -= 1;
	return substring(s, a, b - a);
}
string p8p_strip_cr(string s)
{
	float n = strlen(s);
	if (n > 0 && str2chr(s, n - 1) == 13) return substring(s, 0, n - 1);
	return s;
}
string p8p_pad_zero(string s, float want)
{
	float n = strlen(s);
	if (n > want) return substring(s, 0, want);
	string z = "00000000000000000000000000000000";
	while (n + 32 <= want) { s = strcat(s, z); n += 32; }
	if (n < want) s = strcat(s, substring(z, 0, want - n));
	return s;
}
float p8p_hex2(string s, float pos)
{
	float d0 = p8_digit(str2chr(s, pos)), d1 = p8_digit(str2chr(s, pos + 1));
	if (d0 < 0 || d1 < 0) return -1;
	return d0 * 16 + d1;
}

// ---- Phase 10: read .p8 sections and expand PICO-8 #include directives
float p8p_section_kind(string line)
{
	string tr = p8p_trim(line);
	float len = strlen(tr);
	if (substring(line, 0, 2) != "__" || len < 5 || substring(tr, len - 2, 2) != "__") return 0;
	for (float j = 2; j < len - 2; ++j)
	{
		float ch = str2chr(tr, j);
		if (ch >= 128 || !p8p_is_id_cont(ch)) return 0;
	}
	if (tr == "__lua__") return 1;
	if (tr == "__gfx__") return 2;
	if (tr == "__gff__") return 3;
	if (tr == "__map__") return 4;
	if (tr == "__sfx__") return 5;
	if (tr == "__music__") return 6;
	return 99;
}

float p8p_match_open_lb(string s, float pos, float slen)
{
	if (pos >= slen || str2chr(s, pos) != 91) return -1;
	float k = pos + 1;
	while (k < slen && str2chr(s, k) == 61) k += 1;
	if (k < slen && str2chr(s, k) == 91) return k - pos - 1;
	return -1;
}

void p8p_inc_scan_lb(string line)
{
	float slen = strlen(line), pos = 0;
	while (pos < slen)
	{
		if (p8p_inc_lb >= 0)
		{
			if (str2chr(line, pos) == 93)
			{
				float k = pos + 1;
				while (k < slen && str2chr(line, k) == 61) k += 1;
				if (k < slen && str2chr(line, k) == 93 && k - pos - 1 == p8p_inc_lb)
				{
					p8p_inc_lb = -1;
					pos = k + 1;
					continue;
				}
			}
			pos += 1;
			continue;
		}
		float c = str2chr(line, pos);
		float c1 = ((pos + 1 < slen) ? str2chr(line, pos + 1) : 0);
		if (c == 34 || c == 39)
		{
			pos += 1;
			while (pos < slen)
			{
				float sc = str2chr(line, pos);
				if (sc == 92) { pos += 2; continue; }
				pos += 1;
				if (sc == c) break;
			}
			continue;
		}
		if (c == 45 && c1 == 45)
		{
			float lv = p8p_match_open_lb(line, pos + 2, slen);
			if (lv >= 0) { p8p_inc_lb = lv; pos += 4 + lv; continue; }
			break;
		}
		if (c == 47 && c1 == 47) break;
		if (c == 91)
		{
			float lv2 = p8p_match_open_lb(line, pos, slen);
			if (lv2 >= 0) { p8p_inc_lb = lv2; pos += 2 + lv2; continue; }
		}
		pos += 1;
	}
}

bool p8p_safe_inc_path(string path)
{
	float len = strlen(path);
	if (len < 1 || len > 128 || strstrofs(path, "..", 0) >= 0) return false;
	float seg_len = 0, seg_first = 0, seg_last = 0;
	for (float i = 0; i < len; ++i)
	{
		float ch = str2chr(path, i);
		if (ch == 47)
		{
			if (seg_len < 1 || seg_first == 32 || seg_first == 46 || seg_last == 32 || seg_last == 46) return false;
			seg_len = 0;
			continue;
		}
		bool ok = (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || (ch >= 48 && ch <= 57)
			|| ch == 32 || ch == 45 || ch == 46 || ch == 95;
		if (!ok) return false;
		if (seg_len == 0) seg_first = ch;
		seg_last = ch;
		seg_len += 1;
	}
	if (seg_len < 1 || seg_first == 32 || seg_first == 46 || seg_last == 32 || seg_last == 46) return false;
	return true;
}

void p8p_append_lua_includes(string rawline)
{
	string tr = p8p_trim(rawline);
	if (p8p_inc_lb < 0 && substring(tr, 0, 9) == "#include ")
	{
		string inc = p8p_trim(substring(tr, 9, -1));
		string inc_path = inc;
		float want_tab = -1;
		float colon = strstrofs(inc, ":", 0);
		if (colon >= 0)
		{
			string tab_str = substring(inc, colon + 1, -1);
			float tlen = strlen(tab_str);
			bool all_digits = (tlen > 0);
			float tv = 0;
			for (float d = 0; d < tlen; ++d)
			{
				float dc = str2chr(tab_str, d);
				if (dc < 48 || dc > 57) { all_digits = false; break; }
				tv = tv * 10 + (dc - 48);
			}
			if (!all_digits) { p8p_fail(strcat("could not #include ", inc), p8_lines); return; }
			want_tab = tv;
			inc_path = substring(inc, 0, colon);
		}
		if (!p8p_safe_inc_path(inc_path))
		{
			p8p_fail(strcat("could not #include ", inc), p8_lines);
			return;
		}
		float ib = buf_create();
		float ok = 0;
		// When the active cart lives in a category subfolder (e.g. "puzzle/game"),
		// prefer sibling #include files in that same subfolder before falling back to data/p8/.
		float last_slash = -1;
		for (float si = 0, sl = strlen(p8_cart); si < sl; ++si)
			if (str2chr(p8_cart, si) == 47) last_slash = si;
		if (last_slash >= 0)
		{
			string cdir = substring(p8_cart, 0, last_slash + 1);
			ok = p8_buf_loadfile(strcat("data/p8/", cdir, inc_path), ib);
			if (!ok) ok = p8_buf_loadfile(strcat("p8/", cdir, inc_path), ib);
		}
		if (!ok) ok = p8_buf_loadfile(strcat("data/p8/", inc_path), ib);
		if (!ok) ok = p8_buf_loadfile(strcat("p8/", inc_path), ib);
		if (!ok)
		{
			buf_del(ib);
			p8p_fail(strcat("could not #include ", inc), p8_lines);
			return;
		}
		float in_n = buf_getsize(ib);
		bool has_sections = false;
		for (float j = 0; j < in_n; ++j)
		{
			if (p8p_section_kind(p8p_strip_cr(bufstr_get(ib, j))) > 0) { has_sections = true; break; }
		}
		float sec = ((has_sections) ? 0 : 1);
		float cur_tab = 0;
		for (float k = 0; k < in_n; ++k)
		{
			string il = p8p_strip_cr(bufstr_get(ib, k));
			if (has_sections)
			{
				float sk = p8p_section_kind(il);
				if (sk > 0) { sec = sk; continue; }
			}
			if (sec != 1) continue;
			if (want_tab >= 0 && substring(il, 0, 4) == "-->8")
			{
				cur_tab += 1;
				continue;
			}
			if (want_tab >= 0 && cur_tab != want_tab) continue;
			bufstr_set(p8p_lua_buf, p8p_nlua, il);
			p8p_nlua += 1;
			p8p_inc_scan_lb(il);
		}
		buf_del(ib);
		return;
	}
	bufstr_set(p8p_lua_buf, p8p_nlua, rawline);
	p8p_nlua += 1;
	p8p_inc_scan_lb(rawline);
}

float p8p_open(string cart)
{
	float lines = buf_create();
	if (lines < 0) return -1;
	if (p8_buf_loadfile(strcat("data/p8/", cart, ".p8"), lines)) return lines;
	if (p8_buf_loadfile(strcat("p8/", cart, ".p8"), lines)) return lines;
	buf_del(lines);
	return -1;
}

void p8p_start(float lines)
{
	p8p_err = 0;
	p8p_utf8 = cvar("utf8_enable");
	p8p_lines_buf = lines;
	p8p_nlines = buf_getsize(p8p_lines_buf);
	p8p_lua_buf = buf_create();
	p8p_tk_buf = buf_create();
	p8p_tl_buf = buf_create();
	p8p_te_buf = buf_create();
	p8p_tv_buf = buf_create();
	p8p_tb_buf = buf_create();
	p8p_sec_idx = 0; p8p_sec_kind = 0; p8p_sec_any = 0;
	p8p_gfx_r = 0; p8p_map_r = 0; p8p_sfx_r = 0; p8p_mus_r = 0;
	strcpy(p8p_gff_acc, "");
	p8p_nlua = 0; p8p_lex_row = 0; p8p_lex_col = 0; p8p_ntoks = 0; p8p_inc_lb = -1;
	p8p_pos = 0; p8p_parse_depth = 0; p8p_short_line = 0; p8p_last_short_end = 0;
	p8_loading = 10;
}

void p8p_step_sections(float budget)
{
	float t0 = gettime(GETTIME_HIRES);
	while (p8p_sec_idx < p8p_nlines && gettime(GETTIME_HIRES) - t0 < budget)
	{
		string line = p8p_strip_cr(bufstr_get(p8p_lines_buf, p8p_sec_idx));
		p8p_sec_idx += 1;
		p8_lines += 1;
		if (strlen(line) >= 16380)
			LOG_WARNF("p8: line %g reached DarkPlaces 16383-byte line limit and may be truncated", p8_lines);
		string tr = p8p_trim(line);
		float section = p8p_section_kind(line);
		if (section > 0)
		{
			p8p_sec_any = 1;
			p8p_sec_kind = section;
			continue;
		}
		if (p8p_sec_kind == 1)
		{
			p8p_append_lua_includes(line);
			if (p8p_err) return;
		}
		else if (p8p_sec_kind == 2 && tr != "" && p8p_gfx_r < 128)
		{
			strcpy(p8_gfxtext[p8p_gfx_r], p8p_pad_zero(tr, 128));
			p8p_gfx_r += 1;
		}
		else if (p8p_sec_kind == 3 && tr != "")
		{
			if (strlen(p8p_gff_acc) < 512)
			{
				string next_gff = strcat(p8p_gff_acc, tr);
				strcpy(p8p_gff_acc, next_gff);
			}
		}
		else if (p8p_sec_kind == 4 && tr != "" && p8p_map_r < 32)
		{
			strcpy(p8_maptext[p8p_map_r], p8p_pad_zero(tr, 256));
			p8p_map_r += 1;
		}
		else if (p8p_sec_kind == 5 && tr != "" && p8p_sfx_r < 64)
		{
			string h = p8p_pad_zero(tr, 168);
			float nz = 0;
			for (float k = 0; k < 168; ++k) if (str2chr(h, k) != 48) { nz = 1; break; }
			if (nz) p8_audio_set_sfx(p8p_sfx_r, h);
			p8p_sfx_r += 1;
		}
		else if (p8p_sec_kind == 6 && tr != "" && p8p_mus_r < 64)
		{
			if (strlen(tr) >= 11)
			{
				float fl = p8p_hex2(tr, 0);
				float p = 2;
				while (p < strlen(tr) && p8p_is_space(str2chr(tr, p))) p += 1;
				if (fl >= 0 && p + 8 <= strlen(tr))
				{
					float c0 = p8p_hex2(tr, p), c1 = p8p_hex2(tr, p + 2), c2 = p8p_hex2(tr, p + 4), c3 = p8p_hex2(tr, p + 6);
					if (c0 >= 0 && c1 >= 0 && c2 >= 0 && c3 >= 0 && (fl || c0 || c1 || c2 || c3))
						p8_audio_set_music(p8p_mus_r, fl, c0, c1, c2, c3);
				}
			}
			p8p_mus_r += 1;
		}
	}
	if (p8p_sec_idx >= p8p_nlines)
	{
		if (!p8p_sec_any)
		{
			// Bare Lua file without section headers
			LOG_INFOF("p8: warning: '%s.p8' has no PICO-8 section headers (__lua__/__gfx__/__map__/__sfx__/__music__); sprites, maps, and audio will be blank (extract full cart from .p8.png with 'node tools/pico-8/pico-8.mjs extract')", p8_cart);
			for (float j = 0; j < p8p_nlines; ++j)
			{
				p8p_append_lua_includes(p8p_strip_cr(bufstr_get(p8p_lines_buf, j)));
				if (p8p_err) return;
			}
		}
		for (float r = p8p_gfx_r; r < 128; ++r) strcpy(p8_gfxtext[r], p8p_pad_zero("", 128));
		for (float r2 = p8p_map_r; r2 < 32; ++r2) strcpy(p8_maptext[r2], p8p_pad_zero("", 256));
		strcpy(p8_gfftext, p8p_pad_zero(p8p_gff_acc, 512));
		strcpy(p8p_gff_acc, "");
		buf_del(p8p_lines_buf); p8p_lines_buf = -1;
		p8_loading = 11;
	}
}

// ---- Phase 11: incremental lexer
void p8p_push_tok_span(float tk, float line, float end_line, string val, float blen)
{
	bufstr_set(p8p_tk_buf, p8p_ntoks, ftos(tk));
	bufstr_set(p8p_tl_buf, p8p_ntoks, ftos(line));
	bufstr_set(p8p_te_buf, p8p_ntoks, ftos(end_line));
	if (val != "") bufstr_set(p8p_tv_buf, p8p_ntoks, val);
	else bufstr_set(p8p_tv_buf, p8p_ntoks, "");
	if (blen > 0) bufstr_set(p8p_tb_buf, p8p_ntoks, ftos(blen));
	else bufstr_set(p8p_tb_buf, p8p_ntoks, "");
	p8p_ntoks += 1;
}
void p8p_push_tok(float tk, float line, string val, float blen)
{
	p8p_push_tok_span(tk, line, line, val, blen);
}

float p8p_keyword(string w)
{
	float n = strlen(w);
	if (n < 2 || n > 8) return TK_NAME;
	if (w == "and") return TK_AND;
	if (w == "break") return TK_BREAK;
	if (w == "do") return TK_DO;
	if (w == "else") return TK_ELSE;
	if (w == "elseif") return TK_ELSEIF;
	if (w == "end") return TK_END;
	if (w == "false") return TK_FALSE;
	if (w == "for") return TK_FOR;
	if (w == "function") return TK_FUNCTION;
	if (w == "goto") return TK_GOTO;
	if (w == "if") return TK_IF;
	if (w == "in") return TK_IN;
	if (w == "local") return TK_LOCAL;
	if (w == "nil") return TK_NIL;
	if (w == "not") return TK_NOT;
	if (w == "or") return TK_OR;
	if (w == "repeat") return TK_REPEAT;
	if (w == "return") return TK_RETURN;
	if (w == "then") return TK_THEN;
	if (w == "true") return TK_TRUE;
	if (w == "until") return TK_UNTIL;
	if (w == "while") return TK_WHILE;
	return TK_NAME;
}

// Check for [=[... long bracket at s[pos], returning number of '=' or -1
float p8p_long_bracket(string s, float pos, float slen)
{
	if (pos >= slen || str2chr(s, pos) != 91) return -1;
	float j = pos + 1, eq = 0;
	while (j < slen && str2chr(s, j) == 61) { eq += 1; j += 1; }
	if (j < slen && str2chr(s, j) == 91) return eq;
	return -1;
}

// Incremental string-literal builder that seamlessly promotes to an O(1) chunked p8_sbuf
// on NUL or when length reaches P8_SBUF_MIN (avoiding DarkPlaces' 16383-byte VM_strcat limit).
float p8p_sb_buf, p8p_sb_ci, p8p_sb_cc, p8p_sb_len, p8p_sb_segc;
string p8p_sb_raw, p8p_sb_rseg, p8p_sb_chunk, p8p_sb_cseg;

void p8p_sb_begin()
{
	p8p_sb_buf = -1; p8p_sb_ci = 0; p8p_sb_cc = 0; p8p_sb_len = 0; p8p_sb_segc = 0;
	p8p_sb_raw = ""; p8p_sb_rseg = ""; p8p_sb_chunk = ""; p8p_sb_cseg = "";
}
void p8p_sb_emit_sbuf(float ch)
{
	p8p_sb_cseg = strcat(p8p_sb_cseg, p8_sbuf_enc[ch & 255]);
	p8p_sb_cc += 1;
	if ((p8p_sb_cc & 15) == 0) { p8p_sb_chunk = strcat(p8p_sb_chunk, p8p_sb_cseg); p8p_sb_cseg = ""; }
	if (p8p_sb_cc >= 256) { bufstr_set(p8p_sb_buf, p8p_sb_ci, p8p_sb_chunk); p8p_sb_chunk = ""; p8p_sb_ci += 1; p8p_sb_cc = 0; }
}
void p8p_sb_promote()
{
	p8p_sb_buf = buf_create();
	string prior = strcat(p8p_sb_raw, p8p_sb_rseg);
	p8p_sb_raw = ""; p8p_sb_rseg = ""; p8p_sb_segc = 0;
	float pn = strlen(prior);
	for (float pk = 0; pk < pn; ++pk) p8p_sb_emit_sbuf(str2chr(prior, pk));
}
void p8p_sb_add(float ch)
{
	ch = floor(ch) & 255;
	if (p8p_sb_buf < 0 && (ch == 0 || p8p_sb_len + 1 >= P8_SBUF_MIN)) p8p_sb_promote();
	p8p_sb_len += 1;
	if (p8p_sb_buf >= 0) { p8p_sb_emit_sbuf(ch); return; }
	p8p_sb_rseg = strcat(p8p_sb_rseg, chr2str(ch));
	p8p_sb_segc += 1;
	if (p8p_sb_segc >= 64) { p8p_sb_raw = strcat(p8p_sb_raw, p8p_sb_rseg); p8p_sb_rseg = ""; p8p_sb_segc = 0; }
}
void p8p_sb_finish(float start_line, float end_line)
{
	if (p8p_sb_buf >= 0)
	{
		if (p8p_sb_cseg != "") p8p_sb_chunk = strcat(p8p_sb_chunk, p8p_sb_cseg);
		if (p8p_sb_chunk != "") bufstr_set(p8p_sb_buf, p8p_sb_ci, p8p_sb_chunk);
		p8p_push_tok_span(TK_STR, start_line, end_line, ftos(p8p_sb_buf), p8p_sb_len);
	}
	else
	{
		p8p_push_tok_span(TK_STR, start_line, end_line, strcat(p8p_sb_raw, p8p_sb_rseg), 0);
	}
	p8p_sb_buf = -1; p8p_sb_raw = ""; p8p_sb_rseg = ""; p8p_sb_chunk = ""; p8p_sb_cseg = "";
}
void p8p_sb_abort()
{
	if (p8p_sb_buf >= 0) { buf_del(p8p_sb_buf); p8p_sb_buf = -1; }
	p8p_sb_raw = ""; p8p_sb_rseg = ""; p8p_sb_chunk = ""; p8p_sb_cseg = "";
}

// Scan long comment or long string across p8p_lua_buf starting right after [=[
void p8p_lex_long(float eq, float is_str, float start_line)
{
	string close = "]";
	for (float e = 0; e < eq; ++e) close = strcat(close, "=");
	close = strcat(close, "]");
	float clen = strlen(close);
	float first_nl = 1;
	if (is_str) p8p_sb_begin();
	while (p8p_lex_row < p8p_nlua)
	{
		string s = bufstr_get(p8p_lua_buf, p8p_lex_row);
		float slen = strlen(s);
		if (first_nl && p8p_lex_col >= slen)
		{
			// Immediate newline after [=[ is stripped per Lua spec
			first_nl = 0;
			p8p_lex_row += 1; p8p_lex_col = 0;
			continue;
		}
		first_nl = 0;
		float hit = strstrofs(s, close, p8p_lex_col);
		float endp = ((hit >= 0) ? hit : slen);
		if (is_str)
		{
			float p = p8p_lex_col;
			while (p < endp)
			{
				float ch = p8p_next_ch(s, p, endp);
				p = p8p_ch_next;
				if (ch < 0) break;
				p8p_sb_add(ch);
			}
		}
		if (hit >= 0)
		{
			p8p_lex_col = hit + clen;
			if (is_str) p8p_sb_finish(start_line, p8p_lex_row + 1);
			return;
		}
		if (is_str) p8p_sb_add(10);
		p8p_lex_row += 1; p8p_lex_col = 0;
	}
	if (is_str) { p8p_sb_abort(); p8p_fail("a long string not closed", start_line); }
}

// Lex quoted string literal ("..." or '...') with P8SCII escapes, \z, \<newline>, and NUL/long safety
void p8p_lex_string(float quote, float start_line)
{
	p8p_sb_begin();
	while (p8p_lex_row < p8p_nlua)
	{
		float row_before = p8p_lex_row;
		string s = bufstr_get(p8p_lua_buf, p8p_lex_row);
		float slen = strlen(s);
		while (p8p_lex_col < slen)
		{
			float ch = p8p_next_ch(s, p8p_lex_col, slen);
			p8p_lex_col = p8p_ch_next;
			if (ch < 0) break;
			if (ch == quote)
			{
				p8p_sb_finish(start_line, p8p_lex_row + 1);
				return;
			}
			if (ch == 92) // '\'
			{
				if (p8p_lex_col >= slen)
				{
					// Escaped newline across line break
					p8p_sb_add(10);
					p8p_lex_row += 1; p8p_lex_col = 0;
					break;
				}
				float e = p8p_next_ch(s, p8p_lex_col, slen);
				p8p_lex_col = p8p_ch_next;
				float outc = -1;
				if (e == 42) outc = 1;       // \*
				else if (e == 35) outc = 2;  // \#
				else if (e == 45) outc = 3;  // \-
				else if (e == 124) outc = 4; // \|
				else if (e == 43) outc = 5;  // \+
				else if (e == 94) outc = 6;  // \^
				else if (e == 97) outc = 7;  // \a
				else if (e == 98) outc = 8;  // \b
				else if (e == 116) outc = 9; // \t
				else if (e == 110) outc = 10;// \n
				else if (e == 118) outc = 11;// \v
				else if (e == 102) outc = 12;// \f
				else if (e == 114) outc = 13;// \r
				else if (e == 92 || e == 34 || e == 39) outc = e;
				else if (e >= 48 && e <= 57)
				{
					float dv = e - 48, dc = 1;
					while (dc < 3 && p8p_lex_col < slen)
					{
						float nd = str2chr(s, p8p_lex_col);
						if (nd < 48 || nd > 57) break;
						dv = dv * 10 + (nd - 48);
						p8p_lex_col += 1; dc += 1;
					}
					outc = dv & 255;
				}
				else if (e == 120) // \xHH
				{
					float h0 = ((p8p_lex_col < slen) ? p8_digit(str2chr(s, p8p_lex_col)) : -1);
					float h1 = ((p8p_lex_col + 1 < slen) ? p8_digit(str2chr(s, p8p_lex_col + 1)) : -1);
					if (h0 < 0) h0 = 0;
					if (h1 < 0) h1 = 0;
					p8p_lex_col = min(slen, p8p_lex_col + 2);
					outc = h0 * 16 + h1;
				}
				else if (e == 122) // \z skip whitespace across lines
				{
					for (;;)
					{
						while (p8p_lex_col < slen && p8p_is_space(str2chr(s, p8p_lex_col))) p8p_lex_col += 1;
						if (p8p_lex_col < slen) break;
						p8p_lex_row += 1; p8p_lex_col = 0;
						if (p8p_lex_row >= p8p_nlua) break;
						s = bufstr_get(p8p_lua_buf, p8p_lex_row);
						slen = strlen(s);
					}
					row_before = p8p_lex_row;
					continue;
				}
				else outc = e;
				if (outc >= 0) p8p_sb_add(outc);
				continue;
			}
			p8p_sb_add(ch);
		}
		if (p8p_lex_row == row_before)
		{
			p8p_sb_abort();
			p8p_fail("a string not closed", start_line);
			return;
		}
	}
	p8p_sb_abort();
	p8p_fail("a string not closed", start_line);
}

// Parse number literal without scientific notation (hex 0x, binary 0b, or decimal)
void p8p_lex_number(string s, float slen, float line)
{
	float p = p8p_lex_col;
	float c0 = str2chr(s, p), c1 = ((p + 1 < slen) ? str2chr(s, p + 1) : 0);
	float p0 = p;
	if (c0 == 48 && (c1 == 120 || c1 == 88)) // 0x
	{
		p += 2;
		while (p < slen && p8p_is_hex(str2chr(s, p))) p += 1;
		if (p < slen && str2chr(s, p) == 46 && !(p + 1 < slen && str2chr(s, p + 1) == 46))
		{
			p += 1;
			while (p < slen && p8p_is_hex(str2chr(s, p))) p += 1;
		}
		p8p_lex_col = p;
		p8p_push_tok(TK_NUM, line, substring(s, p0, p - p0), 0);
		return;
	}
	if (c0 == 48 && (c1 == 98 || c1 == 66)) // 0b
	{
		p += 2;
		while (p < slen && (str2chr(s, p) == 48 || str2chr(s, p) == 49)) p += 1;
		if (p < slen && str2chr(s, p) == 46 && !(p + 1 < slen && str2chr(s, p + 1) == 46))
		{
			p += 1;
			while (p < slen && (str2chr(s, p) == 48 || str2chr(s, p) == 49)) p += 1;
		}
		p8p_lex_col = p;
		p8p_push_tok(TK_NUM, line, substring(s, p0, p - p0), 0);
		return;
	}
	while (p < slen && p8p_is_digit(str2chr(s, p))) p += 1;
	if (p < slen && str2chr(s, p) == 46 && !(p + 1 < slen && str2chr(s, p + 1) == 46))
	{
		p += 1;
		while (p < slen && p8p_is_digit(str2chr(s, p))) p += 1;
	}
	string ns = substring(s, p0, p - p0);
	p8p_lex_col = p;
	p8p_push_tok(TK_NUM, line, ns, 0);
}

void p8p_step_lex(float budget)
{
	float t0 = gettime(GETTIME_HIRES), toks_this_tick = 0;
	while (p8p_lex_row < p8p_nlua && !p8p_err)
	{
		if (toks_this_tick >= 120)
		{
			toks_this_tick = 0;
			if (gettime(GETTIME_HIRES) - t0 >= budget) return;
		}
		string s = bufstr_get(p8p_lua_buf, p8p_lex_row);
		float slen = strlen(s);
		if (p8p_lex_col >= slen) { p8p_lex_row += 1; p8p_lex_col = 0; continue; }
		float line = p8p_lex_row + 1;
		float p = p8p_lex_col;
		float c = p8p_next_ch(s, p, slen);
		if (c < 0) { p8p_lex_row += 1; p8p_lex_col = 0; continue; }
		p = p8p_ch_start;
		p8p_lex_col = p;
		if (c == 32 || c == 9 || c == 13) { p8p_lex_col = p8p_ch_next; continue; }
		float c1 = ((p8p_ch_next < slen) ? str2chr(s, p8p_ch_next) : 0);
		// Comments: -- or //
		if ((c == 45 && c1 == 45) || (c == 47 && c1 == 47))
		{
			p8p_lex_col = p8p_ch_next + 1;
			if (c == 45)
			{
				float lb = p8p_long_bracket(s, p8p_lex_col, slen);
				if (lb >= 0) { p8p_lex_col += lb + 2; p8p_lex_long(lb, 0, line); continue; }
			}
			p8p_lex_row += 1; p8p_lex_col = 0;
			continue;
		}
		// Identifiers & keywords
		if (p8p_is_id_start(c))
		{
			float p1 = p8p_ch_next;
			if (c >= 32 && c < 128 && p1 == p + 1)
			{
				float pure_ascii = 1;
				while (p1 < slen)
				{
					float nc = str2chr(s, p1);
					if (nc >= 128 || (nc >= 16 && nc <= 31)) { pure_ascii = 0; break; }
					if (!p8p_is_id_cont(nc)) break;
					p1 += 1;
				}
				if (pure_ascii)
				{
					string w = substring(s, p, p1 - p);
					p8p_lex_col = p1;
					float kw = p8p_keyword(w);
					p8p_push_tok(kw, line, ((kw == TK_NAME) ? w : ""), 0);
					toks_this_tick += 1;
					continue;
				}
			}
			string w2 = chr2str(c);
			p1 = p8p_ch_next;
			while (p1 < slen)
			{
				float nc2 = p8p_next_ch(s, p1, slen);
				if (nc2 < 0 || !p8p_is_id_cont(nc2)) break;
				w2 = strcat(w2, chr2str(nc2));
				p1 = p8p_ch_next;
			}
			p8p_lex_col = p1;
			float kw2 = p8p_keyword(w2);
			p8p_push_tok(kw2, line, ((kw2 == TK_NAME) ? w2 : ""), 0);
			toks_this_tick += 1;
			continue;
		}
		// Numbers
		if (p8p_is_digit(c) || (c == 46 && p8p_is_digit(c1)))
		{
			p8p_lex_number(s, slen, line);
			toks_this_tick += 1;
			continue;
		}
		// Quoted strings
		if (c == 34 || c == 39)
		{
			p8p_lex_col = p8p_ch_next;
			p8p_lex_string(c, line);
			toks_this_tick += 1;
			continue;
		}
		// Long strings [=[...]=]
		if (c == 91)
		{
			float lb2 = p8p_long_bracket(s, p, slen);
			if (lb2 >= 0)
			{
				p8p_lex_col = p + lb2 + 2;
				p8p_lex_long(lb2, 1, line);
				toks_this_tick += 1;
				continue;
			}
		}
		// Symbols (longest match)
		float c2 = ((p8p_ch_next + 1 < slen) ? str2chr(s, p8p_ch_next + 1) : 0);
		float c3 = ((p8p_ch_next + 2 < slen) ? str2chr(s, p8p_ch_next + 2) : 0);
		float sym = -1, adv = 1;
		if (c == 62) // >
		{
			if (c1 == 62 && c2 == 62 && c3 == 61) { sym = TK_LSHR_EQ; adv = 4; }
			else if (c1 == 62 && c2 == 60 && c3 == 61) { sym = TK_ROTR_EQ; adv = 4; }
			else if (c1 == 62 && c2 == 62) { sym = TK_LSHR; adv = 3; }
			else if (c1 == 62 && c2 == 60) { sym = TK_ROTR; adv = 3; }
			else if (c1 == 62 && c2 == 61) { sym = TK_SHR_EQ; adv = 3; }
			else if (c1 == 62) { sym = TK_SHR; adv = 2; }
			else if (c1 == 61) { sym = TK_GE; adv = 2; }
			else sym = TK_GT;
		}
		else if (c == 60) // <
		{
			if (c1 == 60 && c2 == 62 && c3 == 61) { sym = TK_ROTL_EQ; adv = 4; }
			else if (c1 == 60 && c2 == 62) { sym = TK_ROTL; adv = 3; }
			else if (c1 == 60 && c2 == 61) { sym = TK_SHL_EQ; adv = 3; }
			else if (c1 == 60) { sym = TK_SHL; adv = 2; }
			else if (c1 == 61) { sym = TK_LE; adv = 2; }
			else sym = TK_LT;
		}
		else if (c == 46) // .
		{
			if (c1 == 46 && c2 == 46) { sym = TK_DOTS; adv = 3; }
			else if (c1 == 46 && c2 == 61) { sym = TK_CAT_EQ; adv = 3; }
			else if (c1 == 46) { sym = TK_CAT; adv = 2; }
			else sym = TK_DOT;
		}
		else if (c == 94) // ^
		{
			if (c1 == 94 && c2 == 61) { sym = TK_BXOR_EQ; adv = 3; }
			else if (c1 == 94) { sym = TK_BXOR; adv = 2; }
			else if (c1 == 61) { sym = TK_POW_EQ; adv = 2; }
			else sym = TK_POW;
		}
		else if (c == 61) { if (c1 == 61) { sym = TK_EQ; adv = 2; } else sym = TK_ASSIGN; }
		else if (c == 126) { if (c1 == 61) { sym = TK_NE; adv = 2; } else sym = TK_TILDE; }
		else if (c == 33) { if (c1 == 61) { sym = TK_NE; adv = 2; } }
		else if (c == 43) { if (c1 == 61) { sym = TK_ADD_EQ; adv = 2; } else sym = TK_PLUS; }
		else if (c == 45) { if (c1 == 61) { sym = TK_SUB_EQ; adv = 2; } else sym = TK_MINUS; }
		else if (c == 42) { if (c1 == 61) { sym = TK_MUL_EQ; adv = 2; } else sym = TK_STAR; }
		else if (c == 47) { if (c1 == 61) { sym = TK_DIV_EQ; adv = 2; } else sym = TK_SLASH; }
		else if (c == 92) { if (c1 == 61) { sym = TK_IDIV_EQ; adv = 2; } else sym = TK_IDIV; }
		else if (c == 37) { if (c1 == 61) { sym = TK_MOD_EQ; adv = 2; } else sym = TK_MOD; }
		else if (c == 124) { if (c1 == 61) { sym = TK_BOR_EQ; adv = 2; } else sym = TK_BOR; }
		else if (c == 38) { if (c1 == 61) { sym = TK_BAND_EQ; adv = 2; } else sym = TK_BAND; }
		else if (c == 58) { if (c1 == 58) { sym = TK_DCOLON; adv = 2; } else sym = TK_COLON; }
		else if (c == 35) sym = TK_HASH;
		else if (c == 40) sym = TK_LPAREN;
		else if (c == 41) sym = TK_RPAREN;
		else if (c == 123) sym = TK_LBRACE;
		else if (c == 125) sym = TK_RBRACE;
		else if (c == 91) sym = TK_LBRACK;
		else if (c == 93) sym = TK_RBRACK;
		else if (c == 59) sym = TK_SEMI;
		else if (c == 44) sym = TK_COMMA;
		else if (c == 64) sym = TK_AT;
		else if (c == 36) sym = TK_DOLLAR;
		else if (c == 63) sym = TK_QUEST;
		if (sym < 0)
		{
			p8p_fail(strcat("unexpected character ", ftos(c)), line);
			return;
		}
		p8p_lex_col = p + adv;
		p8p_push_tok(sym, line, "", 0);
		toks_this_tick += 1;
	}
	if (!p8p_err && p8p_lex_row >= p8p_nlua)
	{
		// Strip a trailing `end\0` artifact produced by older .p8.png extractors that escaped a C-string NUL at EOF.
		if (p8p_ntoks >= 3
			&& stof(bufstr_get(p8p_tk_buf, p8p_ntoks - 3)) == TK_END
			&& stof(bufstr_get(p8p_tk_buf, p8p_ntoks - 2)) == TK_IDIV
			&& stof(bufstr_get(p8p_tk_buf, p8p_ntoks - 1)) == TK_NUM
			&& bufstr_get(p8p_tv_buf, p8p_ntoks - 1) == "0"
			&& bufstr_get(p8p_tl_buf, p8p_ntoks - 3) == bufstr_get(p8p_tl_buf, p8p_ntoks - 2)
			&& bufstr_get(p8p_tl_buf, p8p_ntoks - 2) == bufstr_get(p8p_tl_buf, p8p_ntoks - 1))
		{
			p8p_ntoks -= 2;
		}
		p8p_push_tok(TK_EOF, p8p_nlua + 1, "", 0);
		buf_del(p8p_lua_buf); p8p_lua_buf = -1;
		p8p_pos = 0;
		p8p_main_proto = NULL; p8p_main_head = NULL; p8p_main_tail = NULL;
		for (float h = 0; h < 256; ++h) p8p_sh[h] = NULL;
		p8_loading = 12;
	}
}

// ---- node & interned string builders
float p8p_tl(float idx);
entity p8p_mknode(float op)
{
	entity e = p8_new();
	e.p8_kind = 1; e.p8_op = op; e.p8_num = 0; e.p8_is = -1; e.p8_x = 0;
	e.p8_src_line = ((p8p_tl_buf >= 0 && p8p_pos < p8p_ntoks) ? p8p_tl(p8p_pos) : 0);
	e.p8_a = e.p8_b = e.p8_c = e.p8_d = e.p8_nx = e.p8_k = e.p8_sl = NULL;
	e.p8_multi = 0; e.p8_vararg = 0; e.p8_ib = -1; e.p8_ic = -1; e.p8_i0 = 0; e.p8_i1 = 0; e.p8_i2 = 0;
	bufstr_set(p8_nodes_buf, p8_nnodes, ftos(etof(e)));
	p8_nnodes += 1;
	return e;
}

float p8p_intern(string s, float blen)
{
	float n = strlen(s), h = 0;
	for (float k = 0; k < n; ++k) { h = h * 31 + str2chr(s, k); h = h - 65521 * floor(h / 65521); }
	float b = floor(h) & 255;
	for (entity c = p8p_sh[b]; c; c = c.p8_hnx)
	{
		if (!c.p8_sbuf && c.p8_str == s) return c.p8_is;
	}
	entity e = p8_new();
	e.p8_kind = 2; e.p8_str = strzone(s); e.p8_hash = -1; e.p8_bin = 0; e.p8_sbuf = 0;
	float id = p8_nstrings;
	e.p8_is = id;
	e.p8_hnx = p8p_sh[b]; p8p_sh[b] = e;
	bufstr_set(p8_strings_buf, id, ftos(etof(e)));
	p8_nstrings += 1;
	return id;
}

float p8p_tk(float idx);
float p8p_tl(float idx);
float p8p_te(float idx);
string p8p_tv(float idx);
float p8p_tb(float idx);

float p8p_intern_tok(float idx)
{
	float blen = p8p_tb(idx);
	string val = p8p_tv(idx);
	if (blen <= 0) return p8p_intern(val, 0);
	float sbuf = stof(val);
	// Transfer buffer ownership out of the lexer token so p8p_cleanup() will not free it.
	if (p8p_tb_buf >= 0 && idx >= 0 && idx < p8p_ntoks) bufstr_set(p8p_tb_buf, idx, "");
	float h = 0, step = ((blen > 256) ? floor(blen / 64) : 1);
	for (float k = 0; k < blen; k += step)
	{
		float ch = p8_sbuf_byte(sbuf, k);
		h = (h * 31 + ch) - 65521 * floor((h * 31 + ch) / 65521);
	}
	h = (h * 31 + blen) - 65521 * floor((h * 31 + blen) / 65521);
	float b = floor(h) & 255;
	float nc = ceil(blen / 256);
	for (entity c = p8p_sh[b]; c; c = c.p8_hnx)
	{
		if (c.p8_sbuf > 0 && c.p8_bin == blen)
		{
			float cb = c.p8_sbuf - 1, eq = 1;
			for (float ci = 0; ci < nc; ++ci)
				if (bufstr_get(cb, ci) != bufstr_get(sbuf, ci)) { eq = 0; break; }
			if (eq) { buf_del(sbuf); return c.p8_is; }
		}
	}
	entity e = p8_new();
	e.p8_kind = 2; e.p8_str = ""; e.p8_hash = h; e.p8_bin = blen; e.p8_sbuf = sbuf + 1;
	float id = p8_nstrings;
	e.p8_is = id;
	e.p8_hnx = p8p_sh[b]; p8p_sh[b] = e;
	bufstr_set(p8_strings_buf, id, ftos(etof(e)));
	p8_nstrings += 1;
	return id;
}

// ---- Phase 12: recursive-descent parser (exact grammar of pico-8.js)
float p8p_tk(float idx) { if (p8p_tk_buf < 0 || idx < 0 || idx >= p8p_ntoks) return TK_EOF; return stof(bufstr_get(p8p_tk_buf, idx)); }
float p8p_tl(float idx) { if (p8p_tl_buf < 0 || idx < 0 || idx >= p8p_ntoks) return 0; return stof(bufstr_get(p8p_tl_buf, idx)); }
float p8p_te(float idx) { if (p8p_te_buf < 0 || idx < 0 || idx >= p8p_ntoks) return 0; return stof(bufstr_get(p8p_te_buf, idx)); }
string p8p_tv(float idx) { if (p8p_tv_buf < 0 || idx < 0 || idx >= p8p_ntoks) return ""; return bufstr_get(p8p_tv_buf, idx); }
float p8p_tb(float idx) { if (p8p_tb_buf < 0 || idx < 0 || idx >= p8p_ntoks) return 0; return stof(bufstr_get(p8p_tb_buf, idx)); }

float p8p_cur() { if (p8p_err) return TK_EOF; return p8p_tk(p8p_pos); }
float p8p_cur_line() { if (p8p_err) return 0; return p8p_tl(p8p_pos); }
float p8p_prev_end_line() { if (p8p_err || p8p_pos <= 0) return 0; return p8p_te(p8p_pos - 1); }
float p8p_accept(float tk) { if (p8p_err) return 0; if (p8p_cur() == tk) { p8p_pos += 1; return 1; } return 0; }
void p8p_expect(float tk, string what)
{
	if (p8p_err) return;
	if (p8p_cur() != tk) { p8p_fail(strcat(what, " expected"), p8p_cur_line()); return; }
	p8p_pos += 1;
}
float p8p_expect_name()
{
	if (p8p_err) return -1;
	if (p8p_cur() != TK_NAME) { p8p_fail("name expected", p8p_cur_line()); return -1; }
	float sidx = p8p_intern(p8p_tv(p8p_pos), 0);
	p8p_pos += 1;
	return sidx;
}
float p8p_block_end()
{
	float t = p8p_cur();
	return t == TK_END || t == TK_ELSE || t == TK_ELSEIF || t == TK_UNTIL || t == TK_EOF;
}

float p8p_binop_id(float tk)
{
	if (tk == TK_TILDE) return 17;
	if (tk >= TK_PLUS && tk <= TK_ROTR) return tk - TK_PLUS + 1;
	return 0;
}
float p8p_comp_binop(float tk)
{
	if (tk == TK_ADD_EQ) return 1;
	if (tk == TK_SUB_EQ) return 2;
	if (tk == TK_MUL_EQ) return 3;
	if (tk == TK_DIV_EQ) return 4;
	if (tk == TK_IDIV_EQ) return 5;
	if (tk == TK_MOD_EQ) return 6;
	if (tk == TK_POW_EQ) return 7;
	if (tk == TK_CAT_EQ) return 8;
	if (tk == TK_BAND_EQ) return 15;
	if (tk == TK_BOR_EQ) return 16;
	if (tk == TK_BXOR_EQ) return 17;
	if (tk == TK_SHL_EQ) return 18;
	if (tk == TK_SHR_EQ) return 19;
	if (tk == TK_LSHR_EQ) return 20;
	if (tk == TK_ROTL_EQ) return 21;
	if (tk == TK_ROTR_EQ) return 22;
	return 0;
}
float p8p_unop_id(float tk)
{
	if (tk == TK_MINUS) return 1;
	if (tk == TK_NOT) return 2;
	if (tk == TK_HASH) return 3;
	if (tk == TK_TILDE) return 4;
	if (tk == TK_AT) return 5;
	if (tk == TK_MOD) return 6;
	if (tk == TK_DOLLAR) return 7;
	return 0;
}
float p8p_prec_l(float tk)
{
	if (tk == TK_OR) return 1;
	if (tk == TK_AND) return 2;
	if (tk >= TK_EQ && tk <= TK_GE) return 3;
	if (tk == TK_BOR) return 4;
	if (tk == TK_BXOR || tk == TK_TILDE) return 5;
	if (tk == TK_BAND) return 6;
	if (tk >= TK_SHL && tk <= TK_ROTR) return 7;
	if (tk == TK_CAT) return 9;
	if (tk == TK_PLUS || tk == TK_MINUS) return 10;
	if (tk == TK_STAR || tk == TK_SLASH || tk == TK_IDIV || tk == TK_MOD) return 11;
	if (tk == TK_POW) return 14;
	return 0;
}
float p8p_prec_r(float tk)
{
	if (tk == TK_CAT) return 8;
	if (tk == TK_POW) return 13;
	return p8p_prec_l(tk);
}

entity p8p_expr(float limit);
entity p8p_block(float stop_line);
entity p8p_statement(float stop_line);

entity p8p_expr_list()
{
	entity head = p8p_expr(0);
	if (p8p_err || !head) return NULL;
	entity tail = head;
	while (p8p_accept(TK_COMMA))
	{
		entity nx = p8p_expr(0);
		if (p8p_err || !nx) return head;
		tail.p8_nx = nx; tail = nx;
	}
	return head;
}

entity p8p_func_body(float is_method)
{
	p8p_expect(TK_LPAREN, "'('");
	entity phead = NULL, ptail = NULL;
	float nparams = 0, is_va = 0;
	if (is_method)
	{
		entity ps = p8p_mknode(O_SLOT);
		ps.p8_is = p8p_intern("self", 0);
		phead = ptail = ps; nparams = 1;
	}
	if (p8p_cur() != TK_RPAREN)
	{
		for (;;)
		{
			if (p8p_accept(TK_DOTS)) { is_va = 1; break; }
			float sn = p8p_expect_name();
			if (p8p_err) return NULL;
			entity ps2 = p8p_mknode(O_SLOT);
			ps2.p8_is = sn;
			if (ptail) ptail.p8_nx = ps2; else phead = ps2;
			ptail = ps2; nparams += 1;
			if (!p8p_accept(TK_COMMA)) break;
		}
	}
	p8p_expect(TK_RPAREN, "')'");
	entity body = p8p_block(0);
	p8p_expect(TK_END, "'end' to close function");
	entity proto = p8p_mknode(O_PROTO);
	proto.p8_num = nparams;
	proto.p8_vararg = is_va;
	proto.p8_a = body;
	proto.p8_c = phead; // temporarily holds ALL param O_SLOT nodes until capture pass
	entity fn = p8p_mknode(O_FUNC);
	fn.p8_a = proto;
	return fn;
}

entity p8p_table()
{
	p8p_expect(TK_LBRACE, "'{'");
	entity head = NULL, tail = NULL;
	while (!p8p_err && p8p_cur() != TK_RBRACE && p8p_cur() != TK_EOF)
	{
		entity it;
		if (p8p_accept(TK_LBRACK))
		{
			entity key = p8p_expr(0);
			p8p_expect(TK_RBRACK, "']'");
			p8p_expect(TK_ASSIGN, "'='");
			entity val = p8p_expr(0);
			it = p8p_mknode(O_KEYITEM);
			it.p8_a = key; it.p8_b = val;
		}
		else if (p8p_cur() == TK_NAME && p8p_tk(p8p_pos + 1) == TK_ASSIGN)
		{
			float kname = p8p_intern(p8p_tv(p8p_pos), 0);
			p8p_pos += 2;
			entity kn = p8p_mknode(O_STR); kn.p8_is = kname;
			entity val2 = p8p_expr(0);
			it = p8p_mknode(O_KEYITEM);
			it.p8_a = kn; it.p8_b = val2;
		}
		else
		{
			entity val3 = p8p_expr(0);
			it = p8p_mknode(O_ITEM);
			it.p8_a = val3;
		}
		if (tail) tail.p8_nx = it; else head = it;
		tail = it;
		if (!p8p_accept(TK_COMMA) && !p8p_accept(TK_SEMI)) break;
	}
	p8p_expect(TK_RBRACE, "'}' to close table");
	entity tab = p8p_mknode(O_TABLE);
	tab.p8_a = head;
	return tab;
}

entity p8p_call_args()
{
	float t = p8p_cur();
	if (t == TK_STR)
	{
		entity sn = p8p_mknode(O_STR);
		sn.p8_is = p8p_intern_tok(p8p_pos);
		p8p_pos += 1;
		return sn;
	}
	if (t == TK_LBRACE) return p8p_table();
	p8p_expect(TK_LPAREN, "'('");
	entity args = NULL;
	if (p8p_cur() != TK_RPAREN) args = p8p_expr_list();
	p8p_expect(TK_RPAREN, "')'");
	return args;
}

entity p8p_primary()
{
	float t = p8p_cur();
	if (t == TK_NAME)
	{
		entity g = p8p_mknode(O_GLOBAL);
		g.p8_is = p8p_intern(p8p_tv(p8p_pos), 0);
		p8p_pos += 1;
		return g;
	}
	if (p8p_accept(TK_LPAREN))
	{
		entity e = p8p_expr(0);
		p8p_expect(TK_RPAREN, "')'");
		// Parentheses only matter when they truncate a multi-value expression.
		// The tree already holds precedence, so drop the others to save an eval.
		if (e && e.p8_op != O_CALL && e.p8_op != O_METHOD && e.p8_op != O_VARARG) return e;
		entity par = p8p_mknode(O_PAREN);
		par.p8_a = e;
		return par;
	}
	p8p_fail("an expression expected", p8p_cur_line());
	return NULL;
}

entity p8p_suffixed()
{
	entity e = p8p_primary();
	if (p8p_err || !e) return NULL;
	while (!p8p_err)
	{
		float t = p8p_cur();
		if (t == TK_DOT)
		{
			p8p_pos += 1;
			float fname = p8p_expect_name();
			entity ks = p8p_mknode(O_STR); ks.p8_is = fname;
			entity ix = p8p_mknode(O_INDEX); ix.p8_a = e; ix.p8_b = ks;
			e = ix;
		}
		else if (t == TK_LBRACK)
		{
			p8p_pos += 1;
			entity key = p8p_expr(0);
			p8p_expect(TK_RBRACK, "']'");
			entity ix2 = p8p_mknode(O_INDEX); ix2.p8_a = e; ix2.p8_b = key;
			e = ix2;
		}
		else if (t == TK_COLON)
		{
			p8p_pos += 1;
			float mname = p8p_expect_name();
			entity args = p8p_call_args();
			entity mc = p8p_mknode(O_METHOD); mc.p8_a = e; mc.p8_b = args; mc.p8_is = mname;
			e = mc;
		}
		else if (t == TK_LPAREN || t == TK_STR || t == TK_LBRACE)
		{
			if (t == TK_LPAREN && p8p_short_line > 0 && p8p_tl(p8p_pos) != p8p_short_line) break;
			entity args2 = p8p_call_args();
			entity cl = p8p_mknode(O_CALL); cl.p8_a = e; cl.p8_b = args2;
			e = cl;
		}
		else break;
	}
	return e;
}

entity p8p_number(string raw, float neg)
{
	entity n = p8p_mknode(O_NUM);
	p8_number_node(n, raw, neg, 0);
	return n;
}

entity p8p_quest_call()
{
	float line = p8p_cur_line();
	p8p_pos += 1;
	entity ahead = NULL, atail = NULL;
	float active_line = line;
	if (!p8p_err && p8p_cur() != TK_EOF && p8p_cur_line() == active_line)
	{
		ahead = p8p_expr(0); atail = ahead;
		active_line = p8p_prev_end_line();
		while (!p8p_err && p8p_cur() == TK_COMMA && p8p_cur_line() == active_line)
		{
			p8p_pos += 1;
			entity an = p8p_expr(0);
			if (p8p_err) return NULL;
			if (atail) atail.p8_nx = an; else ahead = an;
			atail = an;
			active_line = p8p_prev_end_line();
		}
	}
	if (p8p_err) return NULL;
	entity pfn = p8p_mknode(O_GLOBAL); pfn.p8_is = p8p_intern("print", 0);
	entity cl = p8p_mknode(O_CALL); cl.p8_a = pfn; cl.p8_b = ahead;
	return cl;
}

entity p8p_simple()
{
	if (p8p_err) return NULL;
	float t = p8p_cur();
	if (t == TK_NUM)
	{
		entity n = p8p_number(p8p_tv(p8p_pos), 0);
		p8p_pos += 1;
		return n;
	}
	if (t == TK_STR)
	{
		entity s = p8p_mknode(O_STR);
		s.p8_is = p8p_intern_tok(p8p_pos);
		p8p_pos += 1;
		return s;
	}
	if (t == TK_NIL) { p8p_pos += 1; return p8p_mknode(O_NIL); }
	if (t == TK_TRUE) { p8p_pos += 1; return p8p_mknode(O_TRUE); }
	if (t == TK_FALSE) { p8p_pos += 1; return p8p_mknode(O_FALSE); }
	if (t == TK_DOTS) { p8p_pos += 1; return p8p_mknode(O_VARARG); }
	if (t == TK_LBRACE) return p8p_table();
	if (t == TK_FUNCTION) { p8p_pos += 1; return p8p_func_body(0); }
	if (t == TK_QUEST) return p8p_quest_call();
	return p8p_suffixed();
}

entity p8p_expr(float limit)
{
	if (p8p_err) return NULL;
	p8p_parse_depth += 1;
	if (p8p_parse_depth > 120) { p8p_fail("expression nesting too deep", p8p_cur_line()); p8p_parse_depth -= 1; return NULL; }
	entity e;
	float t = p8p_cur();
	float uop = p8p_unop_id(t);
	if (uop > 0)
	{
		p8p_pos += 1;
		if (uop == 1 && p8p_cur() == TK_NUM)
		{
			// Exact match to pico-8.js: fold unary minus directly onto raw numeric literal
			string raw = p8p_tv(p8p_pos);
			p8p_pos += 1;
			// Handle exponentiation binding tighter than unary minus (-2^2 == -(2^2))
			if (p8p_cur() == TK_POW)
			{
				entity base = p8p_number(raw, 0);
				p8p_pos += 1;
				entity rhs = p8p_expr(13);
				entity pw = p8p_mknode(O_BIN); pw.p8_num = 7; pw.p8_a = base; pw.p8_b = rhs;
				e = p8p_mknode(O_UN); e.p8_num = 1; e.p8_a = pw;
			}
			else
			{
				e = p8p_number(raw, 1);
			}
		}
		else
		{
			entity a = p8p_expr(12);
			e = p8p_mknode(O_UN); e.p8_num = uop; e.p8_a = a;
		}
	}
	else e = p8p_simple();
	while (!p8p_err)
	{
		float op = p8p_cur();
		float pl = p8p_prec_l(op);
		if (pl <= limit) break;
		p8p_pos += 1;
		entity b = p8p_expr(p8p_prec_r(op));
		if (op == TK_AND || op == TK_OR)
		{
			entity ao = p8p_mknode(((op == TK_AND) ? O_AND : O_OR));
			ao.p8_a = e; ao.p8_b = b; e = ao;
		}
		else
		{
			entity bn = p8p_mknode(O_BIN);
			bn.p8_num = p8p_binop_id(op); bn.p8_a = e; bn.p8_b = b; e = bn;
		}
	}
	p8p_parse_depth -= 1;
	return e;
}

entity p8p_parse_if()
{
	if (p8p_err) return NULL;
	float start_line = p8p_cur_line();
	p8p_pos += 1; // consume 'if' or 'elseif'
	float starts_paren = (p8p_cur() == TK_LPAREN) || (p8p_cur() == TK_NOT && p8p_tk(p8p_pos + 1) == TK_LPAREN);
	entity cond = p8p_expr(0);
	if (p8p_err) return NULL;
	float cond_end = p8p_prev_end_line();
	if (!p8p_accept(TK_THEN) && !p8p_accept(TK_DO))
	{
		if (starts_paren && cond_end == start_line && p8p_cur_line() == start_line && !p8p_block_end())
		{
			entity tb = p8p_block(start_line);
			if (p8p_err) return NULL;
			float after_then = p8p_last_short_end;
			entity eb = NULL;
			float has_else = 0;
			if (p8p_cur() == TK_ELSE && p8p_cur_line() == after_then)
			{
				p8p_pos += 1;
				eb = p8p_block(after_then);
				if (p8p_err) return NULL;
				has_else = 1;
			}
			entity node = p8p_mknode(O_IF);
			node.p8_a = cond; node.p8_b = tb; node.p8_c = eb; node.p8_x = has_else;
			return node;
		}
		p8p_expect(TK_THEN, "'then' after if");
		if (p8p_err) return NULL;
	}
	entity tb2 = p8p_block(0);
	if (p8p_err) return NULL;
	entity eb2 = NULL;
	float has_else2 = 0;
	if (p8p_cur() == TK_ELSEIF)
	{
		eb2 = p8p_parse_if();
		if (p8p_err) return NULL;
		has_else2 = 1;
		entity node2 = p8p_mknode(O_IF);
		node2.p8_a = cond; node2.p8_b = tb2; node2.p8_c = eb2; node2.p8_x = has_else2;
		return node2;
	}
	if (p8p_accept(TK_ELSE)) { eb2 = p8p_block(0); if (p8p_err) return NULL; has_else2 = 1; }
	p8p_expect(TK_END, "'end' to close if");
	if (p8p_err) return NULL;
	entity node3 = p8p_mknode(O_IF);
	node3.p8_a = cond; node3.p8_b = tb2; node3.p8_c = eb2; node3.p8_x = has_else2;
	return node3;
}

entity p8p_statement(float stop_line)
{
	if (p8p_err) return NULL;
	float t = p8p_cur(), line = p8p_cur_line();
	if (t == TK_IF) return p8p_parse_if();
	if (t == TK_WHILE)
	{
		p8p_pos += 1;
		float w_starts_paren = (p8p_cur() == TK_LPAREN) || (p8p_cur() == TK_NOT && p8p_tk(p8p_pos + 1) == TK_LPAREN);
		entity cond = p8p_expr(0);
		if (p8p_err) return NULL;
		float w_cond_end = p8p_prev_end_line();
		if (!p8p_accept(TK_DO))
		{
			if (w_starts_paren && w_cond_end == line && p8p_cur_line() == line && !p8p_block_end())
			{
				entity body = p8p_block(line);
				if (p8p_err) return NULL;
				entity w = p8p_mknode(O_WHILE); w.p8_a = cond; w.p8_b = body;
				return w;
			}
			p8p_expect(TK_DO, "'do'");
			if (p8p_err) return NULL;
		}
		entity body2 = p8p_block(0);
		if (p8p_err) return NULL;
		p8p_expect(TK_END, "'end' to close while");
		if (p8p_err) return NULL;
		entity w2 = p8p_mknode(O_WHILE); w2.p8_a = cond; w2.p8_b = body2;
		return w2;
	}
	if (t == TK_DO)
	{
		p8p_pos += 1;
		entity body = p8p_block(0);
		p8p_expect(TK_END, "'end' to close do");
		entity d = p8p_mknode(O_DO); d.p8_a = body;
		return d;
	}
	if (t == TK_REPEAT)
	{
		p8p_pos += 1;
		entity body = p8p_block(0);
		p8p_expect(TK_UNTIL, "'until'");
		entity cond = p8p_expr(0);
		entity r = p8p_mknode(O_REPEAT); r.p8_a = body; r.p8_b = cond;
		return r;
	}
	if (t == TK_FOR)
	{
		p8p_pos += 1;
		float v1 = p8p_expect_name();
		if (p8p_err) return NULL;
		if (p8p_accept(TK_ASSIGN))
		{
			entity from = p8p_expr(0);
			p8p_expect(TK_COMMA, "','");
			entity to = p8p_expr(0);
			entity step = ((p8p_accept(TK_COMMA)) ? p8p_expr(0) : NULL);
			p8p_expect(TK_DO, "'do'");
			entity body = p8p_block(0);
			p8p_expect(TK_END, "'end' to close for");
			entity vslot = p8p_mknode(O_SLOT); vslot.p8_is = v1;
			entity nf = p8p_mknode(O_NUMFOR);
			nf.p8_a = from; nf.p8_b = to; nf.p8_c = step; nf.p8_d = body; nf.p8_sl = vslot;
			return nf;
		}
		entity vhead = p8p_mknode(O_SLOT); vhead.p8_is = v1;
		entity vtail = vhead; float vcnt = 1;
		while (p8p_accept(TK_COMMA))
		{
			float vn = p8p_expect_name();
			entity vs = p8p_mknode(O_SLOT); vs.p8_is = vn;
			vtail.p8_nx = vs; vtail = vs; vcnt += 1;
		}
		p8p_expect(TK_IN, "'in'");
		entity exprs = p8p_expr_list();
		p8p_expect(TK_DO, "'do'");
		entity body2 = p8p_block(0);
		p8p_expect(TK_END, "'end' to close for");
		entity gf = p8p_mknode(O_GENFOR);
		gf.p8_a = vhead; gf.p8_b = exprs; gf.p8_d = body2; gf.p8_x = vcnt;
		return gf;
	}
	if (t == TK_FUNCTION)
	{
		p8p_pos += 1;
		float fn_name_s = p8p_expect_name();
		entity target = p8p_mknode(O_GLOBAL);
		target.p8_is = fn_name_s;
		float is_method = 0;
		while (!p8p_err && (p8p_cur() == TK_DOT || p8p_cur() == TK_COLON))
		{
			float is_colon = (p8p_cur() == TK_COLON);
			p8p_pos += 1;
			float kname = p8p_expect_name();
			fn_name_s = kname;
			entity ks = p8p_mknode(O_STR); ks.p8_is = kname;
			entity ix = p8p_mknode(O_INDEX); ix.p8_a = target; ix.p8_b = ks;
			target = ix;
			if (is_colon) { is_method = 1; break; }
		}
		entity fn = p8p_func_body(is_method);
		if (fn && fn.p8_a) { fn.p8_a.p8_is = fn_name_s; fn.p8_a.p8_src_line = line; }
		entity asg = p8p_mknode(O_ASSIGN);
		asg.p8_a = target; asg.p8_b = fn; asg.p8_x = 1; asg.p8_src_line = line;
		return asg;
	}
	if (t == TK_LOCAL)
	{
		p8p_pos += 1;
		if (p8p_accept(TK_FUNCTION))
		{
			float fname = p8p_expect_name();
			entity fn = p8p_func_body(0);
			if (fn && fn.p8_a) { fn.p8_a.p8_is = fname; fn.p8_a.p8_src_line = line; }
			entity sl = p8p_mknode(O_SLOT); sl.p8_is = fname;
			entity lf = p8p_mknode(O_LOCALS);
			lf.p8_a = sl; lf.p8_b = fn; lf.p8_x = 1; lf.p8_num = 1; lf.p8_src_line = line;
			return lf;
		}
		entity vhead = p8p_mknode(O_SLOT); vhead.p8_is = p8p_expect_name();
		entity vtail = vhead; float vcnt = 1;
		while (p8p_accept(TK_COMMA))
		{
			entity vs = p8p_mknode(O_SLOT); vs.p8_is = p8p_expect_name();
			vtail.p8_nx = vs; vtail = vs; vcnt += 1;
		}
		entity exprs = ((p8p_accept(TK_ASSIGN)) ? p8p_expr_list() : NULL);
		entity loc = p8p_mknode(O_LOCALS);
		loc.p8_a = vhead; loc.p8_b = exprs; loc.p8_x = vcnt; loc.p8_num = 0;
		return loc;
	}
	if (t == TK_BREAK) { p8p_pos += 1; return p8p_mknode(O_BREAK); }
	if (t == TK_GOTO)
	{
		p8p_pos += 1;
		entity gt = p8p_mknode(O_GOTO); gt.p8_is = p8p_expect_name();
		return gt;
	}
	if (t == TK_DCOLON)
	{
		p8p_pos += 1;
		float lname = p8p_expect_name();
		p8p_expect(TK_DCOLON, "'::'");
		entity lb = p8p_mknode(O_LABEL); lb.p8_is = lname;
		return lb;
	}
	if (t == TK_QUEST)
	{
		entity cl = p8p_quest_call();
		entity st = p8p_mknode(O_CALLST); st.p8_a = cl;
		return st;
	}
	if (t == TK_RETURN) { p8p_fail("return must end its block", line); return NULL; }
	// Default: assignment, compound assignment, or call statement
	entity e = p8p_suffixed();
	if (p8p_err || !e) return NULL;
	if (p8p_cur() == TK_ASSIGN || p8p_cur() == TK_COMMA)
	{
		entity thead = e, ttail = e; float tcnt = 1;
		if (e.p8_op != O_GLOBAL && e.p8_op != O_INDEX) { p8p_fail("cannot assign to this", line); return NULL; }
		while (p8p_accept(TK_COMMA))
		{
			entity tg = p8p_suffixed();
			if (p8p_err || !tg) return NULL;
			if (tg.p8_op != O_GLOBAL && tg.p8_op != O_INDEX) { p8p_fail("cannot assign to this", line); return NULL; }
			ttail.p8_nx = tg; ttail = tg; tcnt += 1;
		}
		p8p_expect(TK_ASSIGN, "'='");
		entity exprs = p8p_expr_list();
		entity asg = p8p_mknode(O_ASSIGN);
		asg.p8_a = thead; asg.p8_b = exprs; asg.p8_x = tcnt;
		return asg;
	}
	float cop = p8p_comp_binop(p8p_cur());
	if (cop > 0)
	{
		p8p_pos += 1;
		if (e.p8_op != O_GLOBAL && e.p8_op != O_INDEX) { p8p_fail("cannot assign to this", line); return NULL; }
		entity val = p8p_expr(0);
		entity ops = p8p_mknode(O_OPSET);
		ops.p8_num = cop; ops.p8_a = e; ops.p8_b = val;
		// `if (btnp(0)) x-=1, sfx(2)`: trailing expressions run and their values are dropped
		// (as in tools/pico-8/pico-8.js). Calls become statements; other extras have no side effects.
		if (p8p_cur() != TK_COMMA) return ops;
		entity otail = ops;
		while (p8p_accept(TK_COMMA))
		{
			entity extra = p8p_expr(0);
			if (p8p_err || !extra) return NULL;
			if (extra.p8_op == O_CALL || extra.p8_op == O_METHOD)
			{
				entity xst = p8p_mknode(O_CALLST); xst.p8_a = extra;
				otail.p8_nx = xst; otail = xst;
			}
		}
		entity odo = p8p_mknode(O_DO); odo.p8_a = ops;
		return odo;
	}
	if (e.p8_op != O_CALL && e.p8_op != O_METHOD) { p8p_fail("a statement expected", line); return NULL; }
	entity cst = p8p_mknode(O_CALLST); cst.p8_a = e;
	return cst;
}

entity p8p_block(float stop_line)
{
	float prev_short = p8p_short_line;
	float active_line = stop_line;
	p8p_short_line = active_line;
	entity head = NULL, tail = NULL;
	while (!p8p_err && !p8p_block_end())
	{
		if (active_line > 0 && p8p_cur_line() != active_line) break;
		if (p8p_accept(TK_SEMI)) continue;
		if (p8p_cur() == TK_RETURN)
		{
			p8p_pos += 1;
			entity exprs = NULL;
			if (!p8p_block_end() && p8p_cur() != TK_SEMI && !(active_line > 0 && p8p_cur_line() != active_line))
				exprs = p8p_expr_list();
			if (p8p_err) { p8p_last_short_end = active_line; p8p_short_line = prev_short; return head; }
			p8p_accept(TK_SEMI);
			entity ret = p8p_mknode(O_RETURN); ret.p8_a = exprs;
			if (tail) tail.p8_nx = ret; else head = ret;
			if (active_line > 0) active_line = max(active_line, p8p_prev_end_line());
			break;
		}
		entity st = p8p_statement(active_line);
		if (p8p_err) { p8p_last_short_end = active_line; p8p_short_line = prev_short; return head; }
		if (st) { if (tail) tail.p8_nx = st; else head = st; tail = st; }
		if (active_line > 0)
		{
			active_line = max(active_line, p8p_prev_end_line());
			p8p_short_line = active_line;
		}
	}
	p8p_last_short_end = active_line;
	p8p_short_line = prev_short;
	return head;
}

float p8p_env_sym;
void p8p_step_parse(float budget)
{
	float t0 = gettime(GETTIME_HIRES);
	while (!p8p_err && !p8p_block_end() && gettime(GETTIME_HIRES) - t0 < budget)
	{
		if (p8p_accept(TK_SEMI)) continue;
		if (p8p_cur() == TK_RETURN)
		{
			p8p_pos += 1;
			entity exprs = NULL;
			if (!p8p_block_end() && p8p_cur() != TK_SEMI) exprs = p8p_expr_list();
			p8p_accept(TK_SEMI);
			entity ret = p8p_mknode(O_RETURN); ret.p8_a = exprs;
			if (p8p_main_tail) p8p_main_tail.p8_nx = ret; else p8p_main_head = ret;
			p8p_main_tail = ret;
			break;
		}
		entity st = p8p_statement(0);
		if (p8p_err) return;
		if (st) { if (p8p_main_tail) p8p_main_tail.p8_nx = st; else p8p_main_head = st; p8p_main_tail = st; }
	}
	if (p8p_err) return;
	if (p8p_block_end())
	{
		if (p8p_cur() != TK_EOF) { p8p_fail("unexpected token at top level", p8p_cur_line()); return; }
		p8p_main_proto = p8p_mknode(O_PROTO);
		p8p_main_proto.p8_num = 0;
		p8p_main_proto.p8_vararg = 1;
		p8p_main_proto.p8_a = p8p_main_head;
		p8p_main_proto.p8_is = p8p_intern("<main>", 0);
		p8p_env_sym = p8p_intern("_ENV", 0);
		p8_mainidx = p8_nnodes - 1;
		// Free lexer buffers now; keep only AST + string table
		buf_del(p8p_tk_buf); p8p_tk_buf = -1;
		buf_del(p8p_tl_buf); p8p_tl_buf = -1;
		buf_del(p8p_te_buf); p8p_te_buf = -1;
		buf_del(p8p_tv_buf); p8p_tv_buf = -1;
		buf_del(p8p_tb_buf); p8p_tb_buf = -1;
		p8p_ntoks = 0;
		for (float h = 0; h < 256; ++h) p8p_sh[h] = NULL;
		p8_loading = 13;
	}
}

// ---- Phase 13: in-place capture analysis + local/upvalue slot assignment
void p8p_decl_bind(entity sl, float fn_id)
{
	sl.p8_ib = fn_id;
	sl.p8_x = 0;
	bufstr_set(p8p_sc_name, p8p_sc_top, ftos(sl.p8_is));
	bufstr_set(p8p_sc_decl, p8p_sc_top, ftos(etof(sl)));
	bufstr_set(p8p_sc_fn, p8p_sc_top, ftos(fn_id));
	p8p_sc_top += 1;
}

void p8p_mark_block(entity first, float fn_id);
void p8p_mark_node(entity n, float fn_id);

void p8p_mark_proto(entity pr)
{
	float my_id = p8p_next_fn_id; p8p_next_fn_id += 1;
	float saved = p8p_sc_top;
	for (entity ps = pr.p8_c; ps; ps = ps.p8_nx) p8p_decl_bind(ps, my_id);
	p8p_mark_block(pr.p8_a, my_id);
	p8p_sc_top = saved;
}

void p8p_mark_list(entity first, float fn_id)
{
	for (entity e = first; e; e = e.p8_nx) p8p_mark_node(e, fn_id);
}

void p8p_mark_block(entity first, float fn_id)
{
	float saved = p8p_sc_top;
	for (entity s = first; s; s = s.p8_nx) p8p_mark_node(s, fn_id);
	p8p_sc_top = saved;
}

void p8p_mark_node(entity n, float fn_id)
{
	if (!n) return;
	float op = n.p8_op;
	if (op == O_GLOBAL)
	{
		float nm = n.p8_is;
		for (float k = p8p_sc_top - 1; k >= 0; --k)
		{
			if (stof(bufstr_get(p8p_sc_name, k)) == nm)
			{
				entity decl = ftoe(stof(bufstr_get(p8p_sc_decl, k)));
				n.p8_sl = decl;
				if (stof(bufstr_get(p8p_sc_fn, k)) != fn_id) decl.p8_x = 1;
				return;
			}
		}
		if (nm != p8p_env_sym && p8p_env_sym >= 0)
		{
			for (float ek = p8p_sc_top - 1; ek >= 0; --ek)
			{
				if (stof(bufstr_get(p8p_sc_name, ek)) == p8p_env_sym)
				{
					entity edecl = ftoe(stof(bufstr_get(p8p_sc_decl, ek)));
					if (stof(bufstr_get(p8p_sc_fn, ek)) != fn_id) edecl.p8_x = 1;
					entity eref = p8p_mknode(O_GLOBAL); eref.p8_is = p8p_env_sym; eref.p8_sl = edecl; eref.p8_src_line = n.p8_src_line;
					entity kstr = p8p_mknode(O_STR); kstr.p8_is = nm; kstr.p8_src_line = n.p8_src_line;
					n.p8_op = O_INDEX; n.p8_a = eref; n.p8_b = kstr; n.p8_is = -1; n.p8_sl = NULL;
					return;
				}
			}
		}
		return;
	}
	if (op == O_INDEX || op == O_AND || op == O_OR || op == O_BIN || op == O_KEYITEM || op == O_OPSET) { p8p_mark_node(n.p8_a, fn_id); p8p_mark_node(n.p8_b, fn_id); return; }
	if (op == O_CALL || op == O_METHOD) { p8p_mark_node(n.p8_a, fn_id); p8p_mark_list(n.p8_b, fn_id); return; }
	if (op == O_FUNC) { p8p_mark_proto(n.p8_a); return; }
	if (op == O_TABLE || op == O_RETURN) { p8p_mark_list(n.p8_a, fn_id); return; }
	if (op == O_ITEM || op == O_PAREN || op == O_UN || op == O_CALLST) { p8p_mark_node(n.p8_a, fn_id); return; }
	if (op == O_DO) { p8p_mark_block(n.p8_a, fn_id); return; }
	if (op == O_WHILE) { p8p_mark_node(n.p8_a, fn_id); p8p_mark_block(n.p8_b, fn_id); return; }
	if (op == O_REPEAT)
	{
		float saved = p8p_sc_top;
		for (entity s = n.p8_a; s; s = s.p8_nx) p8p_mark_node(s, fn_id);
		p8p_mark_node(n.p8_b, fn_id);
		p8p_sc_top = saved;
		return;
	}
	if (op == O_IF) { p8p_mark_node(n.p8_a, fn_id); p8p_mark_block(n.p8_b, fn_id); if (n.p8_x) p8p_mark_block(n.p8_c, fn_id); return; }
	if (op == O_LOCALS)
	{
		if (n.p8_num == 1) { p8p_decl_bind(n.p8_a, fn_id); p8p_mark_node(n.p8_b, fn_id); return; }
		p8p_mark_list(n.p8_b, fn_id);
		for (entity sl = n.p8_a; sl; sl = sl.p8_nx) p8p_decl_bind(sl, fn_id);
		return;
	}
	if (op == O_ASSIGN) { p8p_mark_list(n.p8_b, fn_id); p8p_mark_list(n.p8_a, fn_id); return; }
	if (op == O_NUMFOR)
	{
		p8p_mark_node(n.p8_a, fn_id); p8p_mark_node(n.p8_b, fn_id); p8p_mark_node(n.p8_c, fn_id);
		float saved2 = p8p_sc_top;
		p8p_decl_bind(n.p8_sl, fn_id);
		for (entity s2 = n.p8_d; s2; s2 = s2.p8_nx) p8p_mark_node(s2, fn_id);
		p8p_sc_top = saved2;
		return;
	}
	if (op == O_GENFOR)
	{
		p8p_mark_list(n.p8_b, fn_id);
		float saved3 = p8p_sc_top;
		for (entity sl2 = n.p8_a; sl2; sl2 = sl2.p8_nx) p8p_decl_bind(sl2, fn_id);
		for (entity s3 = n.p8_d; s3; s3 = s3.p8_nx) p8p_mark_node(s3, fn_id);
		p8p_sc_top = saved3;
		return;
	}
}

float p8p_alloc_slot(float d, entity sl)
{
	float k = p8p_fn_free[d];
	p8p_fn_free[d] = k + 1;
	if (k + 1 > p8p_fn_max[d]) p8p_fn_max[d] = k + 1;
	if (k >= 200) { p8p_fail("more than 200 locals in one function", 0); return 0; }
	sl.p8_num = k;
	if (k >= 64) sl.p8_x = sl.p8_x | 2;
	sl.p8_ic = d;
	return k;
}

float p8p_upval_of(float d, entity decl)
{
	float base = d * 255, cnt = p8p_fn_upcnt[d];
	for (float u = 0; u < cnt; ++u)
		if (ftoe(stof(bufstr_get(p8p_up_buf, base + u))) == decl) return u;
	if (cnt >= 255) { p8p_fail("more than 255 upvalues in one function", 0); return 0; }
	float outer = d - 1, idx, from_up;
	if (decl.p8_ic == outer) { idx = decl.p8_num; from_up = 0; }
	else { idx = p8p_upval_of(outer, decl); from_up = 1; }
	entity up = p8p_mknode(O_UPV);
	up.p8_num = idx; up.p8_x = from_up;
	if (p8p_fn_uptail[d]) p8p_fn_uptail[d].p8_nx = up; else p8p_fn_uphead[d] = up;
	p8p_fn_uptail[d] = up;
	bufstr_set(p8p_up_buf, base + cnt, ftos(etof(decl)));
	p8p_fn_upcnt[d] = cnt + 1;
	return cnt;
}

void p8p_assign_block(entity first, float d);
void p8p_assign_node(entity n, float d);

void p8p_assign_proto(entity pr, float d)
{
	if (d >= 32) { p8p_fail("function nesting too deep", 0); return; }
	p8p_fn_free[d] = 0; p8p_fn_max[d] = 0; p8p_fn_upcnt[d] = 0;
	p8p_fn_uphead[d] = NULL; p8p_fn_uptail[d] = NULL;
	entity chead = NULL, ctail = NULL;
	for (entity ps = pr.p8_c; ps; )
	{
		entity nx = ps.p8_nx;
		ps.p8_nx = NULL;
		p8p_alloc_slot(d, ps);
		if (ps.p8_x & 1)
		{
			if (ctail) ctail.p8_nx = ps; else chead = ps;
			ctail = ps;
		}
		ps = nx;
	}
	pr.p8_c = chead;
	p8p_assign_block(pr.p8_a, d);
	pr.p8_x = p8p_fn_max[d];
	pr.p8_b = p8p_fn_uphead[d];
}

void p8p_assign_list(entity first, float d)
{
	for (entity e = first; e; e = e.p8_nx) p8p_assign_node(e, d);
}

void p8p_assign_block(entity first, float d)
{
	float was = p8p_fn_free[d];
	for (entity s = first; s; s = s.p8_nx) p8p_assign_node(s, d);
	p8p_fn_free[d] = was;
}

void p8p_assign_node(entity n, float d)
{
	if (!n || p8p_err) return;
	float op = n.p8_op;
	if (op == O_GLOBAL)
	{
		entity decl = n.p8_sl;
		if (!decl) return;
		n.p8_sl = NULL; n.p8_is = -1;
		if (decl.p8_ic == d) { n.p8_op = O_LOCAL; n.p8_num = decl.p8_num; n.p8_x = decl.p8_x; }
		else { n.p8_op = O_UPVAL; n.p8_num = p8p_upval_of(d, decl); n.p8_x = 0; }
		return;
	}
	if (op == O_INDEX || op == O_AND || op == O_OR || op == O_BIN || op == O_KEYITEM || op == O_OPSET) { p8p_assign_node(n.p8_a, d); p8p_assign_node(n.p8_b, d); return; }
	if (op == O_CALL || op == O_METHOD) { p8p_assign_node(n.p8_a, d); p8p_assign_list(n.p8_b, d); return; }
	if (op == O_FUNC) { p8p_assign_proto(n.p8_a, d + 1); return; }
	if (op == O_TABLE || op == O_RETURN) { p8p_assign_list(n.p8_a, d); return; }
	if (op == O_ITEM || op == O_PAREN || op == O_UN || op == O_CALLST) { p8p_assign_node(n.p8_a, d); return; }
	if (op == O_DO) { p8p_assign_block(n.p8_a, d); return; }
	if (op == O_WHILE) { p8p_assign_node(n.p8_a, d); p8p_assign_block(n.p8_b, d); return; }
	if (op == O_REPEAT)
	{
		float was = p8p_fn_free[d];
		for (entity s = n.p8_a; s; s = s.p8_nx) p8p_assign_node(s, d);
		p8p_assign_node(n.p8_b, d);
		p8p_fn_free[d] = was;
		return;
	}
	if (op == O_IF) { p8p_assign_node(n.p8_a, d); p8p_assign_block(n.p8_b, d); if (n.p8_x) p8p_assign_block(n.p8_c, d); return; }
	if (op == O_LOCALS)
	{
		if (n.p8_num == 1) { p8p_alloc_slot(d, n.p8_a); p8p_assign_node(n.p8_b, d); return; }
		p8p_assign_list(n.p8_b, d);
		for (entity sl = n.p8_a; sl; sl = sl.p8_nx) p8p_alloc_slot(d, sl);
		return;
	}
	if (op == O_ASSIGN) { p8p_assign_list(n.p8_a, d); p8p_assign_list(n.p8_b, d); return; }
	if (op == O_NUMFOR)
	{
		p8p_assign_node(n.p8_a, d); p8p_assign_node(n.p8_b, d); p8p_assign_node(n.p8_c, d);
		float was2 = p8p_fn_free[d];
		p8p_alloc_slot(d, n.p8_sl);
		for (entity s2 = n.p8_d; s2; s2 = s2.p8_nx) p8p_assign_node(s2, d);
		p8p_fn_free[d] = was2;
		return;
	}
	if (op == O_GENFOR)
	{
		p8p_assign_list(n.p8_b, d);
		float was3 = p8p_fn_free[d];
		for (entity sl2 = n.p8_a; sl2; sl2 = sl2.p8_nx) p8p_alloc_slot(d, sl2);
		for (entity s3 = n.p8_d; s3; s3 = s3.p8_nx) p8p_assign_node(s3, d);
		p8p_fn_free[d] = was3;
		return;
	}
}

void p8p_step_resolve_scopes()
{
	p8p_sc_name = buf_create();
	p8p_sc_decl = buf_create();
	p8p_sc_fn = buf_create();
	p8p_up_buf = buf_create();
	p8p_sc_top = 0; p8p_next_fn_id = 0;
	p8p_mark_proto(p8p_main_proto);
	if (!p8p_err) p8p_assign_proto(p8p_main_proto, 0);
	buf_del(p8p_sc_name); p8p_sc_name = -1;
	buf_del(p8p_sc_decl); p8p_sc_decl = -1;
	buf_del(p8p_sc_fn); p8p_sc_fn = -1;
	buf_del(p8p_up_buf); p8p_up_buf = -1;
	if (p8p_err) return;
	p8_resolving = 0;
	p8_loading = 14;
}

// ---- Phase 14: finalize runtime fields on directly-linked nodes (no index remapping)
void p8p_finalize_nodes(float from, float to)
{
	for (float i = from; i < to; ++i)
	{
		entity e = p8_node(i); float op = e.p8_op;
		if (op != O_SLOT && e.p8_is >= 0) e.p8_k = ftoe(stof(bufstr_get(p8_strings_buf, e.p8_is)));
		if (op == O_CALL || op == O_METHOD || op == O_VARARG) e.p8_multi = 1;
		if (op == O_LOCAL || op == O_SLOT || op == O_UPVAL || op == O_UPV) { p8_slotf(e.p8_num & 63); e.p8_ft = p8_gft; e.p8_fn = p8_gfn; e.p8_fe = p8_gfe; }
		if (op == O_CALL) p8_positions(e.p8_b, 0);
		else if (op == O_METHOD) p8_positions(e.p8_b, 1);
		else if (op == O_RETURN) p8_positions(e.p8_a, 0);
		else if (op == O_LOCALS || op == O_ASSIGN || op == O_GENFOR) p8_positions(e.p8_b, 0);
		else if (op == O_PROTO)
		{
			float k = 0;
			for (entity u = e.p8_b; u; u = u.p8_nx) { p8_slotf(k & 63); u.p8_pe = p8_gfe; k += 1; }
		}
	}
}

void p8p_load_some(float budget)
{
	if (p8_loading == 10) p8p_step_sections(budget);
	if (p8_loading == 11) p8p_step_lex(budget);
	if (p8_loading == 12) p8p_step_parse(budget);
	if (p8_loading == 13) p8p_step_resolve_scopes();
	if (p8_loading == 14)
	{
		float t0 = gettime(GETTIME_HIRES);
		while (p8_loading == 14 && gettime(GETTIME_HIRES) - t0 < budget)
		{
			float to = min(p8_nnodes, p8_resolving + 300);
			p8p_finalize_nodes(p8_resolving, to);
			p8_resolving = to;
			if (p8_resolving >= p8_nnodes)
			{
				p8_opt_nodes(0, p8_nnodes);
				p8_main = p8p_main_proto;
				p8p_cleanup();
				p8_loading = 0; p8_loaded = 1;
				p8_newmachine();
				p8_running = 1;
			}
		}
	}
}
