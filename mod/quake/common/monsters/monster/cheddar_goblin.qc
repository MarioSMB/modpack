#include "cheddar_goblin.qh"

#ifdef SVQC
const int anim_cheddar_stand = 0;
const int anim_cheddar_walk = 16; // NOTE: first frame of walk is busted
const int anim_cheddar_run = 26;
const int anim_cheddar_attack = 33;
const int anim_cheddar_pain = 61;
const int anim_cheddar_death = 71;

.float idle_finished;

void cheddar_idle_sound(entity this)
{
	if(time >= this.idle_finished && random() < 0.17)
	{
		this.idle_finished = time + 3;
		if(random() <= 0.3)
			_sound(this, CH_VOICE, "cheddar_goblin/idle1.wav", 1, ATTN_IDLE);
		else
			_sound(this, CH_VOICE, "cheddar_goblin/idle2.wav", 1,  ATTN_IDLE);
	}
}

void cheddar_stand1(entity this)
{
	setthink(this, cheddar_stand1);
	this.nextthink = time + FRAME_TIME;

	this.walkframe += 1;
	if(this.walkframe >= 15)
		this.walkframe = 0;

	this.frame = anim_cheddar_stand + this.walkframe;

	ai_stand(this);

	if(this.walkframe == 0)
		cheddar_idle_sound(this);
}

void cheddar_walk1(entity this)
{
	monster_animate(this, anim_cheddar_walk, 10, cheddar_walk1, cheddar_walk1);

	float mspeed = 2;
	switch(this.walkframe + 1)
	{
		case 1: cheddar_idle_sound(this); break;
		case 2: mspeed = 3; break;
		case 3: mspeed = 4; break;
		case 4: mspeed = 3; break;
		case 5: mspeed = 3; break;
		case 6: mspeed = 3; break;
		case 7: mspeed = 4; break;
		case 8: mspeed = 3; break;
		case 9: mspeed = 3; break;
		case 10: mspeed = 2; break;
	}

	ai_walk(this, mspeed);
}

void cheddar_run1(entity this)
{
	monster_animate(this, anim_cheddar_run, 7, cheddar_run1, cheddar_run1);

	float mspeed = 12;
	switch(this.walkframe + 1)
	{
		case 1: cheddar_idle_sound(this); break;
		case 2: mspeed = 13; break;
		case 3: mspeed = 10; break;
		case 4: mspeed = 7; break;
		case 6: mspeed = 13; break;
		case 7: mspeed = 11; break;
	}

	ai_run(this, mspeed);
}

void cheddar_pool_touch(entity this, entity toucher)
{
	if(toucher == this.owner || toucher.solid == SOLID_TRIGGER || toucher.health < 1 || toucher.takedamage == DAMAGE_NO || !Damage_ValidTarget(toucher, this.owner))
		return;
	if(!Damage_ValidTarget(toucher, this.owner))
		return;

	float poisontime = 7;
	float curtime = StatusEffects_gettime(STATUSEFFECT_Poisoned, toucher);
	if((time + poisontime) > curtime)
		StatusEffects_apply(STATUSEFFECT_Poisoned, toucher, time + poisontime, 0);
}

void cheddar_pool_anim(entity this)
{
	setthink(this, cheddar_pool_anim);
	this.nextthink = time + 0.1;
	this.walkframe += 1;
	if(this.walkframe < 10)
		this.frame = this.walkframe;
	else
		delete(this);
}

void cheddar_spit_touch(entity this, entity toucher)
{
	if(toucher == this.owner || toucher.solid == SOLID_TRIGGER)
		return;

	if(pointcontents(this.origin) < CONTENT_WATER)
	{
		delete(this);
		return;
	}

	if(time >= this.spamtime)
	{
		this.spamtime = time + 1; // prevent spam

		particle(this.origin, '0 0 0', 57, 50);
		_sound(this, CH_WEAPON_SINGLE, "blob/land1.wav", 1, ATTN_NORM);
	}

	if(!this.silent && (toucher.takedamage || IS_MONSTER(toucher)))
	{
		float damage = 15;
		T_Damage(toucher, this, this.owner, damage, this.projectiledeathtype);
		if(toucher.move_movetype != MOVETYPE_PUSH)
			return;
	}

	vector vel_norm = normalize(this.velocity);
	vector vec = this.origin - vel_norm;
	traceline(vec, vec + vel_norm * 16, false, this);
	if(trace_fraction < 1)
	{
		set_movetype(this, MOVETYPE_NONE);
		this.solid = SOLID_TRIGGER;
		_setmodel(this, "progs/s_macpool.mdl");
		setsize(this, '-12 -12 0', '12 12 4');
		setorigin(this, trace_endpos);

		vec = trace_plane_normal;
		this.angles = vectoangles(vec);
		this.angles_x -= 90;
		if(!this.silent)
			settouch(this, cheddar_pool_touch);
		else
			settouch(this, func_null);
		this.frame = 0;
		this.nextthink = time + 4.1;
		setthink(this, cheddar_pool_anim);
	}
}

void cheddar_spit_anim(entity this)
{
	setthink(this, cheddar_spit_anim);
	this.nextthink = time + 0.1;
	if(time >= this.attack2_finished)
	{
		particle(this.origin, '0 0 0', 57, 10);
		this.attack2_finished = time + 1;
	}
	this.walkframe += 1;
	if(this.walkframe > 5)
		this.walkframe = 0;
	this.frame = this.walkframe;

	if(this.velocity == '0 0 0')
		delete(this);
}

void cheddar_spit(entity this, float offset, bool gibbing)
{
	entity newmis = new(acidspit);
	newmis.flags = FL_PROJECTILE;
	newmis.owner = this;
	newmis.realowner = this;
	set_movetype(newmis, MOVETYPE_TOSS);
	newmis.solid = SOLID_CORPSE;

	if(gibbing)
		newmis.dphitcontentsmask = DPCONTENTS_SOLID;
	else
		newmis.dphitcontentsmask = DPCONTENTS_SOLID | DPCONTENTS_BODY | DPCONTENTS_CORPSE;

	fixedmakevectors(this.angles);

	if(gibbing)
	{
		newmis.velocity = randomvec() * 400;
		newmis.velocity_z = 200;
	}
	else
	{
		newmis.velocity = v_forward * 300 + v_right * offset;
		newmis.velocity_z = 20;
	}

	newmis.poisonous = true;
	newmis.silent = gibbing;
	newmis.projectiledeathtype = DEATH_MONSTER_CHEDDAR_GOBLIN.m_id;
	newmis.clipgroup = this.clipgroup;
	newmis.avelocity = '300 300 300';
	newmis.angles = vectoangles(newmis.avelocity);
	_setmodel(newmis, "progs/s_macspit.mdl");
	setsize(newmis, '0 0 0', '0 0 0');
	setorigin(newmis, this.origin + '0 0 6');
	setthink(newmis, cheddar_spit_anim);
	settouch(newmis, cheddar_spit_touch);
	newmis.nextthink = time + 0.1;

	IL_PUSH(g_projectiles, newmis);
}

void cheddar_atk1(entity this)
{
	monster_animate(this, anim_cheddar_attack, 28, cheddar_atk1, cheddar_run1);

	switch(this.walkframe + 1)
	{
		case 12: _sound(this, CH_WEAPON_SINGLE, "cheddar_goblin/spit.wav", 1, ATTN_NORM); break;
		case 15: cheddar_spit(this, -80, false); break;
		case 18: cheddar_spit(this, 0, false); break;
		case 22: cheddar_spit(this, 80, false); break;
	}
}

void cheddar_attack(entity this)
{
	this.attack_finished = time + 3;
	ai_face(this);
	cheddar_atk1(this);
}

//void cheddar_atk11(entity this)	=[	anim_cheddar_attack11,		cheddar_run1	 
//void cheddar_atk10(entity this)	=[	anim_cheddar_attack10,		cheddar_atk11	 
//void cheddar_atk9(entity this)	=[	anim_cheddar_attack9,		cheddar_atk10	 

//===========================================================================

void cheddar_pain1(entity this)
{
	monster_animate(this, anim_cheddar_pain, 10, cheddar_pain1, cheddar_run1);

	switch(this.walkframe + 1)
	{
		case 1: ai_pain(this, 0); break;
		case 2: ai_pain(this, 3); break;
	}
}

void cheddar_pain(entity this, entity attacker, float damage, int deathtype)
{
	if(this.pain_finished > time)
		return;
	if(this.attack_finished > time)
		return;

	float r = random();
	
	if(r > 0.5)
		_sound(this, CH_VOICE, "cheddar_goblin/pain1.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "cheddar_goblin/pain2.wav", 1, ATTN_NORM);

	this.pain_finished = time + 1;
	setthink(this, cheddar_pain1);
	this.nextthink = time;
}

//===========================================================================

void cheddar_die1(entity this)
{
	monster_animate(this, anim_cheddar_death, 15, cheddar_die1, CorpseThink);
}

void cheddar_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			_sound(this, CH_VOICE, "player/udeath.wav", 1, ATTN_NORM);
			ThrowGib(this, inflictor, "progs/h_grem.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib1.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib2.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);

			if(gametype != GAMETYPE_TD)
			{
				for(int j = 0; j < 4; ++j)
				{
					cheddar_spit(this, 0, true);
				}
			}
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

// regular death
	this.solid = SOLID_NOT;
	_sound(this, CH_VOICE, "cheddar_goblin/death.wav", 1, ATTN_NORM);
	cheddar_die1(this);
}

/*QUAKED monster_cheddar_goblin(1 0 0)(-16 -16 -24)(16 16 40) Ambush
*/
spawnfunc(monster_cheddar_goblin) { monster_start(this, true, MON_CHEDDAR_GOBLIN); }
#endif // SVQC

#ifdef SVQC
METHOD(CheddarGoblin, mr_setup, bool(CheddarGoblin this, entity actor))
{
	TC(CheddarGoblin, this);

	precache_model("progs/h_grem.mdl");
	precache_model("progs/s_macpool.mdl");
	precache_model("progs/s_macspit.mdl");
	precache_model("progs/gib1.mdl");
	precache_model("progs/gib2.mdl");
	precache_model("progs/gib3.mdl");

	precache_sound("cheddar_goblin/pain1.wav");
	precache_sound("cheddar_goblin/pain2.wav");
	precache_sound("cheddar_goblin/death.wav");
	precache_sound("cheddar_goblin/idle1.wav");
	precache_sound("cheddar_goblin/idle2.wav");
	precache_sound("cheddar_goblin/spit.wav");
	precache_sound("blob/land1.wav");
	precache_sound("cheddar_goblin/sight.wav");

	actor.health = 110;
	actor.gibhealth = -40;
	actor.th_stand = cheddar_stand1;
	actor.th_walk = cheddar_walk1;
	actor.th_run = cheddar_run1;
	actor.th_melee = cheddar_attack;
	actor.th_pain = cheddar_pain;
	actor.th_die = cheddar_die;

	return true;
}
METHOD(CheddarGoblin, mr_sight, bool(CheddarGoblin this, entity actor))
{
	TC(CheddarGoblin, this);

	_sound(actor, CH_VOICE, "cheddar_goblin/sight.wav", 1, ATTN_NORM);

	return true;
}
#endif

// kirby power
#ifdef CSQC
PRECACHE(Star_CheddarGoblin)
{
	precache_model("progs/v_star_cheddar_goblin.mdl");
}
#endif

#ifdef SVQC
PRECACHE(Star_CheddarGoblin)
{
	precache_sound("kirby/cheddar_eat.wav");
	precache_sound("kirby/cheddar_spit.wav");

	// there might not have been a monster in the stage
	// (we can take abilities between levels)
	// so cache what's used
	precache_model("progs/s_macpool.mdl");
	precache_model("progs/s_macspit.mdl");
	precache_sound("blob/land1.wav");
}

void star_cheddar_goblin_spit_fire(entity actor, .entity weaponentity)
{
	vector org = W_Shotorg(actor, weaponentity);
	makevectors(actor.v_angle);

	entity newmis = new(acidspit);
	newmis.flags = FL_PROJECTILE;
	newmis.owner = actor;
	newmis.realowner = actor;
	set_movetype(newmis, MOVETYPE_TOSS);
	newmis.solid = SOLID_CORPSE;

	newmis.dphitcontentsmask = DPCONTENTS_SOLID | DPCONTENTS_BODY | DPCONTENTS_CORPSE;

	newmis.velocity = v_forward * 500;
	newmis.velocity_z += 20;

	newmis.poisonous = true;
	newmis.silent = false; // not gibbing
	newmis.projectiledeathtype = WEP_STAR.m_id;
	newmis.clipgroup = actor.clipgroup;
	newmis.avelocity = '300 300 300';
	newmis.angles = vectoangles(newmis.avelocity);
	_setmodel(newmis, "progs/s_macspit.mdl");
	setsize(newmis, '0 0 0', '0 0 0');
	setorigin(newmis, org);
	setthink(newmis, cheddar_spit_anim);
	settouch(newmis, cheddar_spit_touch);
	newmis.nextthink = time + 0.1;

	IL_PUSH(g_projectiles, newmis);
}

void star_cheddar_goblin_spit_frame(entity this)
{
	entity actor = this.owner;
	.entity weaponentity = this.weaponentity_fld;

	if(time > (ATTACK_FINISHED(actor, weaponentity) - 0.1))
	{
		w_ready(this);
		return;
	}
	wep_set_anim(this, 0, star_cheddar_goblin_spit_frame);

	star_cheddar_goblin_spit_fire(actor, weaponentity);
}

void star_cheddar_goblin_spit(entity actor, .entity weaponentity)
{
	_sound(actor, CH_WEAPON_SINGLE, "kirby/cheddar_spit.wav", 1, ATTN_NORM);

	if(IS_PLAYER(actor))
		player_shot1(actor);

	ATTACK_FINISHED(actor, weaponentity) = time + 2;

	actor.(weaponentity).m_frame = 0;
	star_cheddar_goblin_spit_frame(actor.(weaponentity));
}

void star_cheddar_goblin_eat_frame(entity this)
{
	entity actor = this.owner;
	.entity weaponentity = this.weaponentity_fld;

	ATTACK_FINISHED(actor, weaponentity) = time + 0.2;

	this.m_frame += 1;
	if(this.m_frame > 6)
	{
		star_cheddar_goblin_spit(actor, weaponentity);
		return;
	}

	wep_set_anim(this, this.m_frame, star_cheddar_goblin_eat_frame);
}

void star_cheddar_goblin_eat(entity actor, .entity weaponentity)
{
	_sound(actor, CH_WEAPON_SINGLE, "kirby/cheddar_eat.wav", 1, ATTN_NORM);

	if(IS_PLAYER(actor))
		player_shot1(actor);

	actor.(weaponentity).m_frame = 0;
	star_cheddar_goblin_eat_frame(actor.(weaponentity));
}

METHOD(CheddarGoblin, star_fire, void(CheddarGoblin this, entity actor, .entity weaponentity))
{
	// we're always going to do *something*, so always cancel out of flight now
	if(STAT(KIRBY_STATE, actor) == KIRBY_FLYING)
		STAT(KIRBY_STATE, actor) = KIRBY_NORMAL;

	// regular slice attack
	star_cheddar_goblin_eat(actor, weaponentity);
}
#endif
