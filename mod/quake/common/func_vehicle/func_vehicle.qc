#include "func_vehicle.qh"

#include "func_vehicle_builtins.qh"

#ifdef SVQC

void PushAndDamageThink(entity this)
{
	entity e = this.p_damage_next;
	while(e)
	{
		T_Damage(e, this, this, e.p_damage_val, DEATH_CRUSH.m_id);
		e.p_damage_val = 0;
		entity temp = e.p_damage_next;
		e.p_damage_next = NULL;
		e = temp;
	}
	this.p_damage_next = NULL;

	this.nextthink = time + 0.2;
}

// FIXME: need to take attacker mass into account
void PushAndDamageTarget(entity instigator, entity targ)
{
	vector vel = instigator.velocity;
	if(!p_damage_thinker)
	{
		p_damage_thinker = new(p_damage_thinker);
		setthink(p_damage_thinker, PushAndDamageThink);
		p_damage_thinker.nextthink = time + 0.2;
	}

	if(IS_MONSTER(targ) || IS_PLAYER(targ))
	{
		if(vdist(vel, >, 100))
		{
			float len = vlen(vel);
			UNSET_ONGROUND(targ);
			targ.velocity += vel * 0.035;
			targ.velocity_z += (len * 0.02);

			float contains = false;
			entity e = p_damage_thinker.p_damage_next;
			while(e)
			{
				if(e == targ)
				{
					contains = true;
					break;
				}
				e = e.p_damage_next;
			}

			if(!contains)
			{
				targ.p_damage_next = p_damage_thinker.p_damage_next;
				p_damage_thinker.p_damage_next = targ;
			}
			targ.p_damage_val += len * 0.01;
		}
	}
}

void PhysCrush(entity this, entity blocker)
{
	PushAndDamageTarget(blocker, this);
}

void Car_TirePlace(entity car, entity tire)
{
	vector base_position;
	if(!tire)
		return;

	entity tireparticle = tire.enemy;

	traceline(tireparticle.origin, tireparticle.origin - tireparticle.lmat_up * tire.frags, true, tire);
	tire.oldorigin = tire.origin;
	if(trace_fraction == 1 || trace_plane_normal_z > 0.7)
	{
		float tracelen = fabs(tireparticle.physobj_spring_length + tireparticle.relative_size);
		tire.frags = min(tire.frags + frametime*30, tracelen*trace_fraction);
		tire.punchangle = trace_endpos + tireparticle.lmat_up * tireparticle.relative_size;
		tire.punchangle -= tireparticle.origin;
		base_position = car.physobj_p1.origin + car.lmat_forward*tire.relative_org_x + car.lmat_left*tire.relative_org_y + car.lmat_up*tire.relative_org_z;
		setorigin(tire, base_position + tire.punchangle);
	}
	else
	{
		base_position = car.physobj_p1.origin + car.lmat_forward*tire.relative_org_x + car.lmat_left*tire.relative_org_y + car.lmat_up*tire.relative_org_z;
		setorigin(tire, base_position + tire.punchangle);
	}
}

void Car_PlaceTires(entity car)
{
	Car_TirePlace(car, car.backleft.enemy);
	Car_TirePlace(car, car.backright.enemy);
	Car_TirePlace(car, car.frontleft.enemy);
	Car_TirePlace(car, car.frontright.enemy);
}

void Car_ChassiThink(entity this)
{
	entity car = this.realowner;

	if(!car.driving)
	{
		car.backleft.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
		car.backright.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
		car.frontleft.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
		car.frontright.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
	}

	this.nextthink = time;
}

void Tracer_Think(entity this)
{
	traceline(this.origin, this.origin + normalize(this.velocity) * (this.frame + 1) * 32, false, this);
	if(trace_fraction < 1.0 || time > this.attack_finished)
		setthink(this, SUB_Remove);

	this.nextthink = time;
}

void Gun_Turn(entity this, float turn, float pitch)
{
	if(!this.driving)
		return;
	float f = 125;
	entity car = this.driving;
	entity base = car.gun;
	if(!base)
		return;
	entity swivel = base.gun;
	if(!swivel || !swivel.modelindex)
		return;
	entity body = swivel.gun;
	entity barrel = body.gun;
	float want_yaw = turn - swivel.base_pose_y;
	swivel.ideal_yaw = MoveTowardsAngle(swivel.ideal_yaw, want_yaw, f*frametime);
	makevectors(swivel.base_pose);
	matrix_forward = v_forward;
	matrix_left = -v_right;
	matrix_up = v_up;
	Matrix_RotateByAxisAngle('0 0 1', swivel.ideal_yaw);
	swivel.relative_forward = matrix_forward;
	swivel.relative_left = matrix_left;
	swivel.relative_up = matrix_up;

	body.relative_org = RotateVectorAxisAngle(body.base_org - swivel.base_org, '0 0 1', -swivel.ideal_yaw) + swivel.base_org;
	barrel.relative_org = RotateVectorAxisAngle(barrel.base_org - swivel.base_org, '0 0 1', -swivel.ideal_yaw) + swivel.base_org;

	want_yaw = bound(-25, pitch, 90) - body.base_pose_x;
	body.ideal_yaw = MoveTowardsAngle(body.ideal_yaw, want_yaw, f*frametime);
	Matrix_RotateByAxisAngle(matrix_left, body.ideal_yaw);
	body.relative_forward = matrix_forward;
	body.relative_left = matrix_left;
	body.relative_up = matrix_up;

	barrel.relative_org = RotateVectorAxisAngle(barrel.relative_org - body.relative_org, matrix_left, -body.ideal_yaw) + body.relative_org;

	if(this.button0)
	{
		barrel.yaw_speed = -1500*frametime;
		if(car.attack_finished <= time)
		{
			car.attack_finished = time + 0.06;

			vector ang = body.angles;
			ang_x = -ang_x;
			makevectors(ang);

			_sound(barrel, CH_WEAPON_SINGLE, "weapons/grenade.wav", 1, ATTN_NORM);

			vector src = body.origin + v_forward*10;

			vector spread = '0.01 0.01 0';

			vector direction = v_forward + crandom()*spread_x*v_right + crandom()*spread_y*v_up;

			traceline(src, src + direction*4096, false, this);

			//if (car.frags % 3 == 0)
			{
				float barrel_len = 29;
				float len = vlen(trace_endpos - src) - barrel_len;
				if(len >= 32) // we have space to spawn a tracer
				{
					src += direction * barrel_len;
					float fram = min(15, len / 32);
					entity tracer = spawn();
					tracer.classname = "tracer";
					_setmodel(tracer, "progs/tracer.mdl");
					setsize(tracer, '0 0 0', '0 0 0');
					tracer.frame = fram - 1;
					tracer.attack_finished = time + 3;

					// random pos style
					//vector endpos = trace_endpos - direction * fram * 32;
					//vector pos = lerpVector(src, endpos, random());
					//setorigin(tracer, pos);
					//tracer.think = SUB_Remove;
					//tracer.nextthink = time + 0.1;

					// fly style
					setorigin(tracer, src);
					set_movetype(tracer, MOVETYPE_FLY);
					tracer.velocity = normalize(direction) * 10000;
					tracer.angles = body.angles;
					setthink(tracer, Tracer_Think);
					tracer.nextthink = time;
				}
			}
			car.frags++;
			if(trace_fraction != 1.0)
			{
				vector vel = normalize(direction + v_up*crandom() + v_right*crandom());
				vel = vel + 2*trace_plane_normal;
				vel = vel * 200;

				vector org = trace_endpos - direction*4;

				if(trace_ent.takedamage)
				{
					SpawnBlood(org, vel*0.2, 10, trace_ent);
					T_Damage(trace_ent, this, this, 10, DEATH_CRUSH.m_id);
				}
				else
				{
					te_gunshot(org);
				}
			}

		}
	}
	else
		barrel.yaw_speed = MoveTowards(barrel.yaw_speed, 0, 10 * frametime);

	barrel.ideal_yaw += barrel.yaw_speed;
	Matrix_RotateByAxisAngle(matrix_forward, barrel.ideal_yaw);
	barrel.relative_forward = matrix_forward;
	barrel.relative_left = matrix_left;
	barrel.relative_up = matrix_up;
}

entity FindStaticOfName(string name, entity obj)
{
	entity e = obj.physobj_staticlist;
	while(e)
	{
		if(e.netname == name)
			return e;
		e = e.physobj_next;
	}
	return NULL;
}

void Car_ExtraThink(entity this);
void Car_InitVehicle(entity car)
{
	entity e = car.physobj_particlelist;
	//if (car.chase_settings == '0 0 0') car.chase_settings = '150 0 50';
	bool hasPoweredWheel = false;
	while (e)
	{
		if(e.netname == "frontright")
			car.frontright = e;
		else if(e.netname == "frontleft")
			car.frontleft = e;
		else if(e.netname == "backright")
			car.backright = e;
		else if(e.netname == "backleft")
			car.backleft = e;
		if(e.physobj_flags & PHFLAGS_POWERED)
			hasPoweredWheel = true;
		e = e.physobj_next;
	}
	bool hasStabilizer = false;
	if(car.frontright && car.frontleft)
	{
		e = car.physobj_sticklist;
		while (e)
		{
			if(e.physobj_p1 == car.frontright || e.physobj_p2 == car.frontright)
			{
				if(e.physobj_p1 == car.frontleft || e.physobj_p2 == car.frontleft)
				{
					e.physobj_flags |= PHFLAGS_STABILIZERBAR;
					hasStabilizer = true;
					break;
				}
			}
			e = e.physobj_next;
		}
		if(!hasStabilizer)
		{ // we better make one then
			e = Phys_ObjectAddStick(car.frontright, car.frontleft, car);
			e.physobj_flags |= PHFLAGS_STABILIZERBAR;
		}
	}
	hasStabilizer = false;
	if(car.backright && car.backleft)
	{
		e = car.physobj_sticklist;
		while (e)
		{
			if(e.physobj_p1 == car.backright || e.physobj_p2 == car.backright)
			{
				if(e.physobj_p1 == car.backleft || e.physobj_p2 == car.backleft)
				{
					e.physobj_flags |= PHFLAGS_STABILIZERBAR;
					hasStabilizer = true;
					break;
				}
			}
			e = e.physobj_next;
		}
		if(!hasStabilizer)
		{
			// we better make one then
			e = Phys_ObjectAddStick(car.backright, car.backleft, car);
			e.physobj_flags |= PHFLAGS_STABILIZERBAR;
		}
		if(!hasPoweredWheel)
		{
			// make back wheels powered if none were defined
			car.backright.physobj_flags |= PHFLAGS_POWERED;
			car.backleft.physobj_flags |= PHFLAGS_POWERED;
		}
	}
	e = car.physobj_staticlist;
	while (e)
	{
		if(e.netname == "frontright")
		{
			car.frontright.enemy = e;
			e.enemy = car.frontright;
		}
		else if(e.netname == "frontleft")
		{
			car.frontleft.enemy = e;
			e.enemy = car.frontleft;
		}
		else if(e.netname == "backright")
		{
			car.backright.enemy = e;
			e.enemy = car.backright;
		}
		else if(e.netname == "backleft")
		{
			car.backleft.enemy = e;
			e.enemy = car.backleft;
		}
		else if(e.netname == "chassis")
		{
			setthink(e, Car_ChassiThink);
			e.nextthink = time;
		}
		else if(e.netname == "roof")
		{
			if(car.spawnflags & VEHICLE_NO_ROOF)
			{
				// hide
				e.modelindex = 0;
			}
		}
		else if(e.netname == "driver")
		{
			car.driver = e;
			e.weaponmodel = e.model;
			e.modelindex = 0;
		}
		else if(e.netname == "turretbase")
		{
			// the turret code expects all four parts
			entity swivel = FindStaticOfName("turretswivel", car);
			entity body = FindStaticOfName("turretbody", car);
			entity barrel = FindStaticOfName("turretbarrel", car);
			if(!swivel)
			{
				e = e.physobj_next;
				continue;
			}
			if(!body)
			{
				e = e.physobj_next;
				continue;
			}
			if(!barrel)
			{
				e = e.physobj_next;
				continue;
			}
			car.gun = e;
			car.gun.gun = swivel;
			car.gun.gun.gun = body;
			car.gun.gun.gun.gun = barrel;
			if(!(car.spawnflags & VEHICLE_PERMANENT_GUN))
			{ // hide
				car.gun.modelindex = 0;
				car.gun.gun.modelindex = 0;
				car.gun.gun.gun.modelindex = 0;
				car.gun.gun.gun.gun.modelindex = 0;
			}
		}
		e = e.physobj_next;
	}
	car.physobj_extra_think = Car_ExtraThink;
	if(car.spawnflags & VEHICLE_SEAT_PLAYER)
		car.physobj_flags |= PHFLAGS_SEAT;
}

bool TryPlacePlayer(entity this, entity exit)
{
	if(!exit)
		return false;
	//setorigin(this, exit.origin);
	tracebox(exit.origin, this.mins, this.maxs, exit.origin, MOVE_NOMONSTERS, this);
	if(trace_startsolid)
		return false;
	setorigin(this, exit.origin);
	UNSET_ONGROUND(this);
	vector vel = (exit.origin - exit.oldorigin) / ((frametime) ? frametime : 1);
	float velscale = vlen(vel) * 0.3;
	vel += normalize(exit.owner.origin - exit.origin) * velscale;
	vel.z += velscale;
	this.velocity = vel;
	return true;
}

void Car_AttachToVehicle(entity ply, entity car)
{
	if(ply.driving)
	{ // already sitting in car
		ply.driving = NULL;
		ply.solid = SOLID_SLIDEBOX;
		set_movetype(ply, MOVETYPE_WALK);
		ply.effects &= ~EF_NODRAW;
		if(!TryPlacePlayer(ply, FindStaticOfName("rightdoor", car)))
			if(!TryPlacePlayer(ply, FindStaticOfName("leftdoor", car)))
				if(!TryPlacePlayer(ply, FindStaticOfName("topexit", car)))
					if(!TryPlacePlayer(ply, FindStaticOfName("botexit", car)))
						if(!TryPlacePlayer(ply, FindStaticOfName("backexit", car)))
							TryPlacePlayer(ply, FindStaticOfName("frontexit", car));
		car.driving = NULL;
		if(car.driver)
			car.driver.modelindex = 0;
	}
	else
	{
		//ply.view_ofs = '0 0 16';
		ply.driving = car;
		ply.solid = SOLID_NOT;
		set_movetype(ply, MOVETYPE_NOCLIP);
		//ply.flags |= FL_FLY;
		ply.effects |= EF_NODRAW;
		setorigin(ply, car.origin);
		car.driving = ply;
		if(car.driver)
			_setmodel(car.driver, car.driver.weaponmodel);
	}
}

void Car_SeatPlayer(entity ply, entity car)
{
	if(car.driving || ply.health <= 0 || ply.deadflag)
		return;
	if(ply.driving)
		Car_AttachToVehicle(ply, ply.driving);
	Car_AttachToVehicle(ply, car);
}

void Car_SeatWhenReady(entity car, entity ply)
{
	if(!IS_PLAYER(ply))
		ply = NULL;
	car.physobj_flags |= PHFLAGS_SEAT;
	car.enemy = ply;
}

void Car_SeatOnReady(entity car)
{
	entity ply = car.enemy;
	if(!ply)
		ply = find(NULL, classname, "player"); // wtf
	if(!ply)
		return;
	car.physobj_flags &= ~PHFLAGS_SEAT;
	car.enemy = NULL;
	Car_SeatPlayer(ply, car);
}

void Car_CheckAttach(entity this)
{
	if(this.driving)
	{
		Car_AttachToVehicle(this, this.driving);
		return;
	}
	entity e = findradius(this.origin + this.view_ofs, 100);
	while(e)
	{
		if(e.physobj_flags & PHFLAGS_VEHICLE)
		{
			if(!e.driving)
			{
				Car_AttachToVehicle(this, e);
				break;
			}
		}
		else if
		(
			e.netname == "leftdoor" ||
			e.netname == "rightdoor" ||
			e.netname == "topexit" ||
			e.netname == "frontexit" ||
			e.netname == "backexit") {
			if (!e.owner.driving)
			{
				Car_AttachToVehicle(this, e.owner);
				break;
			}
		}
		e = e.chain;
	}
}

void Car_Pain(entity this, entity attacker, float damage, int deathtype)
{
	if(!this.realowner.driving)
		return;
	T_Damage(this.realowner.driving, attacker, attacker, damage * 0.5, deathtype); // driving provides protection
}

// clamp rotation speed to not spin backwards visually
float Tire_Spin_Step(float speed)
{
	// 30 degrees of headroom for non-spinning motion (turning, tilting, etc)
	float TIRE_MAX_SPIN_STEP = 150;
	return bound(-TIRE_MAX_SPIN_STEP, speed * frametime, TIRE_MAX_SPIN_STEP);
}

// apply the vistires rotation offset, must call after Matrix_RotateByAxisAngle
void Tire_Apply_Rotation_Offset(entity vistire)
{
	if(vistire.base_pose == '0 0 0')
		return;

	makevectors(vistire.base_pose);
	Matrix_Multiply(v_forward, -v_right, v_up, matrix_forward, matrix_left, matrix_up);
}

void Spin_A_Tire(entity tire, float doMatrix)
{
	entity vistire = tire.enemy;
	if(!vistire)
		return;
	if (!(tire.physobj_flags & PHFLAGS_POWERED))
	{
		if(IS_ONGROUND(tire))
			vistire.yaw_speed = ((tire.velocity * tire.lmat_forward) * 180) / (M_PI * tire.relative_size);
		else
			vistire.yaw_speed = MoveTowards(vistire.yaw_speed, 0, 5 * frametime);
		vistire.ideal_yaw = vistire.ideal_yaw - Tire_Spin_Step(vistire.yaw_speed);
	}
	if(doMatrix)
	{
		makevectors(tire.base_pose);
		matrix_forward = v_forward;
		matrix_left = -v_right;
		matrix_up = v_up;
	}
	Matrix_RotateByAxisAngle(matrix_left, vistire.ideal_yaw);
	Tire_Apply_Rotation_Offset(vistire);
	vistire.relative_forward = matrix_forward;
	vistire.relative_left = matrix_left;
	vistire.relative_up = matrix_up;
}

void Car_Turn(entity this, float turn)
{
	if(!this.driving)
		return;
	
	entity car = this.driving;
	entity tleft = car.frontleft;
	entity tright = car.frontright;
	float f = car.turn_speed;
	float turn_sign = sign(car.max_turn);
	float max_turn_fabs = fabs(car.max_turn);
	float want_yaw = bound(-max_turn_fabs, turn, max_turn_fabs) * turn_sign - tleft.base_pose_y;
	car.ideal_yaw = MoveTowardsAngle(car.ideal_yaw, want_yaw, f * frametime);

	// left tire
	makevectors(tleft.base_pose);
	matrix_forward = v_forward;
	matrix_left = -v_right;
	matrix_up = v_up;
	Matrix_RotateByAxisAngle('0 0 1', car.ideal_yaw);
	tleft.relative_forward = matrix_forward;
	tleft.relative_left = matrix_left;
	tleft.relative_up = matrix_up;

	Spin_A_Tire(tleft, false);

	// right tire
	fixedmakevectors(tright.base_pose);
	matrix_forward = v_forward;
	matrix_left = v_right;
	matrix_up = v_up;
	Matrix_RotateByAxisAngle('0 0 1', car.ideal_yaw);
	tright.relative_forward = matrix_forward;
	tright.relative_left = matrix_left;
	tright.relative_up = matrix_up;

	Spin_A_Tire(tright, false);
}

void Accelerate_A_Tire(entity tire, float frame_acc)
{
	entity vistire = tire.enemy;
	if(!vistire)
		return;
	if(IS_ONGROUND(tire))
		vistire.yaw_speed = ((tire.velocity * tire.lmat_forward) * 180) / (M_PI * tire.relative_size);
	else
		vistire.yaw_speed = MoveTowards(vistire.yaw_speed, 0, 10 * frametime);

	if(frame_acc < 0)
		vistire.yaw_speed = min(vistire.yaw_speed, frame_acc * 0.25);
	else if(frame_acc > 0)
		vistire.yaw_speed = max(vistire.yaw_speed, frame_acc * 0.25);
	vistire.ideal_yaw = vistire.ideal_yaw - Tire_Spin_Step(vistire.yaw_speed);
	makevectors(tire.base_pose);
	matrix_forward = v_forward;
	matrix_left = -v_right;
	matrix_up = v_up;
	Matrix_RotateByAxisAngle(matrix_left, vistire.ideal_yaw);
	Tire_Apply_Rotation_Offset(vistire);
	vistire.relative_forward = matrix_forward;
	vistire.relative_left = matrix_left;
	vistire.relative_up = matrix_up;
}

void Car_Accelerate(entity this, float accel, float maxspeed, entity tire)
{
	if(!this.driving)
		return;
	//entity car = this.driving;

	float frame_acc = accel * frametime;
	if(accel != 0)
	{
		vector normal = tire.physobj_floor_plane_normal;
		vector tangentVel = tire.velocity - normal * (tire.velocity * normal);
		vector sideaxis = normalize(tire.lmat_left - normal * (tire.lmat_left * normal));

		float sideSpeed = tangentVel * sideaxis;
		vector noSideVel = tangentVel - sideaxis * sideSpeed;
		float noSideSpeed = vlen(noSideVel);

		bool allowAccelerate = noSideSpeed < maxspeed;
		if (allowAccelerate && IS_ONGROUND(tire))
		{
			// TODO: this should use a constructed direction rather than tire.lmat_forward
			// to work correctly even when vehicle is tilted forward or back
			tire.velocity = tire.velocity + tire.lmat_forward * frame_acc;
		}
	}

	Accelerate_A_Tire(tire, frame_acc);
}

void Spin_Tires(entity this);
void Car_ExtraThink(entity this)
{
	if(this.physobj_flags & PHFLAGS_SEAT)
		Car_SeatOnReady(this);
	Spin_Tires(this);
}

void Spin_Tires(entity this)
{
	Car_PlaceTires(this);
	if(this.driving)
		return;
	
	entity tleft = this.frontleft;
	entity tright = this.frontright;

	// left tire
	fixedmakevectors(tleft.base_pose);
	matrix_forward = v_forward;
	matrix_left = v_right;
	matrix_up = v_up;
	Matrix_RotateByAxisAngle('0 0 1', this.ideal_yaw);
	tleft.relative_forward = matrix_forward;
	tleft.relative_left = matrix_left;
	tleft.relative_up = matrix_up;
	Spin_A_Tire(tleft, false);

	// right tire
	fixedmakevectors(tright.base_pose);
	matrix_forward = v_forward;
	matrix_left = v_right;
	matrix_up = v_up;
	Matrix_RotateByAxisAngle('0 0 1', this.ideal_yaw);
	tright.relative_forward = matrix_forward;
	tright.relative_left = matrix_left;
	tright.relative_up = matrix_up;
	Spin_A_Tire(tright, false);

	Spin_A_Tire(this.backleft, true);
	Spin_A_Tire(this.backright, true);
}

void Part_AutoLevel(entity part, vector com, vector axis, float angle, float inverse_frametime)
{
	vector rotated_pos = RotateVectorAxisAngle(part.origin - com, axis, angle) + com;
	//Debug_DrawLine(part.origin, rotated_pos, 0.1);
	part.velocity += (rotated_pos - part.origin) * inverse_frametime;
}

void Car_AutoLevel(entity this, float ftime)
{
	float inverse_frametime = 1 / ftime;

	if (!this.driving)
		return;
	entity car = this.driving;

	int grcnt = 0;
	grcnt += IS_ONGROUND(car.frontright);
	grcnt += IS_ONGROUND(car.frontleft);
	grcnt += IS_ONGROUND(car.backright);
	grcnt += IS_ONGROUND(car.backleft);
	if(grcnt > 2)
		return;

	vector com = car.physobj_p1.origin + car.lmat_forward*car.relative_org_x + car.lmat_left*car.relative_org_y + car.lmat_up*car.relative_org_z;

	vector forw = car.lmat_forward;
	if(forw_z > 0.7)
		forw = -car.lmat_up;
	else if(forw_z < -0.7)
		forw = car.lmat_up;
	forw_z = 0;
	forw = normalize(forw);
	//Debug_DrawLine(car.origin, car.origin + forw * 200, 0.1);

	vector left = car.lmat_left;
	if(left_z > 0.7)
		left = -car.lmat_up;
	else if(left_z < -0.7)
		left = car.lmat_up;
	else if(car.lmat_up_z < 0)
		left = -left;
	left_z = 0;
	left = normalize(left);
	//Debug_DrawLine(car.origin, car.origin + left * 200, 0.1);

	vector forw_axis = crossproduct(forw, car.lmat_forward);
	float forw_angle = AngleBetweenVectors(forw, car.lmat_forward, forw_axis);
	forw_axis = -normalize(forw_axis);
	vector left_axis = crossproduct(left, car.lmat_left);
	float left_angle = AngleBetweenVectors(left, car.lmat_left, left_axis);
	left_axis = -normalize(left_axis);

	if(car.lmat_up_z < 0)
	{
		if(fabs(car.lmat_forward_z) > 0.7)
		{
			forw_angle = min(car.autolevel_maxangle_y, forw_angle) * ftime * car.autolevel_force_y;
			left_angle = min(car.autolevel_maxangle_x, left_angle) * ftime * car.autolevel_force_x;
		}
		else
		{
			forw_angle = min(car.autolevel_maxangle_x, forw_angle) * ftime * car.autolevel_force_x;
			left_angle = min(car.autolevel_maxangle_y, left_angle) * ftime * car.autolevel_force_y;
		}
	}
	else
	{
		forw_angle = min(car.autolevel_maxangle_x, forw_angle) * ftime * car.autolevel_force_x;
		left_angle = min(car.autolevel_maxangle_x, left_angle) * ftime * car.autolevel_force_x;
	}

	Part_AutoLevel(car.frontright, com, forw_axis, forw_angle, inverse_frametime);
	Part_AutoLevel(car.frontright, com, left_axis, left_angle, inverse_frametime);

	Part_AutoLevel(car.frontleft, com, forw_axis, forw_angle, inverse_frametime);
	Part_AutoLevel(car.frontleft, com, left_axis, left_angle, inverse_frametime);

	Part_AutoLevel(car.backright, com, forw_axis, forw_angle, inverse_frametime);
	Part_AutoLevel(car.backright, com, left_axis, left_angle, inverse_frametime);

	Part_AutoLevel(car.backleft, com, forw_axis, forw_angle, inverse_frametime);
	Part_AutoLevel(car.backleft, com, left_axis, left_angle, inverse_frametime);
}

void Car_Roll(entity this, float accel, float maxspeed)
{
	if(!this.driving)
		return;

	entity f_left = this.driving.frontleft;
	entity f_right = this.driving.frontright;
	entity b_left = this.driving.backleft;
	entity b_right = this.driving.backright;

	if(IS_ONGROUND(f_right) && IS_ONGROUND(f_left) && IS_ONGROUND(b_right) && IS_ONGROUND(b_left)) // all tires touching ground, no rolling allowed
		return;

	float fright_lzvel = f_right.velocity * f_right.lmat_up;
	float fleft_lzvel = f_left.velocity * f_left.lmat_up;
	float bright_lzvel = b_right.velocity * b_right.lmat_up;
	float bleft_lzvel = b_left.velocity * b_left.lmat_up;

	float rel_bzvel = fabs(bright_lzvel - bleft_lzvel);
	float rel_fzvel = fabs(fright_lzvel - fleft_lzvel);

	float allowRollFront = (rel_fzvel) < maxspeed;
	float allowRollBack = (rel_bzvel) < maxspeed;
	if(allowRollFront && allowRollBack)
	{
		f_right.velocity = f_right.velocity + f_right.lmat_up *accel*frametime;
		b_right.velocity = b_right.velocity + b_right.lmat_up *accel*frametime;
		f_left.velocity = f_left.velocity - f_left.lmat_up *accel*frametime;
		b_left.velocity = b_left.velocity - b_left.lmat_up *accel*frametime;
	}
}

void BrakingAndAccelerating(entity this, entity car)
{
	float forward_vel = (car.velocity * car.lmat_forward);

	makevectors(this.v_angle);
	float forw = (v_forward * this.velocity);
	float turn = (v_right * this.velocity);

	if(forw > 100)
	{
		if(forward_vel < -100) // braking
		{
			car.backleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			car.backright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			car.frontleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			car.frontright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			if(car.spawnflags & VEHICLE_TANK)
			{
				if(turn > 100)
				{
					if(car.backright.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backright);
					if(car.frontright.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontright);
				}
				else if(turn < -100)
				{
					if(car.backleft.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backleft);
					if(car.frontleft.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontleft);
				}
			}
		}
		else
		{
			car.backleft.physobj_friction_logic_mult = '1 1 1';
			car.backright.physobj_friction_logic_mult = '1 1 1';
			car.frontleft.physobj_friction_logic_mult = '1 1 1';
			car.frontright.physobj_friction_logic_mult = '1 1 1';
			if (car.backleft.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn < -100)
					{
						car.backleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, car.accelerate_forward * car.turn_speed, car.max_forward_speed * car.max_turn, car.backleft);
					}
					else if (turn > 100)
						Car_Accelerate(this, car.accelerate_forward * (2 - car.turn_speed), car.max_forward_speed * (2 - car.max_turn), car.backleft);
					else
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backleft);
				}
				else
					Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backleft);
			}
			if (car.backright.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn > 100)
					{
						car.backright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, car.accelerate_forward * car.turn_speed, car.max_forward_speed * car.max_turn, car.backright);
					}
					else if (turn < -100)
						Car_Accelerate(this, car.accelerate_forward * (2 - car.turn_speed), car.max_forward_speed * (2 - car.max_turn), car.backright);
					else
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backright);
				}
				else
					Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backright);
			}
			if (car.frontleft.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn < -100)
					{
						car.frontleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, car.accelerate_forward * car.turn_speed, car.max_forward_speed * car.max_turn, car.frontleft);
					}
					else if (turn > 100)
						Car_Accelerate(this, car.accelerate_forward * (2 - car.turn_speed), car.max_forward_speed * (2 - car.max_turn), car.frontleft);
					else
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontleft);
				}
				else
					Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontleft);
			}
			if (car.frontright.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn > 100)
					{
						car.frontright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, car.accelerate_forward * car.turn_speed, car.max_forward_speed * car.max_turn, car.frontright);
					}
					else if (turn < -100)
						Car_Accelerate(this, car.accelerate_forward * (2 - car.turn_speed), car.max_forward_speed * (2 - car.max_turn), car.frontright);
					else
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontright);
				}
				else
					Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontright);
			}
		}
	}
	else if (forw < -100)
	{
		if (forward_vel > 100) // braking
		{
			car.backleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			car.backright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			car.frontleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			car.frontright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
			if (car.spawnflags & VEHICLE_TANK)
			{
				if (turn > 100)
				{
					if(car.backleft.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backleft);
					if(car.frontleft.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontleft);
				}
				else if (turn < -100)
				{
					if(car.backright.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backright);
					if(car.frontright.physobj_flags & PHFLAGS_POWERED)
						Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontright);
				}
			}
		}
		else
		{
			car.backleft.physobj_friction_logic_mult = '1 1 1';
			car.backright.physobj_friction_logic_mult = '1 1 1';
			car.frontleft.physobj_friction_logic_mult = '1 1 1';
			car.frontright.physobj_friction_logic_mult = '1 1 1';
			if (car.backleft.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn < -100)
					{
						car.backleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, -car.accelerate_reverse * car.turn_speed, car.max_reverse_speed * car.max_turn, car.backleft);
					}
					else if (turn > 100)
						Car_Accelerate(this, -car.accelerate_reverse * (2 - car.turn_speed), car.max_reverse_speed * (2 - car.max_turn), car.backleft);
					else
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backleft);
				}
				else
				{
					Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backleft);
				}
			}
			if (car.backright.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn > 100)
					{
						car.backright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, -car.accelerate_reverse * car.turn_speed, car.max_reverse_speed * car.max_turn, car.backright);
					}
					else if (turn < -100)
						Car_Accelerate(this, -car.accelerate_reverse * (2 - car.turn_speed), car.max_reverse_speed * (2 - car.max_turn), car.backright);
					else
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backright);
				}
				else
					Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backright);
			}
			if (car.frontleft.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn < -100)
					{
						car.frontleft.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, -car.accelerate_reverse * car.turn_speed, car.max_reverse_speed * car.max_turn, car.frontleft);
					}
					else if (turn > 100)
						Car_Accelerate(this, -car.accelerate_reverse * (2 - car.turn_speed), car.max_reverse_speed * (2 - car.max_turn), car.frontleft);
					else
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontleft);
				}
				else
					Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontleft);
			}
			if (car.frontright.physobj_flags & PHFLAGS_POWERED)
			{
				if (car.spawnflags & VEHICLE_TANK)
				{
					if (turn > 100)
					{
						car.frontright.physobj_friction_logic_mult = car.physobj_friction_braking_mult;
						Car_Accelerate(this, -car.accelerate_reverse * car.turn_speed, car.max_reverse_speed * car.max_turn, car.frontright);
					}
					else if (turn < -100)
						Car_Accelerate(this, -car.accelerate_reverse * (2 - car.turn_speed), car.max_reverse_speed * (2 - car.max_turn), car.frontright);
					else
						Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontright);
				}
				else
					Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontright);
			}
		}
	}
	else {
		float isTurning = false;
		if (car.spawnflags & VEHICLE_TANK)
		{
			if (turn > 100)
			{
				isTurning = true;
				if (car.frontright.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontright);
				if (car.backright.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backright);
				if (car.frontleft.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontleft);
				if (car.backleft.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backleft);
			}
			else if (turn < -100)
			{
				isTurning = true;
				if (car.frontright.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.frontright);
				if (car.backright.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, car.accelerate_forward, car.max_forward_speed, car.backright);
				if (car.frontleft.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.frontleft);
				if (car.backleft.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, -car.accelerate_reverse, car.max_reverse_speed, car.backleft);
			}
		}
		if (isTurning)
		{
			car.backleft.physobj_friction_logic_mult = '1 1 1';
			car.backright.physobj_friction_logic_mult = '1 1 1';
			car.frontleft.physobj_friction_logic_mult = '1 1 1';
			car.frontright.physobj_friction_logic_mult = '1 1 1';
		}
		else
		{
			car.backleft.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
			car.backright.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
			car.frontleft.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
			car.frontright.physobj_friction_logic_mult = car.physobj_friction_logic_mult;
			if (car.backleft.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, 0, 0, car.backleft);
			if (car.backright.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, 0, 0, car.backright);
			if (car.frontleft.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, 0, 0, car.frontleft);
			if (car.frontright.physobj_flags & PHFLAGS_POWERED) Car_Accelerate(this, 0, 0, car.frontright);
		}
	}
	if (!(car.spawnflags & VEHICLE_TANK))
	{
#if 0
		float going_forward = (forward_vel > -2);
		float f = going_forward * 2 - 1;
		float turnmod;

		if (going_forward)
			turnmod = 1 - min(0.5, forward_vel / car.max_forward_speed);
		else
			turnmod = 1 - min(0.5, fabs(forward_vel) / car.max_reverse_speed);

		turn = ((((car.angles_y - this.v_angle_y) + 180) % 360) - 180) * f * turnmod;

		if (f < 0){ // driving backwards, check if we are also aiming backwards, in which case don't flip car around
			if (turn > 100)
				turn -= 180;
			if (turn < -100)
				turn += 180;
		}
#else
		turn = (PHYS_INPUT_BUTTON_JUMP(this)) ? 0 : bound(-1, turn / 350, 1) * fabs(car.max_turn);
#endif
		Car_Turn(this, turn);
	}
}

bool Car_DriverPreThink(entity this)
{
	if(!this.driving)
		return false;
	if(this.driving.spawnflags & DRIVER_TOUCH_TRIGGERS)
		this.solid = SOLID_TRIGGER;
	return true;
}

void vehicle_playerphysics(entity this, float dt)
{
	makevectors(this.angles_y * '0 1 0');
	vector wishvel = v_forward * this.movement_x + v_right * this.movement_y;

	//if(this.move_movetype != MOVETYPE_WALK)
		//wishvel.z += this.movement_z;

	float maxspeed = 320;
	//vector wishdir = normalize(wishvel);
	float wishspeed = vlen(wishvel);
	if (wishspeed > maxspeed)
	{
		if(maxspeed == 0)
			wishvel *= maxspeed;
		else
			wishvel *= maxspeed / wishspeed;
		wishspeed = maxspeed;
	}

	makevectors(this.v_angle);
	wishvel = v_forward * this.movement_x + v_right * this.movement_y;
	this.velocity = wishvel;
}

void TryUpdateVehicle(entity this, float dt)
{
	entity car = this.driving;
	if(car)
		this.solid = SOLID_NOT;

	// TODO: camera stuff here? we probably want it client side!

	if(!car)
		return;

	vehicle_playerphysics(this, dt);

	if(car.autolevel_maxangle_x)
		Car_AutoLevel(this, dt);

	car.physobj_flags &= ~PHFLAGS_RESTING;
	setorigin(this, Car_SpringyOrigin(this));

	BrakingAndAccelerating(this, car);

	Gun_Turn(this, car.angles_y - this.v_angle_y, anglemod180(car.angles_x - this.v_angle_x + 25));
	if(!car.autolevel_maxangle_x && ((car.spawnflags & VEHICLE_TANK) || PHYS_INPUT_BUTTON_JUMP(this)))
	{
		makevectors(this.v_angle);
		float roll = v_right * this.velocity;
		if(roll > 100)
			Car_Roll(this, -car.accelerate_roll, car.max_roll_speed);
		else if(roll < -100)
			Car_Roll(this, car.accelerate_roll, car.max_roll_speed);
	}

	this.velocity = '0 0 0';
	this.effects |= EF_NODRAW;
	this.frame = 0;
}

vector Car_SpringyOrigin(entity this)
{
	entity car = this.driving;
	entity tbleft = car.backleft.enemy;
	if(!tbleft) tbleft = car.backleft;
	entity tbright = car.backright.enemy;
	if(!tbright) tbright = car.backright;
	entity tfleft = car.frontleft.enemy;
	if(!tfleft) tfleft = car.frontleft;
	entity tfright = car.frontright.enemy;
	if(!tfright) tfright = car.frontright;

	vector org = tbleft.origin + tbright.origin + tfleft.origin + tfright.origin;
	org = (org / 4) + car.lmat_up * car.lip;

	return org;
}

void AddWheelStatic(entity wheel, entity car)
{
	entity stat = spawn();
	set_movetype(stat, MOVETYPE_NONE);
	stat.classname = "phys_static";
	stat.netname = wheel.netname;
	setorigin(stat, wheel.origin);
	_setmodel(stat, wheel.model);
	wheel.model = string_null;
	wheel.classname = "phys_particle";
	stat.base_pose = wheel.base_pose;
	stat.relative_org = wheel.relative_org;
	if(wheel.relative_org_y < 0)
		stat.relative_org_y -= wheel.wheel_offset;
	else
		stat.relative_org_y += wheel.wheel_offset;
	stat.relative_forward = wheel.relative_forward;
	stat.relative_left = wheel.relative_left;
	stat.relative_up = wheel.relative_up;
	if(!wheel.relative_size)
	{
		if(wheel.physobj_flags & PHFLAGS_BSPMODEL)
		{
			wheel.relative_size = max(stat.maxs_y - stat.mins_y, stat.maxs_z - stat.mins_z) * 0.5;
		}
		else
		{
			wheel.relative_size = 14;
		}
	}
	stat.relative_size = wheel.relative_size;
	stat.physobj_flags = wheel.physobj_flags;

	// reset particle to identity
	wheel.base_pose = '0 0 0';
	wheel.relative_forward = '1 0 0';
	wheel.relative_left = '0 1 0';
	wheel.relative_up = '0 0 1';

	stat.physobj_next = car.physobj_staticlist;
	car.physobj_staticlist = stat;
}

void BorrowModel(entity part)
{
	if(!part.target || part.target == "")
		return;
	entity e = find(NULL, targetname, part.target);
	if(!e || e.classname != "func_prefab_model")
		return;
	part.model = e.model;
	part.physobj_flags |= PHFLAGS_BSPMODEL;
}

void StartFuncVehicle(entity this)
{
	entity e;

	makevectors(this.angles);
	matrix_forward = v_forward;
	matrix_left = -v_right;
	matrix_up = v_up;
	if(this.phys_particle_target)
	{
		e = find(NULL, targetname, this.phys_particle_target);
		while(e)
		{
			e.physobj_next = this.physobj_particlelist;
			this.physobj_particlelist = e;
			e.owner = this;
			e.relative_org = Matrix_MultiplyPoint(e.origin - this.origin);
			e.base_pose = e.angles - this.angles;
			makevectors(e.base_pose);
			e.relative_forward = v_forward;
			e.relative_left = -v_right;
			e.relative_up = v_up;
			BorrowModel(e);
			if(e.classname == "func_vehicle_wheel" || e.classname == "phys_wheel")
				AddWheelStatic(e, this);
			e = find(e, targetname, this.phys_particle_target);
		}
	}
	if(this.phys_hitmodel_target)
	{
		e = find(NULL, targetname, this.phys_hitmodel_target);
		while(e)
		{
			e.physobj_next = this.physobj_hitmodel;
			this.physobj_hitmodel = e;
			e.owner = this;
			e.relative_org = Matrix_MultiplyPoint(e.origin - this.origin);
			e.base_pose = e.angles - this.angles;
			makevectors(e.base_pose);
			e.relative_forward = v_forward;
			e.relative_left = -v_right;
			e.relative_up = v_up;
			e = find(e, targetname, this.phys_hitmodel_target);
		}
	}
	if(this.phys_static_target)
	{
		e = find(NULL, targetname, this.phys_static_target);
		while(e)
		{
			e.physobj_next = this.physobj_staticlist;
			this.physobj_staticlist = e;
			e.owner = this;
			e.relative_org = Matrix_MultiplyPoint(e.origin - this.origin);
			e.base_pose = e.angles - this.angles;
			makevectors(e.base_pose);
			e.relative_forward = v_forward;
			e.relative_left = -v_right;
			e.relative_up = v_up;
			BorrowModel(e);
			e = find(e, targetname, this.phys_static_target);
		}
	}

	if (this.spawnflags & PHYS_TEMPLATE)
	{
		Phys_MakeTemplate(this);
		return;
	}

	// everything above is relative to how the vehicle was built by the mapper
	// allow optionally teleporting it somewhere else, so it can be built
	// facing north for smooth wheels, but still start facing as intended
	vector startorg = this.origin;
	if(this.target && this.target != "")
	{
		e = find(NULL, targetname, this.target);
		if(e)
		{
			startorg = e.origin;
			this.angles = e.angles;
			setorigin(this, startorg);
			makevectors(this.angles);
			matrix_forward = v_forward;
			matrix_left = -v_right;
			matrix_up = v_up;
		}
	}

	Phys_MakeIntoPhysicsObject(this, startorg, matrix_forward, matrix_left, matrix_up, '0 0 1', 0);
	this.physobj_impactevent = PushAndDamageTarget;
	Car_InitVehicle(this);
}

// keeping the titular name for the memes, but this is a point entity
/*QUAKED func_vehicle (1 0 0) (-8 -8 -8) (8 8 8)
This is the entity which brings all the disjointed particles, statics and hitmodels together for a fully simulated vehicle

"targetname" must be defined, used by the physics object to find the particle
"model" must be defined, loads a .bsp model to use for pushing objects around
"phys_particle_target" must be defined, the targetname of all the particles and/or wheels in this object
"phys_static_target" the targetname of all the statics in this object
"phys_hitmodel_target" the targetname of all the hitmodels in this object
"physobj_mass" the mass of the entire object
"lip" the offset above the wheels where the player resides, good default 16
*/
spawnfunc(func_vehicle)
{
	precache_model("progs/null.spr");

	this.physobj_flags |= PHFLAGS_VEHICLE;

	// defaults for unset keys taken from the builtin hotrod, or the bulldozer for tanks
	if (!this.physobj_mass) this.physobj_mass = 1000;
	if (!this.lip) this.lip = 16;
	if (!this.accelerate_roll) this.accelerate_roll = 2000;
	if (!this.max_roll_speed) this.max_roll_speed = 350;
	if (this.physobj_friction_logic_mult == '0 0 0') this.physobj_friction_logic_mult = '2 1 1';
	if (this.spawnflags & VEHICLE_TANK)
	{
		if (!this.max_forward_speed) this.max_forward_speed = 350;
		if (!this.max_reverse_speed) this.max_reverse_speed = 350;
		if (!this.accelerate_forward) this.accelerate_forward = 2500;
		if (!this.accelerate_reverse) this.accelerate_reverse = 2500;
		if (!this.max_turn) this.max_turn = 0.75;
		if (!this.turn_speed) this.turn_speed = 0.4;
		if (this.physobj_friction_braking_mult == '0 0 0') this.physobj_friction_braking_mult = '10 1 1';
	}
	else
	{
		if (!this.max_forward_speed) this.max_forward_speed = 950;
		if (!this.max_reverse_speed) this.max_reverse_speed = 800;
		if (!this.accelerate_forward) this.accelerate_forward = 3000;
		if (!this.accelerate_reverse) this.accelerate_reverse = 2500;
		if (!this.max_turn) this.max_turn = 35;
		if (!this.turn_speed) this.turn_speed = 125;
		if (this.physobj_friction_braking_mult == '0 0 0') this.physobj_friction_braking_mult = '22.25 1 1';
	}

	setthink(this, StartFuncVehicle);
	this.nextthink = time;
}
/*QUAKED phys_hitmodel (1 0 0) (-8 -8 -8) (8 8 8)
Hitmodels are brushes that move together with the physics-object and push entities around (for example monsters).

"targetname" must be defined, used by the physics object to find the particle
"model" must be defined, loads a .bsp model to use for pushing objects around
"angle" base-pose for the physics object
*/
spawnfunc(phys_hitmodel)
{
	this.physobj_flags |= PHFLAGS_BSPMODEL; // this is always a bmodel
	setorigin(this, this.origin);
	if(!this.model || this.model == "")
	{
		objerror(this, "hitmodel with no model");
		return;
	}
	precache_model(this.model);
	_setmodel(this, this.model);
}
/*QUAKED func_vehicle_hitmodel (1 0 0) ?
Brush version of phys_hitmodel.

Hitmodels are brushes that move together with the physics-object and push entities around (for example monsters).

"targetname" must be defined, used by the physics object to find the particle
*/
spawnfunc(func_vehicle_hitmodel)
{
	spawnfunc_phys_hitmodel(this);
}


void Phys_ParticleDefaults(entity this)
{
	if (!this.part_mass) this.part_mass = 1;
	if (this.part_mass < 0) this.part_mass = 0;
	if (this.physobj_friction_ground == '0 0 0') this.physobj_friction_ground = '400 400 0';
	if (this.physobj_friction_water == '0 0 0') this.physobj_friction_water = '2 2 2';
	if (!this.physobj_bounce) this.physobj_bounce = 1.025;
	if (!this.physobj_buoyancy) this.physobj_buoyancy = -0.75;
};

/*QUAKED phys_particle (1 0 0) (-8 -8 -8) (8 8 8)
Particles are what define the simulation-shape of a physics-object. These collide with the world and other entities.

"targetname" must be defined, used by the physics object to find the particle
"angle" base-pose angle for this particle in the physics object
"physobj_spring_length" length of spring for this particle, primarily meant for wheels (see phys_wheel instead)
"physobj_spring_force" x and y are spring forces based on distance to surface, z is unused, primarily meant for wheels (see phys_wheel instead)
"relative_size" extra-height for particles as an offset from the floor, good default 1
"physobj_stepup" quake-style step-up in stairs. relative_size already gives some step-up inherently, but if relative_size is 0 the quake default would be 18
"part_mass" mass multiplier of this particle, affects center of mass of entire object, mass of 0 makes particle stick in mid-air, good default 1
"physobj_friction_ground" directional ground friction, good default '8 8 8'
"physobj_friction_water" directional water friction, good default '2 2 2'
"physobj_friction_air" directional air friction
"physobj_bounce" 1 means no bounce, 2 means perfect reflection-bounce, good default 1.025
"physobj_buoyancy" gravity multiplier when under-water, good default -0.75
*/
spawnfunc(phys_particle)
{
	Phys_ParticleDefaults(this);
	setorigin(this, this.origin);
	if(this.model && this.model != "")
	{
		precache_model(this.model);
		_setmodel(this, this.model);
	}
}

/*QUAKED func_prefab_model (1 0 0) ?
A bmodel template for vehicle parts. phys_wheel, phys_static and phys_particle can use its brushes as their model by setting their "target" to its targetname. Any number of parts can use the same template.

If used for wheels, it is strongly recommended to be built with X axis being the axle of the wheel, for wobble-free spinning!

"targetname" must be defined, used by the parts to find the model
*/
spawnfunc(func_prefab_model)
{
	this.solid = SOLID_NOT;
	this.modelindex = 0;
}
spawnfunc(func_template_model)
{
	spawnfunc_func_prefab_model(this);
}

/*QUAKED phys_static (1 0 0) (-8 -8 -8) (8 8 8)
Statics are objects which follow the physics-object around but don't affect the physics themselves. Useful for models visually representing the physics-object, and for entrances/exits in a vehicle.

"targetname" must be defined, used by the physics-object to find the static
"model" the model to be loaded for visualization
"netname" in vehicle-contexts useful names are chassis, roof, driver, but also rightdoor, leftdoor, topexit, botexit, backexit, frontexit
"angle" base-pose angle for this static in the physics-object
*/
spawnfunc(phys_static)
{
	if (this.netname == "turretbase") precache_model("progs/tracer.mdl");
	else if (this.netname == "turretswivel") precache_model("progs/tracer.mdl");
	else if (this.netname == "turretbody") precache_model("progs/tracer.mdl");
	else if (this.netname == "turretbarrel") precache_model("progs/tracer.mdl");
	setorigin(this, this.origin);
	if(this.model && this.model != "")
	{
		precache_model(this.model);
		_setmodel(this, this.model);
	}
}
/*QUAKED func_vehicle_static (1 0 0) ?
Brush version of phys_static.

Statics are objects which follow the physics-object around but don't affect the physics themselves. Useful for models visually representing the physics-object, and for entrances/exits in a vehicle.

"targetname" must be defined, used by the physics-object to find the static
"netname" in vehicle-contexts useful names are chassis, roof, driver, but also rightdoor, leftdoor, topexit, botexit, backexit, frontexit
*/
spawnfunc(func_vehicle_static)
{
	this.physobj_flags |= PHFLAGS_BSPMODEL;
	spawnfunc_phys_static(this);
}

/*QUAKED phys_wheel (1 0 0) (-8 -8 -8) (8 8 8)
Wheels are useful for vehicles! They're a combo of a particle and a static. Make four of these, with correct netnames and targetnames.

"targetname" must be defined, used by the physics object to find the wheel
"netname" useful names are frontleft, frontright, backleft, backright
"wheel_offset" moves the visible wheel along its axle, away from the vehicle with positive values or towards it with negative values, without moving where the wheel touches the ground
"model" the model to be loaded for visualization
"target" optional, targetname of a func_prefab_model to use as the model instead
"angle" how the wheel model is turned, relative to the func_vehicle's angle
"physobj_spring_length" length of spring for this wheel, default 12
"physobj_spring_force" x and y are spring forces based on distance to surface, z is damping, default '0 7.5 0.07'
"relative_size" radius of wheel, default 14
"physobj_stepup" quake-style step-up in stairs. relative_size already gives some step-up inherently, but if relative_size is 0 the quake default would be 18
"part_mass" mass multiplier of this wheel, affects center of mass of entire object, default 1, a negative mass pins a wheel in place
"physobj_friction_ground" directional ground friction, higher value on y than x is what allows steering of vehicles. x and y are coulomb friction, z is additional "goopy" sideways friction which makes handling at high speeds nicer. default '200 1000 4.4'
"physobj_friction_water" directional water friction, default '2 2 2'
"physobj_bounce" 1 means no bounce, 2 means perfect reflection-bounce, default 1.025
"physobj_buoyancy" gravity multiplier when under-water, default -0.75
*/
spawnfunc(phys_wheel)
{
	// wheel defaults from the builtin hotrod
	if (!this.physobj_spring_length) this.physobj_spring_length = 12;
	if (this.physobj_spring_force == '0 0 0') this.physobj_spring_force = '0 7.5 0.07';
	if (this.physobj_friction_ground == '0 0 0') this.physobj_friction_ground = '200 1000 4.4';
	setorigin(this, this.origin);
	if(this.model && this.model != "")
		precache_model(this.model);
}
/*QUAKED func_vehicle_wheel (1 0 0) ?
Brush version of phys_wheel.

Wheels are useful for vehicles! They're a combo of a particle and a static. Make four of these, with correct netnames and targetnames.

"targetname" must be defined, used by the physics object to find the wheel
"netname" useful names are frontleft, frontright, backleft, backright
"physobj_spring_length" length of spring for this wheel, good default 12
"physobj_spring_force" x and y are spring forces based on distance to surface, z is unused, good default '2 4 0'
"relative_size" radius of wheel, good default 14
"physobj_stepup" quake-style step-up in stairs. relative_size already gives some step-up inherently, but if relative_size is 0 the quake default would be 18
"part_mass" mass multiplier of this wheel, affects center of mass of entire object, mass of 0 makes wheel stick in mid-air, good default 1
"physobj_friction_ground" directional ground friction, higher value on y than x is what allows steering of vehicles. z is used for damping the spring! good default '0.225 3.3 5'
"physobj_friction_water" directional water friction, good default '2 2 2'
"physobj_friction_air" directional air friction
"physobj_bounce" 1 means no bounce, 2 means perfect reflection-bounce, good default 1.025
"physobj_buoyancy" gravity multiplier when under-water, good default -0.75
*/
spawnfunc(func_vehicle_wheel)
{
	this.physobj_flags |= PHFLAGS_BSPMODEL;
	spawnfunc_phys_wheel(this);
}

void Vehicle_Destroy(entity obj)
{
	if(obj.driving)
		Car_AttachToVehicle(obj.driving, obj);
	Phys_ObjectRemove(obj);
}

void StartBuiltinVehicle(entity this)
{
	makevectors(this.angles);
	entity car = Phys_MakeIntoPhysicsObject(this, this.origin, v_forward, -v_right, v_up, '0 0 1', 0);
	Car_InitVehicle(car);
}


void Vehicle_PrecacheBuiltin(string name)
{
	precache_model("maps/cube16.bsp");
	precache_model("maps/cube32.bsp");
	precache_model("maps/round16.bsp");
	precache_model("maps/round32.bsp");

	precache_model("progs/null.spr");
	precache_model("progs/null.mdl");

	if(name == "triton")
	{
		precache_model("progs/test/whl.mdl");
		precache_model("progs/test/triton.mdl");
	}
	else if(name == "hotrod")
	{
		precache_model("progs/HotRod_body.mdl");
		precache_model("progs/HotRod_roof.mdl");
		precache_model("progs/HotRod_player_driver.mdl");
		precache_model("progs/HotRod_wheel_front.mdl");
		precache_model("progs/HotRod_wheel_rear.mdl");
		precache_model("progs/HotRod_turret_base.mdl");
		precache_model("progs/HotRod_turret_swivel.mdl");
		precache_model("progs/HotRod_turret_body.mdl");
		precache_model("progs/HotRod_turret_barrel.mdl");
		precache_model("progs/tracer.mdl");
	}
	else if(name == "atv")
	{
		precache_model("progs/atv.mdl");
		precache_model("progs/atvtire.mdl");
	}
	else if(name == "bulldozer")
	{
		precache_model("progs/bulldozer.mdl");
	}
	else if(name == "forklift")
	{
		precache_model("progs/forklift.mdl");
		precache_model("progs/atvtire.mdl");
		precache_model("progs/forklift_tire_back.mdl");
	}
	else if(name == "apc")
	{
		precache_model("progs/apc_body.mdl");
		precache_model("progs/apc_turret_body.mdl");
		precache_model("progs/apc_turret_swivel.mdl");
		precache_model("progs/apc_wheel.mdl");
		precache_model("progs/tracer.mdl");
	}
}

entity Vehicle_SpawnBuiltin(string name, vector org, vector ang, float flags)
{
	entity car = NULL;

	if(name == "triton")
		car = triton(org);
	else if(name == "hotrod")
		car = hotrod(org);
	else if(name == "atv")
		car = atv(org);
	else if(name == "bulldozer")
		car = bulldozer(org);
	else if(name == "forklift")
		car = forklift(org);
	else if(name == "apc")
		car = apc(org);
	if(!car)
		return NULL;

	car.physobj_flags |= PHFLAGS_VEHICLE;
	car.angles = ang;
	setthink(car, StartBuiltinVehicle);
	car.nextthink = time;
	car.spawnflags |= flags;
	return car;
}

/*QUAKED func_vehicle_builtins (1 0 0) (-8 -8 -8) (8 8 8) VEHICLE_NO_ROOF VEHICLE_PERMANENT_GUN x x VEHICLE_SEAT_PLAYER DRIVER_TOUCH_TRIGGERS
Built-in vehicle selected by netname.

"netname" the builtin vehicle to make: hotrod or apc

SPAWNFLAGS
"VEHICLE_NO_ROOF" convertible style
"VEHICLE_PERMANENT_GUN" turret always active
"VEHICLE_SEAT_PLAYER" puts the first player in it as soon as it's ready, waiting for one to join if there's nobody yet
"DRIVER_TOUCH_TRIGGERS" its driver sets off triggers, opens doors and picks up items like a player on foot
*/
spawnfunc(func_vehicle_builtins)
{
	Vehicle_PrecacheBuiltin(this.netname);
	Vehicle_SpawnBuiltin(this.netname, this.origin, this.angles, this.spawnflags);
}

/*QUAKED vehicle_hotrod (1 0 0) (-8 -8 -8) (8 8 8) VEHICLE_NO_ROOF VEHICLE_PERMANENT_GUN x x VEHICLE_SEAT_PLAYER DRIVER_TOUCH_TRIGGERS
The built-in Mad Max styled hotrod. 

SPAWNFLAGS
"VEHICLE_NO_ROOF" convertible style
"VEHICLE_PERMANENT_GUN" turret always active
"VEHICLE_SEAT_PLAYER" puts the first player in it as soon as it's ready, waiting for one to join if there's nobody yet
"DRIVER_TOUCH_TRIGGERS" its driver sets off triggers, opens doors and picks up items like a player on foot
*/
spawnfunc(vehicle_hotrod)
{
	Vehicle_PrecacheBuiltin("hotrod");
	Vehicle_SpawnBuiltin("hotrod", this.origin, this.angles, this.spawnflags);
}

#if 0
void Vehicle_SpawnHotrodImpulse(entity this)
{
	if(deathmatch || this.driving || this.health <= 0)
		return;

	makevectors('0 1 0' * this.v_angle_y);
	// the hotrod is about 130 long and 60 wide, check for room around where it goes
	traceline(this.origin, this.origin + v_forward * 140, TRUE, this);
	if (trace_fraction < 1)
	{
		sprint(this, "no room for a hotrod here\n");
		return;
	}
	vector spot = this.origin + v_forward * 88;
	traceline(spot, spot + v_right * 72, TRUE, this);
	if (trace_fraction == 1)
		traceline(spot, spot - v_right * 72, TRUE, this);
	if (trace_fraction < 1)
	{
		sprint(this, "no room for a hotrod here\n");
		return;
	}
	// drop it from a bit above the floor
	traceline(spot, spot - '0 0 128', TRUE, this);
	spot = trace_endpos + '0 0 40';

	vector across = '0 1 0' * (this.v_angle_y + 90);
	Vehicle_SpawnBuiltin("hotrod", spot, across, VEHICLE_PERMANENT_GUN);
};
#endif

const int SPAWNER_REPLACE = 1;
const int SPAWNER_START_SPAWNED = 2;
const int SPAWNER_NO_ROOF = 4;
const int SPAWNER_PERMANENT_GUN = 8;
const int SPAWNER_SEAT_ACTIVATOR = 16;
const int SPAWNER_TOUCH_TRIGGERS = 32;

void Vehicle_SpawnerUseThink(entity this);
void Vehicle_SpawnerUse(entity this, entity actor, entity trigger)
{
	entity tmpl = NULL;
	if(this.target && this.target != "")
	{
		tmpl = find(NULL, targetname, this.target);
		while(tmpl && !(tmpl.spawnflags & PHYS_TEMPLATE))
			tmpl = find(tmpl, targetname, this.target);
		if (!tmpl)
		{
			return;
		}
		if (tmpl.classname != "physics_template")
		{
			// the template sets itthis up on its first frame, try again in a bit
			setthink(this, Vehicle_SpawnerUseThink);
			this.nextthink = time + 0.1;
			return;
		}
	}

	if ((this.spawnflags & SPAWNER_REPLACE) && this.enemy != NULL && this.enemy.owner == this && this.enemy.classname == "physics_object")
		Phys_KillTarget(this.enemy);
	this.enemy = NULL;

	entity car = NULL;
	if(this.target && this.target != "")
		car = Phys_SpawnFromTemplate(tmpl, this.origin, this.angles);
	else
	{
		int spflags = 0;
		if (this.spawnflags & SPAWNER_NO_ROOF)
			spflags |= VEHICLE_NO_ROOF;
		if (this.spawnflags & SPAWNER_PERMANENT_GUN)
			spflags |= VEHICLE_PERMANENT_GUN;
		car = Vehicle_SpawnBuiltin(this.netname, this.origin, this.angles, spflags);
	}
	if(!car)
		return;
	car.owner = this;
	car.targetname = this.vehicle_targetname;
	this.enemy = car;
	if(this.spawnflags & SPAWNER_TOUCH_TRIGGERS)
		car.spawnflags |= DRIVER_TOUCH_TRIGGERS;
	if(this.spawnflags & SPAWNER_SEAT_ACTIVATOR)
		Car_SeatWhenReady(car, actor);
}

void Vehicle_SpawnerUseThink(entity this)
{
	Vehicle_SpawnerUse(this, NULL, NULL);
}

/*QUAKED func_vehicle_spawner (1 0 0) (-8 -8 -8) (8 8 8) SPAWNER_REPLACE SPAWNER_START_SPAWNED SPAWNER_NO_ROOF SPAWNER_PERMANENT_GUN SPAWNER_SEAT_ACTIVATOR SPAWNER_TOUCH_TRIGGERS
Makes a copy of a func_vehicle template, or a builtin vehicle when triggered.

"targetname" fire this to make a vehicle
"target" targetname of a func_vehicle with the template spawnflag, to make copies of
"netname" a builtin vehicle to make instead: hotrod or apc
"angle" which way the vehicle faces
"vehicle_targetname" targetname for the vehicles it makes, so they can be killtargeted

SPAWNFLAGS
"SPAWNER_REPLACE" removes the vehicle it made last time when making a new one, so only one is around at a time
"SPAWNER_START_SPAWNED" makes a vehicle at the start of the map too
"SPAWNER_NO_ROOF", "SPAWNER_PERMANENT_GUN" like the builtin vehicles' spawnflags, for netname vehicles
"SPAWNER_SEAT_ACTIVATOR" puts whoever triggered it in the new vehicle, or the first player if it wasn't a player
"SPAWNER_TOUCH_TRIGGERS" gives the vehicles it makes the DRIVER_TOUCH_TRIGGERS spawnflag
*/
spawnfunc(func_vehicle_spawner)
{
	if(!this.target)
		Vehicle_PrecacheBuiltin(this.netname);
	this.use = Vehicle_SpawnerUse;
	if(this.spawnflags & SPAWNER_START_SPAWNED)
	{
		setthink(this, Vehicle_SpawnerUseThink);
		this.nextthink = time + 0.1;
	}
}

#endif
