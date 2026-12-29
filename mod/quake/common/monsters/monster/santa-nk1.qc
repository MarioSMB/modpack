#include "santa-nk1.qh"

const int anim_santank1_stand = 0;
const int anim_santank1_walk = 18;
const int anim_santank1_attacka = 36;
const int anim_santank1_attackb = 61;
const int anim_santank1_attackc = 86;
const int anim_santank1_death = 104;

#ifdef SVQC
void santank1_run1(entity this);

void santank1_stand1(entity this)
{
	monster_animate(this, anim_santank1_stand, 18, santank1_stand1, santank1_stand1);

	ai_stand(this);
}

void santank1_walk1(entity this)
{
	monster_animate(this, anim_santank1_walk, 18, santank1_walk1, santank1_walk1);

	ai_walk(this, 4);
}

vector tuba_calc_arc_grav(vector org, vector tgt, float ht, float grav); // copy-pasta
vector santank1_calc_velocity(entity actor, vector org, vector targ_org)
{
	//vector oldvel = normalize(actor.enemy.origin - org) * 500 + v_up * 500;

	vector tpos1 = targ_org;
	vector v = org;

	traceline(v, v + '0 0 1' * 65535, MOVE_WORLDONLY, actor);
	float h1 = 0.75 * vlen(v - trace_endpos);

	traceline(v, tpos1 + '0 0 1' * 65535, MOVE_WORLDONLY, actor);
	float h2 = 0.75 * vlen(tpos1 - v);

	return tuba_calc_arc_grav(v, tpos1, ((h1 < h2) ? h1 : h2), autocvar_sv_gravity * 0.3);
}

void santank1_festive_bomb(entity this)
{
	_sound(this, CH_WEAPON_A, "santa-nk1/festive_bomb_fire.wav", 1, ATTN_BOSS);

	entity targ = this.enemy;
	vector org = CENTER_OR_VIEWOFS(this);
	vector targ_org = CENTER_OR_VIEWOFS(targ);

	int maxflames = 3; // per fire frame
	for(int j = 0; j < maxflames; ++j)
	{
		vector spread = vec2(randomvec() * 255);

		entity newmis = launch_spike(this, org, '0 0 0');
		newmis.projectiledeathtype = DEATH_MONSTER_SANTANK1.m_id;
		newmis.dmg = 50;
		newmis.classname = "festive_bomb";
		settouch(newmis, T_MissileTouch);
		setsize(newmis, '0 0 0', '0 0 0');
		setthink(newmis, SUB_Remove);
		newmis.nextthink = time + 7;
		//newmis.count = time + 7;
		newmis.gravity = 0.3;
		set_movetype(newmis, MOVETYPE_TOSS);
		newmis.angles = '0 0 0';
		newmis.avelocity = '0 0 0';
		//newmis.angles_y = random() * 180;
		newmis.noise = "destroyer/explode.wav";

		newmis.velocity = santank1_calc_velocity(this, org, targ_org + spread);

		CSQCProjectile(newmis, true, PROJECTILE_FESTIVE_BOMB, true);
	}	
}

void santank1_atkc1(entity this)
{
	monster_animate(this, anim_santank1_attackc, 18, santank1_atkc1, santank1_run1);

	switch(this.walkframe + 1)
	{
		case 2:
		case 7:
		case 10:
		case 14:
		{
			santank1_festive_bomb(this);
			break;
		}
	}
}

void santank1_minigun_fire(entity this)
{
	_sound(this, CH_WEAPON_A, "weapons/minishark_fire.wav", 1, ATTN_BOSS);

	makevectors(this.angles);
	entity targ = this.enemy;

	for(int j = 0; j < 2; ++j)
	{
		int dir_offset = (j == 0) ? -1 : 1;
		dir_offset *= 48;

		Projectile ptype = PROJECTILE_SANTANK_BULLET;
		vector org = CENTER_OR_VIEWOFS(this) + v_right * dir_offset;
		vector targ_org = ai_shotlead(org, targ.origin, targ.velocity, ptype.m_speed);
		vector dir = normalize(targ_org - org);

		Projectile_Create(ptype, this, org, dir, DEATH_MONSTER_SANTANK1.m_id);
	}
}

void santank1_run1(entity this);

void santank1_atkd1(entity this)
{
	monster_animate(this, anim_santank1_attackb, 25, santank1_atkd1, santank1_run1);

	ai_face(this);
	santank1_minigun_fire(this);
}

void santank1_attack_check(entity this)
{
	float height_diff = 300;
	if(time >= this.attack_finished && (this.origin_z + height_diff) >= this.enemy.origin_z && (this.origin_z - height_diff) <= this.enemy.origin_z && random() < 0.16)
	{
		this.attack_finished = time + 2 + (random() * 2);
		santank1_atkd1(this);
		return;
	}
	if(time >= this.attack_finished && random() < 0.3)
	{
		this.attack_finished = time + 2 + (random() * 2);
		ai_face(this);
		santank1_atkc1(this);
		return;
	}
}

void santank1_run1(entity this)
{
	monster_animate(this, anim_santank1_walk, 18, santank1_run1, santank1_run1);

	switch(this.walkframe + 1)
	{
		case 1:
		case 9:
		{
			santank1_attack_check(this);
			break;
		}
	}

	ai_run(this, 16);
}

void santank1_pain(entity this, entity attacker, float damage, int deathtype)
{
	spamsound(this, CH_VOICE, SND_MECHBOSS_HIT, 1, ATTN_NORM);
}

void gib_santank1(entity this)
{
	Send_Effect(EFFECT_EXPLOSION_BIG, CENTER_OR_VIEWOFS(this), '0 0 0', 1);
	_sound(this, CH_VOICE, "destroyer/explode.wav", 1, ATTN_BOSS);
}

void santank1_die(entity this, entity inflictor, entity attacker, int deathtype)
{
	int killed_type = Death_SpecialType(this, inflictor, attacker, deathtype);
	switch(killed_type)
	{
		case KILLED_NORMAL: break; // normal death
		case KILLED_GIBBED:
		{
			gib_santank1(this);
			// fall through to special handling
		}
		default: Death_SpecialHandle(this, attacker, killed_type); return;
	}

	gib_santank1(this);
	delete(this);
}

spawnfunc(monster_santank1) { monster_start(this, true, MON_SANTANK1); }
#endif // SVQC

#ifdef SVQC
METHOD(SantaNK1, mr_setup, bool(SantaNK1 this, entity actor))
{
	TC(SantaNK1, this);

	precache_sound("destroyer/explode.wav");
	precache_sound("santa-nk1/festive_bomb_fire.wav");
	precache_sound("weapons/minishark_fire.wav");
	precache_sound("santa-nk1/sight.wav");

	actor.health = 3000;
	actor.th_stand = santank1_stand1;
	actor.th_walk = santank1_walk1;
	actor.th_run = santank1_run1;
	actor.th_pain = santank1_pain;
	actor.th_die = santank1_die;

	return true;
}
METHOD(SantaNK1, mr_sight, bool(SantaNK1 this, entity actor))
{
	TC(SantaNK1, this);

	_sound(actor, CH_VOICE, "santa-nk1/sight.wav", 1, ATTN_BOSS);

	return true;
}
#endif
