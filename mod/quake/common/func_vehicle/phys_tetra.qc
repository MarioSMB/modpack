#include "phys_tetra.qh"

#include "phys_exec.qh"

#ifdef SVQC

vector maxvec(vector v1, vector v2)
{
	vector rv;
	rv.x = max(v1.x, v2.x);
	rv.y = max(v1.y, v2.y);
	rv.z = max(v1.z, v2.z);
	return rv;
}

vector minvec(vector v1, vector v2)
{
	vector rv;
	rv.x = min(v1.x, v2.x);
	rv.y = min(v1.y, v2.y);
	rv.z = min(v1.z, v2.z);
	return rv;
}

float GetTetraVolumeSextupled(entity tetra, bool islocal)
{
	vector a, b, c, d;
	entity p1, p2, p3, p4;

	p1 = tetra.physobj_p1;
	p2 = tetra.physobj_p2;
	p3 = tetra.physobj_p3;
	p4 = tetra.physobj_p4;

	if(islocal)
	{
		a = p1.relative_org;
		b = p2.relative_org;
		c = p3.relative_org;
		d = p4.relative_org;
	}
	else
	{
		a = p1.origin;
		b = p2.origin;
		c = p3.origin;
		d = p4.origin;
	}

	vector d0 = b - a;
    vector d1 = c - a;
    vector d2 = d - a;

    return crossproduct(d1, d2) * d0;
}

entity Tetrahedron_Circumcenter(entity a, entity b, entity c, entity d)
{
	float EPSILON = 0.0001;

	// Use coordinates relative to point 'a' of the tetrahedron.
	vector ba = b.relative_org - a.relative_org;
	vector ca = c.relative_org - a.relative_org;
	vector da = d.relative_org - a.relative_org;

	// Cross products of these edges.
	vector cross_bc = crossproduct(ba, ca);
	float tripleproduct = (da) * (cross_bc);
	if(fabs(tripleproduct) < EPSILON)
	{
		/*
		dprint("detected coplanar:\n");
		dprint(vtos(a.relative_org));
		dprint("\n");
		dprint(vtos(b.relative_org));
		dprint("\n");
		dprint(vtos(c.relative_org));
		dprint("\n");
		dprint(vtos(d.relative_org));
		dprint(" - end\n");
		*/
		return NULL;
	}
	vector cross_cd = crossproduct(ca, da);
	vector cross_db = crossproduct(da, ba);

	// Squares of lengths of the edges incident to 'a'.
	float len_ba = vlensqr(ba);
	float len_ca = vlensqr(ca);
	float len_da = vlensqr(da);

	// Calculate the denominator of the formula.
	float cross_dot = (ba * cross_cd);
	float denominator = (cross_dot) ? 0.5 / cross_dot : 0;

	// Calculate offset (from 'a') of circumcenter.
	vector circ;
	circ_x = (len_ba * cross_cd.x + len_ca * cross_db.x + len_da * cross_bc.x) * denominator;
	circ_y = (len_ba * cross_cd.y + len_ca * cross_db.y + len_da * cross_bc.y) * denominator;
	circ_z = (len_ba * cross_cd.z + len_ca * cross_db.z + len_da * cross_bc.z) * denominator;
	
	entity tetra = spawn();
	set_movetype(tetra, MOVETYPE_NONE);
	tetra.classname = "tetra";
	tetra.physobj_p1 = a;
	tetra.physobj_p2 = b;
	tetra.physobj_p3 = c;
	tetra.physobj_p4 = d;
	tetra.phys_center = circ + a.relative_org;
	tetra.phys_radius = vlen(circ);
	tetra.phys_volume = GetTetraVolumeSextupled(tetra, true);
	return tetra;
}

entity SuperTetra(entity obj)
{
	vector vmin, vmax;

	vmin_x = vmin_y = vmin_z = 9999999999;
	vmax_x = vmax_y = vmax_z = -9999999999;

	entity e = obj.physobj_particlelist;
	while(e)
	{
		vmin = minvec(vmin, e.relative_org);
		vmax = maxvec(vmax, e.relative_org);
		e = e.physobj_next;
	}

	makevectors(obj.angles);
	matrix_forward = v_forward;
	matrix_left = -v_right;
	matrix_up = v_up;

	vector d = vmax - vmin;
	vector mid = (vmax + vmin) * 0.5;
	float dmax = max(d.x, max(d.y, d.z));
	float dscale = 50;

	vector p1;
	p1.x = mid.x - dmax * dscale;
	p1.y = mid.y - dmax;
	p1.z = mid.z - dmax;

	vector p2;
	p2.x = mid.x + dmax * dscale;
	p2.y = mid.y - dmax;
	p2.z = mid.z - dmax;

	vector p3;
	p3.x = mid.x;
	p3.y = mid.y + dmax * dscale;
	p3.z = mid.z - dmax;

	vector p4;
	p4.x = mid.x;
	p4.y = mid.y;
	p4.z = mid.z + dmax * dscale;

	entity support_p1 = spawn();
	set_movetype(support_p1, MOVETYPE_NONE);
	support_p1.classname = "support_particle";
	support_p1.relative_org = p1;

	entity support_p2 = spawn();
	set_movetype(support_p2, MOVETYPE_NONE);
	support_p2.classname = "support_particle";
	support_p2.relative_org = p2;

	entity support_p3 = spawn();
	set_movetype(support_p3, MOVETYPE_NONE);
	support_p3.classname = "support_particle";
	support_p3.relative_org = p3;

	entity support_p4 = spawn();
	set_movetype(support_p4, MOVETYPE_NONE);
	support_p4.classname = "support_particle";
	support_p4.relative_org = p4;
	
	return Tetrahedron_Circumcenter(support_p1, support_p2, support_p3, support_p4);
}

void UpdateSupportTriangles(entity tetra, entity sup)
{
	entity tri0,tri1,tri2,tri3;
	tri0 = sup;
	tri1 = tri0.physobj_next;
	tri2 = tri1.physobj_next;
	tri3 = tri2.physobj_next;

	tri0.physobj_p1 = tetra.physobj_p1;
	tri0.physobj_p2 = tetra.physobj_p2;
	tri0.physobj_p3 = tetra.physobj_p3;

	tri1.physobj_p1 = tetra.physobj_p1;
	tri1.physobj_p2 = tetra.physobj_p3;
	tri1.physobj_p3 = tetra.physobj_p4;

	tri2.physobj_p1 = tetra.physobj_p1;
	tri2.physobj_p2 = tetra.physobj_p4;
	tri2.physobj_p3 = tetra.physobj_p2;

	tri3.physobj_p1 = tetra.physobj_p2;
	tri3.physobj_p2 = tetra.physobj_p4;
	tri3.physobj_p3 = tetra.physobj_p3;
}

bool ContainsTriangle(entity tetra, entity tri)
{
	float sharedVerts = 0;
	if(tetra.physobj_p1 == tri.physobj_p1 || tetra.physobj_p2 == tri.physobj_p1 || tetra.physobj_p3 == tri.physobj_p1 || tetra.physobj_p4 == tri.physobj_p1)
		sharedVerts++;
	if(tetra.physobj_p1 == tri.physobj_p2 || tetra.physobj_p2 == tri.physobj_p2 || tetra.physobj_p3 == tri.physobj_p2 || tetra.physobj_p4 == tri.physobj_p2)
		sharedVerts++;
	if(tetra.physobj_p1 == tri.physobj_p3 || tetra.physobj_p2 == tri.physobj_p3 || tetra.physobj_p3 == tri.physobj_p3 || tetra.physobj_p4 == tri.physobj_p3)
		sharedVerts++;
	return sharedVerts == 3;
}

bool SharesVertex(entity tetra1, entity tetra2)
{
	if(tetra1.physobj_p1 == tetra2.physobj_p1 || tetra1.physobj_p2 == tetra2.physobj_p1 || tetra1.physobj_p3 == tetra2.physobj_p1 || tetra1.physobj_p4 == tetra2.physobj_p1)
		return true;
	if(tetra1.physobj_p1 == tetra2.physobj_p2 || tetra1.physobj_p2 == tetra2.physobj_p2 || tetra1.physobj_p3 == tetra2.physobj_p2 || tetra1.physobj_p4 == tetra2.physobj_p2)
		return true;
	if(tetra1.physobj_p1 == tetra2.physobj_p3 || tetra1.physobj_p2 == tetra2.physobj_p3 || tetra1.physobj_p3 == tetra2.physobj_p3 || tetra1.physobj_p4 == tetra2.physobj_p3)
		return true;
	if(tetra1.physobj_p1 == tetra2.physobj_p4 || tetra1.physobj_p2 == tetra2.physobj_p4 || tetra1.physobj_p3 == tetra2.physobj_p4 || tetra1.physobj_p4 == tetra2.physobj_p4)
		return true;
	return false;
}

entity AddEntityToSupportList(entity list_pointer, string name)
{
	if(!list_pointer.physobj_next)
	{
		entity l_next = spawn();
		set_movetype(l_next, MOVETYPE_NONE);
		l_next.classname = name;
		list_pointer.physobj_next = l_next;
	}
	return list_pointer.physobj_next;
}

void GenerateTetrasForParticle(entity obj, entity e, entity bad_tetra_list, entity volume_list, entity support_triangles, entity super_tetra)
{
	entity bad_tetra_pointer;
	entity volume_pointer;
	entity tetra;
	float i, j;

	float EPSILON = 0.001;

		float badtetras = 0;
		bad_tetra_pointer = bad_tetra_list;
		// find all tetras whose circumcenter overlap the new point we are adding
		tetra = obj.physobj_tetralist;
		while(tetra)
		{
			if(vdist(e.relative_org - tetra.phys_center, <, tetra.phys_radius - EPSILON))
			{
				bad_tetra_pointer.enemy = tetra;

				badtetras++;
				bad_tetra_pointer = AddEntityToSupportList(bad_tetra_pointer, "bad_tetra");
			}
			tetra = tetra.physobj_next;
		}

		// create a volume inside the hull of tetrahedrons
		float volume_size = 0;
		volume_pointer = volume_list;
		bad_tetra_pointer = bad_tetra_list;
		for(i = 0; i < badtetras; i++)
		{
			UpdateSupportTriangles(bad_tetra_pointer.enemy, support_triangles);

			entity tri = support_triangles;
			while(tri)
			{
				float rejectTriangle = false;
				tetra = bad_tetra_list;
				for (j = 0; j < badtetras; j++)
				{
					if(i != j)
					if(ContainsTriangle(tetra.enemy, tri))
					{
						rejectTriangle = true;
						break;
					}
					tetra = tetra.physobj_next;
				}
				if(!rejectTriangle)
				{
					volume_pointer.physobj_p1 = tri.physobj_p1;
					volume_pointer.physobj_p2 = tri.physobj_p2;
					volume_pointer.physobj_p3 = tri.physobj_p3;

					volume_size++;
					volume_pointer = AddEntityToSupportList(volume_pointer, "volume_triangle");
				}
				tri = tri.physobj_next;
			}
			bad_tetra_pointer = bad_tetra_pointer.physobj_next;
		}

		// remove all the tetras overlapping the new volume
		bad_tetra_pointer = bad_tetra_list;
		for (i = 0; i < badtetras; i++)
		{
			entity bad = bad_tetra_pointer.enemy;
			if(obj.physobj_tetralist == bad)
				obj.physobj_tetralist = bad.physobj_next;
			else {
				tetra = obj.physobj_tetralist;
				while(tetra)
				{
					if(tetra.physobj_next == bad)
					{
						tetra.physobj_next = bad.physobj_next;
						break;
					}
					tetra = tetra.physobj_next;
				}
			}
			if(bad != super_tetra)
			{
				delete(bad);
				bad_tetra_pointer.enemy = NULL;
			}

			bad_tetra_pointer = bad_tetra_pointer.physobj_next;
		}

		// create new tetras inside the volume
		volume_pointer = volume_list;
		for (i = 0; i < volume_size; i++)
		{
			tetra = Tetrahedron_Circumcenter(e, volume_pointer.physobj_p1, volume_pointer.physobj_p2, volume_pointer.physobj_p3);
			if(tetra)
			{
				tetra.physobj_next = obj.physobj_tetralist;
				obj.physobj_tetralist = tetra;
			}
			volume_pointer = volume_pointer.physobj_next;
		}
}

void CleanUpOuterTetrasAndSupports(entity obj)
{
	entity e, t, temp, tetra;
	// remove the outer tetrahedrons sharing verts with the supertetra, leaving only the convex hull of the object left
	tetra = obj.physobj_tetralist;
	while(tetra)
	{
		temp = tetra.physobj_next;

		if(SharesVertex(obj.super_tetra_save, tetra))
		{
			if(obj.physobj_tetralist == tetra)
				obj.physobj_tetralist = tetra.physobj_next;
			else
			{
				t = obj.physobj_tetralist;
				while(t)
				{
					if(t.physobj_next == tetra)
					{
						t.physobj_next = tetra.physobj_next;
						break;
					}
					t = t.physobj_next;
				}
			}
			delete(tetra);
		}
		/*
		else if(cvar("developer") != 0) {
			vector center = tetra.physobj_p1.relative_org + tetra.physobj_p2.relative_org + tetra.physobj_p3.relative_org + tetra.physobj_p4.relative_org;
			center /= 4;
			setorigin(tetra, obj.origin + center);
			setmodel(tetra, "progs/debug/point.spr");
		}
		*/
		tetra = temp;
	}
	delete(obj.super_tetra_save.physobj_p1);
	delete(obj.super_tetra_save.physobj_p2);
	delete(obj.super_tetra_save.physobj_p3);
	delete(obj.super_tetra_save.physobj_p4);
	delete(obj.super_tetra_save);
	e = obj.bad_tetra_start;
	while(e)
	{
		setthink(e, SUB_Remove);
		e.nextthink = time;
		e = e.physobj_next;
	}
	e = obj.volume_start;
	while(e)
	{
		setthink(e, SUB_Remove);
		e.nextthink = time;
		e = e.physobj_next;
	}
	e = obj.support_tris_start;
	while(e)
	{
		setthink(e, SUB_Remove);
		e.nextthink = time;
		e = e.physobj_next;
	}
}

void ThinkGenerateTetras(entity this)
{
	entity e = this.physobj_next;
	if(e)
	{
		GenerateTetrasForParticle(this, e, this.bad_tetra_start, this.volume_start, this.support_tris_start, this.super_tetra_save);
		this.physobj_next = e.physobj_next;
		this.nextthink = time;
		return;
	}
	CleanUpOuterTetrasAndSupports(this);
	GenerateSticksFromTetrahedrons(this);
}

void GenerateTetrahedrons(entity obj)
{
	// support entities
	obj.bad_tetra_start = spawn();
	set_movetype(obj.bad_tetra_start, MOVETYPE_NONE);
	obj.bad_tetra_start.classname = "bad_tetra";

	obj.volume_start = spawn();
	set_movetype(obj.volume_start, MOVETYPE_NONE);
	obj.volume_start.classname = "volume_triangle";

	obj.support_tris_start = spawn();
	set_movetype(obj.support_tris_start, MOVETYPE_NONE);
	obj.support_tris_start.classname = "support_triangle";
	obj.support_tris_start.physobj_next = spawn();
	set_movetype(obj.support_tris_start.physobj_next, MOVETYPE_NONE);
	obj.support_tris_start.physobj_next.classname = "support_triangle";
	obj.support_tris_start.physobj_next.physobj_next = spawn();
	set_movetype(obj.support_tris_start.physobj_next.physobj_next, MOVETYPE_NONE);
	obj.support_tris_start.physobj_next.physobj_next.classname = "support_triangle";
	obj.support_tris_start.physobj_next.physobj_next.physobj_next = spawn();
	set_movetype(obj.support_tris_start.physobj_next.physobj_next.physobj_next, MOVETYPE_NONE);
	obj.support_tris_start.physobj_next.physobj_next.physobj_next.classname = "support_triangle";

	// start the tetras list with the supertetra
	obj.physobj_tetralist = obj.super_tetra_save = SuperTetra(obj);
	obj.super_tetra_save.classname = "supertetra";


#ifdef QUICKSPAWN
	entity e = obj.physobj_particlelist;
	while (e) {
		GenerateTetrasForParticle(obj, e, obj.bad_tetra_start, obj.volume_start, obj.support_tris_start, obj.super_tetra_save);
		e = e.physobj_next;
	}
	CleanUpOuterTetrasAndSupports(obj);
	GenerateSticksFromTetrahedrons(obj);
	setthink(obj, Phys_ObjectThink);
	obj.nextthink = time + 0.2;
#else
	setthink(obj, ThinkGenerateTetras);
	obj.nextthink = time + random();
	obj.physobj_next = obj.physobj_particlelist;
#endif
}

bool CheckIfStickExists(entity p1, entity p2, entity sticklist)
{
	entity e = sticklist;
	while(e)
	{
		if(e.physobj_p1 == p1 && e.physobj_p2 == p2)
			return true;
		if(e.physobj_p2 == p1 && e.physobj_p1 == p2)
			return true;
		e = e.physobj_next;
	}
	return false;
}

entity AddStick(entity p1, entity p2, entity obj)
{
	entity e = spawn();
	set_movetype(e, MOVETYPE_NONE);
	e.classname = "stick";
	e.owner = obj;

	e.physobj_next = obj.physobj_sticklist;
	obj.physobj_sticklist = e;

	e.physobj_p1 = p1;
	e.physobj_p2 = p2;
	e.stick_preferredlength = vlen(p2.relative_org - p1.relative_org);
	return e;
};

void GenerateSticksForTetra(entity tetra, entity obj)
{
	entity p1 = tetra.physobj_p1;
	entity p2 = tetra.physobj_p2;
	entity p3 = tetra.physobj_p3;
	entity p4 = tetra.physobj_p4;
	if(!CheckIfStickExists(p1, p2, obj.physobj_sticklist))
		AddStick(p1, p2, obj);
	if(!CheckIfStickExists(p2, p3, obj.physobj_sticklist))
		AddStick(p2, p3, obj);
	if(!CheckIfStickExists(p3, p1, obj.physobj_sticklist))
		AddStick(p3, p1, obj);
	if(!CheckIfStickExists(p4, p1, obj.physobj_sticklist))
		AddStick(p4, p1, obj);
	if(!CheckIfStickExists(p4, p2, obj.physobj_sticklist))
		AddStick(p4, p2, obj);
	if(!CheckIfStickExists(p4, p3, obj.physobj_sticklist))
		AddStick(p4, p3, obj);
}

void ThinkGenerateSticks(entity this)
{
	entity e = this.physobj_next;
	if(e)
	{
		GenerateSticksForTetra(e, this);
		this.physobj_next = e.physobj_next;
		this.nextthink = time;
		return;
	}
	setthink(this, Phys_ObjectThink);
	this.nextthink = time;
}

void GenerateSticksFromTetrahedrons(entity obj)
{
#ifdef QUICKSPAWN
	entity e = obj.physobj_tetralist;
	while(e)
	{
		GenerateSticksForTetra(e, obj);
		e = e.physobj_next;
	}
#else
	setthink(obj, ThinkGenerateSticks);
	obj.nextthink = time;
	obj.physobj_next = obj.physobj_tetralist;
#endif
}

#endif
