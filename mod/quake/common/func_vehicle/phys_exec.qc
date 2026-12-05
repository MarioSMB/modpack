#include "phys_exec.qh"

#ifdef SVQC

vector Clamp(vector c_maxs, vector c_mins, vector c_org)
{
	vector ret_vec;

	ret_vec_x = min(c_maxs_x, c_org_x);
	ret_vec_x = max(c_mins_x, ret_vec_x);
	ret_vec_y = min(c_maxs_y, c_org_y);
	ret_vec_y = max(c_mins_y, ret_vec_y);
	ret_vec_z = min(c_maxs_z, c_org_z);
	ret_vec_z = max(c_mins_z, ret_vec_z);
	return ret_vec;
}

void setvelocity(entity targ, vector vel)
{
	targ.physobj_flags |= PHFLAGS_FORCE;
	targ.velocity = vel;
}

void Phys_Force(entity targ, float in_mass, vector inforce, vector hitspot, vector normal)
{
	float dot;
	float t_mass;
	float closest_dist;
	vector force;
	entity part;

	if(!targ.physobj_mass || !in_mass)
		return;

	if(targ.classname == "hitmodel")
		targ = targ.realowner;

	t_mass = min(1, in_mass/targ.physobj_mass);
	targ.physobj_flags |= PHFLAGS_FORCE;
	targ.physobj_flags &= ~PHFLAGS_RESTING;
	UNSET_ONGROUND(targ);

	if(targ.physobj_particlelist)
	{
		closest_dist = 999999999;
		part = targ.physobj_particlelist;
		while(part)
		{
			part.force_calcdist = vlen(part.origin - hitspot);
			closest_dist = min(part.force_calcdist, closest_dist);
			part = part.physobj_next;
		}
		part = targ.physobj_particlelist;
		while(part)
		{
			part.force_calcscale = closest_dist/part.force_calcdist;
			part = part.physobj_next;
		}
		targ = targ.physobj_particlelist;
	}
	while(targ)
	{
		dot = normalize(inforce)*normal;
		force = normal*vlen(inforce)*dot*t_mass*targ.force_calcscale;
		setvelocity(targ, targ.velocity + force*0.8); // hack to soften things up a bit, before I figure out wtf is wrong
		//targ.physobj_flags = targ.physobj_flags - (targ.physobj_flags & PHFLAGS_RESTING);
		UNSET_ONGROUND(targ);
		targ = targ.physobj_next;
	}
}

void Phys_UpdateStatus(entity obj)
{
	float f = 0;

	entity part = obj.physobj_particlelist;
	while(part)
	{
		Particle_CheckOnGround(part);
		if(IS_ONGROUND(part))
			f++;
		traceline(part.origin, part.origin, true, part);
		if(trace_startsolid) // we got jammed by a hitmodel or are generally stuck
		{
			//dprint("stuck :(\n");
			traceline(obj.origin, part.origin, true, part);
			if(trace_fraction < 1)
			{
				//dprint("!!UNSTUCK!!\n");
				setorigin(part, trace_endpos + normalize(obj.origin - part.origin));
				obj.physobj_flags &= ~PHFLAGS_RESTING;
			}
		}
		part = part.physobj_next;
	}
	if(f < 3)
		obj.physobj_flags &= ~PHFLAGS_RESTING;
}

// Fixes the worst cases of being stuck inside walls and objects
void Phys_CheckStatus(entity this, entity targ)
{
	float thedot, success, best_dot, best_dist;
	vector best_normal;
	entity stick, part, t_ent;
	float f = 0;

	float inverse_frametime = 1 / frametime;
	if(targ)
	{
		part = targ;
		this = targ.realowner;
	}
	else
		part = this.physobj_particlelist;

	while(part)
	{
		Particle_CheckOnGround(part);
		if(IS_ONGROUND(part))
			f++;
		if(part.physobj_flags & PHFLAGS_FORCE)
		{
			this.physobj_flags |= PHFLAGS_FORCE;
			part.physobj_flags &= ~PHFLAGS_FORCE;
		}
		// Wake up in case we got pushed
		if(part.origin != part.pushorigin)
		{
			this.physobj_flags &= ~PHFLAGS_RESTING;
			//part.physobj_flags = part.physobj_flags - (part.physobj_flags & PHFLAGS_RESTING);
		}

		//tracebox(part.origin, part.mins, part.maxs, part.origin, true, part);
		traceline(part.origin, part.origin, true, part);
		if(trace_startsolid) // we got jammed by a hitmodel or are generally stuck
		{
			//part.solid = SOLID_NOT;
			//part.movetype = MOVETYPE_NONE;
			//part.flags = part.flags - (part.flags & FL_FLY);
			//part.physobj_movetype = MOVE_WORLDONLY;
			part.physobj_movetype = MOVE_NOMONSTERS;
			part.physobj_flags |= PHFLAGS_BLOCKED;
			this.physobj_flags &= ~PHFLAGS_RESTING;
			//part.physobj_flags = part.physobj_flags - (part.physobj_flags & PHFLAGS_RESTING);
			success = false;
			best_dot = 0;
			best_normal = '0 0 0';
			best_dist = 0;
			t_ent = NULL;
			stick = this.physobj_sticklist;
			while(stick) // trace from any of the free 
			{
				if(stick.physobj_p1 == part)
				{
					if(stick.physobj_p2.relative_size >= stick.physobj_p1.relative_size)
						traceline(stick.physobj_p2.origin, stick.physobj_p1.origin, false, stick.physobj_p2);
						//tracebox(stick.physobj_p2.origin, stick.physobj_p2.mins, stick.physobj_p2.maxs, stick.physobj_p1.origin, false, stick.physobj_p2);
					if(trace_fraction < 1)
					{
						thedot = normalize(stick.physobj_p1.origin-stick.physobj_p2.origin)*trace_plane_normal*-1;
						if(thedot > best_dot)
						{
							t_ent = trace_ent;
							best_dot = thedot;
							best_dist = vlen(trace_endpos - part.origin);
							best_normal = trace_plane_normal;
						}
					}
				}
				else if(stick.physobj_p2 == part)
				{
					if(stick.physobj_p1.relative_size >= stick.physobj_p2.relative_size)
						traceline(stick.physobj_p1.origin, stick.physobj_p2.origin, false, stick.physobj_p1);
						//tracebox(stick.physobj_p1.origin, stick.physobj_p1.mins, stick.physobj_p1.maxs, stick.physobj_p2.origin, false, stick.physobj_p1);
					if(trace_fraction < 1)
					{
						thedot = normalize(stick.physobj_p2.origin-stick.physobj_p1.origin)*trace_plane_normal*-1;
						if(thedot > best_dot)
						{
							t_ent = trace_ent;
							best_dot = thedot;
							best_dist = vlen(trace_endpos - part.origin);
							best_normal = trace_plane_normal;
						}
					}
				}
				stick = stick.physobj_next;
			}
			if(best_dot)
			{
				part.velocity = best_normal*best_dist*best_dot*inverse_frametime;
				//Phys_Force(hitmodel, this.physobj_mass*part.part_mass, part.velocity*-0.01, part.origin+part.velocity*frametime, trace_plane_normal); // lolhax
			}
		}
		else
		{
			//part.solid = SOLID_TRIGGER;
			setorigin(part, part.origin);
			//part.movetype = MOVETYPE_STEP;
			//part.flags = part.flags | FL_FLY;
			part.physobj_flags &= ~PHFLAGS_BLOCKED;
			part.physobj_movetype = MOVE_NORMAL;
		}
		if(!targ)
			part = part.physobj_next;
		else
			part = NULL;
	}
	if(f < 3)
		this.physobj_flags &= ~PHFLAGS_RESTING;
}

// Particle acceleration, such as gravity, buoyancy
void Phys_Acceleration(entity this, float ftime, float checkground)
{
	entity part = this.physobj_particlelist;
	while(part)
	{
		if (checkground)
		{
			Particle_CheckOnGround(part);
			traceline(part.origin, part.origin, false, part);
			//tracebox(part.origin, part.mins, part.maxs, part.origin, false, part);
			part.physobj_inwater = trace_inwater;
		}
		if (!part.physobj_inversemass)
		{
			part.velocity = '0 0 0';
			part.destorigin = part.origin;
			part = part.physobj_next;
			continue;
		}
		if (part.physobj_inwater)
			part.velocity_z = part.velocity_z + autocvar_sv_gravity*part.physobj_buoyancy*ftime; // Buoyancy
		else
			part.velocity_z = part.velocity_z - autocvar_sv_gravity*ftime; // Gravity
		
		if (part.physobj_spring_length)
		{
			if (part.physobj_flags & PHFLAGS_SPRING_TOUCH)
			{
				float springdist = max(0, part.physobj_floor_dist - part.relative_size);
				float spring_frac = 1 - springdist / part.physobj_spring_length;
				
				vector v = part.physobj_spring_force;
				float f = lerpfloat(v_x, v_y, spring_frac) * part.physobj_spring_mult;

				//Debug_DrawLine(part.origin, part.origin + part.lmat_up * 50 * part.physobj_spring_mult, 0.02);

				float damping = part.physobj_spring_force_z;
				vector springdir = part.lmat_up;

				float dampingForce = (part.velocity * springdir) * damping;
				part.frags = autocvar_sv_gravity * max(0, (f - dampingForce));
				vector spring = springdir * part.frags;

				part.velocity += spring*ftime;
			}
			else
			{
				part.frags = autocvar_sv_gravity*part.physobj_spring_force_x;
			}
		}
		// Build future positions for particles
		part.destorigin = part.origin + part.velocity * ftime * 2;
		Particle_Friction(part, ftime); // TODO: this should logically be before building future positions, but this feels better
		part = part.physobj_next;
	}
}

vector GetGradient(entity p1, entity p2, entity p3)
{
	vector p2p1 = p2.origin - p1.origin;
	vector p3p1 = p3.origin - p1.origin;

	return crossproduct(p2p1, p3p1);
}

// Run constraints on all tetras
void Phys_Constraints_Volume(entity this, float ftime)
{
	float C, wTotal, lambda;
	float current_volume, rest_volume;
	entity p1, p2, p3, p4, tetra;
	vector grad1, grad2, grad3, grad4;
	float w1, w2, w3, w4;

	tetra = this.physobj_tetralist;
	while(tetra)
	{
		wTotal = 0.0;

		p1 = tetra.physobj_p1;
		p2 = tetra.physobj_p2;
		p3 = tetra.physobj_p3;
		p4 = tetra.physobj_p4;

		w1 = p1.physobj_inversemass;
		w2 = p2.physobj_inversemass;
		w3 = p3.physobj_inversemass;
		w4 = p4.physobj_inversemass;

		grad1 = GetGradient(p2, p4, p3);
		wTotal += w1 * vlensqr(grad1);

		grad2 = GetGradient(p1, p3, p4);
		wTotal += w2 * vlensqr(grad2);

		grad3 = GetGradient(p1, p4, p2);
		wTotal += w3 * vlensqr(grad3);

		grad4 = GetGradient(p1, p2, p3);
		wTotal += w4 * vlensqr(grad4);

		if(wTotal == 0)
			continue;

		current_volume = GetTetraVolumeSextupled(tetra, false);
		rest_volume = tetra.phys_volume;
		C = current_volume - rest_volume;
		lambda = -C / wTotal;

		p1.destorigin += grad1 * lambda * w1;
		p2.destorigin += grad2 * lambda * w2;
		p3.destorigin += grad3 * lambda * w3;
		p4.destorigin += grad4 * lambda * w4;

		tetra = tetra.physobj_next;
	}
}

// Run constraints on all sticks
void Phys_Constraints_Linear(entity this, float ftime)
{
	float offsetlength, diff, lendiff, springdist;
	vector offset;
	entity stick;
	entity p1, p2;

	// Marko 2023: we are running a single iteration because the entire update loop runs multiple times instead, XPBD style
	stick = this.physobj_sticklist;
	while(stick)
	{
		p1 = stick.physobj_p1;
		p2 = stick.physobj_p2;

		if((stick.physobj_flags & PHFLAGS_STABILIZERBAR) && p1.physobj_spring_length && p2.physobj_spring_length)
		{
			springdist = max(0, p1.physobj_floor_dist - p1.relative_size);
			float p1_spring_frac = springdist / p1.physobj_spring_length;
			springdist = max(0, p2.physobj_floor_dist - p2.relative_size);
			float p2_spring_frac = springdist / p2.physobj_spring_length;

			float p1_mult = p2_spring_frac - p1_spring_frac;
			float p2_mult = p1_spring_frac - p2_spring_frac;
			
			if(p1_mult < 0)
				p1.physobj_spring_mult = remap(p1_mult + 1, 0, 1, -0.5, 1);
			else
				p1.physobj_spring_mult = 1;
			if(p2_mult < 0)
				p2.physobj_spring_mult = remap(p2_mult + 1, 0, 1, -0.5, 1);
			else
				p2.physobj_spring_mult = 1;
		}

		offset = p1.destorigin - p2.destorigin;
		offsetlength = vlen(offset);
		lendiff = offsetlength-stick.stick_preferredlength;
		if(resting_allowed)
		if(fabs(lendiff) > stick.stick_preferredlength * 0.05)
			resting_allowed = false;
		diff = lendiff/(offsetlength*(p1.physobj_inversemass+p2.physobj_inversemass));
		p1.destorigin = p1.destorigin - p1.physobj_inversemass*offset*diff*STABILITY_MULTIPLIER;
		p2.destorigin = p2.destorigin + p2.physobj_inversemass*offset*diff*STABILITY_MULTIPLIER;
		stick = stick.physobj_next;
	}
}

// Floor offset constraint
void Phys_Constraints_Floor(entity this, float ftime)
{
	vector add;

	entity part = this.physobj_particlelist;
	while(part)
	{
		if(part.relative_size)
		{
			traceline(part.origin, part.destorigin, part.physobj_movetype, part);
			vector testpos = trace_endpos;
			vector tpos = testpos;
			tpos.z -= part.relative_size;
			traceline(testpos, tpos, part.physobj_movetype, part);
			if(trace_fraction < 1 && trace_plane_normal_z > 0.7)
			{
				vector save_normal = trace_plane_normal;
				//vector save_endpos = trace_endpos;
				float save_fraction = trace_fraction;
				traceline(testpos, testpos - trace_plane_normal * part.relative_size, part.physobj_movetype, part);
				if(trace_fraction < 1 && trace_plane_normal_z > 0.7)
				{
					add = trace_plane_normal * (part.relative_size * (1-trace_fraction));
					//Debug_DrawLine(trace_endpos, trace_endpos + trace_plane_normal * 16, 10);
				}
				else
				{
					add = save_normal * (part.relative_size * (1-save_fraction));
					//Debug_DrawLine(save_endpos, save_endpos + save_normal * 16, 10);
				}
				part.destorigin += add * min(1, ftime * 10);
				// this doesn't add energy to the system, but will result in big rigs off the road racing, so let's not
				//part.destorigin += [0, 0, part.relative_size * (1-trace_fraction)];
			}
		}
		part = part.physobj_next;
	}
}

void Particle_CheckOnGround(entity part)
{
	vector tpos = part.origin;
	tpos.z -= (1 + part.relative_size);
	traceline(part.origin, tpos, false, part);
	if(trace_fraction < 1 && trace_plane_normal_z > 0.7)
	{
		SET_ONGROUND(part);
		part.groundentity = trace_ent;
		part.physobj_floor_plane_normal = trace_plane_normal;
		// TODO: check ground type here, and change physobj_friction_ground_mult accordingly
		// set to 1 for normal friction, lower for icy friction for example
	}
	else
	{
		UNSET_ONGROUND(part);
		part.groundentity = NULL;
	}


	if(part.physobj_spring_length)
	{
		float checklen = part.relative_size + part.physobj_spring_length;

		traceline(part.origin, part.origin - part.lmat_up * checklen, false, part);
		part.physobj_floor_dist = checklen * trace_fraction;
		if(trace_fraction < 1 && trace_plane_normal_z > 0.7)
		{
			part.physobj_flags |= PHFLAGS_SPRING_TOUCH;
			SET_ONGROUND(part);
			part.groundentity = trace_ent;
			part.physobj_floor_plane_normal = trace_plane_normal;
			// TODO: check ground type here, and change physobj_friction_ground_mult accordingly
			// set to 1 for normal friction, lower for icy friction for example
		}
		else
		{
			part.physobj_flags &= ~PHFLAGS_SPRING_TOUCH;
			UNSET_ONGROUND(part);
			part.groundentity = NULL;
		}
	}
}

void Particle_Friction(entity part, float ftime)
{
	float side_speed, no_side_speed, dot, friction, drop;
	vector axis, dir, vel_dir, tangent_vel, side_axis, normal, side_vel, no_side_vel;

	if(IS_ONGROUND(part))
	{
		normal = part.physobj_floor_plane_normal;
		tangent_vel = part.velocity - normal * (part.velocity * normal);

		side_axis = part.lmat_left;
		// this is arguably more correct than the above, but not projecting feels better
		// when driving, the reason being that when the wheels tilt due to the springs
		// being pushed by high forces, coulomb sideways friction lowers, making the
		// vehicle less likely to tip over etc
		//side_axis = normalize(part.lmat_left - normal * (part.lmat_left * normal));

		side_speed = tangent_vel * side_axis;

		if (part.physobj_friction_ground_x) // coulomb friction forwards
		{
			no_side_vel = tangent_vel - side_axis * side_speed;
			axis = normalize(no_side_vel);
			no_side_speed = no_side_vel * axis;

			friction = part.physobj_friction_ground_x * part.physobj_friction_ground_mult * part.physobj_friction_logic_mult_x;

			drop = friction * ftime;
			
			if (fabs(no_side_speed) <= drop)
				no_side_speed = 0;
			else
				no_side_speed -= sign(no_side_speed) * drop;

			tangent_vel += axis * (no_side_speed - (tangent_vel * axis));
		}
		if (part.physobj_friction_ground_y) // coulomb friction sideways
		{
			friction = part.physobj_friction_ground_y * part.physobj_friction_ground_mult * part.physobj_friction_logic_mult_y;

			drop = friction * ftime;

			if (fabs(side_speed) <= drop)
				side_speed = 0;
			else
				side_speed -= sign(side_speed) * drop;

			tangent_vel += side_axis * (side_speed - (tangent_vel * side_axis));
		}
		part.velocity = tangent_vel + normal * (part.velocity * normal);

		if (part.physobj_friction_ground_z) // oldschool func_vehicle weird sideways friction for nicer handling at high speeds
		{
			float thespeed = vlen(part.velocity);
			vel_dir = part.velocity / thespeed;
			side_vel = part.lmat_left * (part.velocity * part.lmat_left);
			dir = normalize(side_vel);
			dot = 1-fabs(dir * normal);
			part.velocity -= part.lmat_left*thespeed*(vel_dir*part.lmat_left)*part.physobj_friction_ground_z*4*ftime*dot*part.physobj_friction_logic_mult_z*part.physobj_friction_ground_mult;
		}
	}
	//traceline(part.origin, part.origin, true, part);
	//tracebox(part.origin, part.mins, part.maxs, part.origin, true, part);
	// Water friction
	//if(trace_inwater)
	if(pointcontents(part.origin) < CONTENT_SOLID)
	{
		if(part.physobj_friction_water_x)
			part.velocity = part.velocity - part.lmat_forward*vlen(part.velocity)*normalize(part.velocity)*part.lmat_forward*part.physobj_friction_water_x*ftime;
		if(part.physobj_friction_water_y)
			part.velocity = part.velocity - part.lmat_left*vlen(part.velocity)*normalize(part.velocity)*part.lmat_left*part.physobj_friction_water_y*ftime;
		if(part.physobj_friction_water_z)
			part.velocity = part.velocity - part.lmat_up*vlen(part.velocity)*normalize(part.velocity)*part.lmat_up*part.physobj_friction_water_z*ftime;
	}
	/*
	// Marko 2023: disabled air friction because it's a bunch of calcs for probably unused feature, remove the comments if you need it
	// Air friction
	else if(!trace_startsolid)
	{
		if(part.physobj_friction_air_x)
			part.velocity = part.velocity - part.lmat_forward*vlen(part.velocity)*normalize(part.velocity)*part.lmat_forward*part.physobj_friction_air_x*ftime;
		if(part.physobj_friction_air_y)
			part.velocity = part.velocity - part.lmat_left*vlen(part.velocity)*normalize(part.velocity)*part.lmat_left*part.physobj_friction_air_y*ftime;
		if(part.physobj_friction_air_z)
			part.velocity = part.velocity - part.lmat_up*vlen(part.velocity)*normalize(part.velocity)*part.lmat_up*part.physobj_friction_air_z*ftime;
	}
	*/
}


// Velocity Verlet physics, meant to be used for all moving entities in the game
void Phys_Move(entity this, float ftime)
{
	int f = 0;

	vector save_endpos = '0 0 0';
	vector save_normal = '0 0 0';
	vector save_velocity = '0 0 0';
	float save_fraction = 0;
	entity save_ent = NULL;

	float inverse_frametime = 1 / ftime;

	entity part = this.physobj_particlelist;
	if(!part)
		part = this;
	while(part)
	{
		// Convert back from future positions set by constraints to velocities again
		part.velocity = (part.destorigin - part.origin) * inverse_frametime;

		part.oldorigin = part.origin;
		int bump = 0;
		//it = 0;
		//bool stuck = false;
		float t = ftime;
		vector test_org = part.origin;
		while(bump < 24)
		{
			// let's test if we're stuck first
			//it = 0;
			bump += 1;
			/*
			if(!stuck && !(part.physobj_flags & PHFLAGS_BLOCKED))
			{
				traceline(part.origin, part.origin, true, part);
				//tracebox(part.origin, part.mins, part.maxs, part.origin, true, part);
				if(trace_startsolid)
					stuck = true;
			}
			while(stuck && it < 16)
			{
				it = it + 1;
				test_org = part.origin + randomvec()*0.125; // let's nudge the origin a bit
				traceline(test_org, test_org, true, part);
				//tracebox(test_org, part.mins + '-0.05 -0.05 -0.05', part.maxs + '0.05 0.05 0.05', test_org, true, part);
				if(!trace_startsolid)
				{
					stuck = false;
					break;
				}
				else
					test_org = part.origin;
			}
			*/
			traceline(test_org, test_org + part.velocity*t, part.physobj_movetype, part);
			//tracebox(test_org, part.mins, part.maxs, test_org + part.velocity*t, part.physobj_movetype, part);
			/*
			save_fraction = trace_fraction;
			save_normal = trace_plane_normal;
			save_endpos = trace_endpos;
			// check if the move was valid
			if(!(part.physobj_flags & PHFLAGS_BLOCKED))
			{
				traceline(trace_endpos, trace_endpos, true, part);
				//tracebox(trace_endpos, part.mins, part.maxs, trace_endpos, true, part);
				if(trace_startsolid)
				{
					stuck = true;
					continue; // nope, start over
				}
			}
			trace_endpos = save_endpos;
			trace_plane_normal = save_normal;
			trace_fraction = save_fraction;
			*/
			if(trace_fraction < 1)
			{
				// Check for stair steps
				if(part.physobj_stepup > 0 && trace_plane_normal_z <= 0)
				{
					save_fraction = trace_fraction;
					save_normal = trace_plane_normal;
					save_endpos = trace_endpos;
					save_ent = trace_ent;
					vector testpos = test_org + vec3(0, 0, part.physobj_stepup);
					vector testvel = part.velocity;
					testvel_z = 0;
					traceline(testpos, testpos + testvel * t, part.physobj_movetype, part);
					//tracebox(trace_endpos + '0 0 1'*part.physobj_stepup, part.mins, part.maxs, trace_endpos + '0 0 1'*part.physobj_stepup + part.velocity * t, part.physobj_movetype, part);
					if(!trace_startsolid && trace_fraction > 0.0001)
					{
						t = t * (1 - trace_fraction);
						save_ent = trace_ent;
						save_normal = trace_plane_normal;
						traceline(trace_endpos, trace_endpos - vec3(0, 0, part.physobj_stepup), part.physobj_movetype, part);
						//tracebox(trace_endpos, part.mins, part.maxs, trace_endpos + '0 0 -1'*part.physobj_stepup, part.physobj_movetype, part);
						//trace_plane_normal = save_normal;
						trace_fraction = save_fraction;
						trace_ent = save_ent;
					}
					else
					{
						trace_endpos = save_endpos;
						trace_plane_normal = save_normal;
						trace_fraction = save_fraction;
						trace_ent = save_ent;
						t = t * (1 - trace_fraction);
					}
				}
				// Let's push stuff we hit
				Phys_Force(trace_ent, part.physobj_mass*part.part_mass, part.velocity, trace_endpos, save_normal);
				// Impact event
				if(this.physobj_impactevent)
					this.physobj_impactevent(part, trace_ent);
				save_velocity = part.velocity;
				// Bounce
				part.velocity = part.velocity - part.physobj_bounce*(trace_plane_normal * (trace_plane_normal * part.velocity));
			}
			else
			{
				t = t*(1-trace_fraction);
				// let's push monsters and players
				save_fraction = trace_fraction;
				save_endpos = trace_endpos;

				vector end_org = test_org + part.velocity*ftime*5;// + normalize(part.velocity)*part.relative_size;
				traceline(test_org, end_org, part.physobj_movetype, part);
				if(trace_fraction < 1 && this.physobj_impactevent)
					this.physobj_impactevent(part, trace_ent);

				trace_fraction = save_fraction;
				trace_endpos = save_endpos;
			}
			
			setorigin(part, trace_endpos);
			force_retouch = 2;
			test_org = part.origin;

			if(trace_fraction == 1)
				break;
		}
		part.pushorigin = part.origin;

		if(resting_allowed)
		{
			if(!(part.physobj_flags & PHFLAGS_BLOCKED))
			{
				if(vdist(part.origin - part.oldorigin, >, ftime*5))
					resting_allowed = false;
				else if(IS_ONGROUND(part))
					f++;
			}
		}

		if(part.physobj_flags & PHFLAGS_KILLME)
		{
			entity killme = part;
			part = part.physobj_next;
			Phys_ObjectRemoveParticle(killme, this);
		}
		else
			part = part.physobj_next;
	}

	if(f < 3)
		resting_allowed = false;
}

void Phys_UpdateStatics(entity this)
{
	entity stat = this.physobj_staticlist;
	while(stat)
	{
		if (stat.relative_forward == '0 0 0')
		{
			stat.lmat_forward = this.lmat_forward;
			stat.lmat_left = this.lmat_left;
			stat.lmat_up = this.lmat_up;
		}
		else
		{
			Matrix_Multiply(stat.relative_forward, stat.relative_left, stat.relative_up, this.lmat_forward, this.lmat_left, this.lmat_up);
			stat.lmat_forward = matrix_forward;
			stat.lmat_left = matrix_left;
			stat.lmat_up = matrix_up;
		}
		if (stat.modelindex)
		{
			vector nextangles = vectoangles2(stat.lmat_forward, stat.lmat_up);
			if (stat.physobj_flags & PHFLAGS_BSPMODEL)
				nextangles_x = nextangles_x*-1;
			stat.angles = AnglesNearestPrev(nextangles, stat.angles);
		}
		stat.oldorigin = stat.origin;
		setorigin(stat, this.physobj_p1.origin + this.lmat_forward*stat.relative_org_x + this.lmat_left*stat.relative_org_y + this.lmat_up*stat.relative_org_z);
		stat = stat.physobj_next;
	}
}

// The think function for our physics objects in the game
void Phys_ObjectThink(entity this)
{
	// Run every frame
	this.nextthink = time;

	vector nextangles;
	entity hitmodel = this.physobj_hitmodel;
	while(hitmodel)
	{
		hitmodel.solid = SOLID_NOT;
		hitmodel = hitmodel.physobj_next;
	}

	//Phys_CheckStatus(NULL); // Check in case we got pushed, got stuck, or the ground beneath us disappeared
	Phys_UpdateStatus(this);

	if(!(this.physobj_flags & PHFLAGS_RESTING))
	{
		int steps = 4; // should be a cvar, higher means more stable but costs more perf
		float ftime = 1 / steps;
		ftime *= frametime;

		resting_allowed = true;
		// Let's run some physics
		bool f = true;
		while(steps)
		{
			steps--;
			Phys_Acceleration(this, ftime*0.5, f);
			f = false;
			Phys_Constraints_Floor(this, ftime);
			Phys_Constraints_Volume(this, ftime);
			Phys_Constraints_Linear(this, ftime);
			Phys_Move(this, ftime);
			Phys_Acceleration(this, ftime*0.5, true);
		}

		this.physobj_flags &= ~PHFLAGS_FORCE;

		if(resting_allowed) // resting still allowed after various checks
			this.physobj_flags |= PHFLAGS_RESTING;

		// calculate an object matrix from the first three particles, used for orientation (magic)
		Matrix_CalculateObjectMatrix(this);
		this.lmat_forward = matrix_forward;
		this.lmat_left = matrix_left;
		this.lmat_up = matrix_up;

		// Update particle orientations
		entity part = this.physobj_particlelist;
		while(part)
		{
			if (part.relative_forward == '0 0 0')
			{
				part.lmat_forward = this.lmat_forward;
				part.lmat_left = this.lmat_left;
				part.lmat_up = this.lmat_up;
			}
			else
			{
				Matrix_Multiply(part.relative_forward, part.relative_left, part.relative_up, this.lmat_forward, this.lmat_left, this.lmat_up);
				part.lmat_forward = matrix_forward;
				part.lmat_left = matrix_left;
				part.lmat_up = matrix_up;
			}
			// Update euler angles for viewing ingame
			if(part.modelindex)
			{
				nextangles = vectoangles2(part.lmat_forward, part.lmat_up);
				if (part.physobj_flags & PHFLAGS_BSPMODEL)
					nextangles_x = nextangles_x*-1;
				part.angles = AnglesNearestPrev(nextangles, part.angles);
			}
			part = part.physobj_next;
		}
		entity stat = this.physobj_staticlist;
		while (stat)
		{
			if (stat.relative_forward == '0 0 0')
			{
				stat.lmat_forward = this.lmat_forward;
				stat.lmat_left = this.lmat_left;
				stat.lmat_up = this.lmat_up;
			}
			else
			{
				Matrix_Multiply(stat.relative_forward, stat.relative_left, stat.relative_up, this.lmat_forward, this.lmat_left, this.lmat_up);
				stat.lmat_forward = matrix_forward;
				stat.lmat_left = matrix_left;
				stat.lmat_up = matrix_up;
			}
			// Update euler angles for viewing ingame
			// Static objects aren't affected by physics
			if(stat.modelindex)
			{
				nextangles = vectoangles2(stat.lmat_forward, stat.lmat_up);
				if (stat.physobj_flags & PHFLAGS_BSPMODEL)
					nextangles_x = nextangles_x*-1;
				stat.angles = AnglesNearestPrev(nextangles, stat.angles);
			}
			stat.oldorigin = stat.origin;
			setorigin(stat, this.physobj_p1.origin + this.lmat_forward*stat.relative_org_x + this.lmat_left*stat.relative_org_y + this.lmat_up*stat.relative_org_z);
			stat = stat.physobj_next;
		}
		// Pushing is broken somehow :(
		// Either causes sign errors, or just acts plain weird and crazy
		// So we have to rely on pushing stuff out of solids
		/*
		hitmodel = this.physobj_hitmodel;
		while(hitmodel)
		{
			if (hitmodel.relative_forward == '0 0 0')
			{
				hitmodel.lmat_forward = this.lmat_forward;
				hitmodel.lmat_left = this.lmat_left;
				hitmodel.lmat_up = this.lmat_up;
			}
			else
			{
				Matrix_Multiply(hitmodel.relative_forward, hitmodel.relative_left, hitmodel.relative_up, this.lmat_forward, this.lmat_left, this.lmat_up);
				hitmodel.lmat_forward = matrix_forward;
				hitmodel.lmat_left = matrix_left;
				hitmodel.lmat_up = matrix_up;
			}
			hitmodel.angles = vectoangles2(hitmodel.lmat_forward, hitmodel.lmat_up);
			if (hitmodel.physobj_flags & PHFLAGS_BSPMODEL)
				hitmodel.angles_x = hitmodel.angles_x*-1;
			setorigin (hitmodel, this.physobj_p1.origin + this.lmat_forward*hitmodel.relative_org_x + this.lmat_left*hitmodel.relative_org_y + this.lmat_up*hitmodel.relative_org_z);
			hitmodel = hitmodel.physobj_next;
		}
		*/
		setorigin(this, this.physobj_p1.origin + this.lmat_forward*this.base_pose_x + this.lmat_left*this.base_pose_y + this.lmat_up*this.base_pose_z);
		this.angles = vectoangles2(this.lmat_forward, this.lmat_up);
		this.angles_x = -this.angles_x;
		this.velocity = this.physobj_p1.velocity; // FIXME: count average velocity
	}
	if(this.physobj_extra_think)
		this.physobj_extra_think(this);
	// Update BSP collision model rotation and velocity
	float f = 1 / frametime;
	hitmodel = this.physobj_hitmodel;
	while(hitmodel)
	{
		hitmodel.solid = SOLID_BSP;
		setorigin(hitmodel, hitmodel.origin); // relink

		vector offset = this.physobj_p1.origin + this.lmat_forward*hitmodel.relative_org_x + this.lmat_left*hitmodel.relative_org_y + this.lmat_up*hitmodel.relative_org_z;
		hitmodel.velocity = (offset - hitmodel.origin)*f;
		
		/*Matrix_Multiply(hitmodel.relative_forward, hitmodel.relative_left, hitmodel.relative_up, this.lmat_forward, this.lmat_left, this.lmat_up);
		vector ang = vectoangles2(matrix_forward, matrix_up);
		if(hitmodel.physobj_flags & PHFLAGS_BSPMODEL)
			ang_x = ang_x*-1;
		vector anglediff = ang - hitmodel.angles;
		anglediff_x = anglediff_x - 360*floor((anglediff_x + 180) / 360);
		anglediff_y = anglediff_y - 360*floor((anglediff_y + 180) / 360);
		anglediff_z = anglediff_z - 360*floor((anglediff_z + 180) / 360);
		hitmodel.avelocity = anglediff*f;*/
		hitmodel.nextthink = 1000000000; // ultimahax
		hitmodel = hitmodel.physobj_next;
	}
	force_retouch = 2;
}

entity Phys_InitStatic(vector org, entity e, entity obj)
{
	vector v;

	e.solid = SOLID_NOT;
	if(e.model && e.model != "")
		_setmodel(e, e.model);

	e.th_die = func_null;
	e.th_pain = func_null;
	//e.contentstransition = func_null;

	setorigin(e, org);
	v_x = e.relative_size;
	v_y = v_x;
	v_z = v_x;
	setsize(e, v*-1, v);
	return e;
}

entity Phys_SpawnStatic(vector org, entity basepart, entity obj)
{
	//float f;
	//vector v;
	//string s;

	entity e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "static";
	e.owner = obj;
	if(e.owner)
	{
		e.physobj_next = e.owner.physobj_staticlist;
		e.owner.physobj_staticlist = e;
	}
	if(basepart)
	{
		e.netname = basepart.netname;
		e.base_pose = basepart.base_pose;
		e.relative_forward = basepart.relative_forward;
		e.relative_left = basepart.relative_left;
		e.relative_up = basepart.relative_up;
		e.relative_org = basepart.relative_org;
		e.relative_size = basepart.relative_size;
		e.model = basepart.model;
	}
	else
	{
		e.netname = "static";
		e.base_pose = '0 0 0';
		e.relative_forward = '1 0 0';
		e.relative_left = '0 1 0';
		e.relative_up = '0 0 1';
		e.relative_org = org;
		e.relative_size = 0;
	}
	return Phys_InitStatic(org, e, obj);
}

// MOVETYPE_STEP/FL_FLY/SOLID_TRIGGER combo is used to make the particles pushable by MOVETYPE_PUSH objects, while still be able to hang in the air and be essentially non-solid
entity Phys_InitParticle(vector org, entity e, entity obj)
{
	vector v = '0 0 0';

	if(e.model && e.model != "")
		_setmodel(e, e.model);

	if(e.owner)
		e.physobj_mass = e.owner.physobj_mass; // used as a shortcut in force calculations
	e.physobj_inversemass = 1 / e.part_mass;
	//e.effects = EF_NOMODELFLAGS;
	e.takedamage = DAMAGE_YES;
	e.solid = SOLID_NOT;
	set_movetype(e, MOVETYPE_NONE);
	//e.solid = SOLID_TRIGGER;
	//e.movetype = MOVETYPE_STEP;
	//e.flags = FL_FLY;
	e.physobj_spring_mult = 1;

	e.th_die = func_null;
	e.th_pain = func_null;
	//e.contentstransition = func_null;

	setorigin(e, org);
	e.pushorigin = e.oldorigin = e.origin;
	v_x = e.relative_size;
	v_y = v_x;
	v_z = v_x;
	setsize(e, v*-1, v);
	return e;
}

// Spawns particles for both the editor and ingame
entity Phys_SpawnParticle(vector org, entity basepart, entity obj)
{
	//float f;
	//vector v;
	//string s;

	entity e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "particle";
	e.owner = obj;
	if(e.owner)
	{
		e.physobj_next = e.owner.physobj_particlelist;
		e.owner.physobj_particlelist = e;
	}
	if(basepart)
	{
		e.netname = basepart.netname;
		e.part_mass = basepart.part_mass;
		e.physobj_bounce = basepart.physobj_bounce;
		e.physobj_spring_length = basepart.physobj_spring_length;
		e.physobj_spring_force = basepart.physobj_spring_force;
		e.physobj_friction_ground = basepart.physobj_friction_ground;
		e.physobj_friction_water = basepart.physobj_friction_water;
		e.physobj_friction_air = basepart.physobj_friction_air;
		e.physobj_buoyancy = basepart.physobj_buoyancy;
		e.physobj_stepup = basepart.physobj_stepup;
		e.physobj_p1 = basepart.physobj_p1;
		e.physobj_p2 = basepart.physobj_p2;
		e.base_pose = basepart.base_pose;
		e.relative_forward = basepart.relative_forward;
		e.relative_left = basepart.relative_left;
		e.relative_up = basepart.relative_up;
		e.base_org = e.relative_org = basepart.relative_org;
		e.relative_size = basepart.relative_size;
		e.model = basepart.model;
	}
	else
	{
		e.part_mass = 1;
		e.physobj_friction_ground = '7.5 7.5 7.5';
		e.physobj_friction_water = '1 1 1';
		e.physobj_friction_air = '0 0 0';
		e.physobj_bounce = 1.2;
		e.physobj_stepup = 0;
		e.physobj_buoyancy = 0.2;
		e.base_pose = '0 0 0';
		e.relative_forward = '1 0 0';
		e.relative_left = '0 1 0';
		e.relative_up = '0 0 1';
		e.base_org = e.relative_org = org;
		e.relative_size = 0;
	}
	return Phys_InitParticle(org, e, obj);
}

entity Phys_InitHitmodel(vector org, entity e, entity obj)
{
	if(e.model && e.model != "")
		_setmodel(e, e.model);
	e.physobj_flags |= PHFLAGS_BSPMODEL; // always assume bmodel for hitmodels

	if(e.owner)
		e.physobj_mass = obj.physobj_mass;
	e.takedamage = DAMAGE_AIM;
	e.solid = SOLID_BSP;
	set_movetype(e, MOVETYPE_PUSH);
	e.health = 99999999;
	e.effects = EF_NOMODELFLAGS | EF_NODRAW;

	e.th_die = func_null;
	//e.contentstransition = func_null;

	setorigin(e, org);
	return e;
}

// Spawns hitmodels for both the editor and ingame
entity Phys_SpawnHitmodel(vector org, entity basepart, entity obj)
{
	//float f;
	//vector v;
	//string s;

	entity e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "hitmodel";
	e.owner = obj;
	if(e.owner)
	{
		e.physobj_next = e.owner.physobj_hitmodel;
		e.owner.physobj_hitmodel = e;
	}
	if(basepart)
	{
		e.netname = basepart.netname;
		e.base_org = e.relative_org = basepart.relative_org;
		e.base_pose = basepart.base_pose;
		e.relative_forward = basepart.relative_forward;
		e.relative_left = basepart.relative_left;
		e.relative_up = basepart.relative_up;
		setblocked(e, getblocked(basepart));
		settouch(e, gettouch(basepart));
		e.th_pain = basepart.th_pain;
		e.model = basepart.model;
	}
	else
	{
		e.netname = "hitmodel";
		e.base_pose = '0 0 0';
		e.relative_forward = '1 0 0';
		e.relative_left = '0 1 0';
		e.relative_up = '0 0 1';
		e.base_org = e.relative_org = org;
		e.th_pain = func_null;
	}
	return Phys_InitHitmodel(org, e, obj);
}

entity Phys_SpawnTetra(entity basepart, entity obj)
{
	entity e;

	e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "tetra";
	e.owner = obj;
	if(e.owner)
	{
		e.physobj_next = obj.physobj_tetralist;
		obj.physobj_tetralist = e;
	}
	if(basepart)
	{
		e.netname = basepart.netname;
		e.phys_volume = basepart.phys_volume;
		e.phys_radius = basepart.phys_radius;
		e.phys_center = basepart.phys_center;
		e.physobj_p1 = basepart.physobj_p1.enemy;
		e.physobj_p2 = basepart.physobj_p2.enemy;
		e.physobj_p3 = basepart.physobj_p3.enemy;
		e.physobj_p4 = basepart.physobj_p4.enemy;
		e.physobj_flags = basepart.physobj_flags;
	}
	return e;
}

entity Phys_SpawnStick(entity basepart, entity obj)
{
	entity e;

	e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "stick";
	e.owner = obj;
	if(e.owner)
	{
		e.physobj_next = obj.physobj_sticklist;
		obj.physobj_sticklist = e;
	}
	if(basepart)
	{
		e.netname = basepart.netname;
		e.physobj_p1 = basepart.physobj_p1.enemy;
		e.physobj_p2 = basepart.physobj_p2.enemy;
		e.physobj_flags = basepart.physobj_flags;
		e.stick_preferredlength = basepart.stick_preferredlength;
	}
	return e;
}

entity Phys_ObjectSpawn(entity basepart)
{
	entity e;
	e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "physics_object";
	e.netname = basepart.netname;
	e.physobj_mass = basepart.physobj_mass;
	e.physobj_impactevent = basepart.physobj_impactevent;
	setorigin(e, basepart.origin);
	setthink(e, Phys_ObjectThink);
	e.nextthink = time + 0.2; // needs more leeway than a normal think tick otherwise there be errors for some reason when spawning from map entity
	//e.contentstransition = func_null;
	e.solid = SOLID_TRIGGER;
	return e;
}

void Phys_ObjectRemove(entity obj)
{
	entity e, next;
	if(!obj)
		return;
	e = obj.physobj_particlelist;
	while(e)
	{
		next = e.physobj_next;
		delete(e);
		e = next;
	}
	e = obj.physobj_sticklist;
	while(e)
	{
		next = e.physobj_next;
		delete(e);
		e = next;
	}
	e = obj.physobj_hitmodel;
	while(e)
	{
		next = e.physobj_next;
		delete(e);
		e = next;
	}
	e = obj.physobj_staticlist;
	while(e)
	{
		next = e.physobj_next;
		delete(e);
		e = next;
	}
	delete(obj);
}

bool Phys_KillTarget(entity e)
{
	entity obj = NULL;

	if(e.classname == "physics_object" || e.classname == "physics_template")
		obj = e;
	else if(e.owner.classname == "physics_object" || e.owner.classname == "physics_template")
		obj = e.owner;
	else
		return false;
	if(obj.driving)
		Vehicle_Destroy(obj);
	else
		Phys_ObjectRemove(obj);
	return true;
}

void Phys_ObjectRemoveStick(entity stick, entity object)
{
	entity e = object.physobj_sticklist;
	if(e == stick)
		object.physobj_sticklist = stick.physobj_next;
	else
	{
		while(e)
		{
			if(e.physobj_next == stick)
			{
				e.physobj_next = stick.physobj_next;
				break;
			}
			e = e.physobj_next;
		}
	}
	delete(stick);
}

void Phys_ObjectRemoveParticle(entity part, entity object)
{
	entity e;

	e = object.physobj_sticklist;
	while(e)
	{
		if(e.physobj_p1 == part || e.physobj_p2 == part)
			Phys_ObjectRemoveStick(e, object);
		e = e.physobj_next;
	}
	e = object.physobj_particlelist;
	if(e == part)
		object.physobj_particlelist = part.physobj_next;
	else
	{
		while(e)
		{
			if(e.physobj_next == part)
			{
				e.physobj_next = part.physobj_next;
				break;
			}
			e = e.physobj_next;
		}
	}
	delete(part);
}

entity Phys_ObjectAddStick(entity p1, entity p2, entity obj)
{
	entity e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "stick";
	e.owner = obj;
	if(e.owner)
	{
		e.physobj_next = e.owner.physobj_sticklist;
		e.owner.physobj_sticklist = e;
	}
	e.physobj_p1 = p1;
	e.physobj_p2 = p2;
	e.stick_preferredlength = vlen(p2.relative_org - p1.relative_org);
	return e;
}

entity Phys_AddParticleToObject(vector org, entity object)
{
	vector save_rel;
	entity e = NULL, stick = NULL, part = NULL, end = NULL;

	part = object.physobj_particlelist;
	while(part)
	{
		end = part;
		part = part.physobj_next;
	}

	e = Phys_SpawnParticle(org, NULL, NULL);
	//e.owner = object.physobj_hitmodel;
	end.physobj_next = e;

	stick = object.physobj_sticklist;
	while(stick)
	{
		end = stick;
		stick = stick.physobj_next;
	}
	part = object.physobj_particlelist;
	while(part && part != e)
	{
		save_rel = part.relative_org;
		part.relative_org = part.origin;
		stick = Phys_ObjectAddStick(e, part, NULL);
		part.relative_org = save_rel;
		stick.owner = object;
		end.physobj_next = stick;
		end = stick;
		part = part.physobj_next;
	}
	return e;
}

// find some particles far apart from eachother, nice for orientation of visible meshes
void Phys_FindNiceOrientationParticles(entity obj)
{
	entity e, temp;
	vector v = '10000 10000 10000';

	// first particle
	e = obj.physobj_particlelist;
	while(e)
	{
		temp = e;
		e = e.physobj_next;
		if(temp.classname == "support_particle")
			continue;
		if(temp.relative_org.x <= v.x && temp.relative_org.y <= v.y && temp.relative_org.z <= v.z)
		{
			obj.physobj_p1 = temp;
			v = temp.relative_org;
		}
	}

	// second particle
	e = obj.physobj_particlelist;
	while(e)
	{
		temp = e;
		e = e.physobj_next;
		if(temp.classname == "support_particle")
			continue;
		if(temp == obj.physobj_p1)
			continue;
		if(temp.relative_org.x > v.x)
		{
			obj.physobj_p2 = temp;
			v = temp.relative_org;
		}
	}
	// found no second particle, include an equals check to be safe
	if(!obj.physobj_p2)
	{
		e = obj.physobj_particlelist;
		while(e)
		{
			temp = e;
			e = e.physobj_next;
			if(temp.classname == "support_particle")
				continue;
			if(temp == obj.physobj_p1)
				continue;
			if(temp.relative_org.x >= v.x)
			{
				obj.physobj_p2 = temp;
				v = temp.relative_org;
			}
		}
	}

	// third particle
	e = obj.physobj_particlelist;
	while(e)
	{
		temp = e;
		e = e.physobj_next;
		if(temp.classname == "support_particle")
			continue;
		if(temp == obj.physobj_p1)
			continue;
		if(temp == obj.physobj_p2)
			continue;
		if(temp.relative_org.y > v.y)
		{
			obj.physobj_p3 = temp;
			v = temp.relative_org;
		}
	}
	// found no third particle, include an equals check to be safe
	if(!obj.physobj_p3)
	{
		e = obj.physobj_particlelist;
		while(e)
		{
			temp = e;
			e = e.physobj_next;
			if(temp.classname == "support_particle")
				continue;
			if(temp == obj.physobj_p1)
				continue;
			if(temp == obj.physobj_p2)
				continue;
			if(temp.relative_org.y >= v.y)
			{
				obj.physobj_p3 = temp;
				v = temp.relative_org;
			}
		}
	}
	if(obj.physobj_p3)
		return;
	// still found no third particle, do the same thing but in the other direction
	e = obj.physobj_particlelist;
	while(e)
	{
		temp = e;
		e = e.physobj_next;
		if(temp.classname == "support_particle")
			continue;
		if(temp == obj.physobj_p1)
			continue;
		if(temp == obj.physobj_p2)
			continue;
		if(temp.relative_org.y < v.y)
		{
			obj.physobj_p3 = temp;
			v = temp.relative_org;
		}
	}
	if(!obj.physobj_p3)
	{
		e = obj.physobj_particlelist;
		while(e)
		{
			temp = e;
			e = e.physobj_next;
			if(temp.classname == "support_particle")
				continue;
			if(temp == obj.physobj_p1)
				continue;
			if(temp == obj.physobj_p2)
				continue;
			if(temp.relative_org.y <= v.y)
			{
				obj.physobj_p3 = temp;
				v = temp.relative_org;
			}
		}
	}
}

void Phys_CheckFirstThreeParticles(entity obj)
{
	if(obj.physobj_p1)
	if(obj.physobj_p2)
	if(obj.physobj_p3)
	if(obj.physobj_p1 != obj.physobj_p2)
	if(obj.physobj_p1 != obj.physobj_p3)
	if(obj.physobj_p2 != obj.physobj_p3)
		return;
	LOG_DEBUG("func_vehicle Error: First three particles were wrong somehow, fallback to original approach");
	obj.physobj_p1 = obj.physobj_particlelist;
	while(obj.physobj_p1 && obj.physobj_p1.classname == "support_particle")
		obj.physobj_p1 = obj.physobj_p1.physobj_next;
	obj.physobj_p2 = obj.physobj_p1.physobj_next;
	while(obj.physobj_p2 && obj.physobj_p2.classname == "support_particle")
		obj.physobj_p2 = obj.physobj_p2.physobj_next;
	obj.physobj_p3 = obj.physobj_p2.physobj_next;
	while(obj.physobj_p3 && obj.physobj_p3.classname == "support_particle")
		obj.physobj_p3 = obj.physobj_p3.physobj_next;
}

entity Phys_InitPhysicsObject(entity obj, vector org, vector forward, vector left, vector up)
{
	float f = 0;
	entity e;
	vector org1, org2, org3, v;

	// Assign the first three particles, used for origin and orientation of the object ingame
	Phys_FindNiceOrientationParticles(obj);
	Phys_CheckFirstThreeParticles(obj);

	// Recalculate relative_org for use ingame
	e = obj.physobj_hitmodel;
	while(e)
	{
		e.realowner = e.owner;
		v = e.origin - obj.physobj_p1.origin;
		e.relative_org_z = up*v;
		e.relative_org_y = left*v;
		e.relative_org_x = forward*v;
		e.base_org = e.relative_org;
		e = e.physobj_next;
	}
	e = obj.physobj_staticlist;
	while(e)
	{
		e.realowner = e.owner;
		//e.owner = obj.physobj_hitmodel;
		v = e.origin - obj.physobj_p1.origin;
		e.relative_org_z = up*v;
		e.relative_org_y = left*v;
		e.relative_org_x = forward*v;
		e.base_org = e.relative_org;
		e = e.physobj_next;
	}
	e = obj.physobj_particlelist;
	while(e)
	{
		e.realowner = e.owner;
		//e.owner = obj.physobj_hitmodel;
		e = e.physobj_next;
	}
	// let's save the center of mass for this object
	v = '0 0 0';
	e = obj.physobj_particlelist;
	while(e)
	{
		f = f + e.part_mass;
		v = v + e.origin*e.part_mass;
		e = e.physobj_next;
	}
	v = v*(1/f);
	v = v-obj.physobj_p1.origin;
	obj.relative_org_z = up*v;
	obj.relative_org_y = left*v;
	obj.relative_org_x = forward*v;
	// self pos relative to first particle
	v = org-obj.physobj_p1.origin;
	obj.base_pose_z = up*v;
	obj.base_pose_y = left*v;
	obj.base_pose_x = forward*v;

	// LadyHavoc: Calculate the matrix of the first three particles
	// this matrix is what the 3 particles produced in the editor, and we need
	// to exactly undo this matrix when generating the ingame orientations
	org1 = obj.physobj_p1.relative_org;
	org2 = obj.physobj_p2.relative_org;
	org3 = obj.physobj_p3.relative_org;

	obj.relative_forward = normalize(org2-org1);
	obj.relative_left = normalize(org3-org1);
	obj.relative_up = normalize(crossproduct(obj.relative_forward, obj.relative_left));
	obj.relative_left = normalize(crossproduct(obj.relative_forward, obj.relative_up));

	return obj;
}

entity Phys_MakeIntoPhysicsObject(entity obj, vector org, vector forward, vector left, vector up, vector toss, float randvel)
{
	entity e;
	vector v;

	physobj_spawning = obj;
	obj.classname = "physics_object";
	obj.solid = SOLID_TRIGGER;

	e = obj.physobj_particlelist;
	while(e)
	{
		v = org + up*e.relative_org_z + left*e.relative_org_y + forward*e.relative_org_x;
		Phys_InitParticle(v, e, physobj_spawning);
		setvelocity(e, toss + randomvec()*randvel);
		e = e.physobj_next;
	}
	GenerateTetrahedrons(obj);
	e = obj.physobj_hitmodel;
	while(e)
	{
		v = org + up*e.relative_org_z + left*e.relative_org_y + forward*e.relative_org_x;
		Phys_InitHitmodel(v, e, physobj_spawning);
		e = e.physobj_next;
	}
	e = obj.physobj_staticlist;
	while(e)
	{
		v = org + up*e.relative_org_z + left*e.relative_org_y + forward*e.relative_org_x;
		Phys_InitStatic(v, e, physobj_spawning);
		e = e.physobj_next;
	}
	
	return Phys_InitPhysicsObject(physobj_spawning, org, forward, left, up);
}

#endif
