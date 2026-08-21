#include "phys_object.qh"

#include "func_vehicle.qh"

#ifdef SVQC

void TeleportPhysObject(entity obj, vector org, vector rot, float keep_velocity)
{
	entity e;
	vector v, forward, left, up;

	makevectors(rot);
	forward = v_forward;
	left = -v_right;
	up = v_up;

	obj.physobj_flags &= ~PHFLAGS_RESTING;

	e = obj.physobj_particlelist;
	while(e)
	{
		v = org + up*e.relative_org_z + left*e.relative_org_y + forward*e.relative_org_x;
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

spawnfunc(phys_object)
{
	precache_model("progs/null.spr");

	setthink(this, StartFuncVehicle);
	this.nextthink = time;
}

#endif
