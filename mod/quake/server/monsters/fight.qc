#include "fight.qh"

#include "ai.qh"
#include "../combat.qh"

/*

A monster is in fight mode if it thinks it can effectively attack its
enemy.

When it decides it can't attack, it goes into hunt mode.

*/


//=============================================================================

// on easy, returns a position slightly behind the target
// on normal, aims directly at the target
// hard and above leads shots
vector ai_shotlead(vector org, vector targorigin, vector targvelocity, float shotspeed)
{
	if(autocvar_skill == 0)
		return targorigin - targvelocity * 0.2;
	else if(autocvar_skill <= 1)
		return targorigin;
	// Try to add code here that predicts gravity effect here, no clue HOW to though ... well not yet atleast...
	// TODO: also make it an average? way too easy to trick shots!
	return targorigin + vec2(targvelocity) * (vlen(targorigin - org) / shotspeed);
}

/*
===========
CheckAttack

The player is in view, so decide to move or launch an attack
Returns false if movement should continue
============
*/
bool CheckAttack(entity this)
{
	if(this.enemy_range == RANGE_FAR)
		return false;

	if(time < this.attack_finished)
		return false;

	entity targ = this.enemy;
	
// see if any entities are in the way of the shot
	vector spot1 = this.origin + this.view_ofs;
	vector spot2 = targ.origin + targ.view_ofs;

	traceline(spot1, spot2, MOVE_NORMAL, this);

	bool driving_check = true;
#ifdef FUNC_VEHICLE
	driving_check = (trace_ent.owner.driving != targ);
#endif

	if(trace_ent != targ && driving_check && !this.charmed) // hipnotic
		return false;		// don't have a clear shot
			
	if(trace_inopen && trace_inwater)
		return false;			// sight line crossed contents

	// melee attack if in range, or wave arms randomly now and then if target is invisible
	if((this.enemy_range == RANGE_MELEE && z_overlap(this, this.enemy)) || (StatusEffects_active(STATUSEFFECT_Invisibility, this.enemy) && random() < 0.1))
	{	// melee attack
		if(this.th_melee)
		{
			this.th_melee(this);
			return true;
		}
	}

	if(!this.th_missile)
		return false;

	float chance;
	if(this.enemy_range == RANGE_MELEE)
	{
		chance = 0.9;
		//this.attack_finished = 0;
	}
	else if(this.enemy_range == RANGE_NEAR)
	{
		if(this.th_melee)
			chance = 0.2;
		else
			chance = 0.4;
	}
	else if(this.enemy_range == RANGE_MID)
	{
		if(this.th_melee)
			chance = 0.05;
		else
			chance = 0.1;
	}
	else
		chance = 0;

	if(this.th_missile && random() < chance)
	{
		this.th_missile(this);
		this.attack_finished = time + (2 * random());
		W_Parry_Trigger(this, 0.5);
		return true;
	}

	return false;
}

/*
=============
ai_face

Stay facing the enemy
=============
*/
void ai_face(entity this)
{
	if(!this.enemy)
		return;
	this.ideal_yaw = vectoyaw(this.enemy.origin - this.origin);
	changeyaw(this);
}

/*
=============
ai_charge

The monster is in a melee attack, so get as close as possible to .enemy
=============
*/

void ai_charge(entity this, float d)
{
	ai_face(this);	
	t_movetogoal(this, d);		// done in C code...
}

//----------------------------------------------------------------------
// ai_chargenoturn (generic)
//----------------------------------------------------------------------
void ai_chargenoturn(entity this, float dist)
{
	t_movetogoal(this, dist);
}

void ai_charge_side(entity this)
{
// aim to the left of the enemy for a flyby

	this.ideal_yaw = vectoyaw(this.enemy.origin - this.origin);
	changeyaw(this);

	fixedmakevectors(this.angles);
	vector dtemp = this.enemy.origin - 30 * v_right;
	float heading = vectoyaw(dtemp - this.origin);
	
	t_walkmove(this, heading, 20);
}

/*======================================================================
 ai_checkmelee
  Check if the monster (this) can attack enemy (target)
  and returns TRUE if the monster is within XYZ range
======================================================================*/
bool ai_checkmelee(entity this, float attackdist, float attackzaxis)
{
	// Setup default
	if(attackzaxis <= 0)
		attackzaxis = 48;
	
	// Calculate distance and z axis difference seperate
	vector spot1 = this.enemy.origin; //SUB_orgEnemyTarget();
	vector spot2 = this.origin;
	float zdiff = fabs(spot1.z - spot2.z);
	spot1.z = spot2.z = 0;				// Flatten Z axis before vector length

	// Is the enemy too far away and the zaxis is wrong (too low/high)
	return (vdist(spot1 - spot2, <=, attackdist) && zdiff <= 48);
}

/*
=============
ai_melee

=============
*/
void ai_melee(entity this, int deathtype, int melee_range, bool check_parry)
{
	if(!this.enemy)
		return;		// removed before stroke

	if(!ai_checkmelee(this, melee_range, false))
		return; // Too far away

	if(check_parry && W_Parry(this, this.enemy))
		return;

	float ldmg = (random() + random() + random()) * 3;
	T_Damage(this.enemy, this, this, ldmg, deathtype);
}

void ai_melee_side(entity this, int deathtype, int melee_range, bool check_parry)
{
	if(!this.enemy)
		return;		// removed before stroke

	ai_charge_side(this);

	if(!ai_checkmelee(this, melee_range, false))
		return; // Too far away
	if(!CanDamage(this.enemy, this))
		return;
	float ldmg = (random() + random() + random()) * 3;
	T_Damage(this.enemy, this, this, ldmg, deathtype);
}

/*======================================================================
 ai_meleesmash (generic)
 - large smashing damage overhead attack, usually a single strike
   really assuming the monster is stationary while attacking
 returns true if the target was hit, for contact damage
======================================================================*/
bool ai_meleesmash(entity this, int deathtype, float melee_range, float dmg_multiplier)
{
	if(!this.enemy)
		return false; // removed before stroke
	ai_damagebreakable(this, 3 * dmg_multiplier); // Damage any breakables
	// Is the enemy too far away, ++ extra Z height
	if(!ai_checkmelee(this, melee_range, true))
		return false;

	// Can the target bleed? - no blood/damage, quick exit
	// This candamage test not in origina id code (sync'd to melee_side)
	if(!CanDamage(this.enemy, this))
		return false;

	// This function is designed for monsters attacking players or infighting
	// If this is infighting do more damage as it will look more impressive
	// Also if this damage is enough to kill in a single blow, gib for effect
	if(IS_MONSTER(this.enemy))
		dmg_multiplier *= 2;

	// 1-9 damage
	float ldmg = (random() + random() + random()) * dmg_multiplier;
	if(ldmg < 1)
		ldmg = 1;
	if(this.enemy.health < ldmg)
		ldmg *= 3;
	T_Damage(this.enemy, this, this, ldmg, deathtype);

	// Lots of blood and gore
	fixedmakevectors(this.angles);
	SpawnMeatSpray(this, this.origin + v_forward * (crandom() * 100), v_right * (crandom() * 100));
	SpawnMeatSpray(this, this.origin + v_forward * (crandom() * 100), v_right * (crandom() * 100));

	return true;
}
