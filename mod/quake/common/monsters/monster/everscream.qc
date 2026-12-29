#include "everscream.qh"

//$frame stand1 stand2 stand3 stand4 stand5 stand6
//$frame walk1 walk2 walk3 walk4 walk5 walk6 walk7 walk8
//$frame attack1 attack2 attack3 attack4 attack5 attack6 attack7 attack8
//$frame pain1 pain2 pain3 pain4
//$frame death1 death2 death3 death4 death5 death6 death7 death8

const int anim_everscream_stand = 0;
const int anim_everscream_walk = 6;
const int anim_everscream_attack = 14;
const int anim_everscream_pain = 22;
const int anim_everscream_death = 26;

#ifdef SVQC
void everscream_run1(entity this);

void everscream_stand1(entity this)
{
	monster_animate(this, anim_everscream_stand, 6, everscream_stand1, everscream_stand1);

	ai_stand(this);
}

void everscream_walk1(entity this)
{
	monster_animate(this, anim_everscream_walk, 8, everscream_walk1, everscream_walk1);

	ai_walk(this, 4);
}

void everscream_ornament(entity this)
{
	vector org = CENTER_OR_VIEWOFS(this);
	vector dir = normalize(CENTER_OR_VIEWOFS(this.enemy) - org);
	Projectile_Create(PROJECTILE_ORNAMENT, this, org, dir, DEATH_MONSTER_EVERSCREAM.m_id);	
}

void everscream_atkc1(entity this)
{
	monster_animate(this, anim_everscream_attack, 8, everscream_atkc1, everscream_run1);

	switch(this.walkframe + 1)
	{
		case 1: ai_face(this); this.attack_finished = time + 2 + (random() * 2); break;
		case 2:
		case 4:
		case 6:
		case 8: everscream_ornament(this); break;
	}
}

void everscream_pine_needle_fire(entity this)
{
	_sound(this, CH_WEAPON_SINGLE, "weapons/terra_swing.wav", 1, ATTN_BOSS);
	vector offset = '0 0 100'; // so it doesn't just plop down
	vector org = CENTER_OR_VIEWOFS(this);
	vector dir = normalize((CENTER_OR_VIEWOFS(this.enemy) - org) + offset);
	Projectile_Create(PROJECTILE_PINE_NEEDLE, this, org, dir, DEATH_MONSTER_EVERSCREAM.m_id);
}

void everscream_run1(entity this);

void everscream_atkd1(entity this)
{
	monster_animate(this, anim_everscream_attack, 8, everscream_atkd1, everscream_run1);

	switch(this.walkframe + 1)
	{
		case 1: ai_face(this); this.attack_finished = time + 2 + (random() * 2); break;
		default: everscream_pine_needle_fire(this); break;
	}
}

void everscream_attack_check(entity this)
{
	if(time >= this.attack_finished && random() < 0.2)
	{
		everscream_atkd1(this);
		return;
	}
	if(time >= this.attack_finished && random() < 0.3)
	{
		everscream_atkc1(this);
		return;
	}
}

void everscream_run1(entity this)
{
	monster_animate(this, anim_everscream_walk, 8, everscream_run1, everscream_run1);

	switch(this.walkframe + 1)
	{
		case 1: everscream_attack_check(this); break;
	}

	ai_run(this, 20);
}

void everscream_suck(entity this)
{
	if(!this.enemy)
		return;
	ai_charge(this, 0);
	if(vdist(this.enemy.origin - this.origin, >, 100))
		return;
	if(!CanDamage(this.enemy, this))
		return;
	float ldmg = (((random() + random()) + random()) * 10);
	T_Damage(this.enemy, this, this, ldmg, DEATH_MONSTER_EVERSCREAM.m_id);
	SpawnMeatSpray(this, (this.origin + (v_forward * 16)), ((crandom() * 100) * v_right));
	SpawnMeatSpray(this, (this.origin + (v_forward * 16)), ((crandom() * 100) * v_right));
	SpawnMeatSpray(this, (this.origin + (v_forward * 16)), ((crandom() * 100) * v_right));
	SpawnMeatSpray(this, (this.origin + (v_forward * 16)), ((crandom() * 100) * v_right));
	SpawnMeatSpray(this, (this.origin + (v_forward * 16)), ((crandom() * 100) * v_right));
	SpawnMeatSpray(this, (this.origin + (v_forward * 16)), ((crandom() * 100) * v_right));
}

void everscream_atk1(entity this)
{
	monster_animate(this, anim_everscream_attack, 8, everscream_atk1, everscream_run1);

	ai_charge(this, 20);

	if((this.walkframe + 1) % 2)
		everscream_suck(this);
}

void everscream_pain1(entity this)
{
	monster_animate(this, anim_everscream_pain, 4, everscream_pain1, everscream_run1);
}

void everscream_pain(entity this, entity attacker, float damage, int deathtype)
{
	if(this.pain_finished > time)
		return;
	if(this.health <= 0)
		return;
	if(random()*200 > damage)
		return;		// didn't flinch
	_sound(this, CH_VOICE, "mourning_wood/pain.wav", 1, ATTN_BOSS);
	this.pain_finished = time + 0.2;

	setthink(this, everscream_pain1);
	this.nextthink = time;
}

void gib_everscream(entity this)
{
	_sound(this, CH_VOICE, "mourning_wood/death.wav", 1, ATTN_BOSS);

	ThrowGib(this, this, "progs/xtragib.mdl", this.health);
	ThrowGib(this, this, "progs/gib1.mdl", this.health);
	ThrowGib(this, this, "progs/bone.mdl", this.health);
	ThrowGib(this, this, "progs/gib2.mdl", this.health);
	ThrowGib(this, this, "progs/xtragib.mdl", this.health);
	ThrowGib(this, this, "progs/bone2.mdl", this.health);
	ThrowGib(this, this, "progs/gib1.mdl", this.health);
	ThrowGib(this, this, "progs/xtragib.mdl", this.health);
	ThrowGib(this, this, "progs/gib2.mdl", this.health);
	ThrowGib(this, this, "progs/xtragib.mdl", this.health);
	ThrowGib(this, this, "progs/rawbone.mdl", this.health);
	ThrowGib(this, this, "progs/gib3.mdl", this.health);
	ThrowGib(this, this, "progs/rawbone.mdl", this.health);
}

void everscream_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			gib_everscream(this);
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

	gib_everscream(this);
	delete(this);
}

spawnfunc(monster_everscream) { monster_start(this, true, MON_EVERSCREAM); }
#endif // SVQC

#ifdef SVQC
METHOD(Everscream, mr_setup, bool(Everscream this, entity actor))
{
	TC(Everscream, this);

	precache_model("progs/xtragib.mdl");
	precache_model("progs/bone.mdl");
	precache_model("progs/bone2.mdl");
	precache_model("progs/rawbone2.mdl");
	precache_sound("mourning_wood/death.wav");
	precache_sound("mourning_wood/pain.wav");
	precache_sound("weapons/terra_swing.wav");

	actor.health = 2500;
	actor.th_stand = everscream_stand1;
	actor.th_walk = everscream_walk1;
	actor.th_run = everscream_run1;
	actor.th_melee = everscream_atk1;
	actor.th_pain = everscream_pain;
	actor.th_die = everscream_die;

	return true;
}
METHOD(Everscream, mr_sight, bool(Everscream this, entity actor))
{
	TC(Everscream, this);

	_sound(actor, CH_VOICE, "mourning_wood/death.wav", 1, ATTN_NORM);

	return true;
}
#endif
