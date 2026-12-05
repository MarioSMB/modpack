#include "arachnofloyd.qh"

#ifdef SVQC
const int anim_arachnofloyd_walk = 0; //'0 13 0'
const int anim_arachnofloyd_idle = 14; //'14 40 0'
const int anim_arachnofloyd_paina = 41; //'41 49 0'
const int anim_arachnofloyd_painb = 50; //'50 68 0'
const int anim_arachnofloyd_leap = 69; //'69 79 0'
const int anim_arachnofloyd_light = 80; //'80 90 0'
const int anim_arachnofloyd_death = 91; //'91 113 0'

.entity sibling;

void arf_step(entity this, float num)
{
	if(num == 1)
		_sound(this, 5, "arachnofloyd/step1.wav", 1, 1.5);
	else
		_sound(this, 5, "arachnofloyd/step2.wav", 1, 1.5);
}

void arf_whirr(entity this)
{
	_sound(this, CHAN_BODY, "arachnofloyd/whirr1.wav", 1, ATTN_IDLE);
}

void check_onground(entity this)
{
	if(IS_ONGROUND(this))
		settouch(this, func_null);
}

//-----------------------------------------------------------------------------

void arf_stand1(entity this)
{
	setthink(this, arf_stand1);
	this.nextthink = time + FRAME_TIME;

	this.walkframe += 1;
	if(this.walkframe >= 27)
		this.walkframe = 0;

	this.frame = anim_arachnofloyd_idle + this.walkframe;

	if(this.walkframe == 0 && random() < 0.2)
	{
		if(random() < 0.1) 	
			_sound(this, CH_VOICE, "arachnofloyd/idle1.wav", 1, ATTN_IDLE);
		else
			_sound(this, CH_VOICE, "arachnofloyd/idle2.wav", 1, ATTN_IDLE);
	}
	ai_stand(this);	
}

void arf_walk1(entity this)
{
	monster_animate(this, anim_arachnofloyd_walk, 14, arf_walk1, arf_walk1);

	float mspeed = 10;
	switch(this.walkframe + 1)
	{
		case 2: mspeed = 4; arf_whirr(this); break;
		case 3: mspeed = 2; break;
		case 4: mspeed = 0; arf_step(this, 1); break;
		case 5: mspeed = 4; break;
		case 6: mspeed = 8; break;
		case 7: mspeed = 8; break;
		case 8: mspeed = 8; break;
		case 9: mspeed = 8; break;
		case 10: mspeed = 8; arf_whirr(this); break;
		case 11: mspeed = 4; break;
		case 12: mspeed = 2; arf_step(this, 2); break;
		case 13: mspeed = 0; break;
		case 14: mspeed = 4; break;
	}

	ai_walk(this, mspeed);
}

void arf_run_fr(entity this, float dist)
{
	check_onground(this);
	ai_run(this, dist);
	this.nextthink = time + 0.075; 
}

void arf_run1(entity this)
{
	monster_animate(this, anim_arachnofloyd_walk, 14, arf_run1, arf_run1);

	float mspeed = 12;
	switch(this.walkframe + 1)
	{
		case 1: arf_whirr(this); break;
		case 2: mspeed = 8; break;
		case 3: mspeed = 4; break;
		case 4: mspeed = 0; arf_step(this, 1); break;
		case 5: mspeed = 0; break;
		case 6: mspeed = 4; break;
		case 7: mspeed = 12; break;
		case 8: mspeed = 12; break;
		case 9: mspeed = 12; arf_whirr(this); break;
		case 10: mspeed = 12; break;
		case 11: mspeed = 6; break;
		case 12: mspeed = 2; arf_step(this, 2); break;
		case 13: mspeed = 0; break;
		case 14: mspeed = 6; break;
	}

	arf_run_fr(this, mspeed);
}

void arf_paina1(entity this)
{
	monster_animate(this, anim_arachnofloyd_paina, 9, arf_paina1, arf_run1);
}

void arf_painb1(entity this)
{
	monster_animate(this, anim_arachnofloyd_painb, 19, arf_painb1, arf_run1);
}

void arf_pain(entity this, entity attacker, float damage, int deathtype)
{
	if(this.pain_finished > time)
		return;
	if(random()*200 > damage)
		return;		// didn't flinch

	this.pain_finished = time + 2;

	if(random() < 0.5)
	{
		this.nextthink = time;
		setthink(this, arf_paina1);
		_sound(this, CH_VOICE, "arachnofloyd/pain1.wav", 1, ATTN_NORM);
	}
	else
	{
		this.nextthink = time;
		setthink(this, arf_painb1);
		_sound(this, CH_VOICE, "arachnofloyd/pain2.wav", 1, ATTN_NORM);
	}
}

void arf_explode(entity this)
{
	_sound(this, CH_VOICE, "arachnofloyd/death1.wav", 1, ATTN_NORM);
	ThrowGib(this, this, "progs/h_arach.mdl", this.health);
	ThrowGib(this, this, "progs/fgib1.mdl", this.health);
	ThrowGib(this, this, "progs/fgib1.mdl", this.health);
	ThrowGib(this, this, "progs/fgib1.mdl", this.health);
	ThrowGib(this, this, "progs/fgib1.mdl", this.health);
	ThrowGib(this, this, "progs/fgib1.mdl", this.health);

	entity exp = spawn();
	exp.nextthink = time;
	setthink(exp, s_explode1);
	_setmodel(exp, "progs/s_explod.spr");
	setsize(exp, '0 0 0', '0 0 0');
	setorigin(exp, this.origin);

	delete(this);
}

void arf_die1(entity this)
{
	monster_animate(this, anim_arachnofloyd_death, 23, arf_die1, arf_explode);
}

void arf_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			arf_explode(this);
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

// regular death
	this.solid = SOLID_NOT;
	_sound(this, CH_VOICE, "arachnofloyd/death2.wav", 1, ATTN_NORM);
	arf_die1(this);
}

void arf_touch_jump(entity this, entity toucher)
{
	if(IS_PLAYER(toucher) && toucher.pain_finished > time)
		return;

	if(toucher.takedamage)
	{
		T_Damage(toucher, this, this, 60, DEATH_MONSTER_ARACHNOFLOYD.m_id);
		// stop the player from taking damage every frame
		toucher.pain_finished = time + 1;
	}
}

void arf_leap1(entity this)
{
	monster_animate(this, anim_arachnofloyd_leap, 11, arf_leap1, arf_run1);

	switch(this.walkframe + 1)
	{
		case 1: this.yaw_speed = 30; ai_face(this); break;
		case 2:
		case 3:
		case 4:
		case 5: ai_face(this); break;
		case 6:
		{
			ai_face(this);
			this.yaw_speed = 20;
			_sound(this, CH_VOICE, "arachnofloyd/leap.wav", 0.7, ATTN_NORM);
			fixedmakevectors(this.angles);
			UNSET_ONGROUND(this);
			//setorigin(this, this.origin + '0 0 16');
			this.velocity = v_forward * 400;
			this.velocity_z += 275;
			settouch(this, arf_touch_jump);
			break;
		}
		case 7:
		case 8:
		case 9:
		case 10: check_onground(this); break;
		case 11: this.attack_finished = time + 2; check_onground(this); break;
	}
}



//-----------------------------------------------------------------------------



void arf_fire_lightning(entity this, float offs)
{
	int cont = Mod_Q1BSP_SuperContentsFromNativeContents(pointcontents(this.origin));
	if(cont & DPCONTENTS_LIQUIDSMASK)
	{
		T_RadiusDamage(this, this, 35 * 8, DEATH_DISCHARGE.m_id, NULL);
		return;
	}

	this.effects |= EF_MUZZLEFLASH;
	makevectors(this.angles);
	vector org = this.origin + v_right * offs * 32 + v_forward * 24 + '0 0 24';
	vector org2 = this.origin + v_right * offs * 32 + v_forward * 24 + '0 0 24';
	vector dir = this.enemy.origin - org;
	dir = normalize(dir);
	
	traceline(org, org + dir*300, true, this);
	
	//fx_beam(org2, trace_endpos, this);
	SendCSQCLightningBeam(org2, trace_endpos);

	LightningDamage(org, trace_endpos, this, 8, DEATH_MONSTER_ARACHNOFLOYD.m_id);
}

void arf_charge_lightning(entity this, float fr)
{
	this.effects |= EF_MUZZLEFLASH;
	makevectors(this.sibling.angles);
	this.sibling.origin = this.origin + v_forward * 48 + v_up * -56 + v_right * -12;
	setorigin(this.sibling, this.sibling.origin);
	this.sibling.angles = this.angles;
	if(fr == 1)
		_sound(this, CH_WEAPON_SINGLE, "misc/power.wav", 1, ATTN_NORM);
}

void arf_lightning_remove(entity lt)
{
	if(lt.owner.sibling == lt)
		lt.owner.sibling = NULL;
	delete(lt);
}

void arf_lightning_think(entity this)
{
	if (time > this.attack_finished)
	{
		arf_lightning_remove(this);
		return;
	}

	if(this.frame >= 2)
		this.frame = 0;
	else
		this.frame += 1;

	this.nextthink = time + 0.05;
}

void arf_light1(entity this)
{
	monster_animate(this, anim_arachnofloyd_light, 11, arf_light1, arf_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		{
			ai_face(this);

			if(!this.sibling)
				this.sibling = spawn();
			this.sibling.owner = this;
			this.sibling.nextthink = time + 0.05;
			setthink(this.sibling, arf_lightning_think);
			this.sibling.attack_finished = time + 0.7;
			_setmodel(this.sibling, "progs/s_light.mdl");

			arf_charge_lightning(this, 1);
			break;
		}
		case 2: ai_face(this); arf_charge_lightning(this, 2); break;
		case 3: ai_face(this); arf_charge_lightning(this, 1); break;
		case 4: ai_face(this); arf_charge_lightning(this, 2); break;
		case 5: ai_face(this); arf_charge_lightning(this, 1); break;
		case 6: ai_face(this); arf_charge_lightning(this, 2); break;
		case 7:
		{
			ai_face(this);
			//delete(this.sibling);
			_sound(this, CH_WEAPON_SINGLE, "shambler/sboom.wav", 1, ATTN_NORM);
			arf_fire_lightning(this, 1);
			break;
		}
		case 8: ai_face(this); arf_fire_lightning(this, -1); break;
		case 9: ai_face(this); arf_fire_lightning(this, 1); break;
		case 10: ai_face(this); arf_fire_lightning(this, -1); break;
		case 11:
		{
			ai_face(this);
			arf_fire_lightning(this, 1);
			this.attack_finished = time + 3.25;
			break;
		}
	}
}

/*
===========
arfCheckAttack

based off ShamCheckAttack
============
*/
bool arfCheckAttack(entity this)
{
	if(this.enemy_range == RANGE_MELEE)
	{
		if(CanDamage(this.enemy, this))
		{
			this.attack_state = AS_MELEE;
			return true;
		}
	}

	if(this.enemy_range == RANGE_FAR)
		return false;

	if(time < this.attack_finished)
		return false;
		
	if(!this.enemy_visible)
		return false;
		
	entity targ = this.enemy;
	
// see if any entities are in the way of the shot
	vector spot1 = this.origin + this.view_ofs;
	vector spot2 = targ.origin + targ.view_ofs;

	if(vdist(spot1 - spot2, >, 600))
		return false;

	traceline(spot1, spot2, false, this);

	if(trace_inopen && trace_inwater)
		return false;			// sight line crossed contents

	if(trace_ent != targ)
	{
		return false;	// don't have a clear shot
	}
			
// missile attack
		
	this.attack_state = AS_MISSILE;
	this.attack_finished = time + (2 * 2 * random());
	return true;
}

/*QUAKED monster_arachnofloyd(1 0 0)(-32 -32 -24)(32 32 64) Ambush
*/
spawnfunc(monster_arachnofloyd) { monster_start(this, true, MON_ARACHNOFLOYD); }
#endif // SVQC

#ifdef SVQC
METHOD(Arachnofloyd, mr_setup, bool(Arachnofloyd this, entity actor))
{
    TC(Arachnofloyd, this);

	precache_model("progs/fgib1.mdl");
	precache_model("progs/h_arach.mdl");

	precache_model("progs/s_light.mdl");
	precache_sound("misc/power.wav");
	precache_sound("shambler/sboom.wav");
	precache_sound("arachnofloyd/whirr1.wav");
	precache_sound("arachnofloyd/step2.wav");
	precache_sound("arachnofloyd/step1.wav");
	precache_sound("arachnofloyd/leap.wav");
	precache_sound("arachnofloyd/death1.wav");
	precache_sound("arachnofloyd/death2.wav");
	precache_sound("arachnofloyd/idle1.wav");
	precache_sound("arachnofloyd/idle2.wav");
	precache_sound("arachnofloyd/pain1.wav");
	precache_sound("arachnofloyd/pain2.wav");
	precache_sound("arachnofloyd/sight.wav");

    actor.health = 600;
    actor.gibhealth = -60;
    actor.th_stand = arf_stand1;
	actor.th_walk = arf_walk1;
	actor.th_run = arf_run1;
	actor.th_missile = arf_light1;
	actor.th_melee = arf_leap1;
	actor.th_pain = arf_pain;
	actor.th_die = arf_die;

	actor.checkattack = arfCheckAttack;

    return true;
}
METHOD(Arachnofloyd, mr_sight, bool(Arachnofloyd this, entity actor))
{
	TC(Arachnofloyd, this);

	_sound(actor, CH_VOICE, "arachnofloyd/sight.wav", 1, ATTN_NORM);

	return true;
}
#endif
