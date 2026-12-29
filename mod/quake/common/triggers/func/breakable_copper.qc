#include "breakable.qh"

#include "breakable_ad.qh"

#ifdef SVQC

// template system from Qmaster -- dumptruck_ds
void make_breakable_templates_debris(entity this)
{
	for(int j = 0; j < 4; ++j)
	{
		string s = "";
		int thecount = 0;
		switch(j)
		{
			case 0: s = this.break_template1; thecount = this.brk_obj_count1; break;
			case 1: s = this.break_template2; thecount = this.brk_obj_count2; break;
			case 2: s = this.break_template3; thecount = this.brk_obj_count3; break;
			case 3: s = this.break_template4; thecount = this.brk_obj_count4; break;
		}

		if(!s || s == "" || thecount <= 0)
			continue;

		for(int k = 0; k < thecount; ++k)
		{
			entity debris = spawn();
			vector org;
			org.x = (this.maxs_x - this.mins_x)*random() + this.mins_x;
			org.y = (this.maxs_y - this.mins_y)*random() + this.mins_y;
			org.z = (this.maxs_z - this.mins_z)*random() + this.mins_z;

			debris.solid = SOLID_NOT;
			setorigin(debris, org);
			_setmodel(debris, s);
			setsize(debris, '0 0 0', '0 0 0');
			debris.velocity = VelocityForDamage(this, this, this.health * 2);
			set_movetype(debris, MOVETYPE_BOUNCE);
			debris.avelocity_x = random()*600;
			debris.avelocity_y = random()*600;
			debris.avelocity_z = random()*600;
			debris.ltime = time;
			setthink(debris, SUB_Remove);
			debris.nextthink = time + 10 + random() * 10;
		}
	}
}


//Below this is from Rubicon2 -- dumptruck_ds

void copper_make_breakable_debris(entity this)
{
	for(int j = 0; j < this.cnt; ++j)
	{
		entity debris = spawn();
		debris.origin_x = (this.maxs_x - this.mins_x)*random() + this.mins_x;
		debris.origin_y = (this.maxs_y - this.mins_y)*random() + this.mins_y;
		debris.origin_z = (this.maxs_z - this.mins_z)*random() + this.mins_z;
		debris.solid = SOLID_NOT;
		_setmodel(debris, this.mdl_debris); //dumptruck_ds
		setsize(debris, '0 0 0', '0 0 0');
		debris.velocity = VelocityForDamage(this, this, this.health * 2);
		set_movetype(debris, MOVETYPE_BOUNCE);
		debris.avelocity_x = random()*600;
		debris.avelocity_y = random()*600;
		debris.avelocity_z = random()*600;
		setthink(debris, SUB_Remove);
		debris.ltime = time;
		debris.nextthink = time + 10 + random()*10;

		// randomly choose size
		if(random() > 0.333)
			debris.frame = 1; //larger
		else
			debris.frame = 2; //smaller

		if(this.style >= 1 && this.style <= 31)
			debris.skin = this.style;
	}
}

void func_explobox_explode_silent(entity this)
{
	this.takedamage = DAMAGE_NO;
	this.origin = ((this.absmin + this.absmax) * 0.5);
	this.classname = "explo_box";
	T_RadiusDamage(this, this, this.dmg, DEATH_TRAP.m_id, this);
	te_explosion(this.origin);
	BecomeExplosion(this);
}

void copper_func_breakable_die(entity this)
{
	if(this.noise1 && this.noise1 != "")
		soundat(NULL, ((this.absmin + this.absmax) * 0.5), CH_TRIGGER, this.noise1, 1, ATTN_NORM);

	if(this.spawnflags & BREAK_EXPLODE)
	{
		if(this.spawnflags & BREAK_CUSTOM)
			make_breakable_templates_debris(this);
		else
			copper_make_breakable_debris(this);

		func_explobox_explode_silent(this);  // to let us use noise2
		// sound(this, CHAN_VOICE, this.noise2, 1, ATTN_NORM); this is broken as of 1.1.0 no custom explosion sound for now -- dumptruck_ds
		// func_explobox_explode_silent already calls deletion!
		//delete(this);
	}
	else
	{
		this.origin = ((this.absmin + this.absmax) * 0.5);
		setorigin(this, this.origin);
		if(this.spawnflags & BREAK_CUSTOM)
		{
			if(this.switchshadstyle)
				lightstyle(this.switchshadstyle, "m");
			make_breakable_templates_debris(this);
			delete(this);
		}
		else
		{
			if(this.switchshadstyle)
				lightstyle(this.switchshadstyle, "m");
			copper_make_breakable_debris(this);
			delete(this);
		}
	}
}

void func_breakable_killed(entity this, entity inflictor, entity attacker, int deathtype)
{
	SUB_UseTargets(this, attacker, attacker);
	copper_func_breakable_die(this);
}

void copper_breakable_use(entity this, entity actor, entity trigger)
{
	SUB_UseTargets(this, actor, actor);
	copper_func_breakable_die(this);
}

/*
===============================================================================
func_breakable - Copper Edition
===============================================================================
*/

void break_template_setup(entity this)
{
	if(this.break_template1 != "") precache_model(this.break_template1);
	if(this.break_template2 != "") precache_model(this.break_template2);
	if(this.break_template3 != "") precache_model(this.break_template3);
	if(this.break_template4 != "") precache_model(this.break_template4);
	if(this.break_template5 != "") precache_model(this.break_template5);
}

/*QUAKED func_breakable (0 .5 .8) ? NO_MONSTERS X X X X X X X NOT_ON_EASY NOT_ON_NORMAL NOT_ON_HARD_OR_NIGHTMARE NOT_IN_DEATHMATCH NOT_IN_COOP NOT_IN_SINGLEPLAYER X NOT_ON_HARD_ONLY NOT_ON_NIGHTMARE_ONLY

"Breakable - See manual for full details

Defaults to built-in .mdl file with 32 styles, cnt is number of pieces of debris to spawn (built-in only)
Or use spawnflag 4 and break_template1-4 to set path of custom .mdl or .bsp models.
brk_object_count1-4 sets the number of pieces of each break_template when using custom .mdl or bsp models.
If noise1 is not set it will default to various sounds in sounds/break folder
Use spawnflag 2 for an explosion, dmg is amount of damage inflicted"

spawnflags(flags)
1 : "No Monster Damage" : 0 : "Only the player can break"
2 : "Explosion" : 0 : "Produces explosion effect and sound"
4 : "Use custom mdls or bsp models" : 0 : "Uses models specified in break_template1, 2, etc"
8 : "Only damage from explosives" : 0 : "Breakable can only be damaged from explosives"

style(choices) : "Built-in debris style" : 0
0 : "Green Metal (default)"
1 : "Red Metal"
2 : "Concrete"
3 : "Pine wood"
4 : "Brown wood"
5 : "Red wood"
6 : "Stained Glass Yellow Flames"
7 : "Stained Glass Red Rays"
8 : "Stained Glass Yellow Dragon"
9 : "Stained Glass Blue Dragon"
10 : "Stained Glass Red Dragon"
11 : "Light Copper"
12 : "Dark Copper"
13 : "Tan Bricks Large"
14 : "Brown Bricks Large"
15 : "Green Bricks Large"
16 : "Generic Light Brown"
17 : "Red Brown Computer"
18 : "Grey Black Computer"
19 : "Blue Green Metal"
20 : "Blue Green Runic Wall"
21 : "Brown Metal"
22 : "Dark Brown Metal"
23 : "Medium Brown Metal"
24 : "Blue Metal"
25 : "Green Stonework"
26 : "Blue Stonework"
27 : "Brown Bricks"
28 : "Tan Blue Bricks"
29 : "Red Bricks"
30 : "Blue Bricks"
31 : "Metal Rivets"

noise1(string) : "Break noise (overrides default sounds)"
cnt(integer) : "Number of pieces of debris to spawn" : 5
health(integer) : "Health of breakable" : 20
dmg(integer) : "Amount of Explosive Damage" : 20
break_template1(string) : "Template 1 model path, e.g. maps/break/brk.bsp or progs/brick.mdl"
break_template2(string) : "Template 2 model path, e.g. maps/break/brk.bsp or progs/brick.mdl"
break_template3(string) : "Template 3 model path, e.g. maps/break/brk.bsp or progs/brick.mdl"
break_template4(string) : "Template 4 model path, e.g. maps/break/brk.bsp or progs/brick.mdl"
break_template5(string) : "Template 5 model path, e.g. maps/break/brk.bsp or progs/brick.mdl"
brk_obj_count1(integer) : "Template 1 spawn count"
brk_obj_count2(integer) : "Template 2 spawn count"
brk_obj_count3(integer) : "Template 3 spawn count"
brk_obj_count4(integer) : "Template 4 spawn count"
brk_obj_count5(integer) : "Template 5 spawn count"
*/

void func_breakable_copper(entity this)
{
	break_template_setup(this);

	this.solid = SOLID_BSP;
	set_movetype(this, MOVETYPE_PUSH);
	_setmodel(this, this.model);
	this.mdl_debris = "progs/debris.mdl";
	precache_model(this.mdl_debris);
	precache_sound("blob/hit1.wav");

	if(this.noise1 && this.noise1 != "")
		precache_sound(this.noise1);
// adding new default sounds for "simple" breakables in 1.2.0 -- dumptruck_ds
// here's genreic metal breaking
	if(this.style == 0 || this.style == 11 || this.style == 12 || this.style == 17 || this.style == 18 || this.style == 19
		|| this.style == 24 || this.style == 31)
	if(!this.noise1 || this.noise1 == "")
	{
		precache_sound("break/metal2.wav");
		this.noise1 = "break/metal2.wav";
	}
	if(this.style == 3 || this.style == 4 || this.style == 5)
	if(!this.noise1 || this.noise1 == "")
	{
		precache_sound("break/wood1.wav");
		precache_sound("break/wood2.wav");
		if(random() > 0.6) // wood only randomized
			this.noise1 = "break/wood1.wav";
		else
			this.noise1 = "break/wood2.wav";
	}
	// glass sounds -- this is more of a shattering sound anyway
	if(this.style == 6 || this.style == 7 || this.style == 8 || this.style == 9 || this.style == 10)
	if(!this.noise1 || this.noise1 == "")
	{
		precache_sound("break/metal1.wav");
		this.noise1 = "break/metal1.wav";
	}
	if(this.style == 1 || this.style == 2 || this.style == 13 || this.style == 14
		|| this.style == 15 || this.style == 16 || this.style == 20 || this.style == 21
		|| this.style == 22 || this.style == 23)
	if(!this.noise1 || this.noise1 == "")
	{
		precache_sound("break/stones1.wav");
		precache_sound("break/bricks1.wav");
		if(random() > 0.6) // wood only randomized
			this.noise1 = "break/bricks1.wav";
		else
			this.noise1 = "break/stones1.wav";
	}
	if(this.style == 25 || this.style == 26 || this.style == 27 || this.style == 28 || this.style == 29 || this.style == 30)
	if(!this.noise1 || this.noise1 == "")
	{
		precache_sound("break/stones1.wav");
		precache_sound("break/bricks1.wav");
		if(random() > 0.6) // wood only randomized
			this.noise1 = "break/stones1.wav";
		else
			this.noise1 = "break/bricks1.wav";
	}

	if(!this.health)
		this.health = 20;
	if(!this.cnt)
		this.cnt = 5; // was 6 dumptruck_ds

	if(this.targetname && this.targetname != "")
	{
		this.use = copper_breakable_use;
	}
	else
	{
		this.takedamage = DAMAGE_YES;
		this.th_die = func_breakable_killed;
	}

	if(this.switchshadstyle)
		lightstyle(this.switchshadstyle, "a");
}

#endif
