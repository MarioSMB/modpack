#include "ai.qh"

bool CanTakedamage(entity e, entity actor)
{
	return (e.takedamage > 0);
}

void spider_wake1(entity this); // TODO?
/*

.enemy
Will be world if not currently angry at anyone.

.movetarget
The next path spot to walk toward.  If .enemy, ignore .movetarget.
When an enemy is killed, the monster will try to return to it's path.

.hunt_ime
Set to time + something when the player is in sight, but movement straight for
him is blocked.  This causes the monster to use wall following code for
movement direction instead of sighting on the player.

.ideal_yaw
A yaw angle of the intended direction, which will be turned towards at up
to 45 deg / state.  If the enemy is in view and hunt_time is not active,
this will be the exact line towards the enemy.

.pausetime
A monster will leave it's stand state and head towards it's .movetarget when
time > .pausetime.

walkmove(angle, speed) primitive is all or nothing
*/

void changeyaw(entity this)
{
#if 1
	float current = ANGLEMOD(this.angles_y);

	if (current == this.ideal_yaw)
		return;

	float move = this.ideal_yaw - current;
	if (this.ideal_yaw > current)
	{
		if(move >= 180)
			move -= 360;
	}
	else
	{
		if(move <= -180)
			move += 360;
	}
	if(move > 0)
	{
		if(move > this.yaw_speed)
			move = this.yaw_speed;
	}
	else
	{
		if(move < -this.yaw_speed)
			move = -this.yaw_speed;
	}

	current += move;
	this.angles_y = ANGLEMOD(current);
#else
	ChangeYaw(this);
#endif
}

bool t_checkbottom(entity this)
{
#if 1
	vector minz = this.origin + this.mins;
	vector maxz = this.origin + this.maxs;

	vector start = minz - '0 0 1';

	// if all the points under the corners are solid world, don't bother with the tougher checks
	// the corners must be within 16 of the midpoint
	for(int j = 0; j <= 1; j++)
	{
		for(int k = 0; k <= 1; k++)
		{
			start.x = (j) ? maxz.x : minz.x;
			start.y = (k) ? maxz.y : minz.y;
			if(pointcontents(start) != CONTENT_SOLID)
				goto realcheck;
		}
	}

	return true; // we got out easy

	LABEL(realcheck)

	// check it for real...
	start.z = minz.z;

	// the midpoint must be within 16 of the bottom
	vector stop;
	start.x = stop.x = (minz.x + maxz.x) * 0.5;
	start.y = stop.y = (minz.y + maxz.y) * 0.5;
	//start = stop = vec2((minz + maxz) * 0.5);
	stop.z = start.z - 2 * autocvar_sv_stepheight;

	traceline(start, stop, MOVE_NOMONSTERS, this);
	if(trace_fraction == 1.0)
		return false;
	float mid, bottom;
	mid = bottom = trace_endpos.z;

	// the corners must be within 16 of the midpoint
	for(int j = 0; j <= 1; j++)
	{
		for(int k = 0; k <= 1; k++)
		{
			start.x = stop.x = ((j) ? maxz.x : minz.x);
			start.y = stop.y = ((k) ? maxz.y : minz.y);

			traceline(start, stop, MOVE_NOMONSTERS, this);

			if(trace_fraction != 1.0 && trace_endpos.z > bottom)
				bottom = trace_endpos.z;
			if(trace_fraction == 1.0 || mid - trace_endpos.z > autocvar_sv_stepheight)
				return false;
		}
	}

	return true;
#else
	return checkbottom(this);
#endif
}

bool PointInWaterBrush(vector org);

bool t_movestep(entity this, vector move, bool relink, bool noenemy)
{
	vector oldorg = this.origin;
	vector neworg = this.origin + move;

	// flying monsters don't step up
	if((this.flags & FL_SWIM) || (this.flags & FL_FLY))
	{
		// try one move with vertical motion, then one without
		for(int j = 0; j < 2; ++j)
		{
			entity targ;
			neworg = this.origin + move;
			if(noenemy)
				targ = NULL;
			else
			{
				targ = this.enemy;
				if(!targ)
					targ = this.goalentity;
				if(j == 0 && targ)
				{
					float dz = this.origin.z - targ.origin.z;
					float maxheight = 40;
					if((this.monsterdef.spawnflags & MONSTER_TYPE_BOSS) && vdist(this.origin - targ.origin, >, 300))
						maxheight = 250;
					else if(this.enemy && this.monsterdef == MON_PVZOMBIE_BALLOON)
						maxheight = 400;
					else if(!this.enemy)
						maxheight = 1;

					if((this.monsterdef == MON_PUMPKING || this.monsterdef == MON_SKELETRON_PRIME) && vdist(this.origin - targ.origin, >, 300))
						dz = this.origin.z - (targ.origin.z + 64);
					else if(this.monsterdef == MON_GOLEM_HEAD)
						dz = this.origin.z - (targ.origin.z + 250);
					else if(this.monsterdef == MON_PVZOMBIE_BALLOON && this.enemy)
						dz = this.origin.z - (targ.origin.z + 200);
					else if(this.monsterdef == MON_ICE_QUEEN)
					{
						dz = this.origin.z - (targ.origin.z + 72);
						maxheight = 250; // never close in!
					}
					if(dz > maxheight)
						neworg.z -= 8;
					if(dz < 30)
						neworg.z += 8;
				}
			}

			tracebox(this.origin, this.mins, this.maxs, neworg, MOVE_NORMAL, this);
			if(trace_fraction == 1)
			{
				if((this.flags & FL_SWIM) && !(Mod_Q1BSP_SuperContentsFromNativeContents(pointcontents(trace_endpos)) & DPCONTENTS_LIQUIDSMASK) && !PointInWaterBrush(trace_endpos))
					return false; // swim monster left water

				this.origin = trace_endpos;
				if(relink)
				{
					// do nothing for now
					_Movetype_LinkEdict(this, true);
				}
				return true;
			}

			if(!targ)
				break;
		}

		return false;
	}

	// push down from a step height above the desired position
	neworg.z += autocvar_sv_stepheight;
	vector end = neworg;
	end.z -= autocvar_sv_stepheight * 2;

	tracebox(neworg, this.mins, this.maxs, end, MOVE_NORMAL, this);
	if(trace_startsolid)
	{
		neworg.z -= autocvar_sv_stepheight;
		tracebox(neworg, this.mins, this.maxs, end, MOVE_NORMAL, this);
		if(trace_startsolid)
			return false;
	}

	bool charmed_check = (autocvar_sv_quake_pets_teleport) ? false : this.charmed;

	if(trace_fraction == 1 && !charmed_check)
	{
		// if monster had the ground pulled out, go ahead and fall
		if(this.flags & FL_PARTIALGROUND)
		{
			this.origin = this.origin + move;
			if(relink)
			{
				// do nothing for now
				_Movetype_LinkEdict(this, true);
			}
			UNSET_ONGROUND(this);
			return true;
		}

		return false; // walked off an edge
	}

	// check point traces down for dangling corners
	vector oldtracenormal = trace_plane_normal;
	entity oldtraceent = trace_ent;
	this.origin = trace_endpos;

	if(!charmed_check && !t_checkbottom(this))
	{
		if(this.flags & FL_PARTIALGROUND)
		{
			// entity had floor mostly pulled out from underneath it
			// and is trying to correct
			if(relink)
			{
				// do nothing for now
				_Movetype_LinkEdict(this, true);
			}
			return true;
		}
		this.origin = oldorg;
		return false;
	}

	this.flags &= ~FL_PARTIALGROUND;

	// gameplayfix: check if reached pretty steep plane and bail
	if(!((this.flags & FL_SWIM) || (this.flags & FL_FLY)) && STAT(GAMEPLAYFIX_NOSTEPMOVEONSTEEPSLOPES))
	{
		if(oldtracenormal.z < 0.5)
		{
			this.origin = oldorg;
			return false;
		}
	}

	this.groundentity = oldtraceent;

	// the move is ok
	if(relink)
	{
		// do nothing for now
		_Movetype_LinkEdict(this, true);
	}

	return true;
}

bool t_walkmove(entity this, float yaw, float dist)
{
	if(gametype == GAMETYPE_TD && this.category == CATEGORY_MONSTER && !this.charmed)
		dist *= td_GetMonsterSpeed(this, dist);

	if(StatusEffects_active(STATUSEFFECT_Slowness, this))
		dist *= 0.15;
	if(StatusEffects_active(STATUSEFFECT_JesterSpeed, this))
		dist *= 1.5;

#if 1
	if(!(IS_ONGROUND(this) || (this.flags & FL_SWIM) || (this.flags & FL_FLY)))
		return false;

	yaw = yaw * M_PI * 2 / 360;
	vector move = '0 0 0';
	move.x = cos(yaw) * dist;
	move.y = sin(yaw) * dist;
	//vector move = vec2(cos(yaw) * dist, sin(yaw) * dist);

	return t_movestep(this, move, true, false);
#else
	return walkmove(this, yaw, dist);
#endif
}

// hacked in version of movetogoal (to be rewritten)
#if 1
bool t_stepdirection(entity this, float yaw, float dist)
{
	this.ideal_yaw = yaw;
	changeyaw(this);

	yaw = yaw * M_PI * 2 / 360;
	vector move = '0 0 0';
	move.x = cos(yaw) * dist;
	move.y = sin(yaw) * dist;
	//vector move = vec2(cos(yaw) * dist, sin(yaw) * dist);
	vector oldorg = this.origin;

	if(t_movestep(this, move, false, false))
	{
		float delta = this.angles_y - this.ideal_yaw;
		if(delta > 45 && delta < 315)
			this.origin = oldorg; // not turned far enough, so don't take the step
		_Movetype_LinkEdict(this, true);
		return true;
	}

	// relink...
	_Movetype_LinkEdict(this, true);

	return false;
}

const float DI_NODIR = -1;
void t_newchasedir(entity this, entity targ, float dist)
{
	float olddir = ANGLEMOD(rint(this.ideal_yaw / 45) * 45);
	float turnaround = ANGLEMOD(olddir - 180);

	vector delta = vec2(targ.origin - this.origin);

	vector d;
	d.x = ((delta.x > 10) ? 0 : ((delta.x < -10) ? 180 : DI_NODIR));
	d.y = ((delta.y < -10) ? 270 : ((delta.y > 10) ? 90 : DI_NODIR));

	// try direct route
	if(d.x != DI_NODIR && d.y != DI_NODIR)
	{
		float tdir;
		if(d.x == 0)
			tdir = (d.y == 90) ? 45 : 315;
		else
			tdir = (d.y == 90) ? 135 : 215;

		if(tdir != turnaround && t_stepdirection(this, tdir, dist))
			return;
	}

	// try other directions
	if(random() <= 0.333 || fabs(delta.y) > fabs(delta.x))
		d = vec2(d.y, d.x);

	if(d.x != DI_NODIR && d.x != turnaround && t_stepdirection(this, d.x, dist))
		return;
	if(d.y != DI_NODIR && d.y != turnaround && t_stepdirection(this, d.y, dist))
		return;

	// there is no direct path to the player, so pick another direction

	if(olddir != DI_NODIR && t_stepdirection(this, olddir, dist))
		return;

	if(random() <= 0.5) // randomly determine direction of search
	{
		for(int j = 0; j <= 315; j += 45)
		{
			if(j != turnaround && t_stepdirection(this, j, dist))
				return;
		}
	}
	else
	{
		for(int j = 315; j >= 0; j -= 45)
		{
			if(j != turnaround && t_stepdirection(this, j, dist))
				return;
		}
	}

	if(turnaround != DI_NODIR && t_stepdirection(this, turnaround, dist))
		return;

	this.ideal_yaw = olddir; // can't move

	// if a bridge was pulled out from underneath a monster, it may not have a valid standing position at all
	if(!t_checkbottom(this))
		this.flags |= FL_PARTIALGROUND;
}
#endif

void t_movetogoal(entity this, float dist)
{
	if(gametype == GAMETYPE_TD && this.category == CATEGORY_MONSTER && !this.charmed)
		dist *= td_GetMonsterSpeed(this, dist);

	if(StatusEffects_active(STATUSEFFECT_Slowness, this))
		dist *= 0.15;
	if(StatusEffects_active(STATUSEFFECT_JesterSpeed, this))
		dist *= 1.5;

	if(random() < 0.75 && StatusEffects_active(STATUSEFFECT_Confused, this))
		this.ideal_yaw = crandom() * 180;

#if 1
	if(!(IS_ONGROUND(this) || (this.flags & FL_SWIM) || (this.flags & FL_FLY)))
		return;

	// if the next step hits the enemy, return immediately
	vector rdist = '1 1 1' * dist;
	if(!(this.monsterdef.spawnflags & MON_FLAG_PASSTARGET) && this.enemy
		&& boxesoverlap(this.goalentity.absmin, this.goalentity.absmax, this.absmin - rdist, this.absmax + rdist))
		return;

	// bump around...
	if(random() <= 0.333 || !t_stepdirection(this, this.ideal_yaw, dist))
		t_newchasedir(this, this.goalentity, dist);
#else
	movetogoal(this, dist);
#endif
}


//
// when a monster becomes angry at a player, that monster will be used
// as the sight target the next frame so that monsters near that one
// will wake up even if they wouldn't have noticed the player
//
entity sight_entity;
float sight_entity_time;

/*
==============================================================================

MOVETARGET CODE

The angle of the movetarget effects standing and bowing direction, but has no effect on movement, which allways heads to the next target.

targetname
must be present.  The name of this movetarget.

target
the next spot to move to.  If not present, stop here for good.

pausetime
The number of seconds to spend standing or bowing for path_stand or path_bow

==============================================================================
*/

void t_movetarget(entity this, entity toucher);

/*QUAKED path_corner(0.5 0.3 0)(-8 -8 -8)(8 8 8)
Monsters will continue walking towards the next target corner.
"delay" delay to wait before proceeding to next segment;
*/
spawnfunc(path_corner)
{
	if(!this.targetname || this.targetname == "")
	{
		objerror(this, "path_corner with no targetname");
		return;
	}

	if(this.wait < 0)
		this.wait = 999999;
	if(!this.wait && this.pausetime)
		this.wait = this.pausetime;

	this.solid = SOLID_TRIGGER;
	settouch(this, t_movetarget);
	setsize(this, '-8 -8 -8', '8 8 8');
}

// compatibility with eagle map
.string path;
void change_path_use(entity this, entity actor, entity trigger)
{
	FOREACH_ENTITY_STRING(targetname, this.target,
	{
		it.target = this.path;
	});
}

spawnfunc(trigger_change_path)
{
	if(!this.path || this.path == "")
	{
		objerror(this, "trigger_change_path with no \"path\"");
		return;
	}

	this.use = change_path_use;
}

// path_angry from alkaline
// TODO: maybe doesn't work, we don't have their full followingpath logic!

entity findunlocked(entity start, .string fld, string match);
void path_angry_touch(entity this, entity toucher)
{
	if(toucher.goalentity != this.owner)
		return;		// not running towards this

	if(this.owner.target && this.owner.target != "")
	{
		entity next, first;
		first = next = findunlocked(NULL, targetname, this.owner.target);

		//next = find(NULL, targetname, this.owner.target);
		toucher.goalentity = next;
	}
	else
	{
		toucher.goalentity = toucher.enemy;
		toucher.oldenemy = NULL;
	}
}

spawnfunc(path_angry)
{
	if(!this.targetname || this.targetname == "")
	{
		objerror(this, "path_angry: no targetname");
		return;
	}

	// if monsters have their enemy field set they'll never touch their goalentity (why?? Mario: because AI doesn't do pathing while "angry")
	// so we create a trigger field around it 
	entity trg = spawn();

	trg.solid = SOLID_TRIGGER;
	settouch(trg, path_angry_touch);
	trg.owner = this;
	trg.classname = "path_angry_trigger";
	this.owner = trg;
	setorigin(trg, this.origin);
	//setsize (this, '-8 -8 -8', '8 8 8');
	setsize(trg, '-24 -24 -24', '24 24 24');
}

/*
=============
t_movetarget

Something has bumped into a movetarget.  If it is a monster
moving towards it, change the next destination and continue.
==============
*/
entity findunlocked(entity start, .string fld, string match);
void t_movetarget(entity this, entity toucher)
{
	if(toucher.movetarget != this)
		return;
	if(toucher.enemy)
		return; // fighting, not following a path

	if(IsMGMap())
	{
		this.owner = toucher; // we have a valid visitor!
		if(toucher.dmg_inflictor && toucher.dmg_inflictor.classname == "path_corner")
		{
			// clear the previous path_corner from owning our new visitor
			if(toucher.dmg_inflictor.owner == toucher.dmg_inflictor)
				toucher.dmg_inflictor.owner = NULL;
		}
		toucher.dmg_inflictor = this;
		if(toucher.pausetime > time)
			return; // waiting to walk...
	}

	if(this.target && this.target != "")
	{
		RandomSelection_Init();
		FOREACH_ENTITY_STRING(targetname, this.target,
		{
			if(it.customflags & CFL_LOCKED)
				continue;
			RandomSelection_AddEnt(it, 1, 1);
		});
		toucher.goalentity = toucher.movetarget = RandomSelection_chosen_ent;
		if (!toucher.movetarget || this.wait == -1)
		{
			toucher.pausetime = -1;
			toucher.th_stand(toucher);
			return;
		}
		else if(this.wait)
		{
			toucher.pausetime = time + this.wait;
			toucher.th_stand(toucher);
		}
		else if(this.delay)
		{
			toucher.pausetime = time + this.delay;
			toucher.th_stand(toucher);
		}
		else
			toucher.ideal_yaw = vectoyaw(toucher.goalentity.origin - toucher.origin);
	}
	else
	{
		toucher.goalentity = toucher.movetarget = NULL;
		toucher.pausetime = -1;
		toucher.th_stand(toucher);
	}
}

//============================================================================
// Functions for changing how path_corners work.
//============================================================================

void target_cancelpause_use(entity this, entity actor, entity trigger)
{
	FOREACH_ENTITY_STRING(targetname, this.target,
	{
		if(IS_MONSTER(it))
		{
			it.pausetime = 0;
			it.use = monster_use;
		}
	});
}

/*QUAKED target_cancelpause (0.5 0.3 0) (-8 -8 -8) (8 8 8)
When activated, will zero out the pausetime for monsters, causing them to continue walking their paths.
*/
spawnfunc(target_cancelpause)
{
	if(!this.target || this.target == "")
		objerror(this, "target_cancelpause with no target given.\n");
	if(!this.targetname || this.targetname == "")
		objerror(this, "target_cancelpause with no targetname given.\n");
	this.use = target_cancelpause_use;
}

void target_switchpath_use(entity this, entity actor, entity trigger)
{
	FOREACH_ENTITY_STRING(targetname, this.target,
	{
		if(it.classname == "path_corner")
		{
			string oldTarget = it.target;
			// Just switch the target
			it.target = this.netname;
			
			// Has this corner been visited by a monster lately?
			if(it.owner)
			{
				entity o = it.owner;
				entity oldtarg = find(NULL, targetname, oldTarget);
				if(o.movetarget == oldtarg)
				{
					// Switch that monster over to walk to the new target instead
					o.goalentity = o.movetarget = find(NULL, targetname, it.target);
					o.ideal_yaw = vectoyaw(o.goalentity.origin - o.origin);
				}
			}
		}
	});
}

/*QUAKED target_switchpath (0.5 0.3 0) (-8 -8 -8) (8 8 8)
When activated, will switch out the target .
*/
spawnfunc(target_switchpath)
{
	if(!this.target || this.target == "")
		objerror(this, "target_switchtarget with no target given.\n");
	if(!this.targetname || this.targetname == "")
		objerror(this, "target_switchtarget with no targetname given.\n");
	if(!this.netname || this.netname == "")
		objerror(this, "target_switchtarget with no netname given.\n");
	this.use = target_switchpath_use;
}

//============================================================================

const vector RANGES_NORMAL = '120 500 1000';
const vector RANGES_NEARSIGHTED = '120 300 340';
const vector RANGES_CHICKEN = '60 500 1000';

const float VISIONCONE_NORMAL = 0.3;
const float VISIONCONE_NEARSIGHTED = 0.866; // ~30 degrees

/*
=============
t_followtarget

Something has bumped into a followtarget.  If it is a monster
moving towards it, change the next destination and continue.
==============
*/
.float followtarget_time;
void t_followtarget(entity this, entity toucher)
{
	if(!IS_MONSTER(toucher))
		return;
	if(toucher.flags & FL_DECOY)
		return;
//  if (toucher.enemy == NULL)
//  	return;
	if (toucher.followtarget_time > time)
		return;
	entity targ = toucher.enemy;

// see if any entities are in the way of the shot
	vector spot1 = toucher.origin + toucher.view_ofs;
	vector spot2 = targ.origin + targ.view_ofs;

	traceline (spot1, spot2, false, toucher);
	if(trace_fraction == 1)
		return;

	if (toucher.enemy)
	{
	  // make the monster tame
		toucher.oldenemy = toucher.enemy;
		toucher.enemy = NULL;
		if(toucher.th_walk)
		{
			setthink(toucher, toucher.th_walk);
			toucher.nextthink = time + 0.1;
		}
	}

	toucher.goalentity = toucher.movetarget = find(NULL, targetname, this.target);

	toucher.ideal_yaw = vectoyaw(toucher.goalentity.origin - toucher.origin);
	toucher.followtarget_time = time + 2;
	if(!toucher.movetarget)
	{
		if (toucher.oldenemy)
		{
			toucher.enemy = toucher.oldenemy;
			FoundTarget(toucher);
			return;
		}
		else
		{
			entity client = t_checkclient(toucher);
			if (client)
			{
				toucher.enemy = client;
				FoundTarget(toucher);
				return;
			}
			toucher.pausetime = -1;
			if(toucher.th_stand)
				toucher.th_stand(toucher);
		}
	}
}

void followtarget_f(entity this)
{
//	if (!this.targetname)
//      objerror ("monster_followtarget: no targetname");

	this.solid = SOLID_TRIGGER;
	settouch(this, t_followtarget);
	_setmodel(this, this.model); // set size and link into world
	set_movetype(this, MOVETYPE_NONE);
	this.modelindex = 0;
	this.model = "";
//   setsize (this, '-8 -8 -8', '8 8 8');

}

/*QUAKED path_follow (0.5 0.3 0) ?
Monsters will stop what they are doing and follow to the path
*/

spawnfunc(path_follow)
{
	followtarget_f(this);
}

/*QUAKED path_follow2 (0.5 0.3 0) (-8 -8 -8) (8 8 8)
Monsters will stop what they are doing and follow to the path
*/

spawnfunc(path_follow2)
{
	this.solid = SOLID_TRIGGER;
	settouch(this, t_followtarget);
	setsize (this, '-8 -8 -8', '8 8 8');
}


//============================================================================

/*
=============
range

returns the range catagorization of an entity reletive to this
0	melee range, will become hostile even if back is turned
1	visibility and infront, or visibility and show hostile
2	infront and show hostile
3	only triggered by damage
=============
*/
int range(entity this, entity targ)
{
	vector spot1 = this.origin + this.view_ofs;
	vector spot2 = targ.origin + targ.view_ofs;

	vector offset = '1 1 1';
	if(boxesoverlap(this.absmin - offset, this.absmax + offset, targ.absmin - offset, targ.absmax + offset))
		return RANGE_MELEE;

	vector ranges = RANGES_NORMAL;
	if((this.spawnflags & SPAWNFLAG_NEARSIGHTED) || this.monsterdef == MON_SQUEAK || this.monsterdef == MON_PVZOMBIE_BALLOON)
	{
		if(this.enemy)
			ranges = RANGES_NORMAL * 0.8;
		else
			ranges = RANGES_NEARSIGHTED;
	}
	else if(this.monsterdef == MON_CHICKEN)
		ranges = RANGES_CHICKEN; // little pecker

	if(vdist(spot1 - spot2, <, ranges.x))
		return RANGE_MELEE;
	if(vdist(spot1 - spot2, <, ranges.y))
		return RANGE_NEAR;
	if(vdist(spot1 - spot2, <, ranges.z))
		return RANGE_MID;
	return RANGE_FAR;
}

/*
=============
visible

returns true if the entity is visible to this, even if not infront()
=============
*/
bool visible(entity this, entity targ)
{
	vector spot1 = this.origin + this.view_ofs;
	vector spot2 = targ.origin + targ.view_ofs;
	traceline(spot1, spot2, MOVE_NOMONSTERS, this); // see through other monsters
	
	if(trace_inopen && trace_inwater)
		return false; // sight line crossed contents
	bool driving_check = true;
#ifdef FUNC_VEHICLE
	driving_check = (trace_ent.owner.driving != targ);
#endif
	if(trace_fraction == 1 && driving_check)
	{
		this.visible_distance = vlen(spot2 - spot1);
		return true;
	}

	return false;
}


/*
=============
infront

returns 1 if the entity is in front(in sight) of this
=============
*/
bool infront(entity this, entity targ)
{
	if(IS_PLAYER(this))
		makevectors(this.v_angle);
	else
		fixedmakevectors(this.angles);
	vector vec = normalize(targ.origin - this.origin);
	float dot = vec * v_forward;
	float dottarget = VISIONCONE_NORMAL;
	if(this.monsterdef == MON_SQUEAK)
		dottarget = 0; // target anything around
	else if(IS_PLAYER(this) || (this.spawnflags & SPAWNFLAG_NEARSIGHTED))
		dottarget = VISIONCONE_NEARSIGHTED;
	
	return (dot > dottarget);
}

/*======================================================================
 viswide (target entity)
  check to see if sightline is blocked by other monsters
  extra wide check using 3 traces, +/- 16 left/right and origin
  All three traces have to complete for a positive result
======================================================================*/
bool visblocked_wide(entity this, entity targ, vector s_ofset, vector t_ofset)
{
	vector spot3;
	vector tr_line = '0 0 0';
	bool tr_leftmon = false, tr_rightmon = false;
	fixedmakevectors(this.angles);

	// Traceline 1 - MIDDLE
	vector spot1 = this.origin + s_ofset_x * v_forward + s_ofset_y * v_right + s_ofset_z * v_up;
	vector spot2 = targ.origin + t_ofset;
	traceline (spot1, spot2, false, this);
	
	// Is trace entity the same as the target entity?
	if(trace_ent == targ)
		tr_line.x = 1;
	// Check for liquid surface block condition
	// Only need to do this once for the central traceline
	// If this fails then the left/right should as well
	if(trace_inopen && trace_inwater)
		tr_line.x = 0;

	// Traceline 2 - 32 units LEFT
	spot3 = spot1 - (v_right * 16);
	traceline(spot3, spot2, false, this);
	// Work out if clear shot, hit world or another entity
	if(trace_ent == targ)
		tr_line.y = 1;
	else if(trace_ent)
		tr_leftmon = true;

	// Traceline 3 - 32 units RIGHT
	spot3 = spot1 + (v_right * 16);
	traceline(spot3, spot2, false, this);
	// Work out if clear shot, hit world or another entity
	if(trace_ent == targ)
		tr_line.z = 1;
	else if(trace_ent)
		tr_rightmon = true;

	// Default = no clear shot (keep aim/moving)
	bool tr_result = true;
	// SIMPLE 3 complete traces = nothing blocking visibility
	if(tr_line.x + tr_line.y + tr_line.z == 3)
		tr_result = false;
	// Central trace is good but either side has hit something?
	else if(tr_line.x)
	{
		// Hit a monster on either side = always fail!
		if(tr_leftmon || tr_rightmon)
			tr_result = true;
		// The crssbow bolt is fired from the LEFT side, only right can be clear
		//else if(this.monsterdef == MON_DCROSSBOW)
		//{
		//	if(tr_line.y == 0 && tr_line.z == 1) tr_result = false;
		//}
		// Default - space available on either side
		else if(tr_line.y + tr_line.z == 1)
			tr_result = false;
	}

	return tr_result;
}

/*
=============
z_overlaps

returns 1 if the entity's bounds on z overlap those of monster
for checking if melee attacks are worthwhile
=============
*/
bool z_overlap(entity this, entity targ)
{
	return (this.absmin_z < targ.absmax_z && targ.absmin_z < this.absmax_z);
}


//============================================================================

int t_checknewclient(entity this, int check)
{
	int j;
	check = bound(1, check, maxclients);
	if(check == maxclients)
		j = 1;
	else
		j = check + 1;

	for( ; ; ++j)
	{
		// wrap around
		if(j == maxclients + 1)
			j = 1;
		// look up client
		entity ent = edict_num(j);
		// check if it is to be ignored, but never ignore the one we started on (prevent infinite loop)
		if(j != check && (wasfreed(ent) || ent.health <= 0 || (ent.flags & FL_NOTARGET)))
			continue;
		// found a valid client (possibly the same one again)
		break;
	}

	return j;
}

.int lastcheck;
.float lastchecktime;
entity t_checkclient(entity this)
{
#if 1
	// find a new check if on a new frame
	if(time - this.lastchecktime >= 0.1)
	{
		this.lastcheck = t_checknewclient(this, this.lastcheck);
		this.lastchecktime = time;
	}

	// return check if it might be visible
	entity ent = edict_num(this.lastcheck);
	if(wasfreed(ent) || ent.health <= 0 || (ent.flags & FL_NOTARGET))
		return NULL;

	// if current entity can't possibly see the check entity, return 0
	if(!checkpvs(this.origin + this.view_ofs, ent))
		return NULL;

	// might be able to see it
	return ent;
#else
	return checkclient(this);
#endif
}


//MED 10/18/96 added charmed stuff
//============================================================================
.float last_teleport; // for charmed monsters, to reduce lag
void UpdateCharmerGoal(entity this)
{
	if (this.huntingcharmer == 1)
	{
		entity targ = (this.trigger_field) ? this.trigger_field : spawn();
		this.trigger_field = targ;
		setorigin(targ,this.charmer.origin);
		this.huntingcharmer = 2;
		this.goalentity = targ;
	}
	else if (this.huntingcharmer == 2)
	{
		entity targ = this.trigger_field;
		// added a cooldown since traces aren't cheap (false economy, but whatever)
		if(time >= targ.last_teleport)
		{
			targ.last_teleport = time + 0.25;
			traceline(this.origin,this.charmer.origin,true,this);
			if (trace_fraction == 1.0)
			{
	//         dprint("can see ");
	//         dprint(vtos(this.charmer.origin));
	//         dprint("\n");
				setorigin(targ,this.charmer.origin);
			}
		}
	}
	else
	{
		vector d = normalize(this.origin - this.charmer.origin);
		entity targ = this.trigger_field;
		setorigin(targ, this.charmer.origin + (d*300));
	}
}

// addition by Mario: attempt to teleport to an empty space near the charmer
// TODO: specially try to avoid spawning infront of the player
void TeleportToTarget(entity this, entity targ, bool show_effect)
{
#if 0
	vector extrasize = '1 1 1' * MAX_CHARMER_DISTANCE;
	vector from = this.origin;
	if(MoveToRandomLocationWithinBounds(this, this.charmer.absmin - extrasize, this.charmer.absmax + extrasize,
											DPCONTENTS_SOLID | DPCONTENTS_CORPSE | DPCONTENTS_PLAYERCLIP, DPCONTENTS_SLIME | DPCONTENTS_LAVA | DPCONTENTS_SKY | DPCONTENTS_BODY | DPCONTENTS_DONOTENTER, 
											Q3SURFACEFLAG_SKY, 20, 64, 256, true))
	{
		// no special treatment needed, we're just using it as a position!
		this.mangle = '0 1 0' * this.angles_y;
		this.angles = '0 0 0';
		te_teleport(this.origin);
		te_teleport(from);
		UNSET_ONGROUND(this);
	}
#else
	// do an initial trace (cheaper than tracetoss) to make sure starting spot is safe, as an early return
	tracebox(targ.origin, this.mins, this.maxs, targ.origin, MOVE_NOMONSTERS, targ);
	if(trace_startsolid)
		return;

	makevectors(targ.angles);

	// randomly place the monster behind or to the side!
	// TODO: more variation? just need to avoid putting it infront!
	vector dir;
	float r = random();
	if(r < 0.33)
		dir = v_right;
	else if(r < 0.66)
		dir = -v_right;
	else
		dir = -v_forward;

	vector from = this.origin;
	vector oldvel = this.velocity;
	this.velocity = dir * 600 + v_up * 220;
	setorigin(this, targ.origin);
	tracetoss(this, targ);

	// didn't get far enough
	if(trace_startsolid || vdist(trace_endpos - targ.origin, <, 32))
	{
		setorigin(this, from);
		this.velocity = oldvel;
		return;
	}

	this.velocity = oldvel;
	setorigin(this, trace_endpos);
	if(show_effect)
	{
		te_teleport(this.origin);
		te_teleport(from);
	}
	UNSET_ONGROUND(this);
#endif
}

bool CanTeleportToTarget(entity this, entity targ, float tprange)
{
	if(!autocvar_sv_quake_pets_teleport || gametype == GAMETYPE_HORDE)
		return false;
	if(this.health <= 0)
		return false;
	if(!IS_ONGROUND(targ) && !(this.flags & FL_FLY))
		return false;
	if((this.monsterdef.spawnflags & MON_FLAG_STATIONARY) || intermission_running || cutscene_running)
		return false;

	return vdist(this.origin - targ.origin, >, tprange);
}

//============================================================================
void HuntCharmer(entity this)
{
	this.huntingcharmer = 1;
	UpdateCharmerGoal(this);
//	this.goalentity = this.charmer;
	setthink(this, this.th_walk);
	this.ideal_yaw = vectoyaw(this.goalentity.origin - this.origin);
	this.nextthink = time + 0.1;
}

//============================================================================
void FleeCharmer(entity this)
{
	this.huntingcharmer = 1;
	UpdateCharmerGoal(this);
	this.huntingcharmer = 3;
//	this.goalentity = this.charmer;
	setthink(this, this.th_walk);
//	this.ideal_yaw = vectoyaw(this.originthis.goalentity.origin - this.origin);
	this.nextthink = time + 0.1;
}

//============================================================================
void StopHuntingCharmer(entity this)
{
	this.goalentity = NULL;
	if (this.huntingcharmer > 1 && this.trigger_field)
		delete(this.trigger_field);
	this.trigger_field = NULL;
	this.huntingcharmer = 0;
	setthink(this, this.th_stand);
	this.nextthink = time + 0.1;
}


//============================================================================

void HuntTarget(entity this)
{
	this.goalentity = this.enemy;
	if(this.th_run)
	{
		setthink(this, this.th_run);
		this.nextthink = time + 0.1;
	}
	this.ideal_yaw = vectoyaw(this.enemy.origin - this.origin);
	this.attack_finished = time + 1; // initial delay for attacking
}

void SUB_UseTargets_Ex(entity this, entity actor, entity trigger, int skiptargets, bool nomessage);
void FoundTarget(entity this)
{
	// prevent getting stuck without an enemy (some triggers set the think frame to this)
	bool nyx_invis = (this.enemy.m_champion == CHAMPION_Nyx && STAT(NYX_INVIS, this.enemy));
	if(!this.enemy || this.enemy.health <= 0 || (this.enemy.flags & FL_NOTARGET) || nyx_invis)
	{
		this.enemy = NULL;
		if(this.th_stand)
		{
			setthink(this, this.th_stand);
			this.nextthink = time + 0.1;
		}
		return;
	}

	if(IS_PLAYER(this.enemy))
	{
		if(this.charmed) // && (this.charmer == this.enemy || this.charmer == this.enemy.charmer))
		{
			this.enemy = NULL;
			return;
		}

		// let other monsters see this monster for a while
		sight_entity = this;
		sight_entity_time = time;
	}
	else if(this.charmed && this.enemy.charmed) //&& (this.charmer == this.enemy.charmer))
	{
		this.enemy = NULL;
		return;
	}

	Monster mon = this.monsterdef;
	if(!(this.spawnflags & MONSTER_NOSIGHTSOUND) && mon.mr_sight && !mon.mr_sight(mon, this))
		return;

	if((this.spawnflags & MONSTER_WAKETRIGGER) && this.target4 && this.target4 != "")
	{
		SUB_UseTargets_Ex(this, this.enemy, this.enemy, BIT(1) | BIT(2) | BIT(3), false);
		this.target4 = "";
	}

	if(IS_PLAYER(this.enemy) && !this.is_frozen && this.target && this.target != "" && (this.spawnflags & SPAWN_ALT_TARG) && IsQBJMap())
	{
		SUB_UseTargets_Ex(this, this.enemy, this.enemy, BIT(2) | BIT(3) | BIT(4), false);
		this.target = string_null;
	}

	// initial jump when angry - from Copper
	if(this.move_movetype == MOVETYPE_STEP && this.movedir != '0 0 0')
	{
		this.velocity = this.movedir;
		UNSET_ONGROUND(this);
		this.movedir = '0 0 0';	// don't leap again if an infight starts
	}

	this.show_hostile = time + 1;		// wake up other monsters
	this.aggro_time = time; // stay on target for a bit
	HuntTarget(this);
}

/*
===========
FindTarget

Self is currently not attacking anything, so try to find a target

Returns true if an enemy was sighted

When a player fires a missile, the point of impact becomes a fakeplayer so
that monsters that see the impact will respond as if they had seen the
player.

To avoid spending too much time, only a single client(or fakeclient) is
checked each frame.  This means multi player games will have slightly
slower noticing monsters.
============
*/
bool FindTarget(entity this)
{
	entity client = NULL;

	// First, if we are attacking friends, try to find another friend
	if((this.spawnflags & MONSTER_ATTACK_FRIEND) && this.target && this.target != "" && IsMGMap())
	{
		RandomSelection_Init();
		FOREACH_ENTITY_STRING(targetname, this.target,
		{
			if(!it.takedamage)
				continue;
			RandomSelection_AddEnt(it, 1, 1);
		});

		entity f = RandomSelection_chosen_ent;
		if(f)
		{
			this.enemy = f;
			FoundTarget(this);
			return true;
		}
	}

// if the first spawnflag bit is set, the monster will only wake up on
// really seeing the player, not another monster getting angry

// spawnflags & 3 is a big hack, because zombie crucified used the first
// spawn flag prior to the ambush flag, and I forgot about it, so the second
// spawn flag works as well
	//MED 10/17/96 added charmed stuff
	if(this.charmed)
	{
		//this.effects |= EF_DIMLIGHT;
		if(this.huntingcharmer > 0)
		{
			float tp_maxrange = 1024;
			if(this.grinch_max) // TODO: allow customising
				tp_maxrange = 512;
			if(IS_PLAYER(this.charmer) && time >= this.charmer.last_teleport && CanTeleportToTarget(this, this.charmer, tp_maxrange))
			{
				this.charmer.last_teleport = time + 0.25;
				TeleportToTarget(this, this.charmer, true);
			}

			UpdateCharmerGoal(this);
//          this.goalentity = this.charmer;
			if(vdist(this.origin - this.goalentity.origin, <, MIN_CHARMER_DISTANCE))
			{
//              dprint("stopping\n");
				if((this.huntingcharmer == 3) && (vdist(this.origin - this.goalentity.origin, >, TOOCLOSE_CHARMER_DISTANCE)))
					return false;
//              this.huntingcharmer = 0;
				StopHuntingCharmer(this);
				return true;
			}
		}
		else if(vdist(this.origin - this.charmer.origin, >, MAX_CHARMER_DISTANCE))
		{
//          this.huntingcharmer = 1;
//          dprint("hunting\n");
			HuntCharmer(this);
			return false;
		}
		else if(vdist(this.origin - this.charmer.origin, <, TOOCLOSE_CHARMER_DISTANCE))
		{
//          this.huntingcharmer = 1;
//          dprint("fleeing\n");
			FleeCharmer(this);
			return false;
		}
	}

	if((this.spawnflags & 4) && IsImpelMap())
		return false;

	if((this.spawnflags & MONSTER_IGNOREPLAYER) && !IsMGMap())
		return false;

	if(this.monsterdef.spawnflags & MON_FLAG_IGNOREPLAYER)
		return false;

	// if the first spawnflag bit is set, the monster will only wake up on
	// really seeing the player, not another monster getting angry

	// in tower defence, bosses always fight players
	if(gametype == GAMETYPE_TD && !this.charmed && this.category == CATEGORY_MONSTER && !(this.monsterdef.spawnflags & MONSTER_TYPE_BOSS))
	{
		entity selected = NULL;
		float dist = 256;
		FOREACH_ENTITY_RADIUS(this.origin, dist, it != this && it.monster_attack && !(it.flags & FL_NOTARGET) && it.health > 0,
		{
			if(it.clipgroup && it.clipgroup == this.clipgroup)
				continue;
			if(IS_PLAYER(it) && vdist(it.origin - this.origin, >, 64))
				continue; // for players, reduce the range further?
			dist = 256;
			if(this.monsterdef == MON_PVZOMBIE_BALLOON && it.classname != "td_tower")
				dist *= 0.5;
			if(visible(this, it) && this.visible_distance < dist)
			{
				selected = it;
				dist = this.visible_distance;
			}
		});
		if(!selected)
			return false;

		client = selected;
	}
	else if(sight_entity_time >= time - 0.1 && !(this.spawnflags & 3) && !this.charmed)
	{
		// spawnflags & 3 is a big hack, because zombie crucified used the first
		// spawn flag prior to the ambush flag, and I forgot about it, so the second
		// spawn flag works as well
		client = sight_entity;
		if(client.enemy == this.enemy)
			return true;
	}
	else if(this.charmed)
	{
		entity selected = NULL;
		float dist = CHARMED_RADIUS;
		FOREACH_ENTITY_RADIUS(this.origin, CHARMED_RADIUS, IS_MONSTER(it) && !(it.flags & FL_NOTARGET) && it.health > 0,
		{
			if(this.monsterdef != MON_SQUEAK && (it.monsterdef.spawnflags & MONSTER_TYPE_UNDEAD))
				continue;
			if(!this.th_missile && (it.flags & FL_FLY))
				continue;
			if(visible(this, it) && this.visible_distance < dist)
			{
				if(it != this && it != this.charmer && it.charmer != this.charmer)
				{
					selected = it;
					dist = this.visible_distance;
				}
			}
		});
		if(!selected)
			return false;

		client = selected;
	}
	else
	{
		client = t_checkclient(this);
		if(!client)
			return false;	// current check entity isn't in PVS
	}

	if(client == this.enemy)
		return false;

	if(client.m_champion == CHAMPION_FloydChamp)
		return false; // TODO: champion hook here?
	if(client.m_champion == CHAMPION_Nyx && STAT(NYX_INVIS, client))
		return false;

	if(!this.charmed && (client.flags & FL_NOTARGET))
		return false;
	if(StatusEffects_active(STATUSEFFECT_Invisibility, client))
		return false;

	if(this.monsterdef.spawnflags & MON_FLAG_NOTARGET)
		return false;

	if(!angry_monsters)
	{
		int r = range(this, client);
		if(r == RANGE_FAR && !(this.monsterdef.spawnflags & MONSTER_TYPE_BOSS) && this.monsterdef != MON_SNOWMAN) // give bosses a further range TODO: allow customisation!
			return false;
			
		if(!visible(this, client))
			return false;

		if(this.charmed) { /* do nothing */ }
		else if(r == RANGE_NEAR)
		{
			if(client.show_hostile < time && !infront(this, client))
				return false;
			if(client.show_hostile < time && (this.monsterdef.spawnflags & MON_FLAG_LOOKAT) && !infront(client, this))
				return false;
		}
		else if(r == RANGE_MID)
		{
			if( /* client.show_hostile < time || */ !infront(this, client))
				return false;
			if((this.monsterdef.spawnflags & MON_FLAG_LOOKAT) && !infront(client, this))
				return false;
		}
	}
	else if(this.enemy)
	{
		if(!visible(this, client))
			return false;
	}
	
//
// got one
//
	this.enemy = client;
	if(!this.charmed && !this.enemy.charmed && !IS_PLAYER(this.enemy) && !this.enemy.monster_attack)
	{
		this.enemy = this.enemy.enemy;
		if((!IS_PLAYER(this.enemy) && !this.enemy.monster_attack) || this.enemy.health < 1 || (this.enemy.flags & FL_NOTARGET))
		{
			this.enemy = NULL;
			return false;
		}
	}

	if(!(this.monsterdef.spawnflags & MON_FLAG_NOAGGRO))
		FoundTarget(this);

	return true;
}

string footstep_sound(string input, int index)
{
	index = bound(1, index, 5); // only 5 sounds
	return strcat("steps/", input, ftos(index), ".wav");
}

/*======================================================================
 monster_footstep
  This function will play a footstep sound
  * Types : Slow, Drag, Light, Medium, Heavy, Large
  * called from animation blocks to sync with sound
======================================================================*/
void monster_footstep(entity this, bool altfoot)
{
	float footvol;
	int footstep, footstepnext;

	if(this.health < 1)
		return;
	if(this.move_movetype == MOVETYPE_NOCLIP)
		return;
	if(this.watertype < CONTENT_EMPTY)
		return;
	if(this.steptype == FS_FLYING)
		return;
	
	// Wide volume range for player
	if(IS_PLAYER(this))
		footvol = 0.2 + random()*0.6;
	// feetsteps need to be louder during combat
	else if(this.enemy)
		footvol = 1;
	// Dogs have too many legs making noise, reduce volume	
	// TODO?
	else if(this.monsterdef == MON_ROTTWEILER)
		footvol = 0.2 + random()*0.6;
	// Slight random volume level out of combat
	else
		footvol = 0.7 + random()*0.3;
	
	// Decide which foot sound to play, long live clubfoot!
	if(altfoot)
	{
		// Switch to ALTernative foot sound
		footstep = this.altsteptype;
		if(this.altsteplast < 1)
			this.altsteplast = rint(1 + random() * 4);

		// Increase footstep sound index by one 
		footstepnext = rint(this.altsteplast + 1);
		// Every loop around, randomly reset
		if(footstepnext > 5)
			footstepnext = rint(1 + random() * 4);
		this.altsteplast = footstepnext;
	}
	else
	{
		// Setup last footstep sound
		footstep = this.steptype;
		if(this.steplast < 1)
			this.steplast = rint(1 + random() * 4);

		// Player is randomly selected footsteps
		if(IS_PLAYER(this))
		{
			// Quake random function is not really super random
			// Probably a bad seed starting point for function
			// Use 3 randoms to create something more random!
			footstepnext = rint(this.steplast + random() + random() + random());
			if(footstepnext > 5)
				footstepnext -= 5;
		}
		else
		{
			// Increase footstep sound index by one 
			footstepnext = rint(this.steplast + 1);
			// Every loop around, randomly reset
			if(footstepnext > 5)
				footstepnext = rint(1 + random() * 4);
		}

		// update last footstep index
		this.steplast = footstepnext;
	}
	
	// Cycle through all footstep types and work out correct sound file
	// All footstep types reduced down to 5 possible choices (speed things up)
	// Could store sound files with entity and cycle round quicker, req more memory
	// re-checking the sound file every footstep is costly on time
	// Luckly most footstep sounds are several frames apart (too noisy as well)
	string stepsound = "misc/null.wav";
	switch(footstep)
	{
		case FS_TYPELIGHT: stepsound = footstep_sound("light", footstepnext); break;
		case FS_TYPEMEDIUM: stepsound = footstep_sound("medium", footstepnext); break;
		case FS_TYPEHEAVY: stepsound = footstep_sound("heavy", footstepnext); break;
		case FS_TYPELARGE: stepsound = footstep_sound("large", footstepnext); break;
		case FS_TYPEGIANT: stepsound = footstep_sound("giant", footstepnext); break;
		case FS_TYPECUSTOM:
		{
			// Custom feet sounds (usually boss type creatures)
			if(footstepnext < 2) stepsound = this.stepc1;
			else if(footstepnext < 3) stepsound = this.stepc2;
			else if(footstepnext < 4) stepsound = this.stepc3;
			else if(footstepnext < 5) stepsound = this.stepc4;
			else stepsound = this.stepc5;
			break;
		}
		case FS_TYPEDRAG: stepsound = footstep_sound("drag", footstepnext); break;
		default: stepsound = footstep_sound("slow", footstepnext); break;
	}
	
	// Play the sound (large feet need to be heard further away)
	if(footstep == FS_TYPELARGE)
		_sound(this, CH_VOICE, stepsound, footvol, ATTN_FEETL);
	else
		_sound(this, CH_VOICE, stepsound, footvol, ATTN_FEET);
}

// we abuse the sound system but these are server-sent sounds
PRECACHE(MonsterFootsteps)
{
	precache_sound("steps/slow1.wav");
	precache_sound("steps/slow2.wav");
	precache_sound("steps/slow3.wav");
	precache_sound("steps/slow4.wav");
	precache_sound("steps/slow5.wav");

	precache_sound("steps/drag1.wav");
	precache_sound("steps/drag2.wav");
	precache_sound("steps/drag3.wav");
	precache_sound("steps/drag4.wav");
	precache_sound("steps/drag5.wav");

	precache_sound("steps/light1.wav");
	precache_sound("steps/light2.wav");
	precache_sound("steps/light3.wav");
	precache_sound("steps/light4.wav");
	precache_sound("steps/light5.wav");

	precache_sound("steps/medium1.wav");
	precache_sound("steps/medium2.wav");
	precache_sound("steps/medium3.wav");
	precache_sound("steps/medium4.wav");
	precache_sound("steps/medium5.wav");

	precache_sound("steps/heavy1.wav");
	precache_sound("steps/heavy2.wav");
	precache_sound("steps/heavy3.wav");
	precache_sound("steps/heavy4.wav");
	precache_sound("steps/heavy5.wav");

	precache_sound("steps/large1.wav");
	precache_sound("steps/large2.wav");
	precache_sound("steps/large3.wav");
	precache_sound("steps/large4.wav");
	precache_sound("steps/large5.wav");

	precache_sound("steps/giant1.wav");
	precache_sound("steps/giant2.wav");
	precache_sound("steps/giant3.wav");
	precache_sound("steps/giant4.wav");
	precache_sound("steps/giant5.wav");
}


//=============================================================================

void ai_forward(entity this, float dist)
{
	t_walkmove(this, this.angles_y, dist);
}

void ai_back(entity this, float dist)
{
	t_walkmove(this, (this.angles_y+180), dist);
}


/*
=============
ai_pain

stagger back a bit
=============
*/
void ai_pain(entity this, float dist)
{
	ai_back(this, dist);
/*
	float away = anglemods(vectoyaw(this.origin - this.enemy.origin) 
	+ 180*(random()- 0.5) );
	
	t_walkmove(this, away, dist);
*/
}

/*
=============
ai_painforward

stagger back a bit
=============
*/
void ai_painforward(entity this, float dist)
{
	t_walkmove(this, this.ideal_yaw, dist);
}

/*
=============
ai_walk

The monster is walking its beat
=============
*/
void ai_walk(entity this, float dist)
{
	if(!IS_MONSTER(this))
		return;
	// check for noticing a player
	if(FindTarget(this))
		return;

	t_movetogoal(this, dist);

	if(this.huntingcharmer)
		this.nextthink = time + ((this.nextthink - time) / 2);
}


/*
=============
ai_stand

The monster is staying in one place for a while, with slight angle turns
=============
*/
void ai_stand(entity this)
{
	if(FindTarget(this))
		return;

	// for physics
	if(IS_ONGROUND(this) && !t_checkbottom(this))
		UNSET_ONGROUND(this);

	if(this.pausetime != -1 && time > this.pausetime)
	{
		setthink(this, this.th_walk);
		this.nextthink = time + 0.1;
	}
}

/*
=============
ai_turn

don't move, but turn towards ideal_yaw
=============
*/
void ai_turn(entity this)
{
	if(FindTarget(this))
		return;
	
	changeyaw(this);
}

//MED 11/10/96 added ai_turn_in_place
/*
=============
ai_turn_in_place

don't move, but turn towards ideal_yaw
=============
*/
void ai_turn_in_place(entity this)
{
	this.nextthink = time + 0.1;
	this.enemy_yaw = vectoyaw(this.enemy.origin - this.origin);
	float delta = fabs(this.angles_y - this.enemy_yaw);
	if (delta > MIN_ANGLE_DELTA)
	{
		this.ideal_yaw = this.enemy_yaw;
		changeyaw(this);
	}
	else
		setthink(this, this.th_run);
}

//=============================================================================

vector ai_steerto(entity this, vector targ_org, float turnrate)
{
	vector desireddir = normalize(targ_org - this.origin);
	vector olddir = normalize(this.velocity);
	vector newdir = normalize(olddir + desireddir * turnrate);

	return newdir;
}

void ai_accelerate(entity this, float dt, vector wishdir, float vel, float wishspeed, float accel_rate)
{
	// copied from PM_Accelerate
	float currentspeed = (this.velocity * wishdir);
	float addspeed = wishspeed - currentspeed;
	if(addspeed > 0)
	{
		float accelspeed = accel_rate * dt * wishspeed;
		if(accelspeed > addspeed)
			accelspeed = addspeed;

		this.velocity += accelspeed * wishdir;
	}
}

/*
=============
ChooseTurn
=============
*/
void ChooseTurn(entity this, vector dest3)
{
	vector dir = this.origin - dest3;
	vector newdir = vec2(trace_plane_normal.y, trace_plane_normal.x);
	
	if(dir * newdir > 0)
	{
		dir.x = 0 - trace_plane_normal.y;
		dir.y = trace_plane_normal.x;
	}
	else
	{
		dir.x = trace_plane_normal.y;
		dir.y = 0 - trace_plane_normal.x;
	}

	dir.z = 0;
	this.ideal_yaw = vectoyaw(dir);	
}

/*
============
FacingIdeal

============
*/
bool FacingIdeal(entity this)
{
	float delta = anglemods(this.angles_y - this.ideal_yaw);
	if(delta > 45 && delta < 315)
		return false;
	return true;
}


//=============================================================================

bool CheckAnyAttack(entity this)
{
	if(!this.enemy_visible)
		return false;
	if(this.checkattack)
		return this.checkattack(this);
	return CheckAttack(this);
}


/*
=============
ai_run_melee

Turn and close until within an angle to launch a melee attack
=============
*/
void ai_run_melee(entity this)
{
	this.ideal_yaw = this.enemy_yaw;
	changeyaw(this);

	if(this.th_melee && FacingIdeal(this))
	{
		this.th_melee(this);
		this.attack_state = AS_STRAIGHT;
	}
}


/*
=============
ai_run_missile

Turn in place until within an angle to launch a missile attack
=============
*/
void ai_run_missile(entity this)
{
	this.ideal_yaw = this.enemy_yaw;
	changeyaw(this);
	if(this.th_missile && FacingIdeal(this))
	{
		this.th_missile(this);
		this.attack_state = AS_STRAIGHT;
	}
}


/*
=============
ai_run_slide

Strafe sideways, but stay at approximately the same range
=============
*/
void ai_run_slide(entity this, float dist)
{
	this.ideal_yaw = this.enemy_yaw;
	changeyaw(this);
	float ofs = (this.lefty) ? 90 : -90;
	
	if(t_walkmove(this, this.ideal_yaw + ofs, dist))
		return;
		
	this.lefty = 1 - this.lefty;
	
	t_walkmove(this, this.ideal_yaw - ofs, dist);
}


//MED
/*
=============
ai_run_dodge

Strafe sideways, but continue moving towards the enemy
Used by the Scourge.
=============
*/
void ai_run_dodge(entity this, float dist)
{
/*
// attempt to jump over missiles
   if (this.enemy.weaponframe == 1)
	  {
	  if (this.flags & FL_ONGROUND)
		 {
		 this.origin_z = this.origin_z + 1;
		 this.velocity = this.velocity + '0 0 500';
		 this.flags = this.flags - FL_ONGROUND;
		 }
	  this.ltime = this.ltime + 1.0;
	  }
*/
	this.nextthink = time + 0.1;

	float ofs = (this.lefty) ? 40 : -40;

	if(time > this.ltime)
	{
		this.lefty = 1 - this.lefty;
		this.ltime = time + 0.8;
	}

	float newyaw = this.enemy_yaw + ofs;
	this.ideal_yaw = this.enemy_yaw;
	if(t_walkmove(this, newyaw, dist))
	{
		changeyaw(this);
		return;
	}

	this.lefty = 1 - this.lefty;
	this.ltime = time + 0.8;
	newyaw = this.enemy_yaw - ofs;
	this.ideal_yaw = this.enemy_yaw;
	t_walkmove(this, newyaw, dist);
	changeyaw(this);
}


/*
=============
ai_run

The monster has an enemy it is trying to kill
=============
*/
.bool run_straight;
.float endtime; // reused
void ai_run(entity this, float dist)
{
	if(!IS_MONSTER(this))
		return;
// see if the enemy is dead
	bool nyx_invis = (this.enemy.m_champion == CHAMPION_Nyx && STAT(NYX_INVIS, this.enemy));
	if(wasfreed(this.enemy) || this.enemy.health <= 0 || (this.charmed && (this.charmer == this.enemy)) || (this.enemy.flags & FL_NOTARGET) || nyx_invis)
	{
		this.enemy = NULL;
		if(this.charmed)
		{
			HuntCharmer(this);
			return;
		}
	// FIXME: look all around for other targets
		nyx_invis = (this.oldenemy.m_champion == CHAMPION_Nyx && STAT(NYX_INVIS, this.oldenemy));
		if(this.oldenemy.health > 0 && !(this.oldenemy.flags & FL_NOTARGET) && !StatusEffects_active(STATUSEFFECT_Invisibility, this.oldenemy) && !nyx_invis)
		{
			this.enemy = this.oldenemy;
			HuntTarget(this);
		}
		else
		{
			if(this.movetarget)
			{
				this.goalentity = this.movetarget;
				this.th_walk(this);
			}
			else
				this.th_stand(this);
			return;
		}
	}

	this.show_hostile = time + 1; // wake up other monsters

// check knowledge of enemy
	this.enemy_visible = visible(this, this.enemy);
	if(this.enemy_visible)
		this.search_time = time + 5;

// look for other coop players
	if(coop && this.search_time < time && !this.charmed)
	{
		if(FindTarget(this))
			return;
	}

	//this.enemy_infront = infront(this, this.enemy);
	this.enemy_range = range(this, this.enemy);
	this.enemy_yaw = vectoyaw(this.enemy.origin - this.origin);
	
	if(this.attack_state == AS_MISSILE)
	{
//dprint("ai_run_missile\n");
		ai_run_missile(this);
		return;
	}
	if(this.attack_state == AS_MELEE)
	{
//dprint("ai_run_melee\n");
		ai_run_melee(this);
		return;
	}

	if(CheckAnyAttack(this))
		return;					// beginning an attack
		
	if(this.attack_state == AS_SLIDING)
	{
		ai_run_slide(this, dist);
		return;
	}

	if (this.attack_state == AS_DODGING)
	{
		ai_run_dodge(this, dist);
		return;
	}

//MED 11/11/96
	if(this.run_straight && time > this.endtime)
	{
		this.run_straight = false;
		bool axis = t_walkmove(this, this.angles_y, dist);
		if (!axis)
		{
			this.endtime = time + 3;
			t_movetogoal(this, dist); // fall back to normal Quake movement behavior.
		}
//      else
//         changeyaw();
	}
	else
	{
		t_movetogoal(this, dist); // fall back to normal Quake movement behavior.
	}
}
