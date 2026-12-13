#include "pico8.qh"

#ifdef CSQC

const float GB_MAX_CARTS = 32;
string gb_carts[32];
float gb_cart_count;
string gb_unextracted_pngs[32];
float gb_unextracted_png_count;
string gb_warned_pngs[32];
float gb_warned_png_count;

entity gb_ent;
float gb_inited;
float gb_equipped_frame;
float gb_wep_visible;
float gb_wep_frame;
float gb_wep_frame2;
float gb_wep_lerpfrac;
float gb_prev_wep_frame;
float gb_recoil;           // 0..1 smooth procedural cartridge-throw kickback (locks shell + 3D screen together)

float gb_raise;            // 0 = hip (lowered), 1 = face (raised)
float gb_pip_blend;        // 0 = centered 3D, 1 = compact bottom-right Picture-in-Picture corner (spectator)
float gb_was_active;
float gb_menu_open;
float gb_menu_sel;         // device actions, then cart options, then cartridges
float gb_menu_scroll;
float gb_menu_cart_indices[P8_MENU_ITEMS];
float gb_menu_cart_items;

STATIC_INIT(pico8_gameboy_alias)
{
	localcmd("\nalias gameboy \"cmd gameboy\"\n");
}

bool gb_is_spectator()
{
	return (STAT(HEALTH) == -666);
}

float gb_menu_action_count()
{
	return ((gb_is_spectator()) ? 5 : 4);
}

void gb_menu_collect_cart_items()
{
	gb_menu_cart_items = 0;
	for (float index = 1; index <= P8_MENU_ITEMS; ++index)
		if (p8_menu_label(index) != "")
		{
			gb_menu_cart_indices[gb_menu_cart_items] = index;
			gb_menu_cart_items += 1;
		}
}

// Key capture state from CSQC_InputEvent
float gb_key_mask;         // bits 0..5 (L,R,U,D,O,X) from direct arrow/Z/X keys
float gb_key_enter;
float gb_key_enter_edge;
float gb_pause_btn_pulse;
bool gb_key_menu;
float gb_key_lr_edge;
float gb_key_up_edge;
float gb_key_down_edge;
float gb_key_ok_edge;
float gb_prev_atck;
float gb_prev_atck2;
float gb_prev_jump;
float gb_prev_up;
float gb_prev_down;
float gb_prev_lr;
float gb_wait_fire_release;
float gb_wait_pico_release;
float gb_wait_atck2_release;
float gb_menu_rep_t;
bool gb_lower_pending;
float gb_devkit_mode, gb_devkit_epoch;
bool gb_devkit_cursor, gb_devkit_has_position, gb_devkit_restore_view;
vector gb_devkit_position, gb_devkit_view_angles;

void gb_sync_devkit(bool controls)
{
	float mode = 0;
	if (controls && !gb_menu_open && p8_running && !p8_haserr && !p8_stopped && !p8_benching
		&& (p8_devkit_flags & P8_DEVKIT_ENABLE))
		mode = p8_devkit_flags & (P8_DEVKIT_ENABLE | P8_DEVKIT_LOCK);

	bool cursor = mode == P8_DEVKIT_ENABLE;
	if (gb_devkit_cursor != cursor)
	{
		gb_devkit_cursor = cursor;
		setcursormode(cursor || cursor_active);
	}
	if (mode != gb_devkit_mode || gb_devkit_epoch != p8_devkit_epoch)
	{
		gb_devkit_has_position = false;
		if (!mode || gb_devkit_epoch != p8_devkit_epoch) p8_devkit_clear();
		gb_devkit_mode = mode;
		gb_devkit_epoch = p8_devkit_epoch;
	}
}

void gb_set_menu(bool opened)
{
	gb_menu_open = opened;
	if (opened)
	{
		gb_sync_devkit(false);
		gb_pause_btn_pulse = 0;
		for (float sc_i = 0; sc_i < 256; ++sc_i) p8_scancode_held[sc_i] = 0;
	}
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, BeforeViewCamera)
{
	if (!gb_devkit_restore_view) return false;
	gb_devkit_restore_view = false;
	// DarkPlaces applies mouse look after sending the relative input event.
	vector turn = getpropertyvec(VF_CL_VIEWANGLES) - gb_devkit_view_angles;
	setproperty(VF_CL_VIEWANGLES, gb_devkit_view_angles);
	setproperty(VF_ANGLES, getpropertyvec(VF_ANGLES) - turn);
	return false;
}

// Frame pacing & perf stats
float gb_acc;
float gb_fps, gb_fps_n, gb_fps_t, gb_ms;
float gb_prof_on, gb_prof_t, gb_prof_frames;
float gb_prof_step, gb_prof_prep, gb_prof_draw3d, gb_prof_audio, gb_prof_quads;
float gb_last_quads;

// Cached 3D screen quad basis for the current frame
vector gb_scr_tl, gb_scr_dx, gb_scr_dy, gb_scr_out;
float gb_scr_zlayer;

void gb_project_devkit_mouse()
{
	if (!gb_devkit_mode) return;
	vector ray = view_forward;
	if (gb_devkit_cursor && gb_devkit_has_position)
		ray = cs_unproject(vec3(gb_devkit_position.x, gb_devkit_position.y, 1)) - view_origin;

	float facing = ray * gb_scr_out;
	if (fabs(facing) < 0.000001) return;
	float dist = ((gb_scr_tl - view_origin) * gb_scr_out) / facing;
	if (dist <= 0) return;
	vector offset = view_origin + ray * dist - gb_scr_tl;
	p8_devkit_mouse.x = floor((offset * gb_scr_dx) / (gb_scr_dx * gb_scr_dx) + 0.0001);
	p8_devkit_mouse.y = floor((offset * gb_scr_dy) / (gb_scr_dy * gb_scr_dy) + 0.0001);
}

void gb_play_ui_snd(string snd, float vol)
{
	if (!gb_ent || autocvar_cl_p8_muted) return;
	sound7(gb_ent, CH_TRIGGER_SINGLE, snd, vol * bound(0, autocvar_cl_p8_volume, 1), ATTEN_NONE, 100, 0);
}

void gb_add_cart_unique(string name)
{
	if (name == "" || gb_cart_count >= GB_MAX_CARTS) return;
	for (float j = 0; j < gb_cart_count; ++j)
		if (gb_carts[j] == name) return;
	strcpy(gb_carts[gb_cart_count], name);
	gb_cart_count += 1;
}

void gb_scan_cart_files(string folder, string extension)
{
	float search = search_begin(strcat(folder, "*", extension), true, true);
	if (search < 0) return;
	float n = search_getsize(search);
	float prefix = strlen(folder), suffix = strlen(extension);
	for (float i = 0; i < n && gb_cart_count < GB_MAX_CARTS; ++i)
	{
		string path = search_getfilename(search, i);
		float length = strlen(path) - prefix - suffix;
		if (length > 0) gb_add_cart_unique(substring(path, prefix, length));
	}
	search_end(search);
}

bool gb_has_cart_ci(string name)
{
	for (float j = 0; j < gb_cart_count; ++j)
		if (strcasecmp(gb_carts[j], name) == 0) return true;
	return false;
}

void gb_scan_unextracted_pngs(string folder)
{
	float search = search_begin(strcat(folder, "*.p8.png"), true, true);
	if (search < 0) return;
	float n = search_getsize(search);
	float prefix = strlen(folder), suffix = 7; // ".p8.png"
	for (float i = 0; i < n && gb_unextracted_png_count < GB_MAX_CARTS; ++i)
	{
		string path = search_getfilename(search, i);
		float length = strlen(path) - prefix - suffix;
		if (length <= 0) continue;
		string stem = substring(path, prefix, length);
		if (gb_has_cart_ci(stem)) continue;
		bool seen = false;
		for (float k = 0; k < gb_unextracted_png_count; ++k)
			if (strcasecmp(gb_unextracted_pngs[k], stem) == 0) { seen = true; break; }
		if (seen) continue;
		strcpy(gb_unextracted_pngs[gb_unextracted_png_count], stem);
		gb_unextracted_png_count += 1;

		bool warned = false;
		for (float w = 0; w < gb_warned_png_count; ++w)
			if (strcasecmp(gb_warned_pngs[w], stem) == 0) { warned = true; break; }
		if (!warned)
		{
			if (gb_warned_png_count < GB_MAX_CARTS)
			{
				strcpy(gb_warned_pngs[gb_warned_png_count], stem);
				gb_warned_png_count += 1;
			}
			LOG_INFOF("p8: skipped unextracted '%s.p8.png' (stock DarkPlaces cannot read binary PNGs; run 'node tools/pico-8/pico-8.mjs extract %s.p8.png' or rebuild with build.sh -a)", stem, stem);
		}
	}
	search_end(search);
}

void gb_scan_carts()
{
	for (float i = 0; i < gb_cart_count; ++i) strfree(gb_carts[i]);
	gb_cart_count = 0;
	for (float j = 0; j < gb_unextracted_png_count; ++j) strfree(gb_unextracted_pngs[j]);
	gb_unextracted_png_count = 0;

	// The loader checks both the packaged and loose Game Boy cart paths.
	gb_scan_cart_files("data/p8/", ".p8");
	gb_scan_cart_files("p8/", ".p8");
	gb_scan_cart_files("data/p8/", ".txt");
	gb_scan_cart_files("p8/", ".txt");
	gb_scan_unextracted_pngs("data/p8/");
	gb_scan_unextracted_pngs("p8/");
}

string gb_find_cart(string filename)
{
	gb_scan_carts();
	for (float i = 0; i < gb_cart_count; ++i)
		if (strcasecmp(filename, gb_carts[i]) == 0) return gb_carts[i];
	return "";
}

void gb_load_default_cart()
{
	if (gb_cart_count <= 0)
	{
		strcpy(p8_why, "no carts found in data/p8/");
		return;
	}
	string want = autocvar_cl_p8_default_cart;
	if (want != "")
	{
		for (float i = 0; i < gb_cart_count; ++i)
		{
			if (gb_carts[i] == want)
			{
				p8_startload(want);
				return;
			}
		}
	}
	p8_startload(gb_carts[0]);
}

void gb_ensure_init()
{
	if (gb_inited) return;
	gb_inited = 1;
	p8_ensure_ready();
	precache_model("progs/v_gameboy.mdl");
	precache_sound("weapons/gameboy_poweron.wav");
	precache_sound("weapons/gameboy_blip.wav");
	gb_ent = new_pure(gameboy_3d);
	_setmodel(gb_ent, "progs/v_gameboy.mdl");
	gb_ent.drawmask = 0;
	gb_scan_carts();
	if (!p8_loaded && !p8_loading)
		gb_load_default_cart();
}

void gb_request_lower()
{
	gb_set_menu(false);
	gb_lower_pending = true;
	gb_sync_devkit(false);
	int channel = MSG_C2S;
	WriteHeader(channel, gameboy_lower);
}

// ---- 3D world-space screen drawing helpers (128x128 pixel coordinates on the Game Boy LCD)
// Uses identical (x0, x1, y0, y1) corner math so adjacent runs share bit-identical 3D edges (watertight rasterization)
void gb_scr_rect(float x, float y, float w, float h, vector col)
{
	if (w <= 0 || h <= 0) return;
	float x1 = x + w;
	float y1 = y + h;
	vector base = gb_scr_tl + gb_scr_out * gb_scr_zlayer;
	vector p0 = base + gb_scr_dx * x  + gb_scr_dy * y;
	vector p1 = base + gb_scr_dx * x1 + gb_scr_dy * y;
	vector p2 = base + gb_scr_dx * x1 + gb_scr_dy * y1;
	vector p3 = base + gb_scr_dx * x  + gb_scr_dy * y1;
	R_BeginPolygon("", DRAWFLAG_NORMAL, false);
	R_PolygonVertex(p0, '0 0 0', col, 1);
	R_PolygonVertex(p1, '0 0 0', col, 1);
	R_PolygonVertex(p2, '0 0 0', col, 1);
	R_PolygonVertex(p3, '0 0 0', col, 1);
	R_EndPolygon();
}

void gb_scr_text(float x0, float y0, string s, vector col)
{
	float len = strlen(s);
	float cx = x0;
	for (float i = 0; i < len; ++i)
	{
		float ch = str2chr(s, i);
		// In PICO-8's font (P8_FONT), standard uppercase Latin glyphs live at lowercase ASCII 97..122
		if (ch >= 65 && ch <= 90) ch += 32;
		float width = ((ch >= 128) ? 8 : 4);
		if (cx + width > 126) break;
		if (ch >= 32 && ch < 256)
		{
			float base = ch * 5;
			for (float r = 0; r < 5; ++r)
			{
				float bits = p8_font[base + r];
				if (!bits) continue;
				// Coalesce horizontal pixel runs within this glyph row
				float c = 0;
				while (c < width)
				{
					while (c < width && !(bits & pow(2, c))) ++c;
					if (c >= width) break;
					float c0 = c;
					while (c < width && (bits & pow(2, c))) ++c;
					gb_scr_rect(cx + c0, y0 + r, c - c0, 1, col);
				}
			}
		}
		cx += width;
	}
}

void gb_draw_pico_3d()
{
	float tp0 = ((gb_prof_on) ? gettime(GETTIME_HIRES) : 0);
	p8_prepare_rects();
	float tp1 = ((gb_prof_on) ? gettime(GETTIME_HIRES) : 0);
	p8_draw_rects_3d(gb_scr_tl, gb_scr_dx, gb_scr_dy, gb_scr_out);
	float quads = p8_rcount + 1;
	gb_last_quads = quads;
	if (gb_prof_on)
	{
		float tp2 = gettime(GETTIME_HIRES);
		gb_prof_prep += (tp1 - tp0);
		gb_prof_draw3d += (tp2 - tp1);
		gb_prof_quads += quads;
	}
}

void gb_draw_status_3d(string title, string line1, string line2, float progress)
{
	// Classic DMG-01 LCD palette fallback while loading / error (layered depth prevents tilted Z-fighting)
	gb_scr_zlayer = 0; gb_scr_rect(0, 0, 128, 128, P8_RGB[1]);
	gb_scr_zlayer = 1; gb_scr_rect(2, 2, 124, 124, P8_RGB[0]);
	gb_scr_zlayer = 2; gb_scr_rect(2, 2, 124, 13, P8_RGB[3]);
	gb_scr_zlayer = 3;
	gb_scr_text(6, 6, title, P8_RGB[7]);
	gb_scr_text(6, 26, line1, P8_RGB[10]);
	if (line2 != "")
		gb_scr_text(6, 38, line2, P8_RGB[6]);
	if (progress >= 0)
	{
		gb_scr_zlayer = 2; gb_scr_rect(10, 62, 108, 10, P8_RGB[5]);
		gb_scr_zlayer = 3; gb_scr_rect(12, 64, 104, 6, P8_RGB[0]);
		float bw = bound(2, floor(104 * bound(0, progress, 1)), 104);
		gb_scr_zlayer = 4; gb_scr_rect(12, 64, bw, 6, P8_RGB[11]);
	}
	gb_scr_zlayer = 3;
	gb_scr_text(6, 114, "ALT-FIRE: MENU", P8_RGB[12]);
	gb_scr_zlayer = 0;
}

void gb_draw_menu_3d()
{
	bool is_spec = gb_is_spectator();
	float n_act = gb_menu_action_count();
	gb_menu_collect_cart_items();
	float list_items = gb_menu_cart_items + gb_cart_count;
	gb_menu_sel = bound(0, gb_menu_sel, n_act + list_items - 1);

	// Crisp retro Game Boy PICO-8 menu rendered directly on the 128x128 3D LCD
	gb_scr_zlayer = 0; gb_scr_rect(0, 0, 128, 128, P8_RGB[1]);
	gb_scr_zlayer = 1; gb_scr_rect(1, 1, 126, 126, P8_RGB[17]);
	gb_scr_zlayer = 2; gb_scr_rect(2, 2, 124, 12, P8_RGB[3]);
	gb_scr_zlayer = 3; gb_scr_text(6, 5, ((is_spec) ? "SPECTATOR // PICO-8" : "GAME BOY // PICO-8"), P8_RGB[7]);

	// Status strip
	string cur = ((p8_cart != "") ? p8_cart : "NONE");
	if (strlen(cur) > 13) cur = substring(cur, 0, 13);
	gb_scr_zlayer = 3; gb_scr_text(5, 16, sprintf("CART:%s %dFPS", cur, floor(gb_fps + 0.5)), P8_RGB[15]);
	gb_scr_zlayer = 2; gb_scr_rect(4, 23, 120, 1, P8_RGB[12]);

	// Built-in actions (0..3 for players; +4 VIEW: CENTERED / CORNER PIP for spectators)
	float row_h = ((is_spec) ? 7 : 8);
	for (float a = 0; a < n_act; ++a)
	{
		float ry = 25 + a * row_h;
		bool sel = (gb_menu_sel == a);
		if (sel) { gb_scr_zlayer = 2; gb_scr_rect(4, ry - 1, 120, 7, P8_RGB[10]); }
		string lbl;
		if (a == 0) lbl = "RESUME GAME";
		else if (a == 1) lbl = ((is_spec) ? "CLOSE GAMEBOY" : "LOWER GAMEBOY");
		else if (a == 2) lbl = "RESTART CART";
		else if (a == 3) lbl = ((autocvar_cl_p8_muted) ? "AUDIO: MUTED" : "AUDIO: ON");
		else lbl = ((autocvar_cl_p8_spectator_pip) ? "VIEW: CORNER PIP" : "VIEW: CENTERED");
		vector tc = ((sel) ? P8_RGB[0] : ((a == 1) ? P8_RGB[14] : ((a == 4) ? P8_RGB[12] : P8_RGB[7])));
		gb_scr_zlayer = 3; gb_scr_text(6, ry, ((sel) ? strcat("> ", lbl) : strcat("  ", lbl)), tc);
	}

	// Keep device actions above the scrolling cart options and catalog.
	float div_y = 25 + n_act * row_h + 1;
	gb_scr_zlayer = 2; gb_scr_rect(4, div_y, 120, 1, P8_RGB[5]);
	string heading = ((gb_menu_cart_items) ? sprintf("CART MENU / CARTRIDGES (%d)", gb_cart_count)
		: sprintf("CARTRIDGES (%d):", gb_cart_count));
	gb_scr_zlayer = 3; gb_scr_text(5, div_y + 3, heading, P8_RGB[11]);

	// Visible scrolling rows (5 for players, 4 for spectators).
	float vis = ((is_spec) ? 4 : 5);
	float list_y = div_y + 11;
	if (gb_menu_sel >= n_act)
	{
		float ci = gb_menu_sel - n_act;
		if (ci < gb_menu_scroll) gb_menu_scroll = ci;
		if (ci >= gb_menu_scroll + vis) gb_menu_scroll = ci - vis + 1;
	}
	float max_scroll = max(0, list_items - vis);
	gb_menu_scroll = bound(0, gb_menu_scroll, max_scroll);

	if (list_items <= 0)
	{
		gb_scr_zlayer = 3; gb_scr_text(8, list_y + 2, "(NO CARTS IN DATA/P8)", P8_RGB[8]);
	}
	else
	{
		for (float row = 0; row < vis; ++row)
		{
			float idx = gb_menu_scroll + row;
			if (idx >= list_items) break;
			float ry = list_y + row * 9;
			bool sel = (gb_menu_sel == n_act + idx);
			if (sel) { gb_scr_zlayer = 2; gb_scr_rect(4, ry - 1, 120, 8, P8_RGB[12]); }
			if (idx < gb_menu_cart_items)
			{
				string label = substring(p8_menu_label(gb_menu_cart_indices[idx]), 0, 16);
				gb_scr_zlayer = 3;
				gb_scr_text(6, ry, strcat(((sel) ? "> " : "  "), label), ((sel) ? P8_RGB[0] : P8_RGB[11]));
				continue;
			}
			string cname = gb_carts[idx - gb_menu_cart_items];
			bool loaded = cname == p8_cart;
			if (strlen(cname) > 22) cname = substring(cname, 0, 22);
			string prefix = ((loaded) ? "* " : "  ");
			if (sel) prefix = "> ";
			vector tc = ((sel) ? P8_RGB[0] : ((loaded) ? P8_RGB[10] : P8_RGB[6]));
			gb_scr_zlayer = 3; gb_scr_text(6, ry, strcat(prefix, cname), tc);
		}
		gb_scr_zlayer = 3;
		if (gb_menu_scroll > 0) gb_scr_text(118, list_y, "^", P8_RGB[10]);
		if (gb_menu_scroll < max_scroll) gb_scr_text(118, list_y + (vis - 1) * 9, "v", P8_RGB[10]);
	}

	// Footer controls bar
	gb_scr_zlayer = 2; gb_scr_rect(2, 117, 124, 9, P8_RGB[1]);
	gb_scr_zlayer = 3; gb_scr_text(5, 119, "W/S:SEL  FIRE:OK  R:BACK", P8_RGB[6]);
	gb_scr_zlayer = 0;
}

void gb_activate_menu_item(float buttons)
{
	float n_act = gb_menu_action_count();
	float row = gb_menu_sel - n_act;
	if (row >= 0 && row < gb_menu_cart_items)
	{
		float index = gb_menu_cart_indices[row];
		if (!p8_menu_activate(index, buttons))
		{
			gb_set_menu(false);
			gb_wait_fire_release = 1;
			gb_wait_pico_release = 48; // Keep the menu's Fire/O/X press out of the resumed game.
		}
		else
		{
			gb_menu_collect_cart_items();
			for (float i = 0; i < gb_menu_cart_items; ++i)
				if (gb_menu_cart_indices[i] == index) { gb_menu_sel = n_act + i; break; }
		}
		if (buttons & P8_MENU_CONFIRM) gb_play_ui_snd("weapons/gameboy_blip.wav", 0.75);
		return;
	}
	if (!(buttons & P8_MENU_CONFIRM)) return;
	gb_play_ui_snd("weapons/gameboy_blip.wav", 0.75);
	if (gb_menu_sel == 0)
	{
		gb_set_menu(false);
		gb_wait_fire_release = 1;
		gb_wait_pico_release = 48;
	}
	else if (gb_menu_sel == 1)
	{
		gb_request_lower();
	}
	else if (gb_menu_sel == 2)
	{
		if (p8_loaded) p8_newmachine();
		gb_set_menu(false);
		gb_wait_fire_release = 1;
		gb_wait_pico_release = 48;
	}
	else if (gb_menu_sel == 3)
	{
		float nm = ((autocvar_cl_p8_muted) ? 0 : 1);
		cvar_set("cl_p8_muted", ftos(nm));
		if (nm) p8_audio_stop_all();
	}
	else if (gb_is_spectator() && gb_menu_sel == 4)
	{
		float np = ((autocvar_cl_p8_spectator_pip) ? 0 : 1);
		cvar_set("cl_p8_spectator_pip", ftos(np));
	}
	else
	{
		float ci = row - gb_menu_cart_items;
		if (ci >= 0 && ci < gb_cart_count)
		{
			p8_startload(gb_carts[ci]);
			gb_set_menu(false);
			gb_wait_fire_release = 1;
			gb_wait_pico_release = 48; // Keep the menu's Fire/O/X press from firing on frame 1 of the new cart (e.g. 11485 btn(5) music stop).
		}
	}
}

// Compute rotated basis (gb_rot_f, gb_rot_r, gb_rot_u) from camera basis by local (dpitch, dyaw, droll) degrees
vector gb_rot_f, gb_rot_r, gb_rot_u;
void gb_rotate_basis(vector cf, vector cr, vector cu, float dpitch, float dyaw, float droll)
{
	// Apply yaw around cu
	float sy = sin(dyaw * DEG2RAD), cy = cos(dyaw * DEG2RAD);
	vector f1 = cf * cy - cr * sy;
	vector r1 = cf * sy + cr * cy;
	vector u1 = cu;

	// Apply pitch around r1 (+dpitch tilts top toward viewer)
	float sp = sin(dpitch * DEG2RAD), cp = cos(dpitch * DEG2RAD);
	vector f2 = f1 * cp - u1 * sp;
	vector u2 = f1 * sp + u1 * cp;
	vector r2 = r1;

	// Apply roll around f2
	float sr = sin(droll * DEG2RAD), crl = cos(droll * DEG2RAD);
	gb_rot_f = normalize(f2);
	gb_rot_r = normalize(r2 * crl + u2 * sr);
	gb_rot_u = normalize(u2 * crl - r2 * sr);
}

float gb_sample_pico_buttons()
{
	getinputstate(clientcommandframe - 1);
	float m = gb_key_mask;
	if (input_movevalues.y < -10) m |= 1;
	if (input_movevalues.y > 10)  m |= 2;
	if (input_movevalues.x > 10)  m |= 4;
	if (input_movevalues.x < -10) m |= 8;
	if (input_buttons & BIT(1))   m |= 16;
	bool atck = ((input_buttons & BIT(0)) != 0);
	if (gb_wait_fire_release)
	{
		if (!atck) gb_wait_fire_release = 0;
	}
	else if (atck)
	{
		m |= 32;
	}
	gb_wait_pico_release &= m;
	return (m - gb_wait_pico_release) & 63;
}

void gb_toggle_menu()
{
	gb_set_menu(!gb_menu_open);
	gb_play_ui_snd("weapons/gameboy_blip.wav", 0.65);
	if (gb_menu_open)
	{
		gb_scan_carts();
		gb_menu_rep_t = time + 0.3;
	}
	else
	{
		gb_wait_fire_release = 1;
		gb_wait_pico_release = 48;
	}
}

void gb_handle_raised_controls()
{
	getinputstate(clientcommandframe - 1);
	bool atck  = ((input_buttons & BIT(0)) != 0);
	bool jump  = ((input_buttons & BIT(1)) != 0);
	bool atck2 = ((input_buttons & BIT(2)) != 0);
	bool mv_up = (input_movevalues.x > 40) || ((gb_key_mask & 4) != 0);
	bool mv_dn = (input_movevalues.x < -40) || ((gb_key_mask & 8) != 0);
	float lr = gb_key_mask & 3;
	if (input_movevalues.y < -40) lr |= 1;
	if (input_movevalues.y > 40) lr |= 2;
	float lr_edge = (lr - (lr & gb_prev_lr)) | gb_key_lr_edge;

	if (gb_wait_atck2_release)
	{
		if (!atck2) gb_wait_atck2_release = 0;
	}
	bool atck_edge  = (atck && !gb_prev_atck && !gb_wait_fire_release);
	bool jump_edge  = (jump && !gb_prev_jump);
	bool atck2_edge = (atck2 && !gb_prev_atck2 && !gb_wait_atck2_release);
	bool up_edge    = (mv_up && !gb_prev_up) || gb_key_up_edge;
	bool dn_edge    = (mv_dn && !gb_prev_down) || gb_key_down_edge;
	bool ok_edge    = atck_edge || jump_edge || gb_key_ok_edge;

	gb_prev_atck  = atck;
	gb_prev_jump  = jump;
	gb_prev_atck2 = atck2;
	gb_prev_up    = mv_up;
	gb_prev_down  = mv_dn;
	gb_prev_lr    = lr;
	gb_key_lr_edge = 0;
	gb_key_up_edge = 0;
	gb_key_down_edge = 0;
	gb_key_ok_edge = 0;
	bool enter_edge = (gb_key_enter_edge != 0);
	gb_key_enter_edge = 0;

	// Toggle menu via Secondary Fire (never block ESC so player can always open the normal Quake menu)
	if (atck2_edge)
	{
		gb_toggle_menu();
		return;
	}

	if (!gb_menu_open)
	{
		// Enter triggers Pause: if cart set poke(0x5f30, 1), suppress menu and deliver btn(6)/btnp(6).
		if (enter_edge && !gb_devkit_mode)
		{
			if (p8_hw_ram[0x30] & 1)
			{
				p8_hw_ram[0x30] = 0;
				gb_pause_btn_pulse = 1;
			}
			else
				gb_toggle_menu();
		}
		return;
	}

	gb_menu_collect_cart_items();
	float total_items = gb_menu_action_count() + gb_menu_cart_items + gb_cart_count;
	if (gb_menu_sel >= total_items) gb_menu_sel = 0;
	if (mv_up || mv_dn)
	{
		if (up_edge || dn_edge)
			gb_menu_rep_t = time + 0.28;
		else if (time >= gb_menu_rep_t)
		{
			gb_menu_rep_t = time + 0.11;
			if (mv_up) up_edge = true;
			if (mv_dn) dn_edge = true;
		}
	}

	if (up_edge)
	{
		gb_menu_sel = (gb_menu_sel - 1 + total_items) % total_items;
		gb_play_ui_snd("weapons/gameboy_blip.wav", 0.5);
	}
	else if (dn_edge)
	{
		gb_menu_sel = (gb_menu_sel + 1) % total_items;
		gb_play_ui_snd("weapons/gameboy_blip.wav", 0.5);
	}
	else if (ok_edge || lr_edge)
	{
		gb_activate_menu_item(lr_edge | ((ok_edge) ? P8_MENU_CONFIRM : 0));
	}
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, DrawViewModel)
{
	entity wepent = M_ARGV(0, entity);
	if (wepent.activeweapon != WEP_GAMEBOY)
		return false;

	gb_equipped_frame = framecount;
	gb_wep_visible = (wepent.drawmask != 0);
	gb_wep_frame = wepent.frame;
	gb_wep_frame2 = wepent.frame2;
	gb_wep_lerpfrac = wepent.lerpfrac;
	// Suppress the engine RF_VIEWMODEL pass; we draw gb_ent + 3D PICO-8 screen together in DrawWorld
	wepent.drawmask = 0;
	return true;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, DrawWorld)
{
	p8_flush_cartdata();
	// Always step active benchmark or loading even if Game Boy isn't currently equipped
	if (p8_benching)
	{
		if (p8_loading) p8_load_some(0.025);
		else if (p8_loaded) p8_bench_step();
		if (p8_benching && !p8_loading && !p8_loaded)
		{
			LOG_INFOF("p8: benchmark stopped during cartridge load: %s", p8_why);
			p8_benching = 0;
		}
	}

	bool is_spec = gb_is_spectator();
	bool equipped = (gb_equipped_frame == framecount && gb_wep_visible && !autocvar_chase_active && STAT(HEALTH) > 0 && !intermission);
	bool spec_active = (is_spec && STAT(GAMEBOY_ACTIVE) && !intermission);
	bool active = (equipped && STAT(GAMEBOY_ACTIVE)) || spec_active;

	if (active && !gb_was_active)
	{
		gb_ensure_init();
		gb_set_menu(false);
		gb_wait_fire_release = 0;
		gb_wait_pico_release = 0;
		gb_wait_atck2_release = 1;
		gb_play_ui_snd("weapons/gameboy_poweron.wav", 0.85);
	}
	else if (!active && gb_was_active)
	{
		gb_set_menu(false);
	}
	gb_was_active = active;
	if (!active) gb_lower_pending = false;
	bool controls = active && !gb_lower_pending && !cursor_active;
	if (controls)
	{
		getinputstate(clientcommandframe - 1);
		// DarkPlaces sets button 10 when the menu, console, chat, or focus owns input.
		controls = !(input_buttons & BIT(9));
	}
	if (!controls)
	{
		gb_key_mask = gb_key_enter = gb_key_enter_edge = gb_pause_btn_pulse = 0;
		gb_key_menu = false;
		gb_key_lr_edge = gb_key_up_edge = gb_key_down_edge = gb_key_ok_edge = 0;
		for (float sc_i = 0; sc_i < 256; ++sc_i) p8_scancode_held[sc_i] = 0;
	}
	gb_sync_devkit(controls);

	// Smooth raise / lower transition (cubic ease over ~0.28s) and spectator PiP glide
	float dt = bound(0.0001, drawframetime, 0.1);
	if (active) gb_raise = min(1, gb_raise + dt * 3.6);
	else gb_raise = max(0, gb_raise - dt * 4.2);

	bool want_pip = (is_spec && autocvar_cl_p8_spectator_pip);
	if (want_pip) gb_pip_blend = min(1, gb_pip_blend + dt * 4.8);
	else gb_pip_blend = max(0, gb_pip_blend - dt * 4.8);

	if (!equipped && gb_raise <= 0.001)
	{
		if (gb_inited && !p8_benching) p8_audio_tick(dt, false);
		if (gb_prof_on)
		{
			gb_prof_frames += 1; gb_prof_t += drawframetime;
			if (gb_prof_t >= 1.0)
			{
				LOG_INFOF("p8 prof [idle]: fps=%.1f frame=%.2fms", gb_prof_frames / gb_prof_t, (gb_prof_t * 1000) / max(1, gb_prof_frames));
				gb_prof_frames = 0; gb_prof_t = 0; gb_prof_step = 0; gb_prof_prep = 0; gb_prof_draw3d = 0; gb_prof_audio = 0; gb_prof_quads = 0;
			}
		}
		return false;
	}

	gb_ensure_init();

	// Handle raised menu & input capture
	if (controls)
		gb_handle_raised_controls();

	// Compute 3D Game Boy pose & smooth raise-to-face + spectator PiP corner animation
	float s = gb_raise * gb_raise * (3 - 2 * gb_raise);
	float ps = gb_pip_blend * gb_pip_blend * (3 - 2 * gb_pip_blend);
	float arc = sin(gb_raise * M_PI) * 0.45 * (1 - ps * 0.6);

	// Adapt scale cleanly to current vertical/horizontal FOV so framing holds across 4:3, 16:9, and ultrawide
	vector vf_fov = getpropertyvec(VF_FOV);
	float tan_y = ((vf_fov.y > 10 && vf_fov.y < 170) ? tan(vf_fov.y * (M_PI / 360)) : 0.75);
	float tan_x = ((vf_fov.x > 10 && vf_fov.x < 170) ? tan(vf_fov.x * (M_PI / 360)) : (tan_y * 1.7778));
	float fov_scale = tan_y / 0.75;

	float hip_scale = 0.72 * fov_scale;
	float center_scale = 0.96 * fov_scale;
	float pip_scale = 0.54 * fov_scale;
	float raised_scale = center_scale + (pip_scale - center_scale) * ps;
	float sc = hip_scale + (raised_scale - hip_scale) * s;

	// Subtle walk bob only when held at hip by an active player
	entity me = CSQCModel_server2csqc(player_localentnum - 1);
	float xyspeed = ((me && !is_spec) ? bound(0, vlen(vec2(me.velocity)), 320) : 0);
	float bob_amt = (1 - s) * (xyspeed / 320);
	float bob_r = sin(time * 7.5) * 0.18 * bob_amt;
	float bob_u = cos(time * 15.0) * 0.10 * bob_amt;

	// Trigger smooth procedural kickback recoil whenever cartridge-throw animation starts (frame 0 -> 1+)
	if (equipped && gb_wep_frame >= 1 && gb_prev_wep_frame == 0)
		gb_recoil = 1.0;
	gb_prev_wep_frame = ((equipped) ? gb_wep_frame : 0);
	gb_recoil = max(0, gb_recoil - dt * 3.8);
	float rk = gb_recoil * gb_recoil; // snappy ease-out kickback curve

	// Local orientation relative to camera: tilted at hip, dead-flat centered, subtly angled inward in corner PiP
	float raised_pitch = 6 * ps;
	float raised_yaw   = -12 * ps;
	float dpitch = 15 * (1 - s) + raised_pitch * s + 16 * rk * (1 - s);
	float dyaw   = -22 * (1 - s) + raised_yaw * s;
	float droll  = -6 * (1 - s) - 4 * rk * (1 - s);

	gb_rotate_basis(view_forward, view_right, view_up, dpitch, dyaw, droll);
	vector m_fwd = gb_rot_f, m_right = gb_rot_r, m_up = gb_rot_u;

	// Hip / stowed target: lower-right in view (dropped below bottom edge when stowing in spectator mode)
	// Recoil kicks both the 3D shell and the 3D LCD screen back & up together in perfect lockstep
	vector hip_org = view_origin
		+ view_forward * ((7.8 - 1.05 * rk) * fov_scale)
		+ view_right   * (((equipped) ? (2.75 + bob_r) : 3.2) * fov_scale)
		+ view_up      * (((equipped) ? (-3.05 + bob_u + 0.45 * rk) : -8.5) * fov_scale);

	// Centered raised target (d=5.5, dead center horizontally) vs compact bottom-right PiP corner target
	vector center_scr = view_origin
		+ view_forward * 5.5
		+ view_up      * (1.18 * fov_scale);
	float pip_right_ofs = max(1.6 * fov_scale, (5.5 * tan_x) - (3.25 * pip_scale));
	float pip_up_ofs    = -(5.5 * tan_y) + (3.35 * pip_scale);
	vector pip_scr = view_origin
		+ view_forward * 5.5
		+ view_right   * pip_right_ofs
		+ view_up      * pip_up_ofs;
	vector raised_scr_center = center_scr + (pip_scr - center_scr) * ps;
	vector raised_org = raised_scr_center
		+ m_fwd * (1.08 * sc)
		- m_up  * (2.25 * sc);

	vector gb_org = hip_org + (raised_org - hip_org) * s + view_up * (arc * fov_scale);

	gb_ent.origin = gb_org;
	gb_ent.angles = vectoangles2(m_fwd, m_up);
	gb_ent.scale = sc;
	// Keep model on rest pose frame 0 so the 3D screen quad never desyncs from baked vertex kickback
	gb_ent.frame = 0;
	gb_ent.frame2 = 0;
	gb_ent.lerpfrac = 0;
	gb_ent.effects = EF_NOSHADOW;
	setorigin(gb_ent, gb_org);
	addentity(gb_ent);

	// Compute exact world-space 128x128 screen plane locked to the model's front screen pocket (x=-1.08)
	// Model local: +X = m_fwd, +Y = -m_right (left), +Z = m_up (up)
	// Top-left (0,0) = (-1.08, +1.76, +4.01); width = 3.52 along +m_right; height = 3.52 along -m_up
	gb_scr_tl = gb_org - m_fwd * (1.08 * sc) - m_right * (1.76 * sc) + m_up * (4.01 * sc);
	gb_scr_dx = m_right * ((3.52 * sc) / 128);
	gb_scr_dy = -m_up   * ((3.52 * sc) / 128);
	gb_scr_out = -m_fwd * (0.0025 * sc);
	gb_scr_zlayer = 0;

	gb_sync_devkit(controls);
	gb_project_devkit_mouse();

	// Advance cartridge loader / emulator
	if (!p8_benching)
	{
		if (p8_loading)
		{
			p8_load_some(0.02);
		}
		else if (p8_gc_pending)
		{
			p8_gc();
		}
		else if (p8_running && !gb_menu_open)
		{
			float t0 = gettime(GETTIME_HIRES);
			float rate = p8_get_target_fps();
			// Throttle idle hip-preview to 10 Hz so running around with the Game Boy lowered keeps full FPS
			if (!active && gb_raise < 0.05) rate = min(rate, 10);
			gb_acc = min(gb_acc + dt, 0.1);
			float mask = ((controls) ? gb_sample_pico_buttons() : 0);
			float ran = 0;
			while ((p8_slicing || gb_acc >= 1 / rate) && (ran == 0 || gettime(GETTIME_HIRES) - t0 < 0.012))
			{
				float step_mask = mask;
				if (controls && gb_pause_btn_pulse)
				{
					step_mask |= 64;
					gb_pause_btn_pulse = 0;
				}
				p8_step(step_mask);
				ran += 1;
				if (p8_apply_cart_request()) break;
				if (p8_pause_requested)
				{
					p8_pause_requested = false;
					if (!gb_menu_open) gb_toggle_menu();
					break;
				}
				if (p8_slicing) break;
				gb_acc -= 1 / rate;
			}
			if (gb_acc > 2 / rate) gb_acc = 2 / rate;
			gb_fps_n += ran;
			gb_fps_t += dt;
			if (ran)
			{
				float dt_step = gettime(GETTIME_HIRES) - t0;
				gb_ms = dt_step * 1000 / ran;
				if (gb_prof_on) gb_prof_step += dt_step;
			}
			if (gb_fps_t >= 1) { gb_fps = gb_fps_n / gb_fps_t; gb_fps_n = 0; gb_fps_t = 0; }
		}
		float ta0 = ((gb_prof_on) ? gettime(GETTIME_HIRES) : 0);
		p8_audio_tick(dt, (equipped || spec_active) && (!gb_menu_open || p8_hw_ram[0x2f] == 2) && !p8_loading);
		if (gb_prof_on) gb_prof_audio += gettime(GETTIME_HIRES) - ta0;
	}

	gb_sync_devkit(controls);

	// Render live screen content directly in 3D world space!
	if (gb_menu_open)
	{
		gb_draw_menu_3d();
	}
	else if (p8_loading)
	{
		float prog = ((p8_loading == 1) ? min(0.75, p8_lines / 4000) : ((p8_loading == 2) ? 0.85 : 0.95));
		gb_draw_status_3d("GAME BOY // PICO-8", strcat("LOADING ", p8_cart), sprintf("%d LINES...", p8_lines), prog);
	}
	else if (p8_why != "")
	{
		gb_draw_status_3d("CARTRIDGE ERROR", p8_why, "OPEN MENU TO SWITCH", -1);
	}
	else if (p8_haserr)
	{
		gb_draw_status_3d("LUA ERROR", p8_errline, "ALT-FIRE: MENU/RESTART", -1);
	}
	else if (p8_loaded)
	{
		gb_draw_pico_3d();
	}
	else
	{
		gb_draw_status_3d("GAME BOY // PICO-8", "NO CARTRIDGE LOADED", "ALT-FIRE: MENU", -1);
	}

	if (gb_prof_on)
	{
		gb_prof_frames += 1;
		gb_prof_t += drawframetime;
		if (gb_prof_t >= 1.0)
		{
			float nf = max(1, gb_prof_frames);
			float fms = (gb_prof_t * 1000) / nf;
			float sms = (gb_prof_step * 1000) / nf;
			float pms = (gb_prof_prep * 1000) / nf;
			float dms = (gb_prof_draw3d * 1000) / nf;
			float ams = (gb_prof_audio * 1000) / nf;
			float ems = max(0, fms - sms - pms - dms - ams);
			LOG_INFOF("p8 prof [%s%s]: fps=%.1f frame=%.2fms step=%.2f prep=%.2f draw3d=%.2f",
				p8_cart, ((active) ? " raised" : " hip"),
				nf / gb_prof_t, fms, sms, pms, dms);
			LOG_INFOF("p8 prof stats: eng=%.2fms quads=%.0f audio=%.2fms p8fps=%.0f",
				ems, gb_prof_quads / nf, ams, gb_fps);
			gb_prof_frames = 0; gb_prof_t = 0; gb_prof_step = 0; gb_prof_prep = 0; gb_prof_draw3d = 0; gb_prof_audio = 0; gb_prof_quads = 0;
		}
	}

	return false;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, DrawCrosshair)
{
	// Hide crosshair while Game Boy is raised to the face
	if (gb_raise > 0.25)
		return true;
	return false;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, DrawHUD)
{
	bool is_spec = gb_is_spectator();
	if (is_spec && !STAT(GAMEBOY_ACTIVE) && !intermission)
	{
		string shint = "Spectating: Press F7 (or type 'gameboy') to play PICO-8";
		vector ssz = '9 9 0';
		float stw = stringwidth(shint, false, ssz);
		vector spos = vec2(vid_conwidth - stw - 14, vid_conheight - 20);
		vector sbg_pos = vec2(spos.x - 8, spos.y - 3);
		vector sbg_sz = vec2(stw + 16, ssz.y + 6);
		drawfill(sbg_pos, sbg_sz, '0.04 0.06 0.1', 0.55, DRAWFLAG_NORMAL);
		drawstring(spos, shint, ssz, '0.82 0.88 0.78', 0.9, DRAWFLAG_NORMAL);
		return false;
	}

	if (gb_raise < 0.7 || !STAT(GAMEBOY_ACTIVE))
		return false;

	string hint;
	if (gb_menu_open)
		hint = ((gb_menu_cart_items) ? "W/S: Move  |  A/D: Adjust  |  Fire/Space/Enter: Select  |  Alt-Fire: Resume"
			: "GAME BOY MENU:  W/S or Arrows: Navigate  |  Fire/Space/Enter: Select  |  Alt-Fire: Resume");
	else if (gb_devkit_mode)
		hint = "PICO-8: Mouse and keyboard  |  Ctrl+Tab: Cart Menu";
	else if (is_spec)
		hint = ((autocvar_cl_p8_spectator_pip)
			? "SPEC PIP:  WASD/Arrows: D-Pad  |  Space/Z: O  |  Fire/X: X  |  P: Center  |  C: Next  |  Alt-Fire: Menu  |  F7: Close"
			: "SPEC PICO-8:  WASD/Arrows: D-Pad  |  Space/Z: O  |  Fire/X: X  |  P: Corner PiP  |  C: Next  |  Alt-Fire: Menu  |  F7: Close");
	else
		hint = "PICO-8:  WASD/Arrows: D-Pad  |  Space/Z: O  |  Fire/X: X  |  Alt-Fire: Cart Menu & Lower";
	vector sz = ((is_spec || gb_menu_open) ? '8 8 0' : '9 9 0');
	float tw = stringwidth(hint, false, sz);
	vector pos = vec2((vid_conwidth - tw) * 0.5, vid_conheight - 24);
	vector bg_pos = vec2(pos.x - 10, pos.y - 4);
	vector bg_sz = vec2(tw + 20, sz.y + 8);
	drawfill(bg_pos, bg_sz, '0.04 0.06 0.1', 0.72, DRAWFLAG_NORMAL);
	drawstring(pos, hint, sz, '0.92 0.94 0.88', 0.95, DRAWFLAG_NORMAL);
	return false;
}

float gb_key_to_sdl_scancode(float key)
{
	if (key >= 97 && key <= 122) return key - 97 + 4;   // a..z -> 4..29
	if (key >= 65 && key <= 90)  return key - 65 + 4;   // A..Z -> 4..29
	if (key >= 49 && key <= 57)  return key - 49 + 30;  // 1..9 -> 30..38
	if (key == 48) return 39;                           // 0 -> 39
	if (key == K_ENTER) return 40;
	if (key == K_ESCAPE) return 41;
	if (key == K_BACKSPACE) return 42;
	if (key == K_TAB) return 43;
	if (key == K_SPACE) return 44;
	if (key == 45) return 45; // -
	if (key == 61) return 46; // =
	if (key == 91) return 47; // [
	if (key == 93) return 48; // ]
	if (key == 92) return 49; // backslash
	if (key == 59) return 51; // ;
	if (key == 39) return 52; // '
	if (key == 96) return 53; // `
	if (key == 44) return 54; // ,
	if (key == 46) return 55; // .
	if (key == 47) return 56; // /
	if (key == K_CAPSLOCK) return 57;
	if (key >= K_F1 && key <= K_F12) return key - K_F1 + 58;
	if (key == K_SCROLLOCK) return 71;
	if (key == K_PAUSE) return 72;
	if (key == K_INS) return 73;
	if (key == K_HOME) return 74;
	if (key == K_PGUP) return 75;
	if (key == K_DEL) return 76;
	if (key == K_END) return 77;
	if (key == K_PGDN) return 78;
	if (key == K_RIGHTARROW) return 79;
	if (key == K_LEFTARROW) return 80;
	if (key == K_DOWNARROW) return 81;
	if (key == K_UPARROW) return 82;
	if (key == K_NUMLOCK) return 83;
	if (key == K_KP_DIVIDE) return 84;
	if (key == K_KP_MULTIPLY) return 85;
	if (key == K_KP_MINUS) return 86;
	if (key == K_KP_PLUS) return 87;
	if (key == K_KP_ENTER) return 88;
	if (key >= K_KP_1 && key <= K_KP_9) return key - K_KP_1 + 89;
	if (key == K_KP_0) return 98;
	if (key == K_KP_PERIOD) return 99;
	if (key == K_CTRL) return 224;
	if (key == K_SHIFT) return 225;
	if (key == K_ALT) return 226;
	return -1;
}

bool gb_devkit_text_event(float key, float ch)
{
	if (key == K_BACKSPACE || key == K_DEL) ch = 8;
	else if (key == K_TAB) ch = 9;
	else if (key == K_ENTER || key == K_KP_ENTER) ch = 13;
	else if (ch < 32 || ch == 127) return false;

	if (ch >= 'A' && ch <= 'Z') ch += 128 - 'A';
	else if (ch > 127)
	{
		float glyph = p8p_glyph_code(ch);
		if (glyph <= 0 || glyph == '?' || glyph == ch) return true;
		ch = glyph;
	}
	p8_devkit_queue(ch);
	return true;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, CSQC_InputEvent)
{
	int bInputType = M_ARGV(0, int);
	float nPrimary = M_ARGV(1, float);
	float nSecondary = M_ARGV(2, float);
	bool raised = STAT(GAMEBOY_ACTIVE) && !gb_lower_pending && !intermission
		&& (gb_is_spectator() || (STAT(HEALTH) > 0 && !autocvar_chase_active));
	bool devkit = raised && gb_devkit_mode && p8_running && !gb_menu_open
		&& !p8_loading && !p8_benching && !cursor_active;
	if (bInputType == 2 || bInputType == 3)
	{
		if (!devkit) return false;
		if (bInputType == 3 && gb_devkit_cursor)
		{
			gb_devkit_position = vec2(nPrimary, nSecondary);
			gb_devkit_has_position = true;
		}
		else if (bInputType == 2 && !gb_devkit_cursor)
		{
			if (!gb_devkit_restore_view)
			{
				gb_devkit_view_angles = getpropertyvec(VF_CL_VIEWANGLES);
				gb_devkit_restore_view = true;
			}
			p8_devkit_pending_delta += vec2(nPrimary, nSecondary);
		}
		return true;
	}
	if (bInputType != 0 && bInputType != 1) return false;
	bool down = (bInputType == 0);

	// Always let the engine see releases, including an attack pressed before capture.
	float sdl_sc = gb_key_to_sdl_scancode(nPrimary);
	if (!down && sdl_sc >= 0) p8_scancode_held[sdl_sc] = 0;
	float mouse_button = 0;
	if (nPrimary == K_MOUSE1) mouse_button = 1;
	else if (nPrimary == K_MOUSE2) mouse_button = 2;
	else if (nPrimary == K_MOUSE3) mouse_button = 4;
	if (!down && mouse_button) BITCLR_ASSIGN(p8_devkit_mouse_buttons, mouse_button);

	// F7 toggles spectator Game Boy cleanly anytime while spectating
	if (gb_is_spectator() && nPrimary == K_F7)
	{
		if (down) localcmd("cmd gameboy\n");
		return true;
	}

	if (!raised) return false;
	if (down && !gb_menu_open && sdl_sc >= 0) p8_scancode_held[sdl_sc] = 1;

	if (nPrimary == K_TAB && (ctrl_held || gb_key_menu))
	{
		if (down && !gb_key_menu) gb_toggle_menu();
		gb_key_menu = down;
		return down;
	}

	bool capture_text = false;
	if (devkit && down)
	{
		if (mouse_button)
		{
			p8_devkit_mouse_buttons |= mouse_button;
			return true;
		}
		if (nPrimary == K_MWHEELUP || nPrimary == K_MWHEELDOWN)
		{
			p8_devkit_pending_wheel += ((nPrimary == K_MWHEELUP) ? 1 : -1);
			return true;
		}
		if (!ctrl_held && !alt_held && getkeybind(nPrimary) != "toggleconsole")
			capture_text = (gb_devkit_text_event(nPrimary, nSecondary) || (nPrimary >= 32 && nPrimary < 127));
	}

	// Spectator-only quick shortcuts while Game Boy is open
	if (gb_is_spectator() && !devkit)
	{
		if (nPrimary == 'p' || nPrimary == 'P')
		{
			if (down)
			{
				float np = ((autocvar_cl_p8_spectator_pip) ? 0 : 1);
				cvar_set("cl_p8_spectator_pip", ftos(np));
				gb_play_ui_snd("weapons/gameboy_blip.wav", 0.6);
			}
			return true;
		}
		if (nPrimary == 'c' || nPrimary == 'C')
		{
			if (down) localcmd("cmd gameboy_spec_next\n");
			return true;
		}
	}

	if (nPrimary == K_LEFTARROW || nPrimary == K_RIGHTARROW)
	{
		float bit = ((nPrimary == K_LEFTARROW) ? 1 : 2);
		if (down)
		{
			if (!(gb_key_mask & bit)) gb_key_lr_edge |= bit;
			gb_key_mask |= bit;
		}
		else BITCLR_ASSIGN(gb_key_mask, bit);
		return down;
	}
	if (nPrimary == K_UPARROW)    { if (down) { gb_key_mask |= 4;  gb_key_up_edge = 1; } else BITCLR_ASSIGN(gb_key_mask, 4); return down; }
	if (nPrimary == K_DOWNARROW)  { if (down) { gb_key_mask |= 8;  gb_key_down_edge = 1; } else BITCLR_ASSIGN(gb_key_mask, 8); return down; }
	if (nPrimary == 'z' || nPrimary == 'Z') { if (down) { gb_key_mask |= 16; gb_key_ok_edge = 1; } else BITCLR_ASSIGN(gb_key_mask, 16); return down; }
	if (nPrimary == 'x' || nPrimary == 'X') { if (down) { gb_key_mask |= 32; gb_key_ok_edge = 1; } else BITCLR_ASSIGN(gb_key_mask, 32); return down; }
	if (nPrimary == K_ENTER || nPrimary == K_KP_ENTER)
	{
		if (down && !gb_key_enter) gb_key_enter_edge = 1;
		gb_key_enter = down;
		if (down) gb_key_ok_edge = 1;
		return down;
	}
	if (!capture_text) return false;
	// Movement and jump still feed the Game Boy D-pad and O through the usercmd.
	string bind = getkeybind(nPrimary);
	return bind != "+forward" && bind != "+back" && bind != "+moveleft" && bind != "+moveright" && bind != "+jump";
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, CSQC_ConsoleCommand)
{
	string cmd = M_ARGV(0, string);
	int argc = M_ARGV(1, int);
	if (cmd == "p8_load")
	{
		// Read argv BEFORE gb_ensure_init(), because p8_init_tables() calls tokenize_console()
		string cart = ((argc > 1) ? argv(1) : "");
		gb_ensure_init();
		if (cart == "")
		{
			LOG_INFO("usage: cl_cmd p8_load <cart>");
			return true;
		}
		p8_startload(cart);
		return true;
	}
	if (cmd == "p8_bench")
	{
		float n = ((argc > 1) ? stof(argv(1)) : 60);
		string keys = "";
		for (int i = 2; i < argc; ++i)
			keys = ((i == 2) ? argv(i) : strcat(keys, " ", argv(i)));
		if (keys == "") keys = "0";
		gb_ensure_init();
		p8_bench_start(n, keys);
		return true;
	}
	if (cmd == "p8_screen")
	{
		bool lcd = argc > 1 && argv(1) == "lcd";
		bool front = argc > 1 && argv(1) == "front";
		gb_ensure_init();
		p8_print_screen(lcd, front);
		return true;
	}
	if (cmd == "p8_list")
	{
		gb_ensure_init();
		gb_scan_carts();
		LOG_INFOF("p8: %d cartridges found:", gb_cart_count);
		for (float i = 0; i < gb_cart_count; ++i)
			LOG_INFOF("  %s%s", gb_carts[i], ((gb_carts[i] == p8_cart) ? " (loaded)" : ""));
		if (gb_unextracted_png_count > 0)
		{
			LOG_INFOF("p8: %d unextracted .p8.png file(s) skipped (convert with 'node tools/pico-8/pico-8.mjs extract <file.p8.png>' or package via build.sh -a):", gb_unextracted_png_count);
			for (float j = 0; j < gb_unextracted_png_count; ++j)
				LOG_INFOF("  %s.p8.png", gb_unextracted_pngs[j]);
		}
		return true;
	}
	if (cmd == "p8_mute")
	{
		float nm = ((autocvar_cl_p8_muted) ? 0 : 1);
		cvar_set("cl_p8_muted", ftos(nm));
		if (nm) p8_audio_stop_all();
		LOG_INFOF("p8: audio %s", ((nm) ? "muted" : "enabled"));
		return true;
	}
	if (cmd == "p8_menu")
	{
		gb_ensure_init();
		gb_set_menu(!gb_menu_open);
		if (gb_menu_open) gb_scan_carts();
		return true;
	}
	if (cmd == "p8_pip")
	{
		float np = ((autocvar_cl_p8_spectator_pip) ? 0 : 1);
		cvar_set("cl_p8_spectator_pip", ftos(np));
		LOG_INFOF("p8: spectator PiP corner mode %s", ((np) ? "enabled" : "disabled"));
		return true;
	}
	if (cmd == "p8_prof")
	{
		gb_prof_on = ((argc > 1) ? stof(argv(1)) : !gb_prof_on);
		gb_prof_frames = 0; gb_prof_t = 0; gb_prof_step = 0; gb_prof_prep = 0; gb_prof_draw3d = 0; gb_prof_audio = 0; gb_prof_quads = 0;
		LOG_INFOF("p8: profiler %s", ((gb_prof_on) ? "enabled" : "disabled"));
		return true;
	}
	return false;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, CSQC_Shutdown)
{
	gb_sync_devkit(false);
	p8_flush_cartdata();
	p8_audio_stop_all();
	return false;
}

#endif
