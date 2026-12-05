#include "phys_object.qh"

#include "func_vehicle.qh"

#ifdef SVQC

void TeleportPhysObject(entity obj, vector org, vector rot, float keep_velocity)
{
	makevectors(rot);
	vector forward = v_forward;
	vector left = -v_right;
	vector up = v_up;

	obj.physobj_flags &= ~PHFLAGS_RESTING;

	entity e = obj.physobj_particlelist;
	while(e)
	{
		vector v = org + up*e.relative_org_z + left*e.relative_org_y + forward*e.relative_org_x;
		e.physobj_flags &= ~PHFLAGS_RESTING;

		setorigin(e, v);
		e.destorigin = e.pushorigin = e.oldorigin = e.origin;
		//if(!keep_velocity) // FIXME: need to figure out how to make this relative to orientation
			setvelocity(e, '0 0 0');

		e = e.physobj_next;
	}
}

// teleport testing stuff
/*
void() lethink =
{
	entity car = find(world, classname, "physics_object");
	TeleportPhysObject(car, this.origin, this.angles, TRUE);
}

void() physobj_teleporter =
{
	this.think = lethink;
	this.nextthink = time + 5;
}
*/

void StartPhysObject(entity this)
{
	vector com = '0 0 0';
	entity e = NULL;

	setthink(this, Phys_ObjectThink);
	this.nextthink = time + 0.2; // needs more leeway than a normal think tick otherwise there be errors for some reason when spawning from map entity
	this.solid = SOLID_TRIGGER;

	makevectors(this.angles);
	matrix_forward = v_forward;
	matrix_left = -v_right;
	matrix_up = v_up;
	if(this.phys_particle_target && this.phys_particle_target != "")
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

			Phys_InitParticle(e.origin, e, this);
			setvelocity(e, randomvec()*1000);
			com += e.relative_org * e.part_mass;

			e = find(e, targetname, this.phys_particle_target);
		}
	}
	GenerateTetrahedrons(this);
	GenerateSticksFromTetrahedrons(this);
	if(this.phys_hitmodel_target && this.phys_hitmodel_target != "")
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

			Phys_InitHitmodel(e.origin, e, this);

			e = find(e, targetname, this.phys_hitmodel_target);
		}
	}
	if(this.phys_static_target && this.phys_static_target != "")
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

			Phys_InitStatic(e.origin, e, this);

			e = find(e, targetname, this.phys_static_target);
		}
	}

	this.physobj_impactevent = func_null;
	Phys_InitPhysicsObject(this, this.origin, matrix_forward, matrix_left, matrix_up);
}

void Phys_HideTemplateParts(entity e)
{
	while(e)
	{
		e.modelindex = 0;
		e = e.physobj_next;
	}
}

void Phys_MakeTemplate(entity tmpl)
{
	Phys_HideTemplateParts(tmpl.physobj_particlelist);
	Phys_HideTemplateParts(tmpl.physobj_hitmodel);
	Phys_HideTemplateParts(tmpl.physobj_staticlist);
	tmpl.solid = SOLID_NOT;
	tmpl.classname = "physics_template";
}

void Phys_CopyPart(entity from, entity to)
{
	to.classname = from.classname;
	to.netname = from.netname;
	to.model = from.model;
	to.skin = from.skin;
	to.frame = from.frame;
	to.effects = from.effects;
	to.solid = from.solid;
	to.th_pain = from.th_pain;
	to.relative_org = from.relative_org;
	to.base_pose = from.base_pose;
	to.relative_forward = from.relative_forward;
	to.relative_left = from.relative_left;
	to.relative_up = from.relative_up;
	to.relative_size = from.relative_size;
	to.physobj_flags = from.physobj_flags;
	to.part_mass = from.part_mass;
	to.physobj_stepup = from.physobj_stepup;
	to.physobj_spring_length = from.physobj_spring_length;
	to.physobj_spring_force = from.physobj_spring_force;
	to.physobj_friction_ground = from.physobj_friction_ground;
	to.physobj_friction_water = from.physobj_friction_water;
	to.physobj_friction_air = from.physobj_friction_air;
	to.physobj_bounce = from.physobj_bounce;
	to.physobj_buoyancy = from.physobj_buoyancy;
}

entity Phys_CloneParts(entity e, entity obj)
{
	entity first = NULL;
	entity last = NULL;
	while(e)
	{
		entity part = spawn();
		set_movetype(part, MOVETYPE_NONE);
		Phys_CopyPart(e, part);
		part.owner = obj;
		if(last)
			last.physobj_next = part;
		else
			first = part;
		last = part;
		e = e.physobj_next;
	}
	return first;
};

entity Phys_SpawnFromTemplate(entity tmpl, vector org, vector ang)
{
	entity obj = spawn();
	set_movetype(obj, MOVETYPE_NONE);
	obj.netname = tmpl.netname;
	obj.spawnflags = tmpl.spawnflags;
	obj.spawnflags &= ~PHYS_TEMPLATE;
	obj.physobj_flags = tmpl.physobj_flags;
	obj.physobj_mass = tmpl.physobj_mass;
	obj.lip = tmpl.lip;
	obj.max_forward_speed = tmpl.max_forward_speed;
	obj.max_reverse_speed = tmpl.max_reverse_speed;
	obj.max_roll_speed = tmpl.max_roll_speed;
	obj.accelerate_forward = tmpl.accelerate_forward;
	obj.accelerate_reverse = tmpl.accelerate_reverse;
	obj.accelerate_roll = tmpl.accelerate_roll;
	obj.max_turn = tmpl.max_turn;
	obj.turn_speed = tmpl.turn_speed;
	obj.autolevel_force = tmpl.autolevel_force;
	obj.autolevel_maxangle = tmpl.autolevel_maxangle;
	//obj.chase_settings = tmpl.chase_settings;
	obj.physobj_friction_logic_mult = tmpl.physobj_friction_logic_mult;
	obj.physobj_friction_braking_mult = tmpl.physobj_friction_braking_mult;

	obj.physobj_particlelist = Phys_CloneParts(tmpl.physobj_particlelist, obj);
	obj.physobj_hitmodel = Phys_CloneParts(tmpl.physobj_hitmodel, obj);
	obj.physobj_staticlist = Phys_CloneParts(tmpl.physobj_staticlist, obj);

	obj.angles = ang;
	setorigin(obj, org);
	makevectors(ang);
	Phys_MakeIntoPhysicsObject(obj, org, v_forward, -v_right, v_up, '0 0 1', 0);
	if(obj.physobj_flags & PHFLAGS_VEHICLE)
	{
		obj.physobj_impactevent = PushAndDamageTarget;
		Car_InitVehicle(obj);
	}
	else
		obj.physobj_impactevent = func_null;
	return obj;
}

spawnfunc(phys_object)
{
	precache_model("progs/null.spr");

	setthink(this, StartFuncVehicle);
	this.nextthink = time;
}

#endif
