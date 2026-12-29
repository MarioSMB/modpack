#include "hand_cannon.qh"

#ifdef SVQC
PRECACHE(HandCannon)
{
	precache_model("progs/g_handcannon.mdl");
	precache_model("progs/v_handcannon.mdl");

	precache_sound("hrot/rocket.wav");
	precache_sound("hrot/rocket_fire1.wav");
	precache_sound("hrot/rocket_fire2.wav");
	precache_sound("hrot/rocket_fire3.wav");
	precache_sound("hrot/rocket_fire4.wav");
}

void T_HROT_GrenadeExplode(entity this, entity directhitentity)
{
	if(directhitentity.takedamage)
		T_Damage(directhitentity, this, this.owner, 140, this.projectiledeathtype);
	T_RadiusDamage(this, this.owner, 140, this.projectiledeathtype, directhitentity);

	Send_Effect(EFFECT_EXPLOSION, this.origin, '0 0 0', 1);
	sound(this, CH_WEAPON_SINGLE, SND_ROCKET_EXPLOSION_HROT, 1, ATTN_NORM);

	this.origin = this.origin - 8*normalize(this.velocity);
	
	BecomeExplosion(this);
}

void T_HROT_GrenadeExplode_think(entity this)
{
	T_HROT_GrenadeExplode(this, this.enemy);	
}

void T_HROT_GrenadeTouch(entity this, entity toucher)
{
	if(toucher == this.owner)
		return; // don't explode on owner
	if(toucher.solid == SOLID_TRIGGER)
		return;

	if(pointcontents(this.origin) == CONTENT_SKY)
	{
		delete(this);
		return;
	}

	// explodes on contact with anything
	this.enemy = toucher;
	setthink(this, T_HROT_GrenadeExplode_think);
	this.nextthink = time;
	settouch(this, func_null);
}

void weaponanim_cannon_loop(entity this)
{
	if(intermission_running)
		return;
			
	if(this.m_frame >= 50)
	{
		this.m_frame = 10;
		w_ready(this);
		return;
	}
	else
		this.m_frame++;

	wep_set_anim(this, this.m_frame, weaponanim_cannon_loop);
	
	if(this.m_frame <= 13)
		this.weapon_nextthink = time + 0.025;
	else
		this.weapon_nextthink = time + 0.05;	
}

void W_Fire_HROT_handcannon(entity actor, .entity weaponentity)
{
	entity this = actor.(weaponentity);

	W_TakeAmmo(actor, IT_ROCKETS, 1);
	
	_sound(actor, CH_WEAPON_A, "hrot/rocket.wav", 1, ATTN_NORM);
	
	float r = random();
	if(r < 0.25)
		_sound(actor, CH_WEAPON_SINGLE, "hrot/rocket_fire1.wav", 1, ATTN_NORM);
	else if (r < 0.5)
		_sound(actor, CH_WEAPON_SINGLE, "hrot/rocket_fire2.wav", 1, ATTN_NORM);
	else if (r < 0.75)
		_sound(actor, CH_WEAPON_SINGLE, "hrot/rocket_fire3.wav", 1, ATTN_NORM);
	else
		_sound(actor, CH_WEAPON_SINGLE, "hrot/rocket_fire4.wav", 1, ATTN_NORM);
	
	makevectors(actor.v_angle);

	vector org = W_Shotorg(actor, weaponentity) + v_right * 6;

	entity missile = new(grenade);
	missile.flags = FL_PROJECTILE;
	missile.owner = actor;
	missile.realowner = actor;
	set_movetype(missile, MOVETYPE_BOUNCE);
	missile.solid = SOLID_BBOX;
	missile.projectiledeathtype = WEP_HAND_CANNON.m_id;
	missile.clipgroup = actor.clipgroup;
	setorigin(missile, org);
	setsize(missile, '0 0 0', '0 0 0');

	if(actor.v_angle_x)
		missile.velocity = v_forward*1200 + v_up * 200 + crandom()*v_right*10 + crandom()*v_up*10;
	else
	{
		missile.velocity = qc_aim_fromorg(actor, org, 1200);
		missile.velocity = missile.velocity * 1200;
		missile.velocity_z = 200;
	}
	
	settouch(missile, T_HROT_GrenadeTouch);
	setthink(missile, T_HROT_GrenadeExplode_think);
	missile.nextthink = time + 1.2;

	IL_PUSH(g_projectiles, missile);

	CSQCProjectile(missile, true, PROJECTILE_GRENADE_HROT, true);

	actor.punchangle_x = -3 * autocvar_sv_quake_recoil;	
	actor.effects |= EF_MUZZLEFLASH;

	wep_set_anim(this, 11, weaponanim_cannon_loop);
	this.weapon_nextthink = time + 0.025;
}

METHOD(HandCannon, wr_think, void(entity thiswep, entity actor, .entity weaponentity, int fire))
{
	if(fire & 1)
	if(!(time < ATTACK_FINISHED(actor, weaponentity)))
	if(thiswep.wr_checkammo1(thiswep, actor, weaponentity))
	{
		if(IS_PLAYER(actor))
			player_rocket1(actor);
		W_Fire_HROT_handcannon(actor, weaponentity);
		weapon_prepareattack(thiswep, actor, weaponentity, 1);
	}
}
METHOD(HandCannon, wr_checkammo1, bool(entity thiswep, entity actor, .entity weaponentity))
{
	float ammo_amount = actor.ammo_rockets >= 1;
	return ammo_amount;
}
METHOD(HandCannon, wr_suicidemessage, Notification(entity thiswep))
{
    return WEAPON_THINKING_WITH_PORTALS;
}
METHOD(HandCannon, wr_killmessage, Notification(entity thiswep))
{
	return WEAPON_FRAG;
}
#endif
