#include "landmine.qh"

#ifdef SVQC
PRECACHE(LandMine)
{
	precache_model("progs/g_mine.mdl");
	precache_model("progs/v_mine.mdl");

	precache_model("progs/landmine.mdl");
	precache_model("progs/fx/radius_active_80.mdl");
	precache_model("progs/fx/radius_80.mdl");

	precache_sound("hrot/sickle_swipe.wav");
	precache_sound("hrot/landmine_beep.wav");
	precache_sound("hrot/landmine_land.wav");
	precache_sound("misc/h2ohit1.wav");
}

void anim_radius(entity this)
{	
	this.alpha -= 0.05;
	
	if(this.alpha <= 0)
	{
		delete(this);
		return;
	}
	setthink(this, anim_radius);
	this.nextthink = time + 0.025;
}

void FX_Radius(vector radius_org, bool isactive)
{
	entity fx = spawn();
	set_movetype(fx, MOVETYPE_NONE);
	fx.solid = SOLID_NOT;
	fx.classname = "impact";
		
	fx.angles = vectoangles('0 90 0');	
	fx.nextthink = time;	
	
	setthink(fx, anim_radius);
	
	if(isactive)
	{
		_setmodel(fx, "progs/fx/radius_active_80.mdl");
		fx.alpha = 0.8;
	}
	else
	{
		_setmodel(fx, "progs/fx/radius_80.mdl");
		fx.alpha = 0.4;
	}
	
	setorigin(fx, radius_org);
	setsize(fx, '0 0 0', '0 0 0');
}

void T_TossLandMineExplode(entity this)
{
	if(this.enemy && this.enemy.takedamage)
		T_Damage(this.enemy, this, this.owner, 120, this.projectiledeathtype);

	T_RadiusDamage(this, this.owner, 120, this.projectiledeathtype, this.enemy);
	
	te_explosion(this.origin);
	BecomeExplosion(this);
}

void ProximityTossLandMineExplode(entity this, entity inflictor, entity attacker, int deathtype)
{
	this.enemy = NULL; // don't want it to directly hit them
	setthink(this, T_TossLandMineExplode);
	this.nextthink = time;
	settouch(this, func_null);
}

void ProximityTossLandMineCheck(entity this)
{
	if(time > this.delay || this.realowner.NumTossLandMine > 10)
	{
		ProximityTossLandMineExplode(this, NULL, NULL, 0);
		return;
	}

	bool blowup = false;
	FOREACH_ENTITY_RADIUS(this.origin, 80, it != this && it.health > 0 && it != this.owner && (IS_PLAYER(it) || IS_MONSTER(it)) && Damage_ValidTarget(it, this),
	{
		if(it.clipgroup && it.clipgroup == this.clipgroup)
			continue;
		if(StatusEffects_active(STATUSEFFECT_Invisibility, it))
			continue;

		FX_Radius(this.origin, true);
		blowup = true;

		traceline(this.origin, it.origin, true, this);
		if(trace_fraction != 1.0)
			blowup = false;

		if(blowup)
			break; // handle it outside the loop
	});

	if(blowup)
	{
		_sound(this, CH_SHOTS, "hrot/landmine_beep.wav", 1, ATTN_NORM);
		ProximityTossLandMineExplode(this, NULL, NULL, 0);
		return;
	}
  	
  	FX_Radius(this.origin, false);
  	 	
	this.solid = SOLID_BBOX;
	this.takedamage = DAMAGE_YES;
	this.health = 5;
	setsize(this, '-16 -16 0', '16 16 16');
  	this.skin = 1;
  	  	
	this.nextthink = time + 0.2;
}

void T_HROT_TossLandMineTouch(entity this, entity toucher)
{
	if(toucher == this.owner)
		return; // don't explode on owner
	if(toucher.solid == SOLID_TRIGGER)
		return;
	if(toucher.takedamage == DAMAGE_AIM)
	{
		this.velocity = '0 0 0';
		this.enemy = toucher;
		setthink(this, T_TossLandMineExplode);
		this.nextthink = time;
		settouch(this, func_null);
		return;
	}
	
	// prevent bounce spam on elevators	
	if(this.bounce_count < 5)	
		_sound(this, CH_SHOTS_SINGLE, "hrot/landmine_land.wav", 1, ATTN_NORM);
	
	if(this.velocity == '0 0 0')
		this.avelocity = '0 0 0';
		
	this.bounce_count++;	
}

void weaponanim_landmine_loop(entity this)
{
	//entity actor = this.owner;
	//.entity weaponentity = this.weaponentity_fld;
	if(intermission_running)
		return;
				
	if(this.m_frame >= 30)
	{
		this.m_frame = 10;
		w_ready(this);
		return;
	}
	else
		this.m_frame++;

	wep_set_anim(this, this.m_frame, weaponanim_landmine_loop);
	
	if(this.m_frame <= 12)
		this.weapon_nextthink = time + 0.025;
	else
		this.weapon_nextthink = time + 0.05;
}

void T_HROT_TossLandMineSkip(entity this)
{
	vector skip = vec2(this.velocity);
	if(this.waterlevel > 0 && pointcontents(this.origin + '0 0 16') == CONTENT_EMPTY && vdist(skip, >, 500))
	{
		this.velocity_z = 250;
		if(this.nextmovesound < time)
		{
			int splashes = 5;
			while(splashes > 0)
			{
				vector rvel;
				rvel.x = crandom()*100;
				rvel.y = crandom()*100;
				rvel.z = random()*200;
				rvel += skip * 0.333;
				entity spl = spawn();
				spl.scale = random()+0.1;
				setorigin(spl, this.origin + '0 0 8');
				_setmodel(spl, "progs/s_bubble.spr");
				setsize(spl, '0 0 0', '0 0 0');
				setthink(spl, SUB_Remove);
				spl.nextthink = time + 0.5;
				set_movetype(spl, MOVETYPE_TOSS);
				spl.solid = SOLID_NOT;
				spl.velocity = rvel;
				splashes--;
			}
			this.nextmovesound = time + 0.1;
			_sound(this, CH_SHOTS_SINGLE, "misc/h2ohit1.wav", 1, ATTN_NORM);
		}
	}
	this.nextthink = time + 0.01;
	//trying to cehck specifically for waterlevel feet wouldnt work cus itd still get counted as WL feet even if it should be WL full, so it was
	//making it float to the top if the mine was thrown underwater

	if(IS_ONGROUND(this))
	{
		setthink(this, ProximityTossLandMineCheck);
		this.nextthink = time + 0.3;
	}
}

void landmine_delete(entity this)
{
	if(this.realowner)
		this.realowner.NumTossLandMine -= 1;
	delete_fn(this);
}

void W_Fire_HROT_tosslandmine(entity actor, .entity weaponentity)
{
	entity this = actor.(weaponentity);

	W_TakeAmmo(actor, IT_ROCKETS, 1);

	actor.NumTossLandMine += 1;
	
	_sound(actor, CH_WEAPON_B, "hrot/sickle_swipe.wav", 1, ATTN_NORM);
	
	makevectors(actor.v_angle);

	vector org = W_Shotorg(actor, weaponentity);
	vector dir = qc_aim_fromorg(actor, org, 600);

	entity mine = spawn();
	mine.flags = FL_PROJECTILE;
	mine.owner = mine.realowner = actor;
	set_movetype(mine, MOVETYPE_TOSS);
	mine.classname = "landmine";
	mine.cnt = time + 5;
	mine.avelocity = '0 -666 0';
	mine.delay = time + 20;
	_setmodel(mine, "progs/landmine.mdl");
	setsize(mine, '0 0 0', '0 0 0');
	setthink(mine, T_HROT_TossLandMineSkip);
	mine.nextthink = time;
	settouch(mine, T_HROT_TossLandMineTouch);
	mine.th_die = ProximityTossLandMineExplode;
	mine.bounce_count = 0;
	mine.skin = 0;
	mine.angles = '0 90 0';
	mine.gravity = 1.5;
	mine.projectiledeathtype = WEP_LAND_MINE.m_id;
	mine.clipgroup = actor.clipgroup;
	setorigin(mine, org);
	mine.velocity = dir * 600;
	mine.dtor = landmine_delete;

	IL_PUSH(g_projectiles, mine);

	wep_set_anim(this, 11, weaponanim_landmine_loop);
	this.weapon_nextthink = time + 0.02;
}

void W_LandMine_Detonate(entity this, .entity weaponentity)
{
	bool didexplode = false;
	FOREACH_ENTITY_CLASS("landmine", it.realowner == this && it.skin == 1,
	{
		ProximityTossLandMineExplode(it, NULL, NULL, 0);
		didexplode = true;
	});

	if(didexplode)
		_sound(this, CH_WEAPON_SINGLE, "hrot/landmine_beep.wav", 1, ATTN_NORM);
}

METHOD(LandMine, wr_think, void(entity thiswep, entity actor, .entity weaponentity, int fire))
{
	if(fire & 1)
	if(!(time < ATTACK_FINISHED(actor, weaponentity)))
	if(thiswep.wr_checkammo1(thiswep, actor, weaponentity))
	{
		if(IS_PLAYER(actor))
			player_rocket1(actor);
		W_Fire_HROT_tosslandmine(actor, weaponentity);
		weapon_prepareattack(thiswep, actor, weaponentity, 0.6);
	}

	if(fire & 2)
	if(!(time < ATTACK_FINISHED(actor, weaponentity)))
	{
		W_LandMine_Detonate(actor, weaponentity);
		weapon_prepareattack(thiswep, actor, weaponentity, 0.6);
	}
}
METHOD(LandMine, wr_checkammo1, bool(entity thiswep, entity actor, .entity weaponentity))
{
	float ammo_amount = actor.ammo_rockets >= 1;
	return ammo_amount;
}
METHOD(LandMine, wr_suicidemessage, Notification(entity thiswep))
{
    return WEAPON_THINKING_WITH_PORTALS;
}
METHOD(LandMine, wr_killmessage, Notification(entity thiswep))
{
	return WEAPON_FRAG;
}
#endif
