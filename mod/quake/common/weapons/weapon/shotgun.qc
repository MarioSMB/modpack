#include "shotgun.qh"

#ifdef SVQC
PRECACHE(Shotgun)
{
	if(IsHROTMap())
	{
		WEP_SHOTGUN.spawnflags |= WEP_FLAG_NODUAL | WEP_FLAG_TWOHANDED;
		precache_sound("hrot/shotgun.wav");
	}
}

void W_FireShotgun(entity this, .entity weaponentity)
{
	if(IsHROTMap())
		_sound(this, CH_WEAPON_SINGLE, "hrot/shotgun.wav", 1, ATTN_NORM);
	else
		_sound(this, CH_WEAPON_SINGLE, "weapons/guncock.wav", 1, ATTN_NORM);

	this.punchangle_x = -2 * autocvar_sv_quake_recoil;

	W_TakeAmmo(this, IT_SHELLS, 1);
	vector org = W_Shotorg(this, weaponentity);
	if(IsHROTMap())
		org = org + v_right * 6;
	vector dir = qc_aim_fromorg(this, org, 2000);

	int shots = 6;
	float damage = 4;
	if(IsHROTMap())
	{
		shots = 4;
		damage = 10;
	}

	FireBullets(this, shots, damage, org, dir, '0.04 0.04 0', WEP_SHOTGUN.m_id);
}

void weaponanim_shotgun_hrot_loop(entity this)
{
	//entity actor = this.owner;
	//.entity weaponentity = this.weaponentity_fld;
	if(intermission_running)
		return;
		
	//if(this.m_frame == 17)
		//Eject_CasingShell();
	
	if(this.m_frame >= 30)
	{
		this.m_frame = 10;
		w_ready(this);
		return;
	}
	else
		this.m_frame++;

	wep_set_anim(this, this.m_frame, weaponanim_shotgun_hrot_loop);
	this.weapon_nextthink = time + 0.05;
}

void weaponanim_shotgun_hrot(entity this)
{
	//entity actor = this.owner;
	//.entity weaponentity = this.weaponentity_fld;

	wep_set_anim(this, 11, weaponanim_shotgun_hrot_loop);
	this.weapon_nextthink = time + 0.02;
}

METHOD(Shotgun, wr_think, void(entity thiswep, entity actor, .entity weaponentity, int fire))
{
	if(fire & 1)
	if(!(time < ATTACK_FINISHED(actor, weaponentity)))
	if(thiswep.wr_checkammo1(thiswep, actor, weaponentity))
	{
		if(IS_PLAYER(actor))
			player_shot1(actor);
		if(IsHROTMap())
			weaponanim_shotgun_hrot(actor.(weaponentity));
		else
			wep_generic_shot1(actor.(weaponentity));
		W_FireShotgun(actor, weaponentity);
		float atime = 0.5;
		if(IsHROTMap())
			atime = 0.7;
		weapon_prepareattack(thiswep, actor, weaponentity, atime);
	}
}
METHOD(Shotgun, wr_checkammo1, bool(entity thiswep, entity actor, .entity weaponentity))
{
	float ammo_amount = actor.ammo_shells >= 1;
	return ammo_amount;
}
METHOD(Shotgun, wr_suicidemessage, Notification(entity thiswep))
{
    return WEAPON_THINKING_WITH_PORTALS;
}
METHOD(Shotgun, wr_killmessage, Notification(entity thiswep))
{
	return WEAPON_FRAG;
}
#endif

#ifdef CSQC
PRECACHE(Shotgun)
{
	if(IsHROTMap())
	{
		WEP_SHOTGUN.m_delta = 0.05;
		precache_model("progs/v_shotgun_hrot.mdl");
	}
}

METHOD(Shotgun, wr_viewmodel, string(entity this, entity wep))
{
	if(IsHROTMap())
		return "shotgun_hrot";
	return this.mdl;
}
#endif
