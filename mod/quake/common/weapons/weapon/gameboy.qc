#include "gameboy.qh"

#ifdef SVQC
PRECACHE(GameBoy)
{
	precache_model("progs/v_gameboy.mdl");
	precache_model("progs/g_gameboy.mdl");
	precache_model("progs/p_gameboy_cart.mdl");
	precache_sound("weapons/gameboy_poweron.wav");
	precache_sound("weapons/gameboy_blip.wav");
	precache_sound("weapons/gameboy_cart_launch.wav");
	precache_sound("weapons/gameboy_cart_hit.wav");
}

void wep_gameboy_throw4(entity this) { wep_set_anim(this, 0, w_ready); }
void wep_gameboy_throw3(entity this) { wep_set_anim(this, 4, wep_gameboy_throw4); }
void wep_gameboy_throw2(entity this) { wep_set_anim(this, 3, wep_gameboy_throw3); }
void wep_gameboy_throw1(entity this) { wep_set_anim(this, 2, wep_gameboy_throw2); }
void wep_gameboy_throw0(entity this) { wep_set_anim(this, 1, wep_gameboy_throw1); }

void GameboyCart_Think(entity this)
{
	if (time >= this.ltime)
	{
		BecomeExplosion(this);
		return;
	}
	// Continually shed fiery sparks while flying
	if (this.watertype != CONTENT_WATER && this.watertype != CONTENT_SLIME)
	{
		te_flamejet(this.origin, -normalize(this.velocity) * 40 + randomvec() * 25, 3);
	}
	this.nextthink = time + 0.05;
}

void GameboyCart_Touch(entity this, entity toucher)
{
	if (toucher == this.owner)
		return;
	if (pointcontents(this.origin) == CONTENT_SKY)
	{
		delete(this);
		return;
	}

	float dmg = 48 + random() * 12;
	if (toucher.takedamage)
	{
		if (Resist_Explosions(toucher))
			dmg *= 0.5;
		T_Damage(toucher, this, this.owner, dmg, this.projectiledeathtype);
		if (toucher.takedamage == DAMAGE_AIM && !(toucher.monsterdef.spawnflags & MON_FLAG_METAL) && !Resist_Explosions(toucher))
		{
			entity fire = SpawnInternalFire(this, toucher);
			if (fire)
				fire.projectiledeathtype = WEP_GAMEBOY.m_id;
		}
	}

	T_RadiusDamage(this, this.owner, 42, this.projectiledeathtype, toucher);
	_sound(this, CH_WEAPON_SINGLE, "weapons/gameboy_cart_hit.wav", 1, ATTN_NORM);
	setorigin(this, findbetterlocation(this.origin, 8));
	SpawnFireSpark(this);
	SpawnFireSpark(this);
	BecomeExplosion(this);
}

void W_FireGameboyCart(entity this, .entity weaponentity)
{
	_sound(this, CH_WEAPON_SINGLE, "weapons/gameboy_cart_launch.wav", 1, ATTN_NORM);
	this.punchangle_x = -2 * autocvar_sv_quake_recoil;

	entity cart = spawn();
	cart.flags = FL_PROJECTILE;
	cart.owner = this;
	cart.realowner = this;
	set_movetype(cart, MOVETYPE_TOSS);
	cart.solid = SOLID_BBOX;
	cart.projectiledeathtype = WEP_GAMEBOY.m_id;
	cart.clipgroup = this.clipgroup;
	cart.classname = "gameboy_cart";
	cart.takedamage = DAMAGE_NO;
	cart.effects = EF_FLAME | EF_DIMLIGHT;
	cart.modelflags = MF_ROCKET;

	makevectors(this.v_angle);
	cart.velocity = v_forward * 920 + v_up * 130 + crandom() * v_right * 14;
	cart.avelocity = '360 720 240';
	cart.angles = vectoangles(cart.velocity);
	settouch(cart, GameboyCart_Touch);
	cart.ltime = time + 4.5;
	cart.nextthink = time + 0.04;
	setthink(cart, GameboyCart_Think);

	_setmodel(cart, "progs/p_gameboy_cart.mdl");
	setsize(cart, '-4 -4 -4', '4 4 4');
	setorigin(cart, W_Shotorg(this, weaponentity));

	IL_PUSH(g_projectiles, cart);
}

METHOD(GameBoy, wr_think, void(entity thiswep, entity actor, .entity weaponentity, int fire))
{
	bool raised = STAT(GAMEBOY_ACTIVE, actor);
	bool fire1 = boolean(fire & 1);
	bool fire2 = boolean(fire & 2);

	if (raised)
	{
		// While raised, buttons are consumed by the client PICO-8 emulator & menu.
		actor.gb_btn2_held = fire2;
		return;
	}

	// Lowered (hip) mode:
	// - Secondary fire (edge-triggered): smoothly raise Gameboy to face & capture input
	if (fire2 && !actor.gb_btn2_held && time >= actor.gb_raise_cooldown)
	{
		STAT(GAMEBOY_ACTIVE, actor) = true;
		actor.gb_btn2_held = true;
		actor.gb_raise_cooldown = time + 0.35;
		_sound(actor, CH_WEAPON_A, "weapons/gameboy_poweron.wav", 0.9, ATTN_NORM);
		return;
	}
	actor.gb_btn2_held = fire2;

	// - Primary fire: launch flaming Gameboy cartridges at enemies!
	if (fire1 && !(time < ATTACK_FINISHED(actor, weaponentity)))
	{
		if (IS_PLAYER(actor))
			player_rocket1(actor);
		wep_gameboy_throw0(actor.(weaponentity));
		W_FireGameboyCart(actor, weaponentity);
		weapon_prepareattack(thiswep, actor, weaponentity, 0.45);
	}
}

METHOD(GameBoy, wr_checkammo1, bool(entity thiswep, entity actor, .entity weaponentity))
{
	return true;
}

METHOD(GameBoy, wr_suicidemessage, Notification(entity thiswep))
{
	return WEAPON_THINKING_WITH_PORTALS;
}

METHOD(GameBoy, wr_killmessage, Notification(entity thiswep))
{
	return WEAPON_FRAG;
}
#endif
