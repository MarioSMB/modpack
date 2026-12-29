#include "sickle.qh"

#include "../../monsters/_mod.qh"

#ifdef SVQC
PRECACHE(Sickle)
{
	precache_model("progs/v_sickle.mdl");
	precache_model("progs/g_sickle.mdl");

	precache_model("progs/fx/s_blood_128x.spr");
	precache_model("progs/fx/s_blood_96x.spr");
	precache_model("progs/fx/s_blood_64x.spr");
	precache_model("progs/fx/s_blood_32x.spr");
	precache_model("progs/fx/null.mdl");

	precache_sound("hrot/goldsickle_tink.wav");
	precache_sound("hrot/sickle_tink.wav");
	precache_sound("weapons/axhit1.wav");
	precache_sound("weapons/axhit2.wav");
	precache_sound("hrot/sickle_swipe.wav");
}

bool has_goldsickle(entity this) { return (STAT(ITEMS, this) & IT_GOLDSICKLE); }

void x_blood_11(entity this);
void GibBloodBath_origin(float bsize, vector org)
{
	entity blood = spawn();
	blood.classname = "blood";
	setorigin(blood, org);
	setthink(blood, x_blood_11);
	blood.nextthink = time;

	switch(bsize)
	{
		case 4: _setmodel(blood, "progs/fx/s_blood_128x.spr"); break;
		case 3: _setmodel(blood, "progs/fx/s_blood_96x.spr"); break;
		case 2: _setmodel(blood, "progs/fx/s_blood_64x.spr"); break;
		case 1: _setmodel(blood, "progs/fx/s_blood_32x.spr"); break;
		default: _setmodel(blood, "progs/fx/null.mdl"); break;
	}

	setsize(blood, '0 0 0', '0 0 0');
}

void play_sickle_hit_sound(entity actor)
{
	if(has_goldsickle(actor))
		_sound(actor, CH_SHOTS, "hrot/goldsickle_tink.wav", 1, ATTN_NORM);
	else
		_sound(actor, CH_SHOTS, "hrot/sickle_tink.wav", 1, ATTN_NORM);
}

void W_SickleHitSound(entity actor)
{
	if(random() < 0.5)
		_sound(actor, CH_SHOTS, "weapons/axhit1.wav", 1, ATTN_NORM);
	else
		_sound(actor, CH_SHOTS, "weapons/axhit2.wav", 1, ATTN_NORM);
}

// TODO: just port their whole FX thing?
void FX_Wrench(vector org, vector dir, bool is_spark);

void hit_HROT_sickle(entity actor, entity hitent, vector org, vector dir)
{	
	if(hitent.takedamage) 
	{		
		hitent.axhitme = true;
		
		makevectors(actor.v_angle);
		actor.punchangle_x = -1;	

		float damage = 10;
		if(has_goldsickle(actor))
			damage = 20;

		T_Damage(hitent, actor, actor, damage, WEP_SICKLE.m_id);

		// ignore doors, buttons, or shootable triggers
		//if ((targ.solid == SOLID_BBOX || targ.solid == SOLID_SLIDEBOX) && targ.move_movetype && targ.move_movetype != MOVETYPE_PUSH)
					
		//johnfitz -- make clank sound when hitting brushmodels
		if(hitent.move_movetype == MOVETYPE_PUSH || hitent.move_movetype == MOVETYPE_NONE || hitent.solid == SOLID_BSP)
		{
			//FX_Impact(FX_SPARK_ORANGE, SFX_METAL, org, 0);
			FX_Wrench(org, dir, false);
			
			if(has_goldsickle(actor))
				particle(org, '0 0 4', 232, 10);
			else
				particle(org, '0 0 2', 232, 5);
			
			play_sickle_hit_sound(actor);
		}
		else if(IS_MONSTER(hitent) || IS_PLAYER(hitent))
		{	
			W_SickleHitSound(actor);

			if((trace_ent.move_movetype == MOVETYPE_STEP || trace_ent.move_movetype == MOVETYPE_WALK)
					&& trace_ent.maxs_x <= 128 && !(trace_ent.monsterdef.spawnflags & MONSTER_TYPE_BOSS))
			{
				vector toss = vec2(v_forward);
				
				toss = normalize(toss) * 100;
				
				toss.z = 50;
				actor.punchangle_x = -2;
								
				trace_ent.origin_z = trace_ent.origin_z + 1;
				trace_ent.velocity = toss;
				UNSET_ONGROUND(trace_ent);
			}		
		
			if(IS_MONSTER(hitent) && (hitent.monsterdef == MON_VORE))
			{
				//FX_Impact(FX_SPARK_ORANGE, SFX_METAL, org, 0);
				FX_Wrench(org, dir, true);
				
				if(has_goldsickle(actor))
					particle(org, '0 0 4', 232, 10);
				else
					particle(org, '0 0 2', 232, 5);
				
				play_sickle_hit_sound(actor);
			}
			else
			{
				//FX_Impact(FX_BLOOD, SFX_MEAT, org, 0);	//sound (actor, CHAN_WEAPON, "zombie/z_hit.wav", 1, ATTN_IDLE);
				FX_Wrench(org, dir, false);
				
				GibBloodBath_origin(1, org);	// sprite pixel blood looks bad up close...

				if(has_goldsickle(actor))
					particle(org, dir*0.1, 73, 60*2);
					//ImpactSpawn(org, dir, 60);
				else
					particle(org, dir*0.1, 73, 30*2);
					//ImpactSpawn(org, dir, 30);	
				
				//W_SickleHitSound(actor);
			}
		}
			
		if(StatusEffects_active(STATUSEFFECT_Quad, actor)) // knockback with quad
		{
			if((trace_ent.move_movetype == MOVETYPE_STEP || trace_ent.move_movetype == MOVETYPE_WALK)
				&& trace_ent.maxs_x <= 128 && !(trace_ent.monsterdef.spawnflags & MONSTER_TYPE_BOSS))
			{
				vector toss = vec2(v_forward);

				toss = normalize(toss) * 100;
				
				toss.z = 200;
				actor.punchangle_x = -4;
							
				trace_ent.origin_z = trace_ent.origin_z + 1;
				trace_ent.velocity = toss;
				UNSET_ONGROUND(trace_ent);
			}
		}
	}
	else	// hit wall
	{
		play_sickle_hit_sound(actor);
			
		//FX_Impact(FX_SPARK, 0, org, 0);
		FX_Wrench(org, dir, true);
		te_gunshot(org);
	}
}

void W_Fire_HROT_sickle(entity this, .entity weaponentity)
{
	entity hitent1 = NULL, hitent2 = NULL;
	vector hitpos1 = '0 0 0', hitpos2 = '0 0 0';
	float shortest_hit1 = 1000;
	float shortest_hit2 = 1000;
	int oldsolid = this.dphitcontentsmask;
	this.dphitcontentsmask = DPCONTENTS_SOLID | DPCONTENTS_BODY | DPCONTENTS_CORPSE;

	float rscale = 1;
	if(this.m_champion && this.m_champion.qcc_meleerange)
		rscale *= this.m_champion.qcc_meleerange;

	makevectors(this.v_angle);
	vector source = this.origin + this.view_ofs - v_up*6;

#define X(s) ((s) * rscale)

	traceline (source, source + v_forward * X(50) - v_right * X(40), false, this);
	if(trace_fraction < 1)
	{
		shortest_hit1 = vlen(trace_endpos - source);
		hitent1 = trace_ent;
		hitpos1 = trace_endpos;
 	}

	traceline(source, source + v_forward * X(60) - v_right * X(20), false, this);
	if(trace_fraction < 1)
	{
		if(trace_ent == hitent1 && vdist(trace_endpos - source, <, shortest_hit1))
		{
			shortest_hit1 = vlen(trace_endpos - source);
			hitent1 = trace_ent;
			hitpos1 = trace_endpos;
		}
		if(trace_ent != hitent1 && vdist(trace_endpos - source, <, shortest_hit2))
		{
			shortest_hit2 = vlen(trace_endpos - source);
			hitent2 = trace_ent;
			hitpos2 = trace_endpos;
		}
	}

	traceline (source, source + v_forward * X(70), false, this);
	if(trace_fraction < 1)
	{
		if(trace_ent == hitent1 && vdist(trace_endpos - source, <, shortest_hit1))
		{
			shortest_hit1 = vlen(trace_endpos - source);
			hitent1 = trace_ent;
			hitpos1 = trace_endpos;
		}
		if(trace_ent != hitent1 && vdist(trace_endpos - source, <, shortest_hit2))
		{
			shortest_hit2 = vlen(trace_endpos - source);
			hitent2 = trace_ent;
			hitpos2 = trace_endpos;
		}
	}

	traceline (source, source + v_forward * X(60) + v_right * X(20), false, this);
	if(trace_fraction < 1)
	{
		if(trace_ent == hitent1 && vdist(trace_endpos - source, <, shortest_hit1))
		{
			shortest_hit1 = vlen(trace_endpos - source);
			hitent1 = trace_ent;
			hitpos1 = trace_endpos;
		}
		if(trace_ent != hitent1 && vdist(trace_endpos - source, <, shortest_hit2))
		{
			shortest_hit2 = vlen(trace_endpos - source);
			hitent2 = trace_ent;
			hitpos2 = trace_endpos;
		}
	}

	traceline (source, source + v_forward * X(50) + v_right * X(40), false, this);
	if(trace_fraction < 1)
	{
		if(trace_ent == hitent1 && vdist(trace_endpos - source, <, shortest_hit1))
		{
			shortest_hit1 = vlen(trace_endpos - source);
			hitent1 = trace_ent;
			hitpos1 = trace_endpos;
		}
		if(trace_ent != hitent1 && vdist(trace_endpos - source, <, shortest_hit2))
		{
			shortest_hit2 = vlen(trace_endpos - source);
			hitent2 = trace_ent;
			hitpos2 = trace_endpos;
		}
	}

#undef X

	this.dphitcontentsmask = oldsolid;

	if(shortest_hit1 == 1000 && shortest_hit2 == 1000)
		return;

	this.show_hostile = time + 1; 		// hit something, so alert monsters
	
	vector dir = v_right * 20 - v_up*5; 	// direction for blood particles

	if(shortest_hit1 < 1000)
		hit_HROT_sickle(this, hitent1, hitpos1 - v_forward*4, dir);
	if(shortest_hit2 < 1000 && hitent1 != hitent2)
		hit_HROT_sickle(this, hitent2, hitpos2 - v_forward*4, dir);
}

void weaponanim_sickle_loop(entity this)
{
	entity actor = this.owner;
	.entity weaponentity = this.weaponentity_fld;
	if(intermission_running)
		return;
		
	if(this.m_frame == 13)
		W_Fire_HROT_sickle(actor, weaponentity);
	
	if(this.m_frame >= 30)
	{
		this.m_frame = 10;
		w_ready(this);
		return;
	}
	else
		this.m_frame++;

	wep_set_anim(this, this.m_frame, weaponanim_sickle_loop);
	
	if(this.m_frame <= 20)
	{
		if(has_goldsickle(actor))
			this.weapon_nextthink = time + 0.04;
		else
			this.weapon_nextthink = time + 0.02;
	}
	else
		this.weapon_nextthink = time + 0.05;
}

void player_axe1(entity this);
void W_Fire_HROT_sickle_swing(entity thiswep, entity actor, .entity weaponentity)
{
	_sound(actor, CH_WEAPON_A, "hrot/sickle_swipe.wav", 1, ATTN_NORM);

	if(IS_PLAYER(actor))
		player_axe1(actor);

	entity this = actor.(weaponentity);

	wep_set_anim(this, 11, weaponanim_sickle_loop);
	this.weapon_nextthink = time + 0.02;
}

METHOD(Sickle, wr_think, void(entity thiswep, entity actor, .entity weaponentity, int fire))
{
	if(fire & 1)
	if(!(time < ATTACK_FINISHED(actor, weaponentity)))
	//if(thiswep.wr_checkammo1(thiswep, actor, weaponentity))
	{
		float aspeed = 1;
		if(actor.m_champion && actor.m_champion.qcc_meleespeed)
			aspeed *= actor.m_champion.qcc_meleespeed;

		W_Fire_HROT_sickle_swing(thiswep, actor, weaponentity);

		weapon_prepareattack(thiswep, actor, weaponentity, 0.2 * aspeed);
	}
}
METHOD(Sickle, wr_checkammo1, bool(entity thiswep, entity actor, .entity weaponentity))
{
	// does not use ammo
	return true;
}
METHOD(Sickle, wr_suicidemessage, Notification(entity thiswep))
{
    return WEAPON_THINKING_WITH_PORTALS;
}
METHOD(Sickle, wr_killmessage, Notification(entity thiswep))
{
	return WEAPON_FRAG;
}
#endif

#ifdef CSQC
PRECACHE(Sickle)
{
	if(IsHROTMap())
		precache_model("progs/v_goldsickle.mdl");
}

METHOD(Sickle, wr_viewmodel, string(entity this, entity wep))
{
	if(STAT(ITEMS) & IT_GOLDSICKLE)
		return "goldsickle";
	return this.mdl;
}
#endif