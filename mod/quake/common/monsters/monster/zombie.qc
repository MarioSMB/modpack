#include "zombie.qh"

#ifdef SVQC
const int anim_zombie_stand = 0; //'0 14 0'
const int anim_zombie_walk = 15; //'15 33 0'
const int anim_zombie_run = 34; //'34 51 0'
const int anim_zombie_atta = 52; //'52 64 0'
const int anim_zombie_attb = 65; //'65 78 0'
const int anim_zombie_attc = 79; //'79 90 0'
const int anim_zombie_paina = 91; //'91 102 0'
const int anim_zombie_painb = 103; //'103 130 0'
const int anim_zombie_painc = 131; //'131 148 0'
const int anim_zombie_paind = 149; //'149 161 0'
const int anim_zombie_paine = 162; //'162 191 0'
const int anim_zombie_cruc = 192; //'192 207 0'

//=============================================================================

.int inpain;
void zombie_escape1(entity this);

void zombie_stand1(entity this)
{
	setthink(this, zombie_stand1);
	this.nextthink = time + FRAME_TIME;

	this.walkframe += 1;
	if(this.walkframe >= 15)
		this.walkframe = 0;

	this.frame = anim_zombie_stand + this.walkframe;

	ai_stand(this);
}

void zombie_lurk(entity this)
{
	if(this.spawnflags & SPAWN_SNEAKY)
	{
		// not pausing before attack, but looking for player
		if(!this.pain_finished)
		{
			if(FindTarget(this))
				return;
		}
		else
		{
			// if we're waited long enough, pounce!
			if(this.pain_finished < time)
			{
				setthink(this, zombie_escape1);
				this.nextthink = time + 1;
				return;
			}
		}
	}
	this.nextthink = time + 0.1 + random() * 0.1;
}

void zombie_cruc1(entity this);
void zombie_cruc6(entity this) { set_animofs(this, anim_zombie_cruc, 6, zombie_cruc1); zombie_lurk(this); }
void zombie_cruc5(entity this) { set_animofs(this, anim_zombie_cruc, 5, zombie_cruc6); zombie_lurk(this); }
void zombie_cruc4(entity this) { set_animofs(this, anim_zombie_cruc, 4, zombie_cruc5); zombie_lurk(this); }
void zombie_cruc3(entity this) { set_animofs(this, anim_zombie_cruc, 3, zombie_cruc4); zombie_lurk(this); }
void zombie_cruc2(entity this) { set_animofs(this, anim_zombie_cruc, 2, zombie_cruc3); zombie_lurk(this); }
void zombie_cruc1(entity this)
{
	set_animofs(this, anim_zombie_cruc, 1, zombie_cruc2);
	zombie_lurk(this);
	if(random() < 0.1)
	{
		if(IsHROTMap())
			_sound(this, CH_VOICE, "zombie_hrot/idle_w2.wav", 1, ATTN_STATIC);
		else
			_sound(this, CH_VOICE, "zombie/idle_w2.wav", 1, ATTN_STATIC);
	}
}

void zombie_walk1(entity this)
{
	monster_animate(this, anim_zombie_walk, 19, zombie_walk1, zombie_walk1);

	float mspeed = 0;
	switch(this.walkframe + 1)
	{
		case 2: mspeed = 2; monster_footstep(this, true); break;
		case 3: mspeed = 3; break;
		case 4: mspeed = 2; break;
		case 5: mspeed = 1; break;
		case 6: mspeed = 0; break;
		case 7: mspeed = 0; break;
		case 8: mspeed = 0; break;
		case 9: mspeed = 0; break;
		case 10: mspeed = 0; break;
		case 11: mspeed = 2; break;
		case 12: mspeed = 2; monster_footstep(this, false); break;
		case 13: mspeed = 1; break;
		case 14: mspeed = 0; break;
		case 15: mspeed = 0; break;
		case 16: mspeed = 0; break;
		case 17: mspeed = 0; break;
		case 18: mspeed = 0; break;
		case 19:
		{
			mspeed = 0;
			if(random() < 0.2)
			{
				if(IsHROTMap())
					_sound(this, CH_VOICE, "zombie_hrot/z_idle.wav", 1, ATTN_IDLE);
				else
					_sound(this, CH_VOICE, "zombie/z_idle.wav", 1, ATTN_IDLE);
			}
			break;
		}
	}

	ai_walk(this, mspeed);
}

void zombie_run1(entity this)
{
	monster_animate(this, anim_zombie_run, 18, zombie_run1, zombie_run1);

	float mspeed = 1;
	switch(this.walkframe + 1)
	{
		case 1: mspeed = 1; this.inpain = 0; break;
		case 2: mspeed = 1; break;
		case 3: mspeed = 0; break;
		case 4: mspeed = 1; break;
		case 5: mspeed = 2; break;
		case 6: mspeed = 3; break;
		case 7: mspeed = 4; break;
		case 8: mspeed = 4; break;
		case 9: mspeed = 2; monster_footstep(this, false); break;
		case 10: mspeed = 0; break;
		case 11: mspeed = 0; break;
		case 12: mspeed = 0; break;
		case 13: mspeed = 2; break;
		case 14: mspeed = 4; break;
		case 15: mspeed = 6; break;
		case 16: mspeed = 7; break;
		case 17: mspeed = 3; monster_footstep(this, false); break;
		case 18:
		{
			mspeed = 8;
			if(random() < 0.2)
			{
				if(IsHROTMap())
					_sound(this, CH_VOICE, "zombie_hrot/z_idle.wav", 1, ATTN_IDLE);
				else
					_sound(this, CH_VOICE, "zombie/z_idle.wav", 1, ATTN_IDLE);
			}
			else if(random() > 0.8)
			{
				if(IsHROTMap())
					_sound(this, CH_VOICE, "zombie_hrot/z_idle1.wav", 1, ATTN_IDLE);
				else
					_sound(this, CH_VOICE, "zombie/z_idle1.wav", 1, ATTN_IDLE);
			}
		}
	}

	ai_run(this, mspeed);
}

/*
=============================================================================

ATTACKS

=============================================================================
*/

void ZombieImpalerFade(entity this)
{
	this.alpha -= 0.025;
	
	if(this.alpha <= 0)
	{
		delete(this);
		return;
	}

	if(!this.state)
	{
		this.angles = vectoangles(this.velocity);
		UNSET_ONGROUND(this);
		this.oldvelocity = this.velocity;
	}

	setthink(this, ZombieImpalerFade);
	this.nextthink = time + 0.05;
}

void ZombieImpalerTouch(entity this, entity toucher)
{
	if(toucher.classname == "func_void")
	{
		settouch(this, func_null);
		setthink(this, SUB_Remove);
		this.nextthink = time;
		this.solid = SOLID_NOT;
		return;
	}

	if(toucher.move_movetype == MOVETYPE_NOCLIP || toucher == this.realowner || toucher.solid == SOLID_TRIGGER)
		return;

	if(toucher.takedamage)
		T_Damage(toucher, this, this.owner, 10, this.projectiledeathtype);

	float chance = random();
	if(chance < 0.33)
		_sound(this, CH_SHOTS, "rebar/pierce1.wav", 0.2, ATTN_NORM);
	else if(chance < 0.5)
		_sound(this, CH_SHOTS, "rebar/pierce2.wav", 0.2, ATTN_NORM);
	else
		_sound(this, CH_SHOTS, "rebar/pierce3.wav", 0.2, ATTN_NORM);

	if((!toucher || toucher.solid == SOLID_BSP) && toucher.classname != "func_movewall")
	{
		set_movetype(this, MOVETYPE_NONE);
		this.solid = SOLID_NOT;
		this.owner = toucher;
		settouch(this, func_null);
		this.classname = "impaler";
		// change model so that smoke doesn't appear when stuck to moving brushes
		// TODO: create a new entity for the stuck rebar
		_setmodel(this, "progs/proj_rebar_zom_nosmoke.mdl");
		setsize(this, '0 0 0', '0 0 0');

		_sound(this, CH_SHOTS, "weapons/tink1.wav", 0.5, ATTN_NORM);
		te_gunshot(this.origin);

		// move origin away from walls when stuck, helps prevent "void-lighting"
		setorigin(this, this.origin - 5 * normalize(this.velocity));
		
		if(toucher)
			this.state = 2;
		else
			this.state = 1;
		
		this.alpha = 1;
		setthink(this, ZombieImpalerFade);
		this.nextthink = time + 10;
	}
	else
		delete(this);
}

void ZombieImpalerThink(entity this)
{
	if(time > this.lifetime_finished)
	{
		ZombieImpalerFade(this);
		return;
	}

	this.angles = vectoangles(this.velocity);
	UNSET_ONGROUND(this);
	this.oldvelocity = this.velocity;
	this.nextthink = time + 0.05;
}

vector lerpVector(vector a, vector b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;
	return (b * mix + a * (1 - mix));
}

void ZombieFireRebar(entity this, vector st)
{
	fixedmakevectors(this.angles);

	vector org = this.origin + st.x * v_forward + st.y * v_right + st.z * v_up;

	float dist = vlen(this.enemy.origin - org);
	if(dist == 0)
		dist = 1; // prevent div0
	vector goodvel = normalize(this.enemy.origin - org);
	vector badvel = vec2(goodvel) * 600;
	badvel.z = 200;
	goodvel.z *= 1.1;
	goodvel *= 750;

	entity missile = launch_spike(this, org, v_forward);
	settouch(missile, ZombieImpalerTouch);
	setthink(missile, ZombieImpalerThink);
	missile.lifetime_finished = time + 2.5;
	missile.nextthink = time + 0.05;
	_setmodel(missile, "progs/proj_rebar_zom.mdl");
	setsize(missile, '0 0 0', '0 0 0');
	missile.velocity = lerpVector(goodvel, badvel, bound(0, 0.2 + dist / 400, 1));
	missile.angles = vectoangles(missile.velocity);
	missile.projectiledeathtype = DEATH_MONSTER_ZOMBIE.m_id;
}

void ZombieGrenadeTouch_Remove(entity this, entity toucher)
{
	delete(this);
}
void ZombieGrenadeTouch(entity this, entity toucher)
{
	if(toucher == this.owner)
		return;		// don't explode on owner
	if(toucher.takedamage)
	{
		T_Damage(toucher, this, this.owner, 10, this.projectiledeathtype);
		if(IsHROTMap())
			_sound(this, CH_SHOTS_SINGLE, "zombie_hrot/z_hit.wav", 1, ATTN_NORM);
		else
			_sound(this, CH_SHOTS_SINGLE, "zombie/z_hit.wav", 1, ATTN_NORM);
		delete(this);
		return;
	}
	if(IsHROTMap())
		_sound(this, CH_SHOTS_SINGLE, "zombie_hrot/z_miss.wav", 1, ATTN_NORM);	// bounce sound
	else
		_sound(this, CH_SHOTS_SINGLE, "zombie/z_miss.wav", 1, ATTN_NORM);	// bounce sound
	this.velocity = '0 0 0';
	this.avelocity = '0 0 0';
	settouch(this, ZombieGrenadeTouch_Remove);
}

/*
================
ZombieFireGrenade
================
*/
void ZombieFireGrenade(entity this, vector st)
{
	if(IsHROTMap())
		_sound(this, CH_WEAPON_SINGLE, "zombie_hrot/z_shot1.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_WEAPON_SINGLE, "zombie/z_shot1.wav", 1, ATTN_NORM);

	if(IsQBJMap())
	{
		ZombieFireRebar(this, st);
		return;
	}

	entity missile = new(zombie_grenade);
	missile.flags = FL_PROJECTILE;
	missile.owner = this;
	set_movetype(missile, MOVETYPE_BOUNCE);
	missile.solid = SOLID_BBOX;
	missile.projectiledeathtype = DEATH_MONSTER_ZOMBIE.m_id;
	missile.clipgroup = this.clipgroup;

// calc org
	fixedmakevectors(this.angles);
	vector org = this.origin + st.x * v_forward + st.y * v_right +(st.z - 24) * v_up;
	
// set missile speed	


	missile.velocity = normalize(this.enemy.origin - org);
	missile.velocity = missile.velocity * 600;
	missile.velocity_z = 200;

	missile.avelocity = '3000 1000 2000';

	settouch(missile, ZombieGrenadeTouch);
	
// set missile duration
	missile.nextthink = time + 2.5;
	setthink(missile, SUB_Remove);

	_setmodel(missile, "progs/zom_gib.mdl");
	setsize(missile, '0 0 0', '0 0 0');		
	setorigin(missile, org);

	IL_PUSH(g_projectiles, missile);
}

void zombie_atta1(entity this)
{
	monster_animate(this, anim_zombie_atta, 13, zombie_atta1, zombie_run1);

	ai_face(this);

	switch(this.walkframe + 1)
	{
		case 13: ZombieFireGrenade(this, '-10 -22 30'); break;
	}
}

void zombie_attb1(entity this)
{
	monster_animate(this, anim_zombie_attb, 13, zombie_attb1, zombie_run1);

	ai_face(this);

	switch(this.walkframe + 1)
	{
		case 13: ZombieFireGrenade(this, '-10 -24 29'); break;
	}
}

void zombie_attc1(entity this)
{
	monster_animate(this, anim_zombie_attc, 12, zombie_attc1, zombie_run1);

	ai_face(this);

	switch(this.walkframe + 1)
	{
		case 12: ZombieFireGrenade(this, '-12 -19 29'); break;
	}
}

void zombie_missile(entity this)
{
	float r = random();
	DropToFloor_QC_DelayedInit(this);
	
	if(r < 0.3)
		zombie_atta1(this);
	else if(r < 0.6)
		zombie_attb1(this);
	else
		zombie_attc1(this);
}


/*
=============================================================================

PAIN

=============================================================================
*/

void zombie_paina1(entity this)
{
	monster_animate(this, anim_zombie_paina, 12, zombie_paina1, zombie_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			if(IsHROTMap())
				_sound(this, CH_VOICE, "zombie_hrot/z_pain.wav", 1, ATTN_NORM);
			else
				_sound(this, CH_VOICE, "zombie/z_pain.wav", 1, ATTN_NORM);
			break;
		}
		case 2: ai_painforward(this, 3); break;
		case 3: ai_painforward(this, 1); break;
		case 4: ai_pain(this, 1); break;
		case 5: ai_pain(this, 3); break;
		case 6: ai_pain(this, 1); break;
	}
}

void zombie_painb1(entity this)
{
	monster_animate(this, anim_zombie_painb, 28, zombie_painb1, zombie_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			if(IsHROTMap())
				_sound(this, CH_VOICE, "zombie/z_pain1.wav", 1, ATTN_NORM);
			else
				_sound(this, CH_VOICE, "zombie_hrot/z_pain1.wav", 1, ATTN_NORM);
			break;
		}
		case 2: ai_pain(this, 2); break;
		case 3: ai_pain(this, 8); break;
		case 4: ai_pain(this, 6); break;
		case 5: ai_pain(this, 2); break;
		case 9:
		{
			if(IsHROTMap())
				_sound(this, CH_PLAYER, "zombie_hrot/z_fall.wav", 1, ATTN_NORM);
			else
				_sound(this, CH_PLAYER, "zombie/z_fall.wav", 1, ATTN_NORM);
			break;
		}
		case 25: ai_painforward(this, 1); break;
		case 26: monster_footstep(this, false); break;
	}
}

void zombie_painc1(entity this)
{
	monster_animate(this, anim_zombie_painc, 18, zombie_painc1, zombie_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			if(IsHROTMap())
				_sound(this, CH_VOICE, "zombie_hrot/z_pain1.wav", 1, ATTN_NORM);
			else
				_sound(this, CH_VOICE, "zombie/z_pain1.wav", 1, ATTN_NORM);
			break;
		}
		case 3: ai_pain(this, 3); break;
		case 4: ai_pain(this, 1); break;
		case 11: ai_painforward(this, 1); break;
		case 12: ai_painforward(this, 1); break;
	}
}

void zombie_paind1(entity this)
{
	monster_animate(this, anim_zombie_paind, 13, zombie_paind1, zombie_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			if(IsHROTMap())
				_sound(this, CH_VOICE, "zombie_hrot/z_pain.wav", 1, ATTN_NORM);
			else
				_sound(this, CH_VOICE, "zombie/z_pain.wav", 1, ATTN_NORM);
			break;
		}
		case 9: ai_pain(this, 1); break;
	}
}

void zombie_paine11(entity this);
void zombie_paine30(entity this) { set_animofs(this, anim_zombie_paine, 30, zombie_run1); }
void zombie_paine29(entity this) { set_animofs(this, anim_zombie_paine, 29, zombie_paine30); }
void zombie_paine28(entity this) { set_animofs(this, anim_zombie_paine, 28, zombie_paine29); ai_pain(this, 1); }
void zombie_paine27(entity this) { set_animofs(this, anim_zombie_paine, 27, zombie_paine28); ai_painforward(this, 1); }
void zombie_paine26(entity this) { set_animofs(this, anim_zombie_paine, 26, zombie_paine27); ai_painforward(this, 3); }
void zombie_paine25(entity this) { set_animofs(this, anim_zombie_paine, 25, zombie_paine26); ai_painforward(this, 5); }
void zombie_paine24(entity this) { set_animofs(this, anim_zombie_paine, 24, zombie_paine25); monster_footstep(this, false); }
void zombie_paine23(entity this) { set_animofs(this, anim_zombie_paine, 23, zombie_paine24); }
void zombie_paine22(entity this) { set_animofs(this, anim_zombie_paine, 22, zombie_paine23); }
void zombie_paine21(entity this) { set_animofs(this, anim_zombie_paine, 21, zombie_paine22); }
void zombie_paine20(entity this) { set_animofs(this, anim_zombie_paine, 20, zombie_paine21); }
void zombie_paine19(entity this) { set_animofs(this, anim_zombie_paine, 19, zombie_paine20); }
void zombie_paine18(entity this) { set_animofs(this, anim_zombie_paine, 18, zombie_paine19); }
void zombie_paine17(entity this) { set_animofs(this, anim_zombie_paine, 17, zombie_paine18); }
void zombie_paine16(entity this) { set_animofs(this, anim_zombie_paine, 16, zombie_paine17); }
void zombie_paine15(entity this) { set_animofs(this, anim_zombie_paine, 15, zombie_paine16); }
void zombie_paine14(entity this) { set_animofs(this, anim_zombie_paine, 14, zombie_paine15); }
void zombie_paine13(entity this) { set_animofs(this, anim_zombie_paine, 13, zombie_paine14); }
void zombie_paine12(entity this)
{
	set_animofs(this, anim_zombie_paine, 12, zombie_paine13);
	// see if ok to stand up
	this.health = 60;
	if(IsHROTMap())
	{
		if(this.model == "progs/zombie_hrot.mdl")
			_setmodel(this, "progs/zombienm_hrot.mdl");
		_sound(this, CH_VOICE, "zombie_hrot/z_res.wav", 1, ATTN_IDLE);
	}
	else
		_sound(this, CH_VOICE, "zombie/z_idle.wav", 1, ATTN_IDLE);
	this.solid = SOLID_SLIDEBOX;
	setsize(this, VEC_HULL_MIN, VEC_HULL_MAX);
	DropToFloor_QC_DelayedInit(this);
	tracebox(this.origin, this.mins, this.maxs, this.origin, MOVE_NOMONSTERS, this);
	if(trace_startsolid)
	{
		setthink(this, zombie_paine11);
		this.nextthink = time + 1;
		return;
	}
}
void zombie_paine11(entity this)
{
	set_animofs(this, anim_zombie_paine, 11, zombie_paine12);
	this.solid = SOLID_CORPSE;
	this.nextthink = time + 5;
	this.health = 60;
	// no infighting!
	if(!IS_PLAYER(this.oldenemy))
		this.oldenemy = NULL;
	if(!IS_PLAYER(this.enemy))
		this.enemy = NULL;
}
void zombie_paine10(entity this)
{
	set_animofs(this, anim_zombie_paine, 10, zombie_paine11);
	if(IsHROTMap())
		_sound(this, CH_PLAYER, "zombie_hrot/z_fall.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_PLAYER, "zombie/z_fall.wav", 1, ATTN_NORM);
	this.solid = SOLID_CORPSE;
}
void zombie_paine9(entity this) { set_animofs(this, anim_zombie_paine, 9, zombie_paine10); ai_pain(this, 2); }
void zombie_paine8(entity this) { set_animofs(this, anim_zombie_paine, 8, zombie_paine9); ai_pain(this, 1); }
void zombie_paine7(entity this) { set_animofs(this, anim_zombie_paine, 7, zombie_paine8); ai_pain(this, 1); }
void zombie_paine6(entity this) { set_animofs(this, anim_zombie_paine, 6, zombie_paine7); ai_pain(this, 2); }
void zombie_paine5(entity this) { set_animofs(this, anim_zombie_paine, 5, zombie_paine6); ai_pain(this, 1); }
void zombie_paine4(entity this) { set_animofs(this, anim_zombie_paine, 4, zombie_paine5); ai_pain(this, 3); }
void zombie_paine3(entity this) { set_animofs(this, anim_zombie_paine, 3, zombie_paine4); ai_pain(this, 5); }
void zombie_paine2(entity this) { set_animofs(this, anim_zombie_paine, 2, zombie_paine3); ai_pain(this, 8); }
void zombie_paine1(entity this)
{
	set_animofs(this, anim_zombie_paine, 1, zombie_paine2);
	if(IsHROTMap())
		_sound(this, CH_VOICE, "zombie_hrot/z_pain.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "zombie/z_pain.wav", 1, ATTN_NORM);
	this.health = 60;
	this.solid = SOLID_CORPSE;
}

void zombie_gib(entity this, entity inflictor)
{
	if(IsHROTMap())
		_sound(this, CH_VOICE, "zombie_hrot/z_gib.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "zombie/z_gib.wav", 1, ATTN_NORM);

	if(IsQBJMap())
		ThrowGib(this, inflictor, "progs/gibs/gibhead_zombie.mdl", this.health);
	else if(IsHROTMap())
	{
		if(this.model == "progs/zombienm_hrot.mdl")
			ThrowGib(this, inflictor, "progs/h_zombnm_hrot.mdl", this.health);
		else
			ThrowGib(this, inflictor, "progs/h_zombie_hrot.mdl", this.health);
	}
	else
		ThrowGib(this, inflictor, "progs/h_zombie.mdl", this.health);
	ThrowGib(this, inflictor, "progs/gib1.mdl", this.health);
	ThrowGib(this, inflictor, "progs/gib2.mdl", this.health);
	ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
}

void zombie_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			zombie_gib(this, inflictor);
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

	zombie_gib(this, inflictor);
	delete(this);
}

/*
=================
zombie_pain

Zombies can only be killed(gibbed) by doing 60 hit points of damage
in a single frame(rockets, grenades, quad shotgun, quad nailgun).

A hit of 25 points or more(super shotgun, quad nailgun) will allways put it
down to the ground.

A hit of from 10 to 40 points in one frame will cause it to go down if it
has been twice in two seconds, otherwise it goes into one of the four
fast pain frames.

A hit of less than 10 points of damage(winged by a shotgun) will be ignored.

FIXME: don't use pain_finished because of nightmare hack
=================
*/
void zombie_pain(entity this, entity attacker, float take, int deathtype)
{
	if(attacker.solid == SOLID_BSP || !attacker)
		return; // if killed by trigger or world, don't reset health

	bool is_parried = (DEATH_IS(deathtype, DEATH_MONSTER_ZOMBIE) && IS_PLAYER(attacker));
	bool is_transform = (DEATH_IS(deathtype, DEATH_MONSTER_FIEND) && IS_PLAYER(attacker));

	Weapon death_weapon = DEATH_WEAPONOF(deathtype);
	if(!(death_weapon.spawnflags & WEP_FLAG_HITUNDEAD) && !DEATH_IS(deathtype, DEATH_MIMEBALL) && !is_transform && !is_parried)
		this.health = 60; // always reset health

	if(this.spawnflags & SPAWN_CRUCIFIED)
		return; // no pain animations for a crucified zombie!

	if(take < 9)
		return;				// totally ignore

	if(this.inpain == 2)
		return;			// down on ground, so don't reset any counters

// go down immediately if a big enough hit
	if(take >= 25)
	{
		this.inpain = 2;
		setthink(this, zombie_paine1);
		this.nextthink = time;
		return;
	}
	
	if(this.inpain)
	{
// if hit again in next gre seconds while not in pain frames, definately drop
		this.pain_finished = time + 3;
		return;			// currently going through an animation, don't change
	}
	
	if(this.pain_finished > time)
	{
// hit again, so drop down
		this.inpain = 2;
		setthink(this, zombie_paine1);
		this.nextthink = time;
		return;
	}

// gp into one of the fast pain animations	
	this.inpain = 1;

	float r = random();
	if(r < 0.25)
		zombie_paina1(this);
	else if(r <  0.5)
		zombie_painb1(this);
	else if(r <  0.75)
		zombie_painc1(this);
	else
		zombie_paind1(this);
}

void zombie_lay12(entity this, entity attacker, float damage, int deathtype) { set_animofs(this, anim_zombie_paine, 12, zombie_paine13); this.th_pain = zombie_pain; }

void zombie_lay(entity this)
{
	set_animofs(this, anim_zombie_paine, 11, zombie_lay);
	this.nextthink += 0.1;
	this.th_stand = zombie_stand1;
	this.th_pain = zombie_lay12;
	this.health = 60;

	if(FindTarget(this))
	{
		zombie_lay12(this, NULL, 0, DEATH_GENERIC.m_id);
		return;
	}
}

void zombie_sleep(entity this) { set_animofs(this, anim_zombie_paine, 11, zombie_sleep); ai_stand(this); }

void zombie_wake(entity this)
{
	this.th_stand = zombie_stand1;
	this.th_walk = zombie_walk1;
	this.th_pain = zombie_pain;
	this.th_run = zombie_run1;
	this.th_missile = zombie_missile;

//	paine12 will handle setting solid, just make the size box correct.
//	this.solid = SOLID_SLIDEBOX;
//	setsize(this, '-16 -16 -24', '16 16 40');

	zombie_paine12(this);
}

void zombie_wake_pain(entity this, entity attacker, float damage, int deathtype)
{
	zombie_wake(this);
}

void zombie_escape16(entity this)
{
	set_animofs(this, anim_zombie_cruc, 16, zombie_run1);

	this.solid = SOLID_SLIDEBOX;
	set_movetype(this, MOVETYPE_STEP);
	this.takedamage = DAMAGE_AIM;
	this.th_stand = zombie_stand1;
	this.th_walk = zombie_walk1;
	this.th_pain = zombie_pain;
	this.th_run = zombie_run1;
	this.th_missile = zombie_missile;
	this.health = 60;
	if(IsHROTMap())
		_sound(this, CH_VOICE, "zombie_hrot/z_idle.wav", 1, ATTN_IDLE);
	else
		_sound(this, CH_VOICE, "zombie/z_idle.wav", 1, ATTN_IDLE);

	DropToFloor_QC_DelayedInit(this);
}
void zombie_escape15(entity this)
{
	set_animofs(this, anim_zombie_cruc, 15, zombie_escape16);

	makevectors(this.angles);
	setorigin(this, this.origin + v_forward * 8);
	this.nextthink = time + 0.15;
}
void zombie_escape14(entity this)
{
	set_animofs(this, anim_zombie_cruc, 14, zombie_escape15);

	makevectors(this.angles);
	setorigin(this, this.origin + v_forward * 8);
	this.nextthink = time + 0.15;
}
void zombie_escape13(entity this) { set_animofs(this, anim_zombie_cruc, 13, zombie_escape14); this.nextthink = time + 0.10; }
void zombie_escape12(entity this) { set_animofs(this, anim_zombie_cruc, 12, zombie_escape13); this.nextthink = time + 0.10; }
void zombie_escape11(entity this) { set_animofs(this, anim_zombie_cruc, 11, zombie_escape12); this.nextthink = time + 0.10; }
void zombie_escape10(entity this) { set_animofs(this, anim_zombie_cruc, 10, zombie_escape11); this.nextthink = time + 0.15; }
void zombie_escape9(entity this) { set_animofs(this, anim_zombie_cruc, 9, zombie_escape10); this.nextthink = time + 0.15; }
void zombie_escape8(entity this) { set_animofs(this, anim_zombie_cruc, 8, zombie_escape9); this.nextthink = time + 0.15; }
void zombie_escape7(entity this) { set_animofs(this, anim_zombie_cruc, 7, zombie_escape8); this.nextthink = time + 0.15; }
void zombie_escape6(entity this) { set_animofs(this, anim_zombie_cruc, 6, zombie_escape7); this.nextthink = time + 0.15; }
void zombie_escape5(entity this) { set_animofs(this, anim_zombie_cruc, 5, zombie_escape6); this.nextthink = time + 0.15; }
void zombie_escape4(entity this) { set_animofs(this, anim_zombie_cruc, 4, zombie_escape5); this.nextthink = time + 0.20; }
void zombie_escape3(entity this) { set_animofs(this, anim_zombie_cruc, 3, zombie_escape4); this.nextthink = time + 0.20; }
void zombie_escape2(entity this) { set_animofs(this, anim_zombie_cruc, 2, zombie_escape3); this.nextthink = time + 0.20; }
void zombie_escape1(entity this) { set_animofs(this, anim_zombie_cruc, 1, zombie_escape2); this.nextthink = time + 0.20; }

void zombie_escape(entity this) 
{
	if(!this.pain_finished)
		this.pain_finished = time + this.delay;

	setthink(this, zombie_cruc1);
	this.nextthink = time + 0.1;
}
void zombie_escape_pain(entity this, entity attacker, float damage, int deathtype)
{
	zombie_escape(this);
}

/*QUAKED monster_zombie(1 0 0)(-16 -16 -24)(16 16 32) Crucified Lying ambush Sneaky

Crucified - Zombie stays stuck in the wall, moans and writhes.
Lying - (rogue only) Zombie will start lying down, and stand when player spotted.
Ambush - Just like all the other ambush flags.
Sneaky - (rogue only) Zombie stays stuck in the wall, but breaks his chains, hops off the wall, and attacks after seeing the player.

If crucified, stick the bounding box 12 pixels back into a wall to look right.
If lying_down in hipnotic, the zombie will be lying down when spawned and will rise up
when awakened by the player.
*/
spawnfunc(monster_zombie)
{
	if(substring(world.model, 0, 9) == "maps/mcj_")
	{
		monster_start(this, true, MON_MCZOMBIE);
		return;
	}

	monster_start(this, true, MON_ZOMBIE);
}

//alkaline
spawnfunc(monster_zombie2) { monster_start(this, true, MON_ZOMBIE); }
#endif // SVQC

#ifdef SVQC
METHOD(Zombie, mr_setup, bool(Zombie this, entity actor))
{
    TC(Zombie, this);

    precache_model("progs/h_zombie.mdl");
    precache_model("progs/zom_gib.mdl");

	precache_sound("zombie/z_idle.wav");
	precache_sound("zombie/z_idle1.wav");
	precache_sound("zombie/z_shot1.wav");
	precache_sound("zombie/z_gib.wav");
	precache_sound("zombie/z_pain.wav");
	precache_sound("zombie/z_pain1.wav");
	precache_sound("zombie/z_fall.wav");
	precache_sound("zombie/z_miss.wav");
	precache_sound("zombie/z_hit.wav");
	precache_sound("zombie/idle_w2.wav");

	actor.health = 60;
	actor.th_stand = zombie_stand1;
	actor.th_walk = zombie_walk1;
	actor.th_run = zombie_run1;
	actor.th_pain = zombie_pain;
	actor.th_die = zombie_die;
	actor.th_missile = zombie_missile;

	actor.steptype = FS_TYPESLOW;

	if(IsQBJMap())
	{
		precache_model("progs/zombie_qbj.mdl");
		precache_model("progs/zombienm_qbj.mdl");
		precache_model("progs/gibs/gibhead_zombie.mdl");
		precache_model("progs/proj_rebar_zom.mdl");
		precache_model("progs/proj_rebar_zom_nosmoke.mdl");

		precache_sound("rebar/pierce1.wav");
		precache_sound("rebar/pierce2.wav");
		precache_sound("rebar/pierce3.wav");

		if(random() < 0.33)
			_setmodel(actor, "progs/zombienm_qbj.mdl");
		else
			_setmodel(actor, "progs/zombie_qbj.mdl");
		setsize(actor, this.m_mins, this.m_maxs);
	}
	else if(IsHROTMap())
	{
		precache_model("progs/zombie_hrot.mdl");
		precache_model("progs/h_zombie_hrot.mdl");
		precache_model("progs/zombienm_hrot.mdl");
		precache_model("progs/h_zombnm_hrot.mdl");

		precache_sound("zombie_hrot/z_idle.wav");
		precache_sound("zombie_hrot/z_idle1.wav");
		precache_sound("zombie_hrot/z_shot1.wav");
		precache_sound("zombie_hrot/z_gib.wav");
		precache_sound("zombie_hrot/z_pain.wav");
		precache_sound("zombie_hrot/z_pain1.wav");
		precache_sound("zombie_hrot/z_fall.wav");
		precache_sound("zombie_hrot/z_miss.wav");
		precache_sound("zombie_hrot/z_hit.wav");
		precache_sound("zombie_hrot/z_res.wav");
		precache_sound("zombie_hrot/idle_w2.wav");

		if(random() < 0.33)
			_setmodel(actor, "progs/zombienm_hrot.mdl");
		else
			_setmodel(actor, "progs/zombie_hrot.mdl");
		setsize(actor, this.m_mins, this.m_maxs);
	}
	else if(random() <= 0.1 && fexists("progs/mon_zombieking.mdl"))
	{
		precache_model("progs/mon_zombieking.mdl");
		_setmodel(actor, "progs/mon_zombieking.mdl");
		setsize(actor, this.m_mins, this.m_maxs);
	}

	// TODO: charmed stuck monster?!
	if(actor.charmed)
		actor.spawnflags &= ~SPAWN_CRUCIFIED;

	// some non-rogue maps set this bit despite it not being used
	if(!IsRogueMap())
		actor.spawnflags &= ~SPAWN_LYING;

	if(actor.spawnflags & SPAWN_CRUCIFIED)
	{
		actor.takedamage = DAMAGE_AIM;
		actor.solid = SOLID_CORPSE;
		set_movetype(actor, MOVETYPE_NONE);
		actor.th_stand = zombie_cruc1;
		actor.th_walk = zombie_cruc1;
		actor.th_run = zombie_cruc1;
		actor.th_pain = zombie_pain;
		actor.th_missile = func_null;
		zombie_cruc1(actor);
	}
	else if((actor.spawnflags & SPAWN_LYING))
	{
		actor.solid = SOLID_CORPSE;
		actor.th_stand = zombie_sleep;
		actor.th_run = zombie_wake;
		actor.th_walk = zombie_wake;
		actor.th_pain = zombie_wake_pain;
		actor.th_missile = zombie_wake;
		setsize(actor, '-16 -16 -24', '16 16 -16');

		// HOLY HACK, BATMAN! - Don't blame me. Check out FindTarget in ai.qc!
		if(actor.spawnflags & SPAWN_AMBUSH)
			actor.spawnflags = SPAWN_LYING;
	}
	else if((actor.spawnflags & SPAWN_SNEAKY))
	{
		set_movetype(actor, MOVETYPE_NONE);
		actor.solid = SOLID_CORPSE;
		actor.th_stand = zombie_cruc1;
		actor.th_run = zombie_escape;
		actor.th_walk = zombie_escape;
		actor.th_pain = zombie_escape_pain;
		actor.th_missile = zombie_escape;

		if(!actor.delay)
			actor.delay = 3;

		actor.ideal_yaw = actor.angles * '0 1 0';
		if(!actor.yaw_speed)
			actor.yaw_speed = 20;
		actor.view_ofs = '0 0 25';
	}
	else
	{
		if((actor.spawnflags & SPAWN_AMBUSH))
			actor.spawnflags = SPAWN_LYING;
	}

	if((actor.spawnflags & SPAWN_LYINGDOWN))
		actor.th_stand = zombie_lay;

    return true;
}
METHOD(Zombie, mr_sight, bool(Zombie this, entity actor))
{
	TC(Zombie, this);

	if(IsHROTMap())
		_sound(actor, CH_VOICE, "zombie_hrot/z_idle.wav", 1, ATTN_NORM);
	else
		_sound(actor, CH_VOICE, "zombie/z_idle.wav", 1, ATTN_NORM);

	return true;
}
#endif
