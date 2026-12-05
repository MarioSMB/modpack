#include "axegrunt.qh"

#ifdef SVQC
const int anim_axegrunt_axrun = 0; //'0 5 0'
const int anim_axegrunt_rockrun = 6; //'6 11 0'
const int anim_axegrunt_stand = 12; //'12 16 0'
const int anim_axegrunt_axstnd = 17; //'17 28 0'
const int anim_axegrunt_axpain = 29; //'29 34 0'
const int anim_axegrunt_pain = 35; //'35 40 0'
const int anim_axegrunt_axdeth = 41; //'41 49 0'
const int anim_axegrunt_deatha = 50; //'50 60 0'
const int anim_axegrunt_deathb = 61; //'61 69 0'
const int anim_axegrunt_deathc = 70; //'70 84 0'
const int anim_axegrunt_deathd = 85; //'85 93 0'
const int anim_axegrunt_deathe = 94; //'94 102 0'
const int anim_axegrunt_nailatt = 103; //'103 104 0'
const int anim_axegrunt_light = 105; //'105 106 0'
const int anim_axegrunt_rockatt = 107; //'107 112 0'
const int anim_axegrunt_shotatt = 113; //'113 118 0'
const int anim_axegrunt_axatt = 119; //'119 124 0'
const int anim_axegrunt_axattb = 125; //'125 130 0'
const int anim_axegrunt_axattc = 131; //'131 136 0'
const int anim_axegrunt_axattd = 137; //'137 142 0'

void axe_stand1(entity this)
{
	monster_animate(this, anim_axegrunt_axstnd, 12, axe_stand1, axe_stand1);

	ai_stand(this);
}

void axe_run1(entity this)
{
	monster_animate(this, anim_axegrunt_axrun, 6, axe_run1, axe_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			this.state = 1; // running
			if(random() < 0.2)
				_sound(this, CH_VOICE, "knight/idle.wav", 1,  ATTN_IDLE);
			ai_run(this, 25);
			break;
		}
		case 2: ai_run(this, 18); break;
		case 3: ai_run(this, 12); break;
		case 4: ai_run(this, 25); break;
		case 5: ai_run(this, 18); break;
		case 6: ai_run(this, 12); break;
	}
}

void axe_walk1(entity this)
{
	monster_animate(this, anim_axegrunt_rockrun, 6, axe_walk1, axe_walk1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			this.nextthink = time + 0.15;
			if(random() < 0.2)
				_sound(this, CH_VOICE, "soldier/idle.wav", 1,  ATTN_IDLE);
			ai_walk(this, 12);
			break;
		}
		case 2: this.nextthink = time + 0.15; ai_walk(this, 9); break;
		case 3: this.nextthink = time + 0.15; ai_walk(this, 4); break;
		case 4: this.nextthink = time + 0.15; ai_walk(this, 12); break;
		case 5: this.nextthink = time + 0.15; ai_walk(this, 9); break;
		case 6: this.nextthink = time + 0.15; ai_walk(this, 4); break;
	}
}

//===========================================================================

void axe_chop(entity this, vector dir)
{
	if(!this.enemy)
		return;		// removed before stroke
		
	ai_charge_side(this);

	if(vdist(this.enemy.origin - this.origin, >, 60))
		return;
	if(!CanDamage(this.enemy, this))
		return;
	float ldmg = (random() + random() + random()) * 2;
	T_Damage(this.enemy, this, this, ldmg, DEATH_MONSTER_AXEGRUNT.m_id);

	vector toss = v_forward * dir_x + v_right * dir_y + v_up * dir_z;
	this.enemy.velocity = this.enemy.velocity + toss;
}

void axe_runatka6(entity this) { set_animofs(this, anim_axegrunt_axatt, 6, axe_run1); ai_charge_side(this);}
void axe_runatka5(entity this) { set_animofs(this, anim_axegrunt_axatt, 5, axe_runatka6); axe_chop(this, '100 -40 10');}
void axe_runatka4(entity this) { set_animofs(this, anim_axegrunt_axatt, 4, axe_runatka5); axe_chop(this, '50 -20 10');}
void axe_runatka3(entity this) { set_animofs(this, anim_axegrunt_axatt, 3, axe_runatka4); ai_charge(this, 10); axe_chop(this, '0 0 0');}
void axe_runatka2(entity this) { set_animofs(this, anim_axegrunt_axatt, 2, axe_runatka3); ai_charge(this, 20); }
void axe_runatka1(entity this)
{
	set_animofs(this, anim_axegrunt_axatt, 1, axe_runatka2);
	if(random() > 0.5)
		_sound(this, CH_WEAPON_SINGLE, "knight/sword2.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_WEAPON_SINGLE, "knight/sword1.wav", 1, ATTN_NORM);
	ai_charge(this, 30);
}

void axe_runatkb6(entity this) { set_animofs(this, anim_axegrunt_axattb, 6, axe_run1); ai_charge_side(this); }
void axe_runatkb5(entity this) { set_animofs(this, anim_axegrunt_axattb, 5, axe_runatkb6); axe_chop(this, '80 150 20'); }
void axe_runatkb4(entity this) { set_animofs(this, anim_axegrunt_axattb, 4, axe_runatkb5); axe_chop(this, '40 75 10'); }
void axe_runatkb3(entity this) { set_animofs(this, anim_axegrunt_axattb, 3, axe_runatkb4); ai_charge(this, 10); axe_chop(this, '0 0 0'); }
void axe_runatkb2(entity this) { set_animofs(this, anim_axegrunt_axattb, 2, axe_runatkb3); ai_charge(this, 20); }
void axe_runatkb1(entity this)
{
	set_animofs(this, anim_axegrunt_axattb, 1, axe_runatkb2);
	if(random() > 0.5)
		_sound(this, CH_WEAPON_SINGLE, "knight/sword2.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_WEAPON_SINGLE, "knight/sword1.wav", 1, ATTN_NORM);
	ai_charge(this, 30);
}

void axe_runatkc6(entity this) { set_animofs(this, anim_axegrunt_axattc, 6, axe_run1); ai_charge_side(this); }
void axe_runatkc5(entity this) { set_animofs(this, anim_axegrunt_axattc, 5, axe_runatkc6); axe_chop(this, '120 0 20'); }
void axe_runatkc4(entity this) { set_animofs(this, anim_axegrunt_axattc, 4, axe_runatkc5); axe_chop(this, '60 0 10'); }
void axe_runatkc3(entity this) { set_animofs(this, anim_axegrunt_axattc, 3, axe_runatkc4); ai_charge(this, 10); axe_chop(this, '0 0 0'); }
void axe_runatkc2(entity this) { set_animofs(this, anim_axegrunt_axattc, 2, axe_runatkc3); ai_charge(this, 20); }
void axe_runatkc1(entity this)
{
	set_animofs(this, anim_axegrunt_axattc, 1, axe_runatkc2);
	if(random() > 0.5)
		_sound(this, CH_WEAPON_SINGLE, "knight/sword2.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_WEAPON_SINGLE, "knight/sword1.wav", 1, ATTN_NORM);
	ai_charge(this, 30);
}

void axe_runatkd1(entity this)
{
	monster_animate(this, anim_axegrunt_axattd, 6, axe_runatkd1, axe_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			if(random() > 0.5)
				_sound(this, CH_WEAPON_SINGLE, "knight/sword2.wav", 1, ATTN_NORM);
			else
				_sound(this, CH_WEAPON_SINGLE, "knight/sword1.wav", 1, ATTN_NORM);
			ai_charge(this, 30);
			break;
		}
		case 2: ai_charge(this, 20); break;
		case 3: ai_charge(this, 10); axe_chop(this, '0 0 0'); break;
		case 4: axe_chop(this, '30 -75 100'); break;
		case 5: axe_chop(this, '60 -150 200'); break;
		case 6: ai_charge_side(this); break;
	}
}

void axe_atk(entity this)
{
	if(this.pain_finished > time)
		return;
	this.state = 2; //attacking
	float r = random();
	
	if(r < 0.25)
		axe_runatka1(this);
	else if(r < 0.5)
		axe_runatkb1(this);
	else if(r < 0.75)
		axe_runatkc1(this);
	else
		axe_runatkd1(this);
}


//===========================================================================

void axe_pain1(entity this)
{
	monster_animate(this, anim_axegrunt_axpain, 6, axe_pain1, axe_run1);

	switch(this.walkframe + 1)
	{
		case 2: ai_painforward(this, -1); break;
		case 3: ai_painforward(this, -2); break;
	}
}

void axe_pain(entity this, entity attacker, float damage, int deathtype)
{
	if(this.health < this.max_health * 0.05)
		this.skin = 3;
	else if(this.health < this.max_health * 0.4)
		this.skin = 2;
	else if(this.health < this.max_health * 0.8)
		this.skin = 1;

	if(this.pain_finished > time)
		return;

	_sound(this, CH_VOICE, "axegrunt/axgpain.wav", 1, ATTN_NORM);
	this.state = 3; // pain state
	this.pain_finished = time + 0.75;
	axe_pain1(this);
}

//===========================================================================

void axe_die1(entity this)
{
	monster_animate(this, anim_axegrunt_axdeth, 9, axe_die1, CorpseThink);
}

void axe_diea1(entity this)
{
	monster_animate(this, anim_axegrunt_deatha, 11, axe_diea1, CorpseThink);
}

void axe_diec1(entity this)
{
	monster_animate(this, anim_axegrunt_deathc, 15, axe_diec1, CorpseThink);

	float ftime = 0.075;
	switch(this.walkframe + 1)
	{
		case 1: ai_painforward(this, 12); break;
		case 2: ai_painforward(this, 12); break;
		case 3: ai_painforward(this, 9); break;
		case 4: ai_painforward(this, 9); break;
		case 5: ai_painforward(this, 8); break;
		case 6: ftime = 0.1; ai_painforward(this, 8); break;
		case 7: ftime = 0.1; ai_painforward(this, 6); break;
		case 8: ftime = 0.1; ai_painforward(this, 6); break;
		case 9: ftime = 0.1; ai_painforward(this, 5); break;
	}

	this.nextthink = time + ftime;
}

void axe_died1(entity this)
{
	monster_animate(this, anim_axegrunt_deathd, 9, axe_died1, CorpseThink);
}

void axe_diee1(entity this)
{
	monster_animate(this, anim_axegrunt_deathe, 9, axe_diee1, CorpseThink);
}

void axe_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			this.skin = 0;
			_sound(this, CH_VOICE, "player/udeath.wav", 1, ATTN_NORM);
			ThrowGib(this, inflictor, "progs/h_guard.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib1.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib1.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib2.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

	this.skin = 3;
	float rnd = random();

	_sound(this, CH_VOICE, "axegrunt/axgdeath.wav", 1, ATTN_NORM);
	this.solid = SOLID_NOT;
	
	if((this.state == 2) && this.health < -15)
		axe_diec1(this);
	else if(rnd < 0.25)
		axe_die1(this);
	else if(rnd < 0.50)
		axe_diea1(this);
	else if(rnd < 0.75)
		axe_died1(this);
	else
		axe_diee1(this);
}

/*QUAKED monster_axegrunt (1 0 0) (-16 -16 -24) (16 16 40) Ambush
*/
spawnfunc(monster_axegrunt) { monster_start(this, true, MON_AXEGRUNT); }

// qdoom
spawnfunc(monster_zombieman) { monster_start(this, true, MON_AXEGRUNT); }

// drake
spawnfunc(monster_thug) { monster_start(this, true, MON_AXEGRUNT); }
spawnfunc(monster_army_axe) { monster_start(this, true, MON_AXEGRUNT); }
spawnfunc(monster_axeman) { monster_start(this, true, MON_AXEGRUNT); }
spawnfunc(monster_ax) { monster_start(this, true, MON_AXEGRUNT); }
#endif // SVQC

#ifdef SVQC
METHOD(AxeGrunt, mr_setup, bool(AxeGrunt this, entity actor))
{
    TC(AxeGrunt, this);

    precache_model("progs/h_guard.mdl");
	precache_sound("axegrunt/axgdeath.wav");
	precache_sound("axegrunt/axgpain.wav");
	precache_sound("axegrunt/axgsight.wav");
	precache_sound("knight/sword1.wav");
	precache_sound("knight/sword2.wav");
	precache_sound("knight/idle.wav");
	precache_sound("soldier/idle.wav");
	precache_sound("axegrunt/axgsight.wav");

    actor.health = 75;
    actor.gibhealth = -30;
    actor.th_stand = axe_stand1;
	actor.th_walk = axe_walk1;
	actor.th_run = axe_run1;
	actor.th_melee = axe_atk;
	actor.th_pain = axe_pain;
	actor.th_die = axe_die;

    return true;
}
METHOD(AxeGrunt, mr_sight, bool(AxeGrunt this, entity actor))
{
	TC(AxeGrunt, this);

	_sound(actor, CH_VOICE, "axegrunt/axgsight.wav", 1, ATTN_NORM);

	return true;
}
#endif
