#include "cacodemon.qh"

#ifdef SVQC
const int anim_caco_hover = 0; //'0 14 0'
const int anim_caco_fly = 15; //'15 28 0'
const int anim_caco_magatt = 29; //'15 41 0'
const int anim_caco_pain = 42; //'42 45 0'
const int anim_caco_death = 46; //'46 53 0'

/*
==============================================================================

CACODEMON

If the player moves behind cover before the missile is launched, launch it
at the last visible spot with no velocity leading, in hopes that the player
will duck back out and catch it.
==============================================================================
*/


void caco_run1(entity this);
void caco_side1(entity this);

/*
=================
CacodemonCheckAttack
=================
*/
bool CacodemonCheckAttack(entity this)
{
	if(time < this.attack_finished)
		return false;
	if(!this.enemy_visible)
		return false;

	if(this.enemy_range == RANGE_FAR)
	{
		if(this.attack_state != AS_STRAIGHT)
		{
			this.attack_state = AS_STRAIGHT;
			caco_run1(this);
		}
		return false;
	}
		
	entity targ = this.enemy;
	
// see if any entities are in the way of the shot
	vector spot1 = this.origin + this.view_ofs;
	vector spot2 = targ.origin + targ.view_ofs;

	traceline(spot1, spot2, false, this);

	bool driving_check = true;
#ifdef FUNC_VEHICLE
	driving_check = (trace_ent.owner.driving != targ);
#endif
	if(trace_ent != targ && driving_check)
	{	// don't have a clear shot, so move to a side
		if(this.attack_state != AS_STRAIGHT)
		{
			this.attack_state = AS_STRAIGHT;
			caco_run1(this);
		}
		return false;
	}

	float chance;	
	if(this.enemy_range == RANGE_MELEE)
		chance = 0.9;
	else if(this.enemy_range == RANGE_NEAR)
		chance = 0.6;
	else if(this.enemy_range == RANGE_MID)
		chance = 0.2;
	else
		chance = 0;

	if(random() < chance)
	{
		this.attack_state = AS_MISSILE;
		return true;
	}

	if(this.enemy_range == RANGE_MID)
	{
		if(this.attack_state != AS_STRAIGHT)
		{
			this.attack_state = AS_STRAIGHT;
			caco_run1(this);
		}
	}
	else
	{
		if(this.attack_state != AS_SLIDING)
		{
			this.attack_state = AS_SLIDING;
			caco_side1(this);
		}
	}
	
	return false;
}

/*
=================
CacodemonAttackFinished
=================
*/
void CacodemonAttackFinished(entity this)
{
	if(this.enemy_range >= RANGE_MID || !this.enemy_visible)
	{
		this.attack_state = AS_STRAIGHT;
		setthink(this, caco_run1);
	}
	else
	{
		this.attack_state = AS_SLIDING;
		setthink(this, caco_side1);
	}
}

/*
==============================================================================

FAST ATTACKS

==============================================================================
*/

void Caco_FastFire(entity this)
{
	entity actor = this.owner;
	if(actor && actor.health > 0 && actor.exptime == 0)
	{
		actor.effects |= EF_MUZZLEFLASH;

		fixedmakevectors(this.enemy.angles);	
		vector dst = this.enemy.origin - 13*this.movedir;
	
		vector vec = normalize(dst - this.origin);
		_sound(actor, CH_WEAPON_SINGLE, "cacodemon/attack.wav", 1, ATTN_NORM);
		entity newmis = launch_spike(this, this.origin, vec);
		newmis.projectiledeathtype = DEATH_MONSTER_CACODEMON.m_id;
		newmis.velocity = vec * 600;
		newmis.owner = actor;
		newmis.classname = "cacodemon_spike";
		newmis.dmg = 40;
		newmis.noise = "cacodemon/hit.wav";
		settouch(newmis, T_MissileTouch);
		setsize(newmis, '0 0 0', '0 0 0');
		CSQCProjectile(newmis, true, PROJECTILE_CACODEMON_FIREBALL, true);
	}

	delete(this);
}

void Caco_StartFast(entity this)
{
	//_sound(this, CH_WEAPON_SINGLE, "cacodemon/attack.wav", 1, ATTN_NORM);
	this.v_angle = this.angles;
	fixedmakevectors(this.angles);

	entity missile = spawn();
	missile.owner = this;
	missile.nextthink = time + 1;
	setsize(missile, '0 0 0', '0 0 0');		
	setorigin(missile, this.origin + v_forward*14);
	missile.enemy = this.enemy;
	missile.nextthink = time + 0.3;
	setthink(missile, Caco_FastFire);
	missile.movedir = '0 0 0' - v_right;
}

void Caco_idle_sound(entity this)
{
	float wr = random() * 5;

	if(this.waitmin < time)
	{
	 	this.waitmin = time + 2;
	 	if(wr > 4.5) 
	 		_sound(this, CH_VOICE, "cacodemon/idle1.wav", 1,  ATTN_IDLE);
	 	if(wr < 1.5)
	 		_sound(this, CH_VOICE, "cacodemon/idle2.wav", 1, ATTN_IDLE);
	}
}

void caco_stand1(entity this)
{
	setthink(this, caco_stand1);
	this.nextthink = time + FRAME_TIME;

	this.walkframe += 1;
	if(this.walkframe >= 8)
		this.walkframe = 0;

	this.frame = anim_caco_hover + this.walkframe;

	ai_stand(this);
}

void caco_walk1(entity this)
{
	monster_animate(this, anim_caco_hover, 8, caco_walk1, caco_walk1);

	ai_walk(this, 8);

	switch(this.walkframe + 1)
	{
		case 1: Caco_idle_sound(this); break;
	}
}

void caco_side1(entity this)
{
	monster_animate(this, anim_caco_hover, 8, caco_side1, caco_side1);

	ai_run(this, 8);

	switch(this.walkframe + 1)
	{
		case 1: Caco_idle_sound(this); break;
	}
}

void caco_run1(entity this)
{
	monster_animate(this, anim_caco_fly, 14, caco_run1, caco_run1);

	ai_run(this, 16);

	switch(this.walkframe + 1)
	{
		case 1: Caco_idle_sound(this); break;
	}
}

void caco_fast1(entity this)
{
	monster_animate(this, anim_caco_magatt, 10, caco_fast1, caco_run1);

	ai_face(this);

	switch(this.walkframe + 1)
	{
		case 1: Caco_StartFast(this); break;
		case 10: this.attack_finished = time + 2; CacodemonAttackFinished(this); break;
	}
}

void caco_pain1(entity this)
{
	monster_animate(this, anim_caco_pain, 4, caco_pain1, caco_run1);
}

void caco_death1(entity this)
{
	monster_animate(this, anim_caco_death, 8, caco_death1, CorpseThink);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			set_movetype(this, MOVETYPE_TOSS);
			this.velocity_x = -200 + 400*random();
			this.velocity_y = -200 + 400*random();
			this.velocity_z = 100 + 100*random();
			UNSET_ONGROUND(this);
			_sound(this, CH_VOICE, "cacodemon/death.wav", 1, ATTN_NORM);
			break;
		}
	}
}

void caco_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			_sound(this, CH_VOICE, "player/udeath.wav", 1, ATTN_NORM);
			ThrowGib(this, inflictor, "progs/h_cacodemon.mdl", this.health);
			ThrowGib(this, inflictor, "progs/grenbone.mdl", this.health);
			ThrowGib(this, inflictor, "progs/grenbone.mdl", this.health);
			ThrowGib(this, inflictor, "progs/grenbone.mdl", this.health);
			ThrowGib(this, inflictor, "progs/grenbone.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib2.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib2.mdl", this.health);
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

	this.solid = SOLID_NOT;
	caco_death1(this);
}

void Caco_Pain(entity this, entity attacker, float damage, int deathtype)
{
	if(this.pain_finished > time)
		return;
	if(random()*70 > damage)
		return;		// didn't flinch
	_sound(this, CH_VOICE, "cacodemon/pain.wav", 1, ATTN_NORM);

	this.pain_finished = time + 1;
	caco_pain1(this);
}

void Caco_Missile(entity this)
{
	caco_fast1(this);
}

/*QUAKED monster_cacodemon(1 0 0)(-16 -16 -24)(16 16 40) Ambush
*/
spawnfunc(monster_cacodemon) { monster_start(this, true, MON_CACODEMON); }
#endif // SVQC

#ifdef SVQC
METHOD(Cacodemon, mr_setup, bool(Cacodemon this, entity actor))
{
    TC(Cacodemon, this);

    precache_model("progs/h_cacodemon.mdl");
    precache_model("progs/grenbone.mdl");
	precache_sound("cacodemon/hit.wav");
	precache_sound("cacodemon/attack.wav");
	precache_sound("cacodemon/death.wav");
	precache_sound("cacodemon/idle1.wav");
	precache_sound("cacodemon/idle2.wav");
	precache_sound("cacodemon/pain.wav");
	precache_sound("cacodemon/sight.wav");

    actor.health = 120;
    actor.gibhealth = -40;
    actor.th_stand = caco_stand1;
	actor.th_walk = caco_walk1;
	actor.th_run = caco_run1;
	actor.th_missile = Caco_Missile;
	actor.th_pain = Caco_Pain;
	actor.th_die = caco_die;

	actor.checkattack = CacodemonCheckAttack;

    return true;
}
METHOD(Cacodemon, mr_sight, bool(Cacodemon this, entity actor))
{
	TC(Cacodemon, this);

	_sound(actor, CH_VOICE, "cacodemon/sight.wav", 1, ATTN_NORM);

	return true;
}
#endif
