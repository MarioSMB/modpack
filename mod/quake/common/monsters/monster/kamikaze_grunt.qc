#include "kamikaze_grunt.qh"

#ifdef SVQC
const int anim_kamikaze_stand = 0;
const int anim_kamikaze_death = 8;
const int anim_kamikaze_deathc = 18;
const int anim_kamikaze_load = 29;
const int anim_kamikaze_pain = 40;
const int anim_kamikaze_painb = 46;
const int anim_kamikaze_painc = 60;
const int anim_kamikaze_run = 73;
const int anim_kamikaze_shoot = 81;
const int anim_kamikaze_prowl = 90;

const float kamispd = 0.08;

.entity kamikaze_box;

void kami_stand1(entity this)
{
	setthink(this, kami_stand1);
	this.nextthink = time + FRAME_TIME;

	this.walkframe += 1;
	if(this.walkframe >= 8)
		this.walkframe = 0;

	this.frame = anim_kamikaze_stand + this.walkframe;

	this.pos1 = '8 2 32';
	ai_stand(this);
}

void kami_walk1(entity this)
{
	monster_animate(this, anim_kamikaze_prowl, 24, kami_walk1, kami_walk1);

	float mspeed = 1;
	switch(this.walkframe + 1)
	{
		case 1:
		{
			this.pos1 = '6 -2 36';
			mspeed = 1; 
			if(random() < 0.2)
				_sound(this, CH_VOICE, "soldier/idle.wav", 1, ATTN_IDLE);
			break;
		}
		case 2: this.pos1 = '6 -2 34'; mspeed = 1; break;
		case 3: this.pos1 = '8 -2 32'; mspeed = 1; break;
		case 4: this.pos1 = '10 -2 32'; mspeed = 1; break;
		case 5: this.pos1 = '10 -4 32'; mspeed = 2; break;
		case 6: this.pos1 = '12 -4 34'; mspeed = 3; break;
		case 7: this.pos1 = '12 -4 34'; mspeed = 4; break;
		case 8: this.pos1 = '10 -4 34'; mspeed = 4; break;
		case 9: this.pos1 = '10 -4 34'; mspeed = 2; break;
		case 10: this.pos1 = '8 -4 34'; mspeed = 2; break;
		case 11: this.pos1 = '8 -4 34'; mspeed = 2; break;
		case 12: this.pos1 = '6 -4 34'; mspeed = 1; break;
		case 13: this.pos1 = '6 -2 34'; mspeed = 0; break;
		case 14: this.pos1 = '6 -2 34'; mspeed = 1; break;
		case 15: this.pos1 = '6 -2 34'; mspeed = 1; break;
		case 16: this.pos1 = '6 0 34'; mspeed = 1; break;
		case 17: this.pos1 = '8 0 34'; mspeed = 3; break;
		case 18: this.pos1 = '8 0 36'; mspeed = 3; break;
		case 19: this.pos1 = '8 0 38'; mspeed = 3; break;
		case 20: this.pos1 = '8 0 38'; mspeed = 3; break;
		case 21: this.pos1 = '6 0 38'; mspeed = 2; break;
		case 22: this.pos1 = '4 0 38'; mspeed = 1; break;
		case 23: this.pos1 = '2 0 36'; mspeed = 1; break;
		case 24: this.pos1 = '4 -2 36'; mspeed = 1; break;
	}

	ai_walk(this, mspeed);
}

void kami_load1(entity this);
void kami_run(entity this, float dist)
{
	if(vdist(this.origin - this.enemy.origin, <=, 100) && visible(this, this.enemy) && infront(this, this.enemy))
	{
		_sound(this, CH_VOICE, "kamikaze/load.wav", 1, ATTN_NORM);
		kami_load1(this);
		return;
	}
	ai_run(this, dist);
}

void kami_run1(entity this);
void kami_run8(entity this) { set_animofs(this, anim_kamikaze_run, 8, kami_run1); this.pos1 = '0 0 34'; this.nextthink = time + kamispd; kami_run(this, 12); }
void kami_run7(entity this) { set_animofs(this, anim_kamikaze_run, 7, kami_run8); this.pos1 = '0 2 34'; this.nextthink = time + kamispd; kami_run(this, 18); }
void kami_run6(entity this) { set_animofs(this, anim_kamikaze_run, 6, kami_run7); this.pos1 = '0 4 34'; this.nextthink = time + kamispd; kami_run(this, 25); }
void kami_run5(entity this) { set_animofs(this, anim_kamikaze_run, 5, kami_run6); this.pos1 = '0 6 34'; this.nextthink = time + kamispd; kami_run(this, 12); }
void kami_run4(entity this) { set_animofs(this, anim_kamikaze_run, 4, kami_run5); this.pos1 = '0 6 34'; this.nextthink = time + kamispd; kami_run(this, 18); }
void kami_run3(entity this) { set_animofs(this, anim_kamikaze_run, 3, kami_run4); this.pos1 = '0 4 34'; this.nextthink = time + kamispd; kami_run(this, 18); }
void kami_run2(entity this) { set_animofs(this, anim_kamikaze_run, 2, kami_run3); this.pos1 = '0 0 34'; this.nextthink = time + kamispd; kami_run(this, 25); }
void kami_run1(entity this)
{
	set_animofs(this, anim_kamikaze_run, 1, kami_run2);
	this.pos1 = '0 0 34';
	this.nextthink = time + kamispd;
	if(random() < 0.2)
		_sound(this, CH_VOICE, "soldier/idle.wav", 1, ATTN_IDLE);
	kami_run(this, 14);
}


//===========================================================================

void kami_pain1(entity this)
{
	monster_animate(this, anim_kamikaze_pain, 6, kami_pain1, kami_run1);

	switch(this.walkframe + 1)
	{
		case 1: this.pos1 = '4 4 30'; break;
		case 2: this.pos1 = '-6 10 34'; break;
		case 3: this.pos1 = '-8 14 32'; break;
		case 4: this.pos1 = '0 10 32'; break;
		case 5: this.pos1 = '6 8 34'; break;
		case 6: this.pos1 = '2 2 34'; ai_pain(this, 1); break;
	}
}

void kami_painb1(entity this)
{
	monster_animate(this, anim_kamikaze_painb, 14, kami_painb1, kami_run1);

	switch(this.walkframe + 1)
	{
		case 1: this.pos1 = '4 8 32'; break;
		case 2: this.pos1 = '2 8 28'; ai_painforward(this, 13); break;
		case 3: this.pos1 = '-2 8 22'; ai_painforward(this, 9); break;
		case 4: this.pos1 = '6 8 20'; break;
		case 5: this.pos1 = '22 12 4'; break;
		case 6: this.pos1 = '18 14 -8'; break;
		case 7: this.pos1 = '16 16 -6'; break;
		case 8: this.pos1 = '16 16 -6'; break;
		case 9: this.pos1 = '16 14 -6'; break;
		case 10: this.pos1 = '20 10 -4'; break;
		case 11: this.pos1 = '20 10 2'; break;
		case 12: this.pos1 = '22 6 12'; ai_pain(this, 2);  break;
		case 13: this.pos1 = '14 8 24'; break;
		case 14: this.pos1 = '8 6 30'; break;
	}
}

void kami_painc1(entity this)
{
	monster_animate(this, anim_kamikaze_painc, 13, kami_painc1, kami_run1);

	switch(this.walkframe + 1)
	{
		case 1: this.pos1 = '0 2 34'; break;
		case 2: this.pos1 = '-4 -4 36'; ai_pain(this, 1); break;
		case 3: this.pos1 = '0 -2 34'; break;
		case 4: this.pos1 = '12 2 28'; break;
		case 5: this.pos1 = '22 6 16'; ai_painforward(this, 1); break;
		case 6: this.pos1 = '22 6 20'; ai_painforward(this, 1); break;
		case 7: this.pos1 = '24 6 16'; break;
		case 8: this.pos1 = '24 6 20'; ai_pain(this, 1); break;
		case 9: this.pos1 = '24 0 20'; ai_painforward(this, 4); break;
		case 10: this.pos1 = '22 0 24'; ai_painforward(this, 3); break;
		case 11: this.pos1 = '20 0 24'; ai_painforward(this, 6); break;
		case 12: this.pos1 = '14 2 30'; ai_painforward(this, 8); break;
		case 13: this.pos1 = '12 2 30'; break;
	}
}

void kami_pain(entity this, entity attacker, float damage, int deathtype)
{
	if(this.pain_finished > time)
		return;

	float r = random();

	if(r < 0.2)
	{
		this.pain_finished = time + 0.6;
		kami_pain1(this);
		_sound(this, CH_VOICE, "soldier/pain1.wav", 1, ATTN_NORM);
	}
	else if(r < 0.6)
	{
		this.pain_finished = time + 1.1;
		kami_painb1(this);
		_sound(this, CH_VOICE, "soldier/pain2.wav", 1, ATTN_NORM);
	}
	else
	{
		this.pain_finished = time + 1.1;
		kami_painc1(this);
		_sound(this, CH_VOICE, "soldier/pain2.wav", 1, ATTN_NORM);
	}
}

//===========================================================================

void kami_die1(entity this)
{
	monster_animate(this, anim_kamikaze_death, 10, kami_die1, CorpseThink);

	switch(this.walkframe + 1)
	{
		case 1: this.pos1 = '-6 4 40'; break;
		case 2: this.pos1 = '-14 4 40'; break;
		case 3: this.pos1 = '-20 4 38'; break;
		case 4: this.pos1 = '-28 6 32'; break;
		case 5: this.pos1 = '-36 4 20'; break;
		case 6: this.pos1 = '-42 4 4'; break;
		case 7: this.pos1 = '-46 4 -10'; break;
		case 8: this.pos1 = '-48 -6 -16'; break;
		case 9: this.pos1 = '-48 -4 -16'; break;
		case 10: this.pos1 = '-48 -6 -16'; break;
	}
}

void kami_cdie1(entity this)
{
	monster_animate(this, anim_kamikaze_deathc, 11, kami_cdie1, CorpseThink);

	switch(this.walkframe + 1)
	{
		case 1: this.pos1 = '-26 -4 32'; break;
		case 2: this.pos1 = '-34 -2 26'; ai_back(this, 5); break;
		case 3: this.pos1 = '-36 -6 22'; ai_back(this, 4); break;
		case 4: this.pos1 = '-34 -10 18'; ai_back(this, 13); break;
		case 5: this.pos1 = '-32 -12 16'; ai_back(this, 3); break;
		case 6: this.pos1 = '-26 -8 14'; ai_back(this, 4); break;
		case 7: this.pos1 = '-30 0 6'; break;
		case 8: this.pos1 = '-40 6 -4'; break;
		case 9: this.pos1 = '-50 8 -16'; break;
		case 10: this.pos1 = '-50 8 -16'; break;
		case 11: this.pos1 = '-50 8 -16'; break;
	}
}

void kami_gib(entity this, entity inflictor)
{
	_sound(this, CH_VOICE, "player/udeath.wav", 1, ATTN_NORM);
	ThrowGib(this, inflictor, "progs/h_guard.mdl", this.health);
	ThrowGib(this, inflictor, "progs/gib1.mdl", this.health);
	ThrowGib(this, inflictor, "progs/gib2.mdl", this.health);
	ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
	ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
	if(random() < 0.2)
		ThrowGib(this, inflictor, "progs/arm_foot.mdl", this.health);
}

void kamikaze_detonate(entity this);
void kami_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			kami_gib(this, inflictor);
			// fall through to special handling
		}
		default:
		{
			Death_SpecialHandle(this, attacker, killed_type);
			// no matter what happens to us, always blow up the box?
			if(this.kamikaze_box && !wasfreed(this.kamikaze_box))
			{
				setthink(this.kamikaze_box, kamikaze_detonate);
				this.kamikaze_box.nextthink = time;
			}
			return;
		}
	}

	this.solid = SOLID_NOT;
	_sound(this, CH_VOICE, "soldier/death1.wav", 1, ATTN_NORM);
	
	if(random() < 0.5)
		kami_die1(this);
	else
		kami_cdie1(this);
}

void kamikaze_explosivethink(entity this)
{
	if(!this.owner || wasfreed(this.owner) || this.owner.kamikaze_box != this)
	{
		delete(this);
		return;
	}
	this.nextthink = time + 0.05;

	if(this.owner.pos1 == this.pos1)
		return; // save resources
	this.pos1 = this.owner.pos1;

	vector ang;
	ang.x = -this.owner.angles_x;
	ang.y = this.owner.angles_y;
	ang.z = this.owner.angles_z;
	makevectors(ang);
	vector offset = this.owner.pos1;
	setorigin(this, this.owner.origin + v_forward * offset.x - v_right * offset.y + v_up * offset.z);
}

void kamikaze_explodethink(entity this)
{
	T_RadiusDamage(this, this.enemy, 160, DEATH_MONSTER_KAMIKAZEGRUNT.m_id, this.owner);

	Send_Effect(EFFECT_EXPLOSION, this.origin, '0 0 0', 1);

	BecomeExplosion(this);
}

void kamikaze_explosiveboom(entity this, entity inflictor, entity attacker, int deathtype)
{
	// already exploding
	if(this.state == 1)
		return;
	
	this.state = 1; // exploding

	this.solid = SOLID_NOT;

	if(this.owner && !wasfreed(this.owner))
	{
		// hacky gib check
		if(this.owner.move_movetype != MOVETYPE_BOUNCE)
		{
			if(this.owner.health <= 0 && this.owner.health > -35)
			{
				this.owner.health = -50;
				kami_gib(this.owner, inflictor);
				delete(this.owner);
			}
			else if(this.owner.health > 0)
			{
				this.owner.health = -50;
				Killed(this.owner, this, this.enemy, DEATH_CRUSH.m_id);
			}
		}
	}

	this.enemy = attacker;

	setthink(this, kamikaze_explodethink);
	this.nextthink = time;
}

void kamikaze_detonate(entity this)
{
	if(this && !wasfreed(this))
		kamikaze_explosiveboom(this, this.owner, this.owner.enemy, DEATH_MONSTER_KAMIKAZEGRUNT.m_id);
}

void kami_load8(entity this) { set_animofs(this, anim_kamikaze_load, 8, kami_load8); }
void kami_load7(entity this) { set_animofs(this, anim_kamikaze_load, 7, kami_load8); }
void kami_load6(entity this) { set_animofs(this, anim_kamikaze_load, 6, kami_load7); }
void kami_load5(entity this) { set_animofs(this, anim_kamikaze_load, 5, kami_load6); kamikaze_detonate(this.kamikaze_box); }
void kami_load4(entity this) { set_animofs(this, anim_kamikaze_load, 4, kami_load5); }
void kami_load3(entity this) { set_animofs(this, anim_kamikaze_load, 3, kami_load4); }
void kami_load2(entity this) { set_animofs(this, anim_kamikaze_load, 2, kami_load3); }
void kami_load1(entity this) { set_animofs(this, anim_kamikaze_load, 1, kami_load2); this.state = 0; this.attack_finished = time + 2; }

void kami_spawnbox(entity this)
{
	if(this.kamikaze_box)
		delete(this.kamikaze_box);

	entity box = spawn();
	box.classname = "kamikaze_explosive";
	box.solid = SOLID_BBOX;
	set_movetype(box, MOVETYPE_NOCLIP);
	setsize(box, '-8 -8 -8', '8 8 8');
	box.owner = this;
	box.health = 15;
	box.takedamage = DAMAGE_YES;
	setthink(box, kamikaze_explosivethink);
	box.nextthink = time + 0.05;
	box.th_die = kamikaze_explosiveboom;

	this.kamikaze_box = box;
}

/*QUAKED monster_kamikazegrunt (1 0 0) (-16 -16 -24) (16 16 40) Ambush
*/
spawnfunc(monster_kamikaze) { monster_start(this, true, MON_KAMIKAZEGRUNT); }
#endif // SVQC

#ifdef SVQC
METHOD(KamikazeGrunt, mr_setup, bool(KamikazeGrunt this, entity actor))
{
    TC(KamikazeGrunt, this);

	precache_model("progs/h_guard.mdl");
	precache_model("progs/gib1.mdl");
	precache_model("progs/gib2.mdl");
	precache_model("progs/gib3.mdl");
	precache_model("progs/arm_foot.mdl");
	precache_model("progs/shelcase.mdl");

	precache_sound("soldier/death1.wav");
	precache_sound("soldier/idle.wav");
	precache_sound("soldier/pain1.wav");
	precache_sound("soldier/pain2.wav");
	precache_sound("soldier/sattck1.wav");
	precache_sound("soldier/sight1.wav");

	precache_sound("kamikaze/load.wav");

	precache_sound("player/udeath.wav");		// gib death

	// for box positioning
	actor.pos1 = '8 0 32';

    actor.health = 40;
    actor.gibhealth = -35;
    actor.th_stand = kami_stand1;
	actor.th_walk = kami_walk1;
	actor.th_run = kami_run1;
	actor.th_pain = kami_pain;
	actor.th_die = kami_die;

	kami_spawnbox(actor);

    return true;
}
METHOD(KamikazeGrunt, mr_sight, bool(KamikazeGrunt this, entity actor))
{
	TC(KamikazeGrunt, this);

	_sound(actor, CH_VOICE, "soldier/sight1.wav", 1, ATTN_NORM);

	return true;
}
#endif
