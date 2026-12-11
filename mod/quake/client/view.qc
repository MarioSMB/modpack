#include "view.qh"

#include "../common/constants.qh"
#include "../common/physics/movetypes/movetypes.qh"
#include "../common/sui_sys.qh"
#include "../common/champions/_mod.qh"
#include "../common/dodgeball/dodgeball.qh"
#include "../common/jumpsdonewell/_mod.qh"
#include "../common/monsters/all.qh"
#include "../common/monsters/bossbars.qh"
#include "../common/radial_menu.qh"
#include "../common/status_effects/cl_status_effects.qh"
#include "../common/weapons/all.qh"
#include "../common/viewloc.qh"
#include "../common/wepent.qh"
#include "../common/util.qh"
#include "../common/td/cl_td.qh"
#include "../common/triggers/target/music.qh"
#include "../common/triggers/trigger/viewloc.qh"
#include "../common/triggers/trigger/multi.qh"
#include "crosshair.qh"
#include "shownames.qh"
#include "powerups.qh"
#include "voting.qh"

void CSQCModel_InterpolateAnimation_Do(entity this);

// shared across viewmodel effects and dynamic hud code
vector cl_followmodel_ofs;
float cl_followmodel_time;

float autocvar_cl_viewmodel_scale;
float autocvar_cl_viewmodel_alpha = 1;

bool autocvar_cl_bobmodel;
float autocvar_cl_bobmodel_speed;
float autocvar_cl_bobmodel_side;
float autocvar_cl_bobmodel_up;

float autocvar_cl_followmodel;
float autocvar_cl_followmodel_speed = 0.3;
float autocvar_cl_followmodel_limit = 135;
float autocvar_cl_followmodel_velocity_lowpass = 0.05;
float autocvar_cl_followmodel_highpass = 0.05;
float autocvar_cl_followmodel_lowpass = 0.03;
bool autocvar_cl_followmodel_velocity_absolute;

float autocvar_cl_leanmodel;
float autocvar_cl_leanmodel_speed = 0.3;
float autocvar_cl_leanmodel_limit = 30;
float autocvar_cl_leanmodel_highpass1 = 0.2;
float autocvar_cl_leanmodel_highpass = 0.2;
float autocvar_cl_leanmodel_lowpass = 0.05;

#define avg_factor(avg_time) (1 - exp(-frametime / max(0.001, avg_time)))

#define lowpass(value, frac, ref_store, ret) \
	ret = ref_store = ref_store * (1 - frac) + (value) * frac;

#define lowpass_limited(value, frac, limit, ref_store, ret) MACRO_BEGIN \
	float __ignore; lowpass(value, frac, ref_store, __ignore); \
	ret = ref_store = bound((value) - (limit), ref_store, (value) + (limit)); \
MACRO_END

#define highpass(value, frac, ref_store, ret) MACRO_BEGIN \
	float __f = 0; lowpass(value, frac, ref_store, __f); \
	ret = (value) - __f; \
MACRO_END

#define highpass_limited(value, frac, limit, ref_store, ret) MACRO_BEGIN \
	float __f = 0; lowpass_limited(value, frac, limit, ref_store, __f); \
	ret = (value) - __f; \
MACRO_END

#define lowpass2(value, frac, ref_store, ref_out) MACRO_BEGIN \
	lowpass(value.x, frac, ref_store.x, ref_out.x); \
	lowpass(value.y, frac, ref_store.y, ref_out.y); \
MACRO_END

#define highpass2(value, frac, ref_store, ref_out) MACRO_BEGIN \
	highpass(value.x, frac, ref_store.x, ref_out.x); \
	highpass(value.y, frac, ref_store.y, ref_out.y); \
MACRO_END

#define highpass2_limited(value, frac, limit, ref_store, ref_out) MACRO_BEGIN \
	highpass_limited(value.x, frac, limit, ref_store.x, ref_out.x); \
	highpass_limited(value.y, frac, limit, ref_store.y, ref_out.y); \
MACRO_END

#define lowpass3(value, frac, ref_store, ref_out) MACRO_BEGIN \
	lowpass(value.x, frac, ref_store.x, ref_out.x); \
	lowpass(value.y, frac, ref_store.y, ref_out.y); \
	lowpass(value.z, frac, ref_store.z, ref_out.z); \
MACRO_END

#define highpass3(value, frac, ref_store, ref_out) MACRO_BEGIN \
	highpass(value.x, frac, ref_store.x, ref_out.x); \
	highpass(value.y, frac, ref_store.y, ref_out.y); \
	highpass(value.z, frac, ref_store.z, ref_out.z); \
MACRO_END

void calc_followmodel_ofs(entity view)
{
	if(cl_followmodel_time == time)
		return; // cl_followmodel_ofs already calculated for this frame

	float frac;
	vector gunorg = '0 0 0';
	static vector vel_average;
	static vector gunorg_adjustment_highpass;
	static vector gunorg_adjustment_lowpass;

	vector vel;
	if (autocvar_cl_followmodel_velocity_absolute)
		vel = view.velocity;
	else
	{
		vector forward, right, up;
		MAKE_VECTORS(view_angles, forward, right, up);
		vel.x = view.velocity * forward;
		vel.y = view.velocity * right * -1;
		vel.z = view.velocity * up;
	}

	vel.x = bound(vel_average.x - autocvar_cl_followmodel_limit, vel.x, vel_average.x + autocvar_cl_followmodel_limit);
	vel.y = bound(vel_average.y - autocvar_cl_followmodel_limit, vel.y, vel_average.y + autocvar_cl_followmodel_limit);
	vel.z = bound(vel_average.z - autocvar_cl_followmodel_limit, vel.z, vel_average.z + autocvar_cl_followmodel_limit);

	frac = avg_factor(autocvar_cl_followmodel_velocity_lowpass);
	lowpass3(vel, frac, vel_average, gunorg);

	gunorg *= -autocvar_cl_followmodel_speed * 0.042;

	// perform highpass/lowpass on the adjustment vectors (turning velocity into acceleration!)
	// trick: we must do the lowpass LAST, so the lowpass vector IS the final vector!
	frac = avg_factor(autocvar_cl_followmodel_highpass);
	highpass3(gunorg, frac, gunorg_adjustment_highpass, gunorg);
	frac = avg_factor(autocvar_cl_followmodel_lowpass);
	lowpass3(gunorg, frac, gunorg_adjustment_lowpass, gunorg);

	if (autocvar_cl_followmodel_velocity_absolute)
	{
		vector fixed_gunorg;
		vector forward, right, up;
		MAKE_VECTORS(view_angles, forward, right, up);
		fixed_gunorg.x = gunorg * forward;
		fixed_gunorg.y = gunorg * right * -1;
		fixed_gunorg.z = gunorg * up;
		gunorg = fixed_gunorg;
	}

	cl_followmodel_ofs = gunorg;
	cl_followmodel_time = time;
}

vector leanmodel_ofs(entity view)
{
	float frac;
	vector gunangles = '0 0 0';
	static vector gunangles_prev = '0 0 0';
	static vector gunangles_highpass = '0 0 0';
	static vector gunangles_adjustment_highpass;
	static vector gunangles_adjustment_lowpass;

	if (view.csqcmodel_teleported)
		gunangles_prev = view_angles;

	// in the highpass, we _store_ the DIFFERENCE to the actual view angles...
	gunangles_highpass += gunangles_prev;
	PITCH(gunangles_highpass) += 360 * floor((PITCH(view_angles) - PITCH(gunangles_highpass)) / 360 + 0.5);
	YAW(gunangles_highpass) += 360 * floor((YAW(view_angles) - YAW(gunangles_highpass)) / 360 + 0.5);
	ROLL(gunangles_highpass) += 360 * floor((ROLL(view_angles) - ROLL(gunangles_highpass)) / 360 + 0.5);
	frac = avg_factor(autocvar_cl_leanmodel_highpass1);
	highpass2_limited(view_angles, frac, autocvar_cl_leanmodel_limit, gunangles_highpass, gunangles);
	gunangles_prev = view_angles;
	gunangles_highpass -= gunangles_prev;

	PITCH(gunangles) *= -autocvar_cl_leanmodel_speed;
	YAW(gunangles) *= -autocvar_cl_leanmodel_speed;

	// we assume here: PITCH = 0, YAW = 1, ROLL = 2
	frac = avg_factor(autocvar_cl_leanmodel_highpass);
	highpass2(gunangles, frac, gunangles_adjustment_highpass, gunangles);
	frac = avg_factor(autocvar_cl_leanmodel_lowpass);
	lowpass2(gunangles, frac, gunangles_adjustment_lowpass, gunangles);

	gunangles.x = -gunangles.x; // pitch was inverted, now that actually matters

	return gunangles;
}

vector bobmodel_ofs(entity view)
{
	bool clonground = IS_ONGROUND(view);
	static bool oldonground;
	static float hitgroundtime;
	if (clonground)
	{
		float f = time; // cl.movecmd[0].time
		if (!oldonground)
			hitgroundtime = f;
	}
	oldonground = clonground;

	// calculate for swinging gun model
	// the gun bobs when running on the ground, but doesn't bob when you're in the air.
	vector gunorg = '0 0 0';
	static float bobmodel_scale = 0;
	static float time_ofs = 0; // makes the effect always restart in the same way
	if (clonground)
	{
		if (time - hitgroundtime > 0.05)
			bobmodel_scale = min(1, bobmodel_scale + frametime * 5);
	}
	else
		bobmodel_scale = max(0, bobmodel_scale - frametime * 5);

	float xyspeed = bound(0, vlen(vec2(view.velocity)), 400);
	if (bobmodel_scale && xyspeed)
	{
		float bspeed = xyspeed * 0.01 * autocvar_cl_viewmodel_scale * bobmodel_scale;
		float s = (time - time_ofs) * autocvar_cl_bobmodel_speed;
		gunorg.y = bspeed * autocvar_cl_bobmodel_side * sin(s);
		gunorg.z = bspeed * autocvar_cl_bobmodel_up * cos(s * 2);
	}
	else
		time_ofs = time;

	return gunorg;
}

void viewmodel_animate(entity this)
{
	if (autocvar_chase_active || STAT(HEALTH) <= 0 || STAT(SKATING) || STAT(SLIDE_ON) || (STAT(ITEMS) & IT_TANK)) return;

	entity view = CSQCModel_server2csqc(player_localentnum - 1);

	if (autocvar_cl_followmodel)
	{
		calc_followmodel_ofs(view);
		this.origin += cl_followmodel_ofs;
	}

	if (autocvar_cl_leanmodel)
		this.angles += leanmodel_ofs(view);

	// vertical view bobbing code
	// TODO: cl_bob

	// horizontal view bobbing code
	// TODO: cl_bob2

	// fall bobbing code
	// causes the view to swing down and back up when touching the ground
	// TODO: cl_bobfall

	// gun model bobbing code
	if (autocvar_cl_bobmodel)
		this.origin += bobmodel_ofs(view);
}

.string name_last;

void wepent_CSQCModel_InterpolateAnimation_Do(entity this, float delta);
void viewmodel_draw(entity this)
{
	wepent_CSQCModel_InterpolateAnimation_Do(this, this.activeweapon.m_delta);

	bool show_viewmodel = true;
	if(STAT(SKATING) || STAT(SLIDE_ON) || (STAT(ITEMS) & IT_TANK) || STAT(CANNON) || STAT(TD_BUILDMODE))
		show_viewmodel = false;
	if(csqcplayer && csqcplayer.m_champion && csqcplayer.m_champion.m_hideweapon)
	{
		if(csqcplayer.m_champion.m_hideweapon(csqcplayer.m_champion, csqcplayer))
			show_viewmodel = false;
	}
	int mask = (intermission || (STAT(HEALTH) <= 0) || autocvar_chase_active || !show_viewmodel) ? 0 : MASK_NORMAL;
	float a = ((autocvar_cl_viewmodel_alpha) ? bound(-1, autocvar_cl_viewmodel_alpha, csqcplayer.m_alpha) : csqcplayer.m_alpha);
	int wepskin = this.m_skin;
	Weapon wep = this.activeweapon;
	entity me = CSQCModel_server2csqc(player_localentnum - 1);
	int fx = ((me.csqcmodel_effects & EFMASK_CHEAP)
		| EF_NODEPTHTEST)
		&~ (EF_FULLBRIGHT); // can mask team color, so get rid of it
	bool swapskin = this.skin != wepskin;
	if(!wep) a = -1;
	this.drawmask = mask;
	this.alpha = a;
	this.skin = wepskin;
	this.colormap = 0; // thanks to quake's colormapping, we can't just apply it willy-nilly
	if(this.activeweapon == WEP_STAR)
	{
		Monster mon = REGISTRY_GET(Monsters, STAT(KIRBY_TYPE));
		if(mon && mon != MON_Null && mon.star_handy && mon.star_viewmodel && mon.star_viewmodel != "")
		{
			int c = entcs_GetClientColors(player_localentnum - 1);
			this.colormap = 256 + c;  // colormap == 0 is black, c == 0 is white
		}
	}

	this.csqcmodel_effects = fx;
	CSQCModel_Effects_Apply(this);
	if(a >= 0)
	{
		string name = wep.mdl;
		string newname = wep.wr_viewmodel(wep, this);
		if(newname)
			name = newname;
		// TODO? very niche case, weapon overrides would be nice though!
		if(csqcplayer && csqcplayer.m_champion && wep == WEP_AXE && csqcplayer.m_champion.qcc_meleename)
			name = csqcplayer.m_champion.qcc_meleename;
		if(wep == WEP_BALL)
			name = dodgeball_viewmodel(this);
		bool swap = name != this.name_last;
		if (swap || swapskin)
		{
			CSQCModel_InterpolateAnimation_1To2_PreNote(this, BIT(23));
			CSQCModel_InterpolateAnimation_1To2_Note(this, BIT(23), true);
			this.lerpfrac = 0; // reset frames
		}

		{
			this.name_last = name;
			CL_WeaponEntity_SetModel(this, name);
			this.origin += autocvar_cl_gunoffset;
		}
	}
	float f = 0; // 0..1; 0: fully active
	this.angles_x = (-90 * f * f);
	if (!MUTATOR_CALLHOOK(DrawViewModel, this))
		viewmodel_animate(this);
	setorigin(this, this.origin);
}

STATIC_INIT(viewmodel) {
    for(int slot = 0; slot < MAX_WEAPONSLOTS; ++slot)
    	viewmodels[slot] = new(viewmodel);

    // forces lerping to work at 10 fps, needed for smooth weapon animations
    cvar_settemp("cl_lerpanim_maxdelta_framegroups", "0.1");
    // random fix for collision issues
    // breaks some maps, fixes clips... tough call!
    cvar_set("mod_q1bsp_polygoncollisions", "0");
}

// visual overlay while in liquids
void HUD_Contents()
{
	if(!autocvar_hud_contents)
		return;

	// improved polyblend
	float contentalpha_temp, incontent, liquidalpha, contentfadetime;
	vector liquidcolor;

	switch(pointcontents(view_origin))
	{
		case CONTENT_WATER:
			liquidalpha = autocvar_hud_contents_water_alpha;
			liquidcolor = autocvar_hud_contents_water_color;
			incontent = 1;
			if(csqcplayer && csqcplayer.m_champion && csqcplayer.m_champion.qcc_clearwater)
				liquidalpha *= 0.2;
			break;

		case CONTENT_LAVA:
			liquidalpha = autocvar_hud_contents_lava_alpha;
			liquidcolor = autocvar_hud_contents_lava_color;
			incontent = 1;
			break;

		case CONTENT_SLIME:
			liquidalpha = autocvar_hud_contents_slime_alpha;
			liquidcolor = autocvar_hud_contents_slime_color;
			incontent = 1;
			break;

		default:
			liquidalpha = 0;
			liquidcolor = '0 0 0';
			incontent = 0;
			break;
	}

	if(incontent) // fade in/out at different speeds so you can do e.g. instant fade when entering water and slow when leaving it.
	{ // also lets delcare previous values for blending properties, this way it isn't reset until after you have entered a different content
		contentfadetime = autocvar_hud_contents_fadeintime;
		liquidalpha_prev = liquidalpha;
		liquidcolor_prev = liquidcolor;
	}
	else
		contentfadetime = autocvar_hud_contents_fadeouttime;

	contentalpha_temp = bound(0, drawframetime / max(0.0001, contentfadetime), 1);
	contentavgalpha = contentavgalpha * (1 - contentalpha_temp) + incontent * contentalpha_temp;

	if(contentavgalpha)
		drawfill('0 0 0', vec2(vid_conwidth, vid_conheight), liquidcolor_prev, contentavgalpha * liquidalpha_prev, DRAWFLAG_NORMAL);
}

bool IsZooming(bool ignore_spectatorbutton_zoom)
{
	bool zoomdir = button_zoom;

		for (int slot = 0; slot < MAX_WEAPONSLOTS; ++slot)
		{
			entity wepent = viewmodels[slot];
			Weapon wep = wepent.activeweapon;
			if (wep != WEP_Null && wep.wr_zoomdir)
			if (wep.wr_zoomdir(wep)) // TODO: merge this with wr_zoom?
				zoomdir = true;
		}

	return zoomdir;
}

const float MAX_ZOOMFACTOR = 30;
float zoomscroll_factor;
float zoomscroll_factor_target;
void ZoomScroll(float nPrimary)
{
	bool zoomin = (nPrimary == K_MWHEELUP);
	if (autocvar_cl_zoomscroll_scale < 0)
		zoomin = !zoomin;

	// allow negatives so that players can scroll the other way, biggest change allowed is +100%
	float zoomscroll_scale = 1 + min(fabs(autocvar_cl_zoomscroll_scale), 1);

	if (zoomin)
		zoomscroll_factor_target = min(MAX_ZOOMFACTOR, zoomscroll_factor_target * zoomscroll_scale);
	else
		zoomscroll_factor_target = max(1, zoomscroll_factor_target / zoomscroll_scale);
}

bool View_InputEvent(int bInputType, float nPrimary, float nSecondary)
{
	if (bInputType == 2 || bInputType == 3)
		return false;

	// at this point bInputType can only be 0 or 1 (key pressed or released)
	bool key_pressed = (bInputType == 0);

	if (nPrimary == K_MWHEELUP || nPrimary == K_MWHEELDOWN)
	{
		if (!autocvar_cl_zoomscroll || autocvar_cl_zoomscroll_scale == 0)
			return false; // zoom scroll disabled
		if (!IsZooming(true))
			return false;
		if (key_pressed)
			ZoomScroll(nPrimary);
		return true;
	}

	return false;
}

//float avgspeed;
vector GetCurrentFov(float fov)
{
	float zoomsensitivity, zoomspeed, zoomfactor, zoomdir;
	float velocityzoom, curspeed;
	vector v;

	zoomdir = IsZooming(false);

	zoomspeed = autocvar_cl_zoomspeed;
	if(zoomspeed >= 0 && (zoomspeed < 0.5 || zoomspeed > 16))
		zoomspeed = 3.5;
	zoomsensitivity = autocvar_cl_zoomsensitivity;

	zoomfactor = autocvar_cl_zoomfactor;
	if(zoomfactor < 1 || zoomfactor > MAX_ZOOMFACTOR)
		zoomfactor = 2.5;

	if ((player_localnum + 1) != player_localentnum || STAT(CANNON) || STAT(TD_BUILDMODE))
		current_viewzoom = 1;
	else if (camera_active)
		current_viewzoom = min(1, current_viewzoom + drawframetime);
	else
	{
		// initialize zoom scroll in the first frame / reset zoom scroll when fully zoomed out
		if (!zoomscroll_factor || (current_viewzoom == 1 && !zoomdir))
		{
			zoomscroll_factor_target = zoomfactor;
			zoomscroll_factor = zoomfactor;
		}
		if (zoomscroll_factor != zoomscroll_factor_target)
		{
			if (fabs(zoomscroll_factor - zoomscroll_factor_target) < 0.001 || autocvar_cl_zoomscroll_speed < 0) // snap
				zoomscroll_factor = zoomscroll_factor_target;
			else if (autocvar_cl_zoomscroll_speed != 0)
			{
				// NOTE: this averaging formula is frametime independent
				float avg_time = 1 / autocvar_cl_zoomscroll_speed;
				float frac = 1 - exp(-drawframetime / max(0.001, avg_time));
				zoomscroll_factor = frac * zoomscroll_factor_target + (1 - frac) * zoomscroll_factor;
			}
		}
		zoomfactor = zoomscroll_factor;

		if(zoomspeed < 0) // instant zoom
		{
			if(zoomdir)
				current_viewzoom = 1 / zoomfactor;
			else
				current_viewzoom = 1;
		}
		else
		{
			if(zoomdir)
				current_viewzoom = 1 / bound(1, 1 / current_viewzoom + drawframetime * zoomspeed * (zoomfactor - 1), zoomfactor);
			else
				current_viewzoom = bound(1 / zoomfactor, current_viewzoom + drawframetime * zoomspeed * (1 - 1 / zoomfactor), 1);
		}
	}

	if(zoomfactor == 1 || current_viewzoom > 0.999) // zoomfactor check prevents a division by 0
		current_zoomfraction = 0;
	else if(STAT(CANNON))
		current_zoomfraction = 1;
	else if(almost_equals(current_viewzoom, 1/zoomfactor))
		current_zoomfraction = 1;
	else
		current_zoomfraction = (current_viewzoom - 1) / (1/zoomfactor - 1);

	if(zoomsensitivity < 1)
		setsensitivityscale(current_viewzoom ** (1 - zoomsensitivity));
	else
		setsensitivityscale(1);

	velocityzoom = 1;

	float frustumx, frustumy, fovx, fovy;
	frustumy = tan(fov * (M_PI / 360)) * 0.75 * current_viewzoom * velocityzoom;
	frustumx = frustumy * vid_width / vid_height / vid_pixelheight;
	fovx = atan2(frustumx, 1) * (360 / M_PI);
	fovy = atan2(frustumy, 1) * (360 / M_PI);

	return '1 0 0' * fovx + '0 1 0' * fovy;
}


vector GetViewLocationFOV(float fov)
{
	float frustumy = tan(fov * M_PI / 360.0) * 0.75;
	float frustumx = frustumy * vid_width / vid_height / vid_pixelheight;
	float fovx = atan2(frustumx, 1) / M_PI * 360.0;
	float fovy = atan2(frustumy, 1) / M_PI * 360.0;
	return '1 0 0' * fovx + '0 1 0' * fovy;
}

float camera_mode;
const float CAMERA_FREE = 1;
const float CAMERA_CHASE = 2;

float autocvar_fov;
void View_UpdateFov()
{
	vector fov;
	if(STAT(CANNON))
		fov = GetViewLocationFOV(70);
	else if(csqcplayer && csqcplayer.viewloc)
		fov = GetViewLocationFOV(110); // enforce 110 fov, so things don't look odd
	else if(gametype == GAMETYPE_JUMPSDONEWELL)
		fov = GetViewLocationFOV(50);
	else
		fov = GetCurrentFov(autocvar_fov);

	setproperty(VF_FOV, fov);
}

void draw_drawMousePointer(vector where)
{
	string cursor = strcat("gfx/menu/", cvar_string("menu_skin"), "/cursor");
	where = vec2(where.x * SIZE_CURSOR.x, where.y * SIZE_CURSOR.y);
	drawpic(where - '0.25 0.125 0', cursor, '32 32 0', '1 1 1', 1, 0);
}

float eventchase_current_distance;
float eventchase_running;
int WantEventchase(entity this, bool want_vehiclechase)
{
	if(STAT(CANNON))
		return 0;
	if(STAT(SKATING) || STAT(SLIDE_ON) || (STAT(ITEMS) & IT_TANK) || STAT(CLOCKWORK))
		return 1;
	//if(STAT(TD_BUILDMODE == 1))
		//return 1; // to ease placement? TODO maybe make this optional
	//if((player_localnum + 1) != player_localentnum) // spectating)
		//return 1;
	if(this.viewloc)
		return 1;
	if(this.m_champion && this.m_champion.qcc_thirdperson)
		return 1;
	return 0;
}

void View_EventChase(entity this)
{
	// event chase camera
	if(autocvar_chase_active <= 0) // greater than 0 means it's enabled manually, and this code is skipped
	{
		if((player_localnum + 1) != player_localentnum || gametype == GAMETYPE_JUMPSDONEWELL)
		{
			if(!autocvar_chase_active)
			{
				cvar_set("chase_active", "-2");
				return;
			}

			if(autocvar_chase_active == -2)
				return;
		}
		else if(autocvar_chase_active == -2)
			cvar_set("chase_active", "0");

		int eventchase = WantEventchase(this, false);
		if (eventchase)
		{
			eventchase_running = true;

			// make special vector since we can't use view_origin (It is one frame old as of this code, it gets set later with the results this code makes.)
			vector current_view_origin = (csqcplayer ? csqcplayer.origin : pmove_org);

			// detect maximum viewoffset and use it
			vector view_offset = '0 0 24';
			if(STAT(ITEMS) & IT_TANK)
				view_offset.z = 48;
			else if(this.m_champion && this.m_champion.qcc_thirdperson_offset)
				view_offset.z = this.m_champion.qcc_thirdperson_offset;

			if(view_offset)
			{
				traceline(current_view_origin, current_view_origin + view_offset + ('0 0 1' * autocvar_cl_eventchase_maxs.z), MOVE_WORLDONLY, this);
				if(trace_fraction == 1) { current_view_origin += view_offset; }
				else { current_view_origin.z += max(0, (trace_endpos.z - current_view_origin.z) - autocvar_cl_eventchase_maxs.z); }
			}

			// We must enable chase_active to get a third person view (weapon viewmodel hidden and own player model showing).
			// Ideally, there should be another way to enable third person cameras, such as through setproperty()
			// -1 enables chase_active while marking it as set by this code, and not by the user (which would be 1)
			if(!autocvar_chase_active) { cvar_set("chase_active", "-1"); }

			// make the camera smooth back
			float chase_distance = 100;
			if(this.m_champion && this.m_champion.qcc_thirdperson_distance)
				chase_distance = this.m_champion.qcc_thirdperson_distance;

			if(autocvar_cl_eventchase_speed && eventchase_current_distance < chase_distance)
				eventchase_current_distance += autocvar_cl_eventchase_speed * (chase_distance - eventchase_current_distance) * frametime; // slow down the further we get
			else if(eventchase_current_distance != chase_distance)
				eventchase_current_distance = chase_distance;

			vector forward, right, up;
			MAKE_VECTORS(view_angles, forward, right, up);

			vector eventchase_target_origin = (current_view_origin - (forward * eventchase_current_distance));
			tracebox(current_view_origin, autocvar_cl_eventchase_mins, autocvar_cl_eventchase_maxs, eventchase_target_origin, MOVE_WORLDONLY, this);

			// If the boxtrace fails, revert back to line tracing.
			if(!this.viewloc)
			if(trace_startsolid)
			{
				eventchase_target_origin = (current_view_origin - (forward * eventchase_current_distance));
				traceline(current_view_origin, eventchase_target_origin, MOVE_WORLDONLY, this);
				setproperty(VF_ORIGIN, (trace_endpos - (forward * autocvar_cl_eventchase_mins.z)));
			}
			else { setproperty(VF_ORIGIN, trace_endpos); }

			if(!this.viewloc)
				setproperty(VF_ANGLES, view_angles);
		}

		if (eventchase <= 0 && autocvar_chase_active < 0) // time to disable chase_active if it was set by this code
		{
			eventchase_running = false;
			cvar_set("chase_active", "0");
			eventchase_current_distance = 0; // start from 0 next time
		}
	}
}

void ViewLocation_Mouse()
{
	viewloc_mousepos += getmousepos() * autocvar_menu_mouse_speed;
	viewloc_mousepos.x = bound(0, viewloc_mousepos.x, vid_conwidth);
	viewloc_mousepos.y = bound(0, viewloc_mousepos.y, vid_conheight);

	//float cursor_alpha = 1 - autocvar__menu_alpha;
	//cursor_type = CURSOR_NORMAL;
	//draw_cursor(viewloc_mousepos, '0.5 0.5 0', "/cursor_move", '1 1 1', cursor_alpha);
}

void HUD_Mouse(entity player)
{
	if(autocvar__menu_alpha == 1)
		return;

	if(!cursor_active && !STAT(CANNON))
	{
		if(player.viewloc && (player.viewloc.spawnflags & VIEWLOC_FREEAIM))
			ViewLocation_Mouse(); // NOTE: doesn't use cursormode

		cl_radial_mouse();
	}
}

void View_CheckButtonStatus()
{
	float is_dead = (STAT(HEALTH) <= 0);

	// FIXME do we need this hack?
	if(isdemo())
	{
		// in demos, input_buttons do not work
		button_zoom = (autocvar__togglezoom == "-");
	}
	else if(button_zoom
		&& autocvar_cl_unpress_zoom_on_death
		&& (is_dead || intermission))
	{
		// no zoom while dead or in intermission please
		localcmd("-zoom\n");
		button_zoom = false;
	}
	else if(button_zoom && STAT(CANNON))
	{
		// no zoom while in a cannon (already done!)
		localcmd("-zoom\n");
		button_zoom = false;
		setsensitivityscale(1);
	}

	if(autocvar_fov <= 59.5)
	{
		if(!zoomscript_caught)
		{
			localcmd("+button9\n");
			zoomscript_caught = 1;
		}
	}
	else
	{
		if(zoomscript_caught)
		{
			localcmd("-button9\n");
			zoomscript_caught = 0;
		}
	}

	if(wheel_active || time < wheel_closetime)
	{
		if(!wheel_wasactive)
		{
			localcmd("+button12\n");
			wheel_wasactive = true;
		}
	}
	else if(wheel_wasactive)
	{
		localcmd("-button12\n");
		wheel_wasactive = false;
	}

	for(int slot = 0; slot < MAX_WEAPONSLOTS; ++slot)
	{
		entity wepent = viewmodels[slot];

		if(wepent.last_switchweapon != wepent.activeweapon)
		{
			wepent.last_switchweapon = wepent.activeweapon;
			if(slot == 0 && button_zoom && autocvar_cl_unpress_zoom_on_weapon_switch)
			{
				localcmd("-zoom\n");
				button_zoom = false;
			}
			if(slot == 0 && autocvar_cl_unpress_attack_on_weapon_switch)
			{
				localcmd("-fire\n");
				localcmd("-fire2\n");
				button_attack2 = false;
			}
		}
	}
}

void View_DemoCamera()
{
	if(camera_active) // Camera for demo playback
	{
		if(autocvar_camera_enable)
			CSQC_Demo_Camera();
		else
		{
			cvar_set("chase_active", ftos(chase_active_backup));
			cvar_set("cl_demo_mousegrab", "0");
			camera_active = false;
		}
	}
	else
	{
#ifdef CAMERATEST
		if(autocvar_camera_enable)
#else
		if(autocvar_camera_enable && isdemo())
#endif
		{
			// Enable required Darkplaces cvars
			chase_active_backup = autocvar_chase_active;
			cvar_set("chase_active", "2");
			cvar_set("cl_demo_mousegrab", "1");
			camera_active = true;
			camera_mode = false;
		}
	}
}

bool autocvar__con_chat_maximized;
bool autocvar_con_chatrect;
float autocvar_con_chatwidth;
float autocvar_con_chat;
float autocvar_con_chatsize;
vector autocvar_hud_panel_chat_pos = '0.01 0.7 0';
vector autocvar_hud_panel_chat_size = '0.46 0.19 0';

float chat_maximized_scroll_ofs;
float chat_maximized_reset_scroll_time;
float HUD_Panel_Chat_InputEvent(float bInputType, float nPrimary, float nSecondary)
{
	if(!autocvar__con_chat_maximized)
		return false;

	if(bInputType == 3)
	{
		mousepos.x = nPrimary;
		mousepos.y = nSecondary;
		return true;
	}

	if(bInputType == 2)
		return false;

	// at this point bInputType can only be 0 or 1 (key pressed or released)
	bool key_pressed = (bInputType == 0);

	if(nPrimary == K_MWHEELUP)
	{
		if (!key_pressed)
			return true;
		chat_maximized_scroll_ofs += 5 * cvar("con_chatsize");
		return true;
	}
	else if(nPrimary == K_MWHEELDOWN)
	{
		if (!key_pressed)
			return true;
		chat_maximized_scroll_ofs -= 5 * cvar("con_chatsize");
		if (chat_maximized_scroll_ofs < 0)
			chat_maximized_scroll_ofs = 0;
		return true;
	}
	else if(nPrimary == K_PGUP)
	{
		if (!key_pressed)
			return true;
		chat_maximized_scroll_ofs += vid_conheight / 2;
		return true;
	}
	else if(nPrimary == K_PGDN)
	{
		if (!key_pressed)
			return true;
		chat_maximized_scroll_ofs -= vid_conheight / 2;
		if (chat_maximized_scroll_ofs < 0)
			chat_maximized_scroll_ofs = 0;
		return true;
	}

	return false;
}

void HUD_Chat()
{
	vector panel_pos = autocvar_hud_panel_chat_pos; //'0.01 0.7 0';
	vector panel_size = autocvar_hud_panel_chat_size; //'0.46 0.19 0';
	float panel_bg_border = 2;
	float panel_bg_alpha = 1;
	float panel_bg_padding = 3;

	if(autocvar__con_chat_maximized)
		chat_maximized_reset_scroll_time = time + 3;
	else if (time > chat_maximized_reset_scroll_time)
		chat_maximized_scroll_ofs = 0;

	// Scale the pos and size vectors to absolute coordinates
	panel_pos.x *= vid_conwidth; panel_pos.y *= vid_conheight;
	panel_size.x *= vid_conwidth; panel_size.y *= vid_conheight;

	if(autocvar__con_chat_maximized) // draw at full screen height if maximized
	{
		panel_pos.y = panel_bg_border;
		panel_size.y = vid_conheight - panel_bg_border * 2;
		panel_bg_alpha = max(0.75, panel_bg_alpha);
		panel_size.y += chat_maximized_scroll_ofs;
	}

	vector pos, mySize;
	pos = panel_pos;
	mySize = panel_size;

	if(panel_bg_padding)
	{
		pos += '1 1 0' * panel_bg_padding;
		mySize -= '2 2 0' * panel_bg_padding;
	}

	if (!autocvar_con_chatrect)
		cvar_set("con_chatrect", "1");

	// can't use a name ending with _x, _y and _z for a float autocvar as for autocvar specs
	// it prevents ambiguity with component names of vector autocvars
	if (cvar_string("con_chatrect_x") != ftos(pos.x / vid_conwidth))
		cvar_set("con_chatrect_x", ftos(pos.x / vid_conwidth));
	if (cvar_string("con_chatrect_y") != ftos(pos.y / vid_conheight))
		cvar_set("con_chatrect_y", ftos(pos.y / vid_conheight));
	// can't use direct comparison here, it would always returns true even if
	// both arguments are equal because con_chatwidth is saved with cvar_set
	//if (autocvar_con_chatwidth != mySize.x / vid_conwidth)
	if (fabs(autocvar_con_chatwidth - mySize.x / vid_conwidth) > 0.00001)
		cvar_set("con_chatwidth", ftos(mySize.x / vid_conwidth));
	if (autocvar_con_chat != floor(mySize.y / autocvar_con_chatsize - 0.5))
		cvar_set("con_chat", ftos(floor(mySize.y / autocvar_con_chatsize - 0.5)));
}

bool autocvar__hud_showbinds_reload;
void Sbar_Draw();
void HUD_Crosshair(entity this);
void draw_cursor_normal(vector pos, vector col, float a);
void CSQC_UpdateView(entity this, float w, float h, bool notmenu)
{
	++framecount;

	drawfontscale = '1 1 0';

	stats_get();

	ReplicateVars(REPLICATEVARS_CHECK);

	if(autocvar__hud_showbinds_reload) // menu can set this one
	{
		// Xonotic expects this to be 0 and reloads the keybind database
		// simply switch it off again to avoid an unnecessary reload upon joining a Xonotic server
		cvar_set("_hud_showbinds_reload", "0");
	}

	button_zoom = PHYS_INPUT_BUTTON_ZOOM(this);

	if(checkextension("DP_CSQC_MINFPS_QUALITY"))
		view_quality = getproperty(VF_MINFPS_QUALITY);
	else
		view_quality = 1;

	button_attack2 = PHYS_INPUT_BUTTON_ATCK2(this);

	vector vf_size = getpropertyvec(VF_SIZE);
	vector vf_min = getpropertyvec(VF_MIN);
	vid_width = vf_size.x;
	vid_height = vf_size.y;

	ticrate = STAT(MOVEVARS_TICRATE) * STAT(MOVEVARS_TIMESCALE);

	MUTATOR_CALLHOOK(BeforeViewCamera);

	if(gametype == GAMETYPE_JUMPSDONEWELL)
		JDW_SetCamera();
	else
		CSQCPlayer_SetCamera();

	entity local_player = ((csqcplayer) ? csqcplayer : CSQCModel_server2csqc(player_localentnum - 1));
	if(!local_player)
		local_player = this; // fall back!

	View_EventChase(local_player);

	// viewmodel_draw needs to use the view_angles set by the engine on every CSQC_UpdateView call
	if(autocvar_r_drawviewmodel)
		for(int slot = 0; slot < MAX_WEAPONSLOTS; ++slot)
			if(viewmodels[slot].activeweapon)
				viewmodel_draw(viewmodels[slot]);

	// Render the Scene
	view_origin = getpropertyvec(VF_ORIGIN);
	view_angles = getpropertyvec(VF_ANGLES);
	MAKE_VECTORS(view_angles, view_forward, view_right, view_up);

	TargetMusic_Advance();

	Fog_Set(string_null, false);

	if(drawtime == 0)
		drawframetime = 0.01666667; // when we don't know fps yet, we assume 60fps
	else
		drawframetime = bound(0.000001, time - drawtime, 1);
	drawtime = time;

	// watch for gametype changes here...
	// in ParseStuffCMD the cmd isn't executed yet :/
	// might even be better to add the gametype to TE_CSQC_INIT...?
	if(!postinit)
		PostInit();

	View_CheckButtonStatus();

	if(intermission && !intermission_time)
		intermission_time = time;

	if(gametype == GAMETYPE_JUMPSDONEWELL)
		View_JumpsDoneWell();

	// ALWAYS Clear Current Scene First
	clearscene();

	setproperty(VF_ORIGIN, view_origin);
	setproperty(VF_ANGLES, view_angles);

	// FIXME engine bug? VF_SIZE and VF_MIN are not restored to sensible values by this
	setproperty(VF_SIZE, vf_size);
	setproperty(VF_MIN, vf_min);

	// Assign Standard Viewflags
	// Draw the World (and sky)
	setproperty(VF_DRAWWORLD, 1);

	// Set the console size vars
	vid_conwidth = autocvar_vid_conwidth;
	vid_conheight = autocvar_vid_conheight;
	vid_pixelheight = autocvar_vid_pixelheight;

	View_UpdateFov();

	View_DemoCamera();

	if(gametype == GAMETYPE_TD)
		td_UpdateView(local_player);

	saturation_override = 1;

	if(gametype == GAMETYPE_JUMPSDONEWELL)
		JDW_DrawWorld();

	champions_DrawWorld();

	MUTATOR_CALLHOOK(DrawWorld);

	if(autocvar_r_glsl_saturation != saturation_override)
		cvar_settemp("r_glsl_saturation", ftos(saturation_override));

	// Draw the Crosshair
	setproperty(VF_DRAWCROSSHAIR, 0);

	// Draw the Engine Status Bar (the default Quake HUD)
	setproperty(VF_DRAWENGINESBAR, 0);

	IL_EACH(g_drawables, it.draw, it.draw(it));

	addentities(MASK_NORMAL | MASK_ENGINE | MASK_ENGINEVIEWMODELS);
	renderscene();

	// Now the the scene has been rendered, begin with the 2D drawing functions

	DrawReticle(local_player);
	HUD_Contents();

	// draw 2D entities
	IL_EACH(g_drawables_2d, it.draw2d, it.draw2d(it));
	Sbar_Draw();
	HUD_CenterPrint();
	HUD_Powerups();
	HUD_Votes();
	HUD_Crosshair(this);
	HUD_Chat();
	HUD_BossBars();
	HUD_Champions();
	HUD_Wheel();
	MUTATOR_CALLHOOK(DrawHUD);
	draw_message_triggers();
	Draw_ShowNames_All();

	if(gametype == GAMETYPE_JUMPSDONEWELL)
		HUD_JumpsDoneWell();
	else if(gametype == GAMETYPE_TD)
		HUD_TD(local_player);

	sui_begin(vid_conwidth, vid_conheight);

	cl_radial_draw();

	cl_shop_draw();

	cl_champion_draw();
	// FIXME: our menu system doesn't scale by aspects, leaving this broken!
	cl_vote_draw();

	sui_end();

	if(cursor_active)
	{
		float cursor_alpha = 1 - autocvar__menu_alpha;
		draw_cursor_normal(_cursor_position, '1 1 1', cursor_alpha);
	}

	HUD_Mouse(local_player);

	if(intermission && !completed_time)
		completed_time = time;

	Net_Flush();

	// let's reset the view back to normal for the end
	setproperty(VF_MIN, '0 0 0');
	setproperty(VF_SIZE, '1 0 0' * w + '0 1 0' * h);

	IL_ENDFRAME();
}

// following vectors must be global to allow seamless switching between camera modes
vector camera_offset, current_camera_offset, mouse_angles, current_angles, current_origin, current_position;
void CSQC_Demo_Camera()
{
	float speed, attenuation, dimensions;
	vector tmp;

	if( autocvar_camera_reset || !camera_mode )
	{
		camera_offset = '0 0 0';
		current_angles = '0 0 0';
		camera_direction = '0 0 0';
		camera_offset.z += 30;
		camera_offset.x += 30 * -cos(current_angles.y * DEG2RAD);
		camera_offset.y += 30 * -sin(current_angles.y * DEG2RAD);
		current_origin = view_origin;
		current_camera_offset  = camera_offset;
		cvar_set("camera_reset", "0");
		camera_mode = CAMERA_CHASE;
	}

	// Camera angles
	if( camera_roll )
		mouse_angles.z += camera_roll * autocvar_camera_speed_roll;

	if(autocvar_camera_look_player)
	{
		vector dir;
		float n;

		dir = normalize(view_origin - current_position);
		n = mouse_angles.z;
		mouse_angles = vectoangles(dir);
		mouse_angles.x = mouse_angles.x * -1;
		mouse_angles.z = n;
	}
	else
	{
		tmp = getmousepos() * 0.1;
		if(vdist(tmp, >, autocvar_camera_mouse_threshold))
		{
			mouse_angles.x += tmp.y * cos(mouse_angles.z * DEG2RAD) + (tmp.x * sin(mouse_angles.z * DEG2RAD));
			mouse_angles.y -= tmp.x * cos(mouse_angles.z * DEG2RAD) + (tmp.y * -sin(mouse_angles.z * DEG2RAD));
		}
	}

	if(autocvar_camera_look_player)
		attenuation = autocvar_camera_look_attenuation;
	else
		attenuation = autocvar_camera_speed_attenuation;

	attenuation = 1 / max(1, attenuation);
	current_angles += (mouse_angles - current_angles) * attenuation;

	// limit current pitch angle to sane values
	if (current_angles.x < -90) current_angles.x = -90;
	if (current_angles.x > 90 ) current_angles.x = 90;

	// limit mouse and current yaw angles to standard values simultaneously so that the difference
	// between these angles is not altered
	while (current_angles.y < -180 && mouse_angles.y < -180) {current_angles.y += 360; mouse_angles.y += 360;}
	while (current_angles.y > 180  && mouse_angles.y > 180 ) {current_angles.y -= 360; mouse_angles.y -= 360;}

	// Camera position
	tmp = '0 0 0';
	dimensions = 0;

	if( camera_direction.x )
	{
		tmp.x = camera_direction.x * cos(current_angles.y * DEG2RAD);
		tmp.y = camera_direction.x * sin(current_angles.y * DEG2RAD);
		if( autocvar_camera_forward_follows && !autocvar_camera_look_player )
			tmp.z = camera_direction.x * -sin(current_angles.x * DEG2RAD);
		++dimensions;
	}

	if( camera_direction.y )
	{
		tmp.x += camera_direction.y * -sin(current_angles.y * DEG2RAD);
		tmp.y += camera_direction.y * cos(current_angles.y * DEG2RAD) * cos(current_angles.z * DEG2RAD);
		tmp.z += camera_direction.y * sin(current_angles.z * DEG2RAD);
		++dimensions;
	}

	if( camera_direction.z )
	{
		tmp.z += camera_direction.z * cos(current_angles.z * DEG2RAD);
		++dimensions;
	}

	if(autocvar_camera_free)
		speed = autocvar_camera_speed_free;
	else
		speed = autocvar_camera_speed_chase;

	if(dimensions)
	{
		speed = speed * sqrt(1 / dimensions);
		camera_offset += tmp * speed;
	}

	current_camera_offset += (camera_offset - current_camera_offset) * attenuation;

	// Camera modes
	if( autocvar_camera_free )
	{
		if ( camera_mode == CAMERA_CHASE )
		{
			current_camera_offset = current_origin + current_camera_offset;
			camera_offset = current_origin + camera_offset;
		}

		camera_mode = CAMERA_FREE;
		current_position = current_camera_offset;
	}
	else
	{
		if ( camera_mode == CAMERA_FREE )
		{
			current_origin = view_origin;
			camera_offset = camera_offset - current_origin;
			current_camera_offset = current_camera_offset - current_origin;
		}

		camera_mode = CAMERA_CHASE;

		if(autocvar_camera_chase_smoothly)
			current_origin += (view_origin - current_origin) * attenuation;
		else
			current_origin = view_origin;

		current_position = current_origin + current_camera_offset;
	}

	setproperty(VF_ANGLES, current_angles);
	setproperty(VF_ORIGIN, current_position);
}
