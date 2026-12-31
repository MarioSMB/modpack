#include "fade.qh"

#ifdef SVQC

#ifndef FUNC_VEHICLE
float lerpfloat(float a, float b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;
	return(b * mix + a * ( 1 - mix ) );
}
#endif

/*
- target_fade
	- sets alpha on entities, or style on lights
	- over time or distance from activator
	- min/max alpha, min/max distance
	- exclude axes
	- alt target: fade target, 2 on start, 3 on finish, 4 on return
*/

.float healthtime;

#define ALPHA_START health
#define ALPHA_END max_health
#define TIME_START healthtime
#define TIME_END pain_finished

// targetname scanning 20 times a frame is a little rude, so we check for
// targets up front and remember them
void target_fade_add(entity this, entity e)
{
	if(this.enemy)
	{
		// if this fader targets more than one entity, we need to list them somehow.
		// the quakeC way is a linked list, but multiple target_fades could affect the 
		// same entity, and even with our own .entity field this would clash. we have
		// to create a chain of dummy entities that just serve to keep the ref instead.
		entity fader = spawn();
		fader.classname = "fader";
		set_movetype(fader, MOVETYPE_NONE);
		fader.enemy = e;
		fader.chain = this.chain;
		this.chain = fader;
	}
	else
	{
		this.enemy = e;
	}
}

void target_fade_find(entity this)
{
	if(this.enemy)
		return;
	
	entity tf = NULL;
	if(this.target && this.target != "") do {
		tf = find(tf, targetname, this.target);
		if(!tf) break;
		target_fade_add(this, tf);
	} while (1);

	if(!(this.spawnflags & SPAWN_ALT_TARG))
	{
		if(this.target2 && this.target2 != "") do {
			tf = find(tf, targetname, this.target2);
			if(!tf) break;
			target_fade_add(this, tf);
		} while (1);
		if(this.target3 && this.target3 != "") do {
			tf = find(tf, targetname, this.target3);
			if(!tf) break;
			target_fade_add(this, tf);
		} while (1);
		if(this.target4 && this.target4 != "") do {
			tf = find(tf, targetname, this.target4);
			if(!tf) break;
			target_fade_add(this, tf);
		} while (1);
	}
}

void target_fade_cleanup(entity this)
{
	entity t = this.chain;
	entity ot;
	while(t)
	{
		ot = t;
		t = t.chain;
		delete(ot);
	}
	this.enemy = NULL;
	this.chain = NULL;
}

void target_fade_set(entity this, float f)
{
	this.strength = f;
	if(!this.enemy)
		return;
	if(f == 0)
		f = -1;
	entity t = this;
	entity e;
	while (t)
	{
		e = t.enemy;		
		e.alpha = f;
		if((e.style || e.switchshadstyle))
		{
			if(e.alpha2)
				bmodel_lightstyle(e, zeroconvert(e.alpha2));
			else if(e.style)
				lightstyle(e.style, light_str(f));
		}	
		t = t.chain;
	}
	
	if(this.style)
		lightstyle(this.style, light_str(f));
}

void target_fade_lerp(entity this, float a_from, float a_to, float f)
{
	float blend;
	
	if(f >= 1)
		blend = a_to;
	else if(f <= 0)
		blend = a_from;
	else
		blend = lerpfloat(a_from, a_to, f);
	
	target_fade_set(this, blend);
}

// fade over time stuff ===========

void target_fade_think(entity this)
{
	float f, n, d;
	n = time - this.TIME_START;
	d = this.TIME_END - this.TIME_START;
	if(d == 0)
		f = 1;
	else
		f = n / d;
	target_fade_lerp(this, this.ALPHA_START, this.ALPHA_END, f);
	
	if(f >= 1)
		this.think1(this);
	else
		this.nextthink = time + 0.05;
}

void target_fade_to(entity this, float a, float tlen, void(entity) endfn)
{
	this.ALPHA_START = this.strength;
	this.ALPHA_END = a;
	this.TIME_START = time;
	this.TIME_END = time + tlen;
	
	setthink(this, target_fade_think);
	this.nextthink = time;
	this.think1 = endfn;
}

void target_fade_time_done(entity this)
{
	if(this.state)
	{
		if(this.noise2 && this.noise2 != "")
			_sound(this, CHAN_VOICE, this.noise2, this.volume, ATTN_NORM);
	}
	else
	{
		if(this.noise4 && this.noise4 != "")
			_sound(this, CHAN_VOICE, this.noise4, this.volume, ATTN_NORM);
	}
	this.nextthink = time + 1;
	setthink(this, target_fade_cleanup);
}

void target_fade_time(entity this, entity actor, entity trigger)
{
	if(time < this.attack_finished)
		return;
	
	target_fade_find(this);
	
	if(this.spawnflags & 1)
	{
		this.state = 1;
		target_fade_set(this, this.alpha);
	}
	else
		this.state = 1 - this.state;
	
	if(this.state)
	{
		if(this.noise && this.noise != "")
			_sound(this, CHAN_VOICE, this.noise, this.volume, ATTN_NORM);

		target_fade_to(this, this.alpha2, this.delay + this.speed, target_fade_time_done);
		this.attack_finished = time + this.delay + this.speed;
	}
	else
	{
		if(this.noise3 && this.noise3 != "")
			_sound(this, CHAN_VOICE, this.noise3, this.volume, ATTN_NORM);

		target_fade_to(this, this.alpha, this.delay + this.speed2, target_fade_time_done);
		this.attack_finished = time + this.delay + this.speed2;
	}
		
	if(this.delay > 0)
	{
		this.TIME_START = time + this.delay;
		this.nextthink = this.TIME_START;
	}
}

// fade over distance stuff ===========

void target_fade_dist_done(entity this)
{
	this.nextthink = time + 1;
	setthink(this, target_fade_cleanup);
}

// sniff around the activator's neighborhood for an involved player
// TODO: get rid of this
entity SUB_PlayerizeActivator(entity actor)
{
	if(IS_PLAYER(actor))
		return actor;
		
	if(IS_MONSTER(actor))
	{
		if(IS_PLAYER(actor.enemy))
			return actor.enemy;
		if(IS_PLAYER(actor.oldenemy))
			return actor.oldenemy;
	}
	
	return NULL;
}

void target_fade_dist(entity this, entity actor, entity trigger)
{
	if(time < this.attack_finished)
		return;
	
	//dprint("in target_fade_dist\n");
	this.attack_finished = time + this.speed;
	
	target_fade_find(this);
	
	float dist;

	entity targ = SUB_PlayerizeActivator(actor);

	vector dir = vec_scale(targ.origin - this.origin, this.dest);

	if(this.movedir)
	{
		dist = (dir * this.movedir);
		if(this.spawnflags & 1)
			dist = max(0, dist);
		else
			dist = fabs(dist);
	}
	else
		dist = vlen(dir);
	
	// state 0: outside
	// state 1: entered transition
	// state 2: entered center
	// state 3: re-entered transition (transition after center)
	// state 0: outside again
	float f = (dist - this.lip) / this.distance;
	if(f > 1)	// outside
	{
		f = 1;
		if(this.state == 3 || this.state == 1)
		{
			this.state = 0;
			if(this.noise4 && this.noise4 != "")
				_sound(this, CHAN_VOICE, this.noise4, this.volume, ATTN_NORM);
			SUB_UseTargets_CopperAlt(this, targ, NULL, BIT(1) | BIT(2) | BIT(3));
		}
	}
	else if(f < 0) // center
	{
		f = 0;
		if(this.state == 1)
		{
			this.state = 2;
			if(this.noise2 && this.noise2 != "")
				_sound(this, CHAN_VOICE, this.noise2, this.volume, ATTN_NORM);
			SUB_UseTargets_CopperAlt(this, targ, NULL, BIT(1) | BIT(2) | BIT(4));
		}
	}
	else // transition
	{
		if(this.state == 0)
		{
			this.state = 1;
			if(this.noise && this.noise != "")
				_sound(this, CHAN_VOICE, this.noise, this.volume, ATTN_NORM);
			SUB_UseTargets_CopperAlt(this, targ, NULL, BIT(1) | BIT(3) | BIT(4));
		}
		else if(this.state == 2)
		{
			this.state = 3;
			if(this.noise3 && this.noise3 != "")
				_sound(this, CHAN_VOICE, this.noise3, this.volume, ATTN_NORM);
		}

	}
	f = lerpfloat(this.alpha, this.alpha2, 1 - f);
	
	target_fade_to(this, f, this.speed, target_fade_dist_done);
}

// hold fade stuff ===========

void target_fade_hold_bottom(entity this)
{
	this.state = STATE_BOTTOM;
	if(this.noise4 && this.noise4 != "")
		_sound(this, CHAN_VOICE, this.noise4, this.volume, ATTN_NORM);
	SUB_UseTargets_CopperAlt(this, NULL, NULL, BIT(1) | BIT(2) | BIT(3));
	setthink(this, target_fade_cleanup);
	this.nextthink = time + 1;
}

void target_fade_down(entity this)
{
	this.state = STATE_DOWN;
	target_fade_to(this, this.alpha, this.speed2, target_fade_hold_bottom);
}

void target_fade_hold_top(entity this)
{
	this.state = STATE_TOP;
	if(this.noise2 && this.noise2 != "")
		_sound(this, CHAN_VOICE, this.noise2, this.volume, ATTN_NORM);
	SUB_UseTargets_CopperAlt(this, NULL, NULL, BIT(1) | BIT(2) | BIT(4));
	
	this.nextthink = time + this.wait;
	setthink(this, target_fade_down);
}

void target_fade_hold(entity this, entity actor, entity trigger)
{
	if(this.state == STATE_BOTTOM)
	{
		target_fade_find(this);
		this.state = STATE_UP;
		if(this.noise && this.noise != "")
			_sound(this, CHAN_VOICE, this.noise, this.volume, ATTN_NORM);
		target_fade_to(this, this.alpha2, this.speed, target_fade_hold_top);
		SUB_UseTargets_CopperAlt(this, NULL, NULL, BIT(1) | BIT(3) | BIT(4));
	}
	else if(this.state == STATE_TOP)
	{
		//dprint("   tfh top\n");
		this.nextthink = time + this.wait;
	}
	else if(this.state == STATE_DOWN)
	{
		//dprint("   tfh down\n");
		this.state = STATE_UP;
		float t = (this.TIME_END - time) / this.speed2;
		target_fade_to(this, this.alpha2, t * this.speed, target_fade_hold_top);
	}
	else if(this.state == STATE_UP)
	{
		//dprint("   tfh up, noop\n");
	}
}

void target_fade_init(entity this)
{
	target_fade_find(this);
	if(!this.enemy)
	{
		dprint("\bERROR:\b target_fade has no targets\n");
		delete(this);
		return;
	}
	target_fade_set(this, this.alpha);
	setthink(this, target_fade_cleanup);
	this.nextthink = time + 1;
}

/*QUAKED target_fade (.5 .5 .2) (-8 -8 -8) (8 8 8) ONE_WAY REVERSE BY_DISTANCE HOLD
Changes the alpha of its targets over time from 'alpha' to 'alpha2'. Triggering again will fade it back, unless ONE_WAY is set.
Set REVERSE to swap the values.

If this targets brushmodels with switchable shadows or lightstyles, the lighting will fade appropriately.

"alpha"		starting translucency. -1 for clear
"alpha2"	ending translucency. -1 for clear
"delay"		pause before beginning to blend
"speed"		time to spend blending, -1 for instant.
"speed2"	time to spend blending back, if different than "speed". -1 for instant.
"style"		fade this lightstyle directly
"noise"		sound to play on begin fade
"noise2"	sound to play on end fade
"noise3"	sound to play on begin reverse fade
"noise4"	sound to play on end reverse fade

If BY_DISTANCE is checked, it will set alpha immediately based on how far the activator is from its origin. 
"distance"	max distance beyond which alpha will be set to 'alpha'
"lip"		min distance within which alpha will be set to 'alpha2'
"angle/angles"	constrain distance measurement to this axis (like a fogblend)
ONE_WAY in distance mode constrains motion along 'angle' to the positive direction, instead of symmetrically.
"dest"		alternate distance constraint (scale position by these three values)

If HOLD is checked, it will exhibit door-like behavior when triggered: triggering multiple times while fading is ignored, triggering while faded extends the wait, and triggering while fading back starts fading out again. If not triggered when faded out, it will wait for 'wait' seconds until returning.

Alt Target Pattern: in distance mode, target is fading object, target2 on begin fade (enter distance range), target3 on complete fade (enter lip range), target4 on exit distance range
*/
/*FGD
@PointClass base(Appearflags, Targetname, Target, AltTarget) color(128 128 50) = target_fade : 
"Target: Fade
Changes the alpha of its targets over time from 'alpha' to 'alpha2'.
If this targets brushmodels with switchable shadows or lightstyles, the lighting will fade appropriately.
If 'Blend By Distance' is set, it will set alpha immediately based on how far the activator is from its origin.
'One Way' in distance mode constrains motion along 'angle' to the positive direction, instead of symmetrically.
If 'Hold Blend' is checked, it will exhibit door-like behavior when triggered: triggering multiple times while fading is ignored, triggering while faded extends the wait, and triggering while fading back starts fading out again. If not triggered when faded out, it will wait for 'wait' seconds until returning.

Alt Target Pattern: in distance mode, target is fading object, target2 on begin fade (enter distance range), target3 on complete fade (enter lip range), target4 on exit distance range" 
[
	spawnflags(flags) = [
		1 : "One Way" : 0
		2 : "Reverse alpha/alpha2" : 0
		4 : "Blend By Distance" : 0
		8 : "Hold Blend" : 0
	]
	delay(string) : "Pause before starting blend"
	alpha(string) : "Start alpha" : "1.0"
	alpha2(string) : "End alpha" : "0.0"
	speed(string) : "Time to blend (-1 for instant)"
	speed2(string) : "Time to blend back, if different (-1 for instant)"
	distance(integer) : "Max distance for 'alpha'"
	lip(integer) : "Min distance for 'alpha2'"
	angle(integer) : "Constrain distance to this axis"
	noise(string) : "Sound to play on begin fade"
	noise2(string) : "Sound to play on end fade"
	noise3(string) : "Sound to play on begin reverse fade"
	noise4(string) : "Sound to play on end reverse fade"
]
*/
spawnfunc(target_fade)
{
	this.state = 0;
	
	this.alpha = zeroconvertdefault(this.alpha, 1);
	this.alpha2 = zeroconvert(this.alpha2);
	
	if(!this.volume)
		this.volume = 1;
	if(this.noise && this.noise != "")
		precache_sound(this.noise);
	if(this.noise2 && this.noise2 != "")
		precache_sound(this.noise2);
	if(this.noise3 && this.noise3 != "")
		precache_sound(this.noise3);
	if(this.noise4 && this.noise4 != "")
		precache_sound(this.noise4);

	if(this.spawnflags & 2)
	{
		float ta = this.alpha;
		this.alpha = this.alpha2;
		this.alpha2 = ta;
		this.spawnflags &= ~2;
	}

	if((this.spawnflags & 4) && this.distance > 0)
	{
		this.speed = zeroconvertdefault(this.speed, 0.2);
		if(!this.dest)
			this.dest = '1 1 1';
		this.use = target_fade_dist;
		this.distance -= this.lip;
		if(this.angles)
			SetMovedir(this);
	}
	else
	{
		this.speed = zeroconvertdefault(this.speed, 1);
		this.speed2 = zeroconvertdefault(this.speed2, this.speed);
		
		if(this.spawnflags & 8)
		{
			this.use = target_fade_hold;
			this.state = STATE_BOTTOM;
			this.wait = zeroconvertdefault(this.wait, 3);
		}
		else
			this.use = target_fade_time;
	}
	setthink(this, target_fade_init);
	this.nextthink = time + 0.2;
}

#undef ALPHA_START
#undef ALPHA_END
#undef TIME_START
#undef TIME_END

#endif
