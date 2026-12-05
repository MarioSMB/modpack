#include "bambler.qh"

#ifdef SVQC
const int anim_bam_stand = 0; //'0 16 0'
const int anim_bam_walk = 17; //'17 28 0'
const int anim_bam_run = 29; //'29 34 0'
const int anim_bam_smash = 35; //'35 46 0'
const int anim_bam_swingr = 47; //'47 55 0'
const int anim_bam_swingl = 56; //'47 64 0'
const int anim_bam_magic = 65; //'65 76 0'
const int anim_bam_pain = 77; //'77 82 0'
const int anim_bam_death = 83; //'83 93 0'

const int MON_BAMBLER_ELMO = BIT(1);

void bam_stand1(entity this)
{
	setthink(this, bam_stand1);
	this.nextthink = time + FRAME_TIME;

	this.walkframe += 1;
	if(this.walkframe >= 12)
		this.walkframe = 0;

	this.frame = anim_bam_stand + this.walkframe;

	ai_stand(this);	
}

void bam_walk1(entity this)
{
	monster_animate(this, anim_bam_walk, 12, bam_walk1, bam_walk1);

	float mspeed = 10;
	switch(this.walkframe + 1)
	{
		case 1: mspeed = 10; break;
		case 2: mspeed = 9; break;
		case 3: mspeed = 9; break;
		case 4: mspeed = 5; break;
		case 5: mspeed = 6; break;
		case 6: mspeed = 12; break;
		case 7: mspeed = 8; break;
		case 8: mspeed = 3; break;
		case 9: mspeed = 13; break;
		case 10: mspeed = 9; break;
		case 11: mspeed = 7; break;
		case 12:
		{
			mspeed = 7;
			if(random() > 0.8)
			{
				if(this.spawnflags & MON_BAMBLER_ELMO)
					_sound(this, CH_VOICE, "bambler/elmo_idle.wav", 1, ATTN_NORM);
				else
					_sound(this, CH_VOICE, "bambler/sidle.wav", 1, ATTN_IDLE);
			}
			break;
		}
	}

	ai_walk(this, mspeed);
}

void bam_run1(entity this);
void bam_run6(entity this)
{
	set_animofs(this, anim_bam_run, 6, bam_run1);
	ai_run(this, 20);
	if(random() > 0.8)
	{
		if(this.spawnflags & MON_BAMBLER_ELMO)
			_sound(this, CH_VOICE, "bambler/elmo_idle.wav", 1, ATTN_NORM);
		else
			_sound(this, CH_VOICE, "bambler/sidle.wav", 1, ATTN_IDLE);
	}
}
void bam_run5(entity this) { set_animofs(this, anim_bam_run, 5, bam_run6); ai_run(this, 24); }
void bam_run4(entity this) { set_animofs(this, anim_bam_run, 4, bam_run5); ai_run(this, 20); }
void bam_run3(entity this) { set_animofs(this, anim_bam_run, 3, bam_run4); ai_run(this, 20); }
void bam_run2(entity this) { set_animofs(this, anim_bam_run, 2, bam_run3); ai_run(this, 24); }
void bam_run1(entity this) { set_animofs(this, anim_bam_run, 1, bam_run2); ai_run(this, 20); }

void bam_smash12(entity this) { set_animofs(this, anim_bam_smash, 12, bam_run1); ai_charge(this, 4); }
void bam_smash11(entity this) { set_animofs(this, anim_bam_smash, 11, bam_smash12); ai_charge(this, 5); }
void bam_smash10(entity this)
{
	set_animofs(this, anim_bam_smash, 10, bam_smash11);
	if(!this.enemy)
		return;
	ai_charge(this, 0);

	if(vdist(this.enemy.origin - this.origin, >, 100))
		return;
	if(!CanDamage(this.enemy, this))
		return;
		
	float ldmg = (random() + random() + random()) * 40;
	T_Damage(this.enemy, this, this, ldmg, DEATH_MONSTER_BAMBLER.m_id);
	if(this.spawnflags & MON_BAMBLER_ELMO)
		_sound(this, CH_VOICE, "bambler/elmo_smack.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "bambler/smack.wav", 1, ATTN_NORM);

	SpawnMeatSpray(this, this.origin + v_forward*16, crandom() * 100 * v_right);
	SpawnMeatSpray(this, this.origin + v_forward*16, crandom() * 100 * v_right);
}
void bam_smash9(entity this) { set_animofs(this, anim_bam_smash, 9, bam_smash10); ai_charge(this, 0); }
void bam_smash8(entity this) { set_animofs(this, anim_bam_smash, 8, bam_smash9); ai_charge(this, 0); }
void bam_smash7(entity this) { set_animofs(this, anim_bam_smash, 7, bam_smash8); ai_charge(this, 0); }
void bam_smash6(entity this) { set_animofs(this, anim_bam_smash, 6, bam_smash7); ai_charge(this, 1); }
void bam_smash5(entity this) { set_animofs(this, anim_bam_smash, 5, bam_smash6); ai_charge(this, 4); }
void bam_smash4(entity this) { set_animofs(this, anim_bam_smash, 4, bam_smash5); ai_charge(this, 5); }
void bam_smash3(entity this) { set_animofs(this, anim_bam_smash, 3, bam_smash4); ai_charge(this, 6); }
void bam_smash2(entity this) { set_animofs(this, anim_bam_smash, 2, bam_smash3); ai_charge(this, 6); }
void bam_smash1(entity this)
{
	set_animofs(this, anim_bam_smash, 1, bam_smash2);
	_sound(this, CH_VOICE, "bambler/melee1.wav", 1, ATTN_NORM);
	ai_charge(this, 2);
}

void bam_swingr1(entity this);

void bamClaw(entity this, float side)
{
	if(!this.enemy)
		return;
	ai_charge(this, 10);

	if(vdist(this.enemy.origin - this.origin, >, 100))
		return;
		
	float ldmg =(random() + random() + random()) * 20;
	T_Damage(this.enemy, this, this, ldmg, DEATH_MONSTER_BAMBLER.m_id);
	if(this.spawnflags & MON_BAMBLER_ELMO)
		_sound(this, CH_VOICE, "bambler/elmo_smack.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "bambler/smack.wav", 1, ATTN_NORM);

	if(side)
	{
		fixedmakevectors(this.angles);
		SpawnMeatSpray(this, this.origin + v_forward*16, side * v_right);
	}
}

void bam_swingl1(entity this)
{
	monster_animate(this, anim_bam_swingl, 9, bam_swingl1, bam_run1);

	switch(this.walkframe + 1)
	{
		case 1: _sound(this, CH_VOICE, "bambler/melee2.wav", 1, ATTN_NORM); ai_charge(this, 5); break;
		case 2: ai_charge(this, 3); break;
		case 3: ai_charge(this, 7); break;
		case 4: ai_charge(this, 3); break;
		case 5: ai_charge(this, 7); break;
		case 6: ai_charge(this, 9); break;
		case 7: ai_charge(this, 5); bamClaw(this, 250); break;
		case 8: ai_charge(this, 4); break;
		case 9:
		{
			ai_charge(this, 8);
			if(random() < 0.5)
				setthink(this, bam_swingr1);
			break;
		}
	}
}

void bam_swingr1(entity this)
{
	monster_animate(this, anim_bam_swingr, 9, bam_swingr1, bam_run1);

	switch(this.walkframe + 1)
	{
		case 1: _sound(this, CH_VOICE, "bambler/melee1.wav", 1, ATTN_NORM); ai_charge(this, 1); break;
		case 2: ai_charge(this, 8); break;
		case 3: ai_charge(this, 14); break;
		case 4: ai_charge(this, 7); break;
		case 5: ai_charge(this, 3); break;
		case 6: ai_charge(this, 6); break;
		case 7: ai_charge(this, 6); bamClaw(this, -250); break;
		case 8: ai_charge(this, 3); break;
		case 9:
		{
			ai_charge(this, 10);
			if(random() < 0.5)
				setthink(this, bam_swingl1);
			break;
		}
	}
}

void bam_melee(entity this)
{
	float chance = random();
	if(chance > 0.6 || this.health >= this.max_health)
		bam_smash1(this);
	else if(chance > 0.3)
		bam_swingr1(this);
	else
		bam_swingl1(this);
}


//============================================================================

void bam_pain1(entity this)
{
	monster_animate(this, anim_bam_pain, 6, bam_pain1, bam_run1);
}

void bam_pain(entity this, entity attacker, float damage, int deathtype)
{
	if(this.health <= 0)
		return;		// allready dying, don't go into pain frame
	if(this.pain_finished > time)
		return;

	this.pain_finished = time; // prevent spam

	if(this.spawnflags & MON_BAMBLER_ELMO)
		_sound(this, CH_VOICE, "bambler/elmo_hurt.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "bambler/shurt2.wav", 1, ATTN_NORM);

	if(random()*400 > damage)
		return;		// didn't flinch

	this.pain_finished = time + 2;
		
	bam_pain1(this);
}


//============================================================================

void bam_death1(entity this)
{
	monster_animate(this, anim_bam_death, 11, bam_death1, CorpseThink);
}

void bam_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			_sound(this, CH_VOICE, "player/udeath.wav", 1, ATTN_NORM);
			ThrowGib(this, inflictor, "progs/h_bams.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib1.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib1.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib2.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
			ThrowGib(this, inflictor, "progs/gib3.mdl", this.health);
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

// regular death
	this.solid = SOLID_NOT;
	if(this.spawnflags & MON_BAMBLER_ELMO)
		_sound(this, CH_VOICE, "bambler/elmo_die.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_VOICE, "bambler/sdeath.wav", 1, ATTN_NORM);
	bam_death1(this);
}

/*QUAKED monster_bambler (1 0 0) (-32 -32 -24) (32 32 64) Ambush
*/
spawnfunc(monster_bambler) { monster_start(this, true, MON_BAMBLER); }
#endif // SVQC

#ifdef SVQC
METHOD(Bambler, mr_setup, bool(Bambler this, entity actor))
{
    TC(Bambler, this);

    precache_model("progs/h_bams.mdl");
	precache_sound("bambler/sdeath.wav");
	precache_sound("bambler/shurt2.wav");
	precache_sound("bambler/sidle.wav");
	precache_sound("bambler/ssight.wav");
	precache_sound("bambler/melee1.wav");
	precache_sound("bambler/melee2.wav");
	precache_sound("bambler/smack.wav");
	precache_sound("bambler/ssight.wav");

	if(autocvar_skill == 3 && random() <= 0.25)
		actor.spawnflags |= MON_BAMBLER_ELMO;

	if(actor.spawnflags & MON_BAMBLER_ELMO)
	{
		precache_model("progs/bambler_elmo.mdl");
		precache_sound("bambler/elmo_idle.wav");
		precache_sound("bambler/elmo_hurt.wav");
		precache_sound("bambler/elmo_die.wav");
		precache_sound("bambler/elmo_sight.wav");
		precache_sound("bambler/elmo_smack.wav");
		_setmodel(actor, "progs/bambler_elmo.mdl");
		setsize(actor, this.m_mins, this.m_maxs);
	}

    actor.health = 450;
    actor.gibhealth = -60;
    actor.th_stand = bam_stand1;
	actor.th_walk = bam_walk1;
	actor.th_run = bam_run1;
	actor.th_die = bam_die;
	actor.th_melee = bam_melee;
	actor.th_pain = bam_pain;

    return true;
}
METHOD(Bambler, mr_sight, bool(Bambler this, entity actor))
{
    TC(Bambler, this);

    if(actor.spawnflags & MON_BAMBLER_ELMO)
		_sound(actor, CH_VOICE, "bambler/elmo_sight.wav", 1, ATTN_NORM);
	else
		_sound(actor, CH_VOICE, "bambler/ssight.wav", 1, ATTN_NORM);

    return true;
}
#endif
