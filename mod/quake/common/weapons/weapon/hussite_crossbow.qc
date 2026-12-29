#include "hussite_crossbow.qh"

#ifdef SVQC
PRECACHE(HussiteCrossbow)
{
	precache_model("progs/v_crossbow_hrot.mdl");
	precache_model("progs/g_crossbow_hrot.mdl");

	precache_model("progs/arrow_static.mdl");

	precache_sound("hrot/crossbow.wav");

	precache_sound("hrot/pierce1.wav");
	precache_sound("hrot/pierce2.wav");
	precache_sound("hrot/pierce3.wav");
	precache_sound("hrot/pierce_impact.wav");
	precache_sound("hrot/stick.wav");
	precache_sound("hrot/stick_metal1.wav");
	precache_sound("hrot/stick_metal2.wav");
}

void FX_Rebar(vector org, vector dir, bool is_spark);
void RebarFade(entity this);

void ImpalerTouch_crossbow(entity this, entity toucher)
{
	if(toucher.solid == SOLID_TRIGGER)
		return;

	if(pointcontents(this.origin) == CONTENT_SKY)
	{
		delete(this);
		return;
	}
	
	if(toucher.takedamage)
	{
		float damage = 160;
		T_Damage(toucher, this, this.realowner, damage, this.projectiledeathtype);

		if((IS_MONSTER(toucher) && toucher.monsterdef != MON_VORE && !(toucher.monsterdef.spawnflags & MON_FLAG_METAL)) || IS_PLAYER(toucher))
		{
			ThrowGib(toucher, this, "progs/zom_gib.mdl", 20);
			ThrowGib(toucher, this, "progs/zom_gib.mdl", 20);

			FX_Rebar(this.origin, this.oldvelocity, false);
			particle(this.origin, this.oldvelocity * 0.1, 73, 80);
		}
		else
		{
			FX_Rebar(this.origin, '0 0 0', true);
			particle(this.origin, '0 0 4', 232, 30);
		}

		float chance = random();
		if(chance < 0.33)
			_sound(this, CH_SHOTS, "hrot/pierce1.wav", 1, ATTN_NORM);
		else if(chance < 0.66)
			_sound(this, CH_SHOTS, "hrot/pierce2.wav", 1, ATTN_NORM);
		else
			_sound(this, CH_SHOTS, "hrot/pierce3.wav", 1, ATTN_NORM);

		_sound(this, CH_SHOTS, "hrot/pierce_impact.wav", 1, ATTN_NORM);

		// doesn't go through doors
		if(toucher.solid != SOLID_BSP && toucher.classname != "door")
		{
			this.velocity = this.oldvelocity;
			setorigin(this, this.origin + normalize(this.velocity) * 0.1);
			return;
		}
	}

	_sound(this, CH_SHOTS, "hrot/stick.wav", 0.5, ATTN_NORM);

	if(random() < 0.5)
		_sound(this, CH_SHOTS, "hrot/stick_metal1.wav", 0.7, ATTN_NORM);
	else
		_sound(this, CH_SHOTS, "hrot/stick_metal2.wav", 0.7, ATTN_NORM);

	FX_Rebar(this.origin, this.oldvelocity, true);

	te_gunshot(this.origin);

	if(toucher.solid == SOLID_BSP && toucher.classname != "func_movewall")
	{
		entity rebar = spawn();
		set_movetype(rebar, MOVETYPE_NONE);
		rebar.solid = SOLID_NOT;
		rebar.owner = toucher;
		rebar.angles = this.angles;
		settouch(rebar, func_null);
		// change model so that smoke doesn't appear when stuck to moving brushes
		_setmodel(rebar, "progs/arrow_static.mdl");
		setsize(rebar, '0 0 0', '0 0 0');

		// move origin away from walls when stuck, helps prevent "void-lighting"
		setorigin(rebar, this.origin - 2 * normalize(this.velocity));
		if(toucher)
			attach_sameorigin(rebar, toucher, "");

		// set state 2 to rebars attached to non-world entities (for movement and validity checks)
		rebar.state = (toucher) ? 2 : 1;

		rebar.alpha = 1;
		setthink(rebar, RebarFade);
		rebar.nextthink = time + 10;
	}

	delete(this);
}

void ImpalerThink_Trail(entity this)
{
	this.nextthink = time;
	if(this.cnt < time)
	{
		RebarFade(this);
		return;
	}

	UNSET_ONGROUND(this);
	this.angles = vectoangles(this.velocity);
	this.oldvelocity = this.velocity;
}

entity launch_impaler_crossbow(entity this, vector org, vector dir, bool isquad, .entity weaponentity)
{
	entity newmis = spawn();
	newmis.flags = FL_PROJECTILE;
	newmis.projectiledeathtype = WEP_HUSSITE_CROSSBOW.m_id;
	newmis.clipgroup = this.clipgroup;
	newmis.owner = newmis.realowner = this;
	set_movetype(newmis, MOVETYPE_BOUNCEMISSILE);
	newmis.solid = SOLID_BBOX;
	newmis.classname = "impaler";
	newmis.gravity = 1;

	newmis.velocity = dir * 2000;
	newmis.angles = vectoangles(newmis.velocity);
	settouch(newmis, ImpalerTouch_crossbow);
	newmis.cnt = time + 6;
	newmis.nextthink = time;
	setthink(newmis, ImpalerThink_Trail);

	_setmodel(newmis, "progs/arrow_static.mdl");
	setsize(newmis, '0 0 0', '0 0 0');
	setorigin(newmis, org);

	IL_PUSH(g_projectiles, newmis);

	//CSQCProjectile(newmis, true, PROJECTILE_REBAR, true);

	return newmis;
}

void W_Fire_crossbow(entity actor, .entity weaponentity)
{
	_sound(actor, CH_WEAPON_SINGLE, "hrot/crossbow.wav", 1, ATTN_NORM);
		
	makevectors(actor.v_angle);
	
	actor.punchangle_x = -2 * autocvar_sv_quake_recoil;

	vector org = W_Shotorg(actor, weaponentity) + v_right * 8;
	vector dir = qc_aim_fromorg(actor, org, 2000);

	entity proj = launch_impaler_crossbow(actor, org, dir, false, weaponentity);
	proj.velocity = dir * 2000 + v_up * 150;
	proj.angles = vectoangles(proj.velocity);
}

void weaponanim_crossbow_loop(entity this)
{
	//entity actor = this.owner;
	//.entity weaponentity = this.weaponentity_fld;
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

	wep_set_anim(this, this.m_frame, weaponanim_crossbow_loop);
	this.weapon_nextthink = time + 0.05;
}

void weaponanim_crossbow(entity this)
{
	entity actor = this.owner;
	.entity weaponentity = this.weaponentity_fld;
	W_TakeAmmo(actor, IT_NAILS, 10);

	W_Fire_crossbow(actor, weaponentity);

	wep_set_anim(this, 11, weaponanim_crossbow_loop);
	this.weapon_nextthink = time + 0.02;
}

METHOD(HussiteCrossbow, wr_think, void(entity thiswep, entity actor, .entity weaponentity, int fire))
{
	if(fire & 1)
	if(!(time < ATTACK_FINISHED(actor, weaponentity)))
	if(thiswep.wr_checkammo1(thiswep, actor, weaponentity))
	{
		if(IS_PLAYER(actor))
			player_shot1(actor);
		weaponanim_crossbow(actor.(weaponentity));
		weapon_prepareattack(thiswep, actor, weaponentity, 1.2);
	}
}
METHOD(HussiteCrossbow, wr_checkammo1, bool(entity thiswep, entity actor, .entity weaponentity))
{
	float ammo_amount = actor.ammo_nails >= 10;
	return ammo_amount;
}
METHOD(HussiteCrossbow, wr_suicidemessage, Notification(entity thiswep))
{
    return WEAPON_THINKING_WITH_PORTALS;
}
METHOD(HussiteCrossbow, wr_killmessage, Notification(entity thiswep))
{
	return WEAPON_FRAG;
}
#endif
