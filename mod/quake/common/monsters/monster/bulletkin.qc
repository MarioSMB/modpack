#include "bulletkin.qh"

// Bullet Kin - designed by Mäggot "QuadLicker" Eater
// code is a clone of the Enforcer

#ifdef SVQC
const int anim_bulletkin_stand = 0; //'0 6 0'
const int anim_bulletkin_walk = 7; //'7 22 0'
const int anim_bulletkin_run = 23; //'23 30 0'
const int anim_bulletkin_attack = 31; //'31 40 0'
const int anim_bulletkin_death = 41; //'41 54 0'
const int anim_bulletkin_fdeath = 55; //'55 65 0'
const int anim_bulletkin_paina = 66; //'66 69 0'
const int anim_bulletkin_painb = 70; //'70 74 0'
const int anim_bulletkin_painc = 75; //'75 82 0'
const int anim_bulletkin_paind = 83; //'83 101 0'

void bulletkin_fire(entity this)
{
	this.effects |= EF_MUZZLEFLASH;

	_sound(this, CH_WEAPON_SINGLE, "bulletkin/attack.wav", 1, ATTN_NORM);

	fixedmakevectors(this.angles);

	vector org = this.origin + v_forward * 30 + v_right * 10.5 + '0 0 12';
	vector enemy_org = (this.enemy.absmin + this.enemy.absmax) * 0.5;
	vector dir = normalize(enemy_org - org);

	entity newmis = launch_spike(this, org, dir);
	newmis.projectiledeathtype = DEATH_MONSTER_BULLETKIN.m_id;
	newmis.noise = "bulletkin/hit.wav";
	newmis.dmg = 15;
	//newmis.velocity = dir * 600;
	//newmis.angles = vectoangles(newmis.velocity);

	CSQCProjectile(newmis, true, PROJECTILE_BULLETKIN_SHOT, true);
}

//============================================================================

void bulletkin_stand1(entity this)
{
	setthink(this, bulletkin_stand1);
	this.nextthink = time + FRAME_TIME;

	this.walkframe += 1;
	if(this.walkframe >= 7)
		this.walkframe = 0;

	this.frame = anim_bulletkin_stand + this.walkframe;

	ai_stand(this);
}

void bulletkin_walk1(entity this)
{
	monster_animate(this, anim_bulletkin_walk, 16, bulletkin_walk1, bulletkin_walk1);

	float mspeed = 2;
	switch(this.walkframe + 1)
	{
		case 2: mspeed = 4; monster_footstep(this, false); break;
		case 3: mspeed = 4; break;
		case 4: mspeed = 3; break;
		case 5: mspeed = 1; break;
		case 6: mspeed = 2; break;
		case 7: mspeed = 2; break;
		case 8: mspeed = 1; break;
		case 9: mspeed = 2; break;
		case 10: mspeed = 4; monster_footstep(this, false); break;
		case 11: mspeed = 4; break;
		case 12: mspeed = 1; break;
		case 13: mspeed = 2; break;
		case 14: mspeed = 3; break;
		case 15: mspeed = 4; break;
		case 16: mspeed = 2; break;
	}

	ai_walk(this, mspeed);
}

void bulletkin_run1(entity this)
{
	monster_animate(this, anim_bulletkin_run, 8, bulletkin_run1, bulletkin_run1);

	float mspeed = 18;
	switch(this.walkframe + 1)
	{
		case 2: mspeed = 14; break;
		case 3: mspeed = 7; break;
		case 4: mspeed = 12; monster_footstep(this, false); break;
		case 5: mspeed = 14; break;
		case 6: mspeed = 14; break;
		case 7: mspeed = 7; monster_footstep(this, false); break;
		case 8: mspeed = 11; break;
	}

	ai_run(this, mspeed);
}

void bulletkin_atk1(entity this);
void bulletkin_atk14(entity this)
{
	set_animofs(this, anim_bulletkin_attack, 10, bulletkin_run1);
	ai_face(this);
}
void bulletkin_atk13(entity this) { set_animofs(this, anim_bulletkin_attack, 9, bulletkin_atk14); ai_face(this); }
void bulletkin_atk12(entity this) { set_animofs(this, anim_bulletkin_attack, 8, bulletkin_atk13); ai_face(this); }
void bulletkin_atk11(entity this) { set_animofs(this, anim_bulletkin_attack, 7, bulletkin_atk12); ai_face(this); }
void bulletkin_atk10(entity this) { set_animofs(this, anim_bulletkin_attack, 6, bulletkin_atk11); bulletkin_fire(this); }
void bulletkin_atk9(entity this) { set_animofs(this, anim_bulletkin_attack, 5, bulletkin_atk10); ai_face(this); }
void bulletkin_atk8(entity this) { set_animofs(this, anim_bulletkin_attack, 8, bulletkin_atk9); ai_face(this); }
void bulletkin_atk7(entity this) { set_animofs(this, anim_bulletkin_attack, 7, bulletkin_atk8); ai_face(this); }
void bulletkin_atk6(entity this) { set_animofs(this, anim_bulletkin_attack, 6, bulletkin_atk7); bulletkin_fire(this); }
void bulletkin_atk5(entity this) { set_animofs(this, anim_bulletkin_attack, 5, bulletkin_atk6); ai_face(this); }
void bulletkin_atk4(entity this) { set_animofs(this, anim_bulletkin_attack, 4, bulletkin_atk5); ai_face(this); }
void bulletkin_atk3(entity this) { set_animofs(this, anim_bulletkin_attack, 3, bulletkin_atk4); ai_face(this); }
void bulletkin_atk2(entity this) { set_animofs(this, anim_bulletkin_attack, 2, bulletkin_atk3); ai_face(this); monster_footstep(this, false); }
void bulletkin_atk1(entity this) { set_animofs(this, anim_bulletkin_attack, 1, bulletkin_atk2); ai_face(this); }

void bulletkin_paina1(entity this)
{
	monster_animate(this, anim_bulletkin_paina, 4, bulletkin_paina1, bulletkin_run1);
}

void bulletkin_painb1(entity this)
{
	monster_animate(this, anim_bulletkin_painb, 5, bulletkin_painb1, bulletkin_run1);
}

void bulletkin_painc1(entity this)
{
	monster_animate(this, anim_bulletkin_painc, 8, bulletkin_painc1, bulletkin_run1);

	switch(this.walkframe + 1)
	{
		case 2: monster_footstep(this, false); break;
	}
}

void bulletkin_paind1(entity this)
{
	monster_animate(this, anim_bulletkin_paind, 19, bulletkin_paind1, bulletkin_run1);

	switch(this.walkframe + 1)
	{
		case 3: monster_footstep(this, false); break;
		case 4: ai_painforward(this, 2); break;
		case 5:
		case 11:
		case 12:
		case 13: ai_painforward(this, 1); break;
		case 16:
		case 17: ai_pain(this, 1); break;
	}
}

void bulletkin_pain(entity this, entity attacker, float damage, int deathtype)
{
	float r = random();
	if(this.pain_finished > time)
		return;

	if(r < 0.5)
		_sound(this, CH_VOICE, "bulletkin/pain1.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "bulletkin/pain2.wav", 1, ATTN_NORM);

	if(r < 0.2)
	{
		this.pain_finished = time + 1;
		bulletkin_paina1(this);
	}
	else if(r < 0.4)
	{
		this.pain_finished = time + 1;
		bulletkin_painb1(this);
	}
	else if(r < 0.7)
	{
		this.pain_finished = time + 1;
		bulletkin_painc1(this);
	}
	else
	{
		this.pain_finished = time + 2;
		bulletkin_paind1(this);
	}
}

//============================================================================

void bulletkin_deadtouch(entity this, entity toucher)
{
	if(!CanTouchItem(this, toucher))
		return;

	if(this.ammo_shells && toucher.ammo_shells < GetAmmoLimit(toucher, IT_SHELLS))
	{
		toucher.ammo_shells += this.ammo_shells;
		SendItemPickup(toucher, IT_SHELLS, this.ammo_shells);
		bound_other_ammo(toucher);

		_sound(toucher, CH_TRIGGER_SINGLE, "weapons/lock4.wav", 1, ATTN_NORM);

		delete(this);
	}
}

void bulletkin_dead(entity this)
{
	if(!IS_MONSTER(this))
		return;

	entity item = new(bulletkin_item);
	item.flags = FL_ITEM;
	item.solid = SOLID_TRIGGER;
	item.ammo_shells = 20;
	set_movetype(item, MOVETYPE_TOSS);
	setorigin(item, this.origin);
	_setmodel(item, this.model);
	setsize(item, this.mins, this.maxs);
	settouch(item, bulletkin_deadtouch);
	item.angles = this.angles;
	item.frame = this.frame;

	Corpse_Fade(item);

	delete(this);
}

void bulletkin_die1(entity this)
{
	monster_animate(this, anim_bulletkin_death, 14, bulletkin_die1, bulletkin_dead);

	switch(this.walkframe + 1)
	{
		case 4: ai_forward(this, 14); break;
		case 5: ai_forward(this, 2); break;
		case 9: ai_forward(this, 3); break;
		case 10:
		case 11:
		case 12: ai_forward(this, 5); break;
	}
}

void bulletkin_fdie1(entity this)
{
	monster_animate(this, anim_bulletkin_fdeath, 11, bulletkin_fdie1, bulletkin_dead);
}

void bulletkin_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			_sound(this, CH_VOICE, "weapons/resist_rocket.wav", 1, ATTN_NORM);
			te_tarexplosion(this.origin);
			entity gib = ThrowGib(this, inflictor, "progs/bullet_casing.mdl", this.health);
			gib.scale = 3;
			gib = ThrowGib(this, inflictor, "progs/bullet_casing.mdl", this.health);
			gib.scale = 3;
			gib = ThrowGib(this, inflictor, "progs/bullet_casing.mdl", this.health);
			gib.scale = 3;
			gib = ThrowGib(this, inflictor, "progs/bullet_casing.mdl", this.health);
			gib.scale = 3;
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

// regular death
	this.solid = SOLID_NOT;
	_sound(this, CH_VOICE, "bulletkin/death.wav", 1, ATTN_NORM);
	if(random() > 0.5)
		bulletkin_die1(this);
	else
		bulletkin_fdie1(this);
}

/*QUAKED monster_bulletkin(1 0 0)(-16 -16 -24)(16 16 24) Ambush
*/
spawnfunc(monster_bulletkin) { monster_start(this, true, MON_BULLETKIN); }
#endif // SVQC

#ifdef SVQC
METHOD(BulletKin, mr_setup, bool(BulletKin this, entity actor))
{
	TC(BulletKin, this);

	precache_model("progs/bullet_casing.mdl");

	precache_sound("bulletkin/attack.wav");
	precache_sound("bulletkin/hit.wav");
	precache_sound("weapons/resist_rocket.wav");
	precache_sound("weapons/lock4.wav");

	precache_sound("bulletkin/death.wav");
	precache_sound("bulletkin/pain1.wav");
	precache_sound("bulletkin/pain2.wav");
	precache_sound("bulletkin/sight.wav");

	actor.health = 70;
	actor.gibhealth = -35;
	actor.th_stand = bulletkin_stand1;
	actor.th_walk = bulletkin_walk1;
	actor.th_run = bulletkin_run1;
	actor.th_pain = bulletkin_pain;
	actor.th_die = bulletkin_die;
	actor.th_missile = bulletkin_atk1;

	// Custom feet sounds
	actor.stepc1 = "bulletkin/step1.wav";
	actor.stepc2 = "bulletkin/step2.wav";
	actor.stepc3 = "bulletkin/step3.wav";
	actor.stepc4 = "bulletkin/step4.wav";
	actor.stepc5 = "bulletkin/step1.wav";
	precache_sound(actor.stepc1);
	precache_sound(actor.stepc2);
	precache_sound(actor.stepc3);
	precache_sound(actor.stepc4);
	actor.steptype = FS_TYPECUSTOM;

	return true;
}
METHOD(BulletKin, mr_sight, bool(BulletKin this, entity actor))
{
	TC(BulletKin, this);

	_sound(actor, CH_VOICE, "bulletkin/sight.wav", 1, ATTN_NORM);

	return true;
}
#endif
