#ifdef SVQC

//======================================================================
// TRAP PENDULUM
//======================================================================
const int PEND_MAXFRAME = 12;	// Frames 0-12
const int PEND_ANIMGROUP = 13;	// Size of animation group
const int PEND_MIDFRAME = 7;	// Fastest think frame

const int PEND_REVERSE = 1;		// Start at frame 12 instead of 0
const int PEND_ONESWING = 2;	// Do one swing cycle and stop (back+forth)
const int PEND_SHORT = 16;		// Short pole version (128 instead of 192)
const int PEND_XSWING = 32;		// Swing X axis (def=Y)

//----------------------------------------------------------------------
// The array is setup from world.qc before anything loads
//----------------------------------------------------------------------
vector pend_X[26];
vector pend_Y[26];
vector pend_short[26];

.int frame_override;

void trap_pendulum_on(entity this);
void trap_pendulum_off(entity this);

//----------------------------------------------------------------------
// As the pendulum swings the bounding box is adjusted around the blade
// Some swings have the bbox ahead of the blade to catch impacts better
// bbox values taken from the original pendulum from Rogue mission pack
// Using view_ofs because the model has been rebuilt/reskinned
//----------------------------------------------------------------------
void pendulum_setuparray(entity this)
{
	pend_Y[0] = '-8 -176 48'; 		pend_Y[1] = '8 -120 128';
	pend_Y[2] = '-8 -172 12';		pend_Y[3] = '8 -112 88';
	pend_Y[4] = '-8 -160 -22';		pend_Y[5] = '8 -96 50';
	pend_Y[6] = '-8 -138 -51';		pend_Y[7] = '8 -70 17';
	pend_Y[8] = '-8 -110 -72';		pend_Y[9] = '8 -38 -8';
	pend_Y[10] = '-8 -76 -83';		pend_Y[11] = '8 0 -23';
	pend_Y[12] = '-8 -40 -88';		pend_Y[13] = '8 40 -32';
	pend_Y[14] = '-8 0 -83';		pend_Y[15] = '8 76 -23';
	pend_Y[16] = '-8 38 -72';		pend_Y[17] = '8 100 -8';
	pend_Y[18] = '-8 70 -51';		pend_Y[19] = '8 138 17';
	pend_Y[20] = '-8 96 -22';		pend_Y[21] = '8 160 50';
	pend_Y[22] = '-8 112 12';		pend_Y[23] = '8 172 88';
	pend_Y[24] = '-8 120 48';		pend_Y[25] = '8 176 128';
	
	// 128 unit pendulum - Y Swing (default)
	pend_short[0] = '0 64 -108';	pend_short[1] = '0 56 -92';
	pend_short[2] = '0 56 -76';		pend_short[3] = '0 48 -60';
	pend_short[4] = '0 36 -52';		pend_short[5] = '0 16 -44';
	pend_short[6] = '0 0 -44';		pend_short[7] = '0 -16 -44';
	pend_short[8] = '0 -32 -52';	pend_short[9] = '0 -48 -60';
	pend_short[10] = '0 -56 -76';	pend_short[11] = '0 -56 -92';
	pend_short[12] = '0 -64 -108';
	
	int loopc = 0;
	int loopd = 0;
	
	while(loopc < PEND_ANIMGROUP)
	{
		// Generate X axis vector offset from Y axis data (short pendulum)
		vector tbuffer = pend_short[loopc];		// Read vector offset
		float tempx = tbuffer.x;					// Tempoary store
		tbuffer.x = tbuffer.y;				// Swap around
		tbuffer.y = tempx;					// Restore temp
		pend_short[PEND_ANIMGROUP + loopc] = tbuffer;
		
		// Generate X axis swing min/max vector from Y axis data
		tbuffer = pend_Y[loopd];			// min bbox
		tempx = tbuffer.x;
		tbuffer.x = tbuffer.y;
		tbuffer.y = tempx;
		pend_X[loopd] = tbuffer;		
		tbuffer = pend_Y[loopd+1];			// max bbox
		tempx = tbuffer.x;
		tbuffer.x = tbuffer.y;
		tbuffer.y = tempx;
		pend_X[loopd+1] = tbuffer;	
		
		loopc += 1;
		loopd += 2;
	}
}

//----------------------------------------------------------------------
// The original rogue pendulum adjusted the bbox every animation frame
// FTEQCC supports arrays and the previous method can now be done easier
// Also sets the nextthink time to adjust for swing momentum
//----------------------------------------------------------------------
void trap_pendsize(entity this, float frame_seq)
{
	this.cnt = frame_seq * 2;
	
	// Short pendulum needs a different offset each frame
	if(this.spawnflags & PEND_SHORT)
	{
		if(this.spawnflags & PEND_XSWING)
			this.view_ofs = pend_short[PEND_ANIMGROUP+frame_seq];
		else
			this.view_ofs = pend_short[frame_seq];
	}

	// X/Y swing axis have different bbox vectors
	if(this.spawnflags & PEND_XSWING)
	{
		this.pos1 = pend_X[this.cnt] + this.view_ofs;
		this.pos2 = pend_X[this.cnt + 1] + this.view_ofs;
	}
	else
	{
		this.pos1 = pend_Y[this.cnt] + this.view_ofs;
		this.pos2 = pend_Y[this.cnt + 1] + this.view_ofs;
	}
	setsize(this, this.pos1, this.pos2);
	
	if(getthink(this))
	{
		// Change nextthink time to simulate the pendulum going fast/slow from momentum
		this.cnt = 0.05 + (fabs(PEND_MIDFRAME - (frame_seq + 1)) * 0.02);
		this.nextthink = time + this.cnt;
	}
}

//----------------------------------------------------------------------
// Pendulum animation frames
//----------------------------------------------------------------------
//$frame pend_frame1 pend_frame2 pend_frame3 pend_frame4 pend_frame5 pend_frame6 pend_frame7
//$frame pend_frame8 pend_frame9 pend_frame10 pend_frame11 pend_frame12 pend_frame13

const int anim_pend = 0;

// Stationary idle for beginning and ending
void pend_idle1(entity this) { set_animofs(this, anim_pend, 1, pend_idle1); }
void pend_idle21(entity this) { set_animofs(this, anim_pend, 13, pend_idle21); }

//----------------------------------------------------------------------
// Pendulum Swing (one cycle is 26 frames)
//----------------------------------------------------------------------
void pend_swing1(entity this);
void pend_swing33(entity this) { set_animofs(this, anim_pend, 1, pend_swing1); trap_pendsize(this, 0); }
void pend_swing32(entity this) { set_animofs(this, anim_pend, 2, pend_swing33); trap_pendsize(this, 1); }
void pend_swing31(entity this) { set_animofs(this, anim_pend, 3, pend_swing32); trap_pendsize(this, 2); }
void pend_swing30(entity this) { set_animofs(this, anim_pend, 4, pend_swing31); trap_pendsize(this, 3); }
void pend_swing29(entity this) { set_animofs(this, anim_pend, 5, pend_swing30); trap_pendsize(this, 4); }
void pend_swing28(entity this) { set_animofs(this, anim_pend, 6, pend_swing29); trap_pendsize(this, 5); }
void pend_swing27(entity this) { set_animofs(this, anim_pend, 7, pend_swing28); trap_pendsize(this, 6); }
void pend_swing26(entity this) { set_animofs(this, anim_pend, 8, pend_swing27); trap_pendsize(this, 7); }
void pend_swing25(entity this) { set_animofs(this, anim_pend, 9, pend_swing26); trap_pendsize(this, 8); }
void pend_swing24(entity this) { set_animofs(this, anim_pend, 10, pend_swing25); trap_pendsize(this, 9); _sound(this, CH_TRIGGER_SINGLE, this.noise1, 0.5, ATTN_NORM); }
void pend_swing23(entity this) { set_animofs(this, anim_pend, 11, pend_swing24); trap_pendsize(this, 10); }
void pend_swing22(entity this) { set_animofs(this, anim_pend, 12, pend_swing23); trap_pendsize(this, 11); }
void pend_swing21(entity this)
{
	set_animofs(this, anim_pend, 13, pend_swing22); 
	// Stop the pendulum if state is OFF / DISABLED
	//if(this.estate & ESTATE_BLOCK)
	if(this.active == ACTIVE_NOT)
		setthink(this, pend_idle21);
	else if(this.state == STATE_OFF)
		setthink(this, pend_idle21);
	else
	{
		this.count = this.count + 1;
		if((this.spawnflags & PEND_ONESWING) && this.count > 2)
		{
			this.state = STATE_OFF;
			setthink(this, pend_idle21);
		}
		else
		{
			trap_pendsize(this, 12);	// Move bbox to frame 12
			this.aflag = -1;		// Direction of pendulum blade (touch function)
		}
	}
}

void pend_swing13(entity this) { set_animofs(this, anim_pend, 13, pend_swing21); trap_pendsize(this, 12); }
void pend_swing12(entity this) { set_animofs(this, anim_pend, 12, pend_swing13); trap_pendsize(this, 11); }
void pend_swing11(entity this) { set_animofs(this, anim_pend, 11, pend_swing12); trap_pendsize(this, 10); }
void pend_swing10(entity this) { set_animofs(this, anim_pend, 10, pend_swing11); trap_pendsize(this, 9); }
void pend_swing9(entity this) { set_animofs(this, anim_pend, 9, pend_swing10); trap_pendsize(this, 8); }
void pend_swing8(entity this) { set_animofs(this, anim_pend, 8, pend_swing9); trap_pendsize(this, 7); }
void pend_swing7(entity this) { set_animofs(this, anim_pend, 7, pend_swing8); trap_pendsize(this, 6); }
void pend_swing6(entity this) { set_animofs(this, anim_pend, 6, pend_swing7); trap_pendsize(this, 5); }
void pend_swing5(entity this) { set_animofs(this, anim_pend, 5, pend_swing6); trap_pendsize(this, 4); }
void pend_swing4(entity this) { set_animofs(this, anim_pend, 4, pend_swing5);  trap_pendsize(this, 3); _sound(this, CH_TRIGGER_SINGLE, this.noise1, 0.5, ATTN_NORM); }
void pend_swing3(entity this) { set_animofs(this, anim_pend, 3, pend_swing4);  trap_pendsize(this, 2); }
void pend_swing2(entity this) { set_animofs(this, anim_pend, 2, pend_swing3);  trap_pendsize(this, 1); }
void pend_swing1(entity this)
{
	set_animofs(this, anim_pend, 1, pend_swing2);
	// Stop the pendulum if state is OFF / DISABLED
	//if(this.estate & ESTATE_BLOCK)
	if(this.active == ACTIVE_NOT)
		setthink(this, pend_idle1);
	else if(this.state == STATE_OFF)
		setthink(this, pend_idle1);
	else
	{
		this.count += 1;
		if((this.spawnflags & PEND_ONESWING) && this.count > 2)
		{
			this.state = STATE_OFF;
			setthink(this, pend_idle1);
		}
		else
		{
			trap_pendsize(this, 0);	// Move bbox to frame 0
			this.aflag = 1;		// Direction of pendulum blade (touch function)
		}
	}
}


//----------------------------------------------------------------------
// if something has touched the pendulum, damage and bounce away
//----------------------------------------------------------------------
void trap_pendulum_touch(entity this, entity toucher)
{
	// Blade can still hurt if touched, except when OFF = not visible
	//if(this.estate & ESTATE_OFF)
	if(this.active == ACTIVE_NOT)
		return;
	// Double check if dead monster body!
	//if(trigger_check_body(toucher,DEAD_EXPLODE))
		//return;
	if(toucher.health < 1 || toucher.takedamage == DAMAGE_NO)
		return;
	if(this.attack_finished > time)
		return;
	if(this.waitmin > 0)
		this.attack_finished = time + this.waitmin;

	// only play hit sound once per second
	if(this.pain_finished < time)
	{
		_sound(this, CH_TRIGGER_SINGLE, this.noise2, 1, ATTN_NORM);
		this.pain_finished = time + 1;
	}
	
	// Instant death for monsters, they can get knocked into wierd locations
	if(IS_MONSTER(toucher)) 
		T_Damage (toucher, this, this, toucher.max_health + 100, DEATH_TRAP.m_id);
	else 
		// Small damage but can be lethal because of how often touch runs
		T_Damage(toucher, this, this, this.dmg, DEATH_TRAP.m_id);

	// Fling the player/object away from blade
	// Setting aflag in animation frame to specify direction
	if(this.spawnflags & PEND_XSWING)
		toucher.velocity_x = this.aflag * 250;
	else
		toucher.velocity_y = this.aflag * 250;
	toucher.velocity_z = 200;		// Little upward lift
	
	// Blood and gore at object location not pendulum
	SpawnMeatSpray(toucher, toucher.origin, toucher.velocity);
}

//----------------------------------------------------------------------
void trap_pendulum_fire(entity this)
{
	// Swing counter
	this.count = 0;
	// Make sure starting frame is start or finish
	if(this.frame != 0 && this.frame != PEND_MAXFRAME)
		this.frame = this.frame_override;
	
	// Setup next frame to update swing
	if(this.frame == 0)
		setthink(this, pend_swing1);
	else
		setthink(this, pend_swing13);
	this.nextthink = time + 0.01 + this.wait;
}

//----------------------------------------------------------------------
void trap_pendulum_use(entity this, entity actor, entity trigger)
{
	// Deal with STARTOFF functionality first
	if(this.spawnflags & ENT_STARTOFF)
	{
		// Remove spawnflag and switch ON entity
		this.spawnflags &= ~ENT_STARTOFF;
		this.state = STATE_OFF;	// use toggle function
		//this.estate_on(this);		// switch on
		trap_pendulum_on(this);
	}

	// Block USE functionality if state wrong
	//if(this.estate & ESTATE_BLOCK)
	if(this.active == ACTIVE_NOT)
		return;

	// Toggle state of pendulum to start/stop
	if(this.state == STATE_OFF)
	{
		this.state = STATE_ON;
		trap_pendulum_fire(this);
	}
	else
		this.state = STATE_OFF;
}

//----------------------------------------------------------------------
void trap_pendulum_on(entity this)
{
	this.active = ACTIVE_ACTIVE;
	// Turn on model/world interaction
	//this.estate = ESTATE_ON;	
	this.solid = SOLID_TRIGGER;
	set_movetype(this, MOVETYPE_NONE);
	_setmodel(this, this.mdl);
	setsize(this, this.mins, this.maxs);
	trap_pendsize(this, this.frame);
}

//----------------------------------------------------------------------
void trap_pendulum_off(entity this)
{
	this.active = ACTIVE_NOT;
	//this.estate = ESTATE_OFF;
	set_movetype(this, MOVETYPE_NONE);
	this.solid = SOLID_NOT;
	_setmodel(this, "");
	this.frame = this.frame_override;
	this.state = STATE_OFF;
	setthink(this, func_null);
	this.nextthink = 0;
}

//----------------------------------------------------------------------
void trap_pendulum_disable(entity this)
{
	this.state = STATE_OFF;
}

//----------------------------------------------------------------------
spawnfunc(trap_pendlong)
{
	// Short/long version of the model
	if(this.spawnflags & PEND_SHORT)
		this.mdl = "progs/trap_pendshort.mdl";
	else
		this.mdl = "progs/trap_pendlong.mdl";
	precache_model(this.mdl);
	
	this.view_ofs = '0 0 -108';	// Offset bbox vectors (new model different location)
	this.oldorigin = '0 0 0';	// Entity is correct location

	this.noise1 = "traps/pend_swing.wav";
	this.noise2 = "traps/pend_hit.wav";
	precache_sound(this.noise1);
	precache_sound(this.noise2);

	//this.classtype = CT_PENDULUM;
	if(this.dmg == 0)
		this.dmg = 5; // Default touch damage
	if(this.dmg < 0)
		this.dmg = 0; // Use -1 for no damage option
	if(this.wait <= 0)
		this.wait = 0; // Default starting delay
	if(!this.waitmin)
		this.waitmin = 0.5; // Damage throttle
	this.state = STATE_OFF;

	// Error - Check for targetname for trigger event
	if(!this.targetname || this.targetname == "")
		LOG_DEBUG("[PENDULUM] missing targetname, cannot be triggered!");
	
	// Rotate model and swing on X axis instead
	if(this.spawnflags & PEND_XSWING)
		this.angles = '0 270 0';
	else
		this.angles = '0 0 0';

	// Start the opposite way around (frame 13 instead of 1)
	// This also affects one swing parameter
	if(this.spawnflags & PEND_REVERSE)
		this.frame_override = PEND_MAXFRAME;
	else
		this.frame_override = 0;
	this.frame = this.frame_override;
	settouch(this, trap_pendulum_touch);

#if 0
	// Setup Entity State functionality
	if(this.targetname && this.targetname != "")
		this.use = entity_state_use;
	this.estate_on = trap_pendulum_on;
	this.estate_off = trap_pendulum_off;
	this.estate_use = trap_pendulum_use;
	this.estate_disable = trap_pendulum_disable;
	if(this.spawnflags & ENT_STARTOFF)
		this.estate_off(this);
	else
		this.estate_on(this);
#else
	if(this.targetname && this.targetname != "")
		this.use = trap_pendulum_use;
	if(this.spawnflags & ENT_STARTOFF)
		trap_pendulum_off(this);
	else
		trap_pendulum_on(this);
#endif
}

//----------------------------------------------------------------------
spawnfunc(trap_pendlongx)
{
	this.spawnflags |= PEND_XSWING;
	spawnfunc_trap_pendlong(this);
}

//----------------------------------------------------------------------
spawnfunc(trap_pendshort)
{
	this.spawnflags |= PEND_SHORT;
	spawnfunc_trap_pendlong(this);
}

//----------------------------------------------------------------------
spawnfunc(trap_pendshortx)
{
	this.spawnflags |= PEND_SHORT;
	this.spawnflags |= PEND_XSWING;
	spawnfunc_trap_pendlong(this);
}

//-----------------------------------------------------------------------------
/*QUAKED trap_pendlong (0.5 0.75 0) (-8 -192 -24) (8 0 24) REVERSE ONESWING x x x x STARTOFF x
Long (192 units) Pendulum (From Rogue mission pack)
-------- KEYS --------
targetname : toggle state (use trigger ent for exact state)
dmg      : Damage to do for each contact, def=5
waitmin  : Damage throttle to touch function, def=0.5s
wait     : amount of time (seconds) before starting swinging. def=0
-------- SPAWNFLAGS --------
REVERSE  : Starts at frame 12 instead 0
ONESWING : Will do a single swing (back + forth) when triggered
STARTOFF : Starts off and waits for trigger
-------- NOTES --------
Long (192 units) Pendulum (From Rogue mission pack)
*/

//-----------------------------------------------------------------------------
/*QUAKED trap_pendlongx (0.5 0.75 0) (-192 -8 -24) (0 8 24) REVERSE ONESWING x x x x STARTOFF x
Long (192 units) Pendulum working on X axis only
-------- KEYS --------
targetname : toggle state (use trigger ent for exact state)
dmg      : Damage to do for each contact, def=5
waitmin  : Damage throttle to touch function, def=0.5s
wait     : amount of time (seconds) before starting swinging. def=0
-------- SPAWNFLAGS --------
REVERSE  : Starts at frame 12 instead 0
ONESWING : Will do a single swing (back + forth) when triggered
STARTOFF : Starts off and waits for trigger
-------- NOTES --------
Long (192 units) Pendulum working on X axis only
*/

//-----------------------------------------------------------------------------
/*QUAKED trap_pendshort (0.5 0.75 0) (-8 -192 -24) (8 0 24) REVERSE ONESWING x x x x STARTOFF x
Short (128 units) Pendulum
-------- KEYS --------
targetname : toggle state (use trigger ent for exact state)
dmg      : Damage to do for each contact, def=5
waitmin  : Damage throttle to touch function, def=0.5s
wait     : amount of time (seconds) before starting swinging. def=0
-------- SPAWNFLAGS --------
REVERSE  : Starts at frame 12 instead 0
ONESWING : Will do a single swing (back + forth) when triggered
STARTOFF : Starts off and waits for trigger
-------- NOTES --------
Short (128 units) Pendulum
*/

//-----------------------------------------------------------------------------
/*QUAKED trap_pendshortx (0.5 0.75 0) (-192 -8 -24) (0 8 24) REVERSE ONESWING x x x x STARTOFF x
Short (128 units) Pendulum working on X axis only
-------- KEYS --------
targetname : toggle state (use trigger ent for exact state)
dmg      : Damage to do for each contact, def=5
waitmin  : Damage throttle to touch function, def=0.5s
wait     : amount of time (seconds) before starting swinging. def=0
-------- SPAWNFLAGS --------
REVERSE  : Starts at frame 12 instead 0
ONESWING : Will do a single swing (back + forth) when triggered
STARTOFF : Starts off and waits for trigger
-------- NOTES --------
Short (128 units) Pendulum working on X axis only
*/

#endif
