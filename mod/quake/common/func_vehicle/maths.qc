#include "maths.qh"

#include "phys_matrix.qh"

float lerpfloat(float a, float b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;
	return(b * mix + a * ( 1 - mix ) );
}

float vlensqr(vector v)
{
	return v_x * v_x + v_y * v_y + v_z * v_z;
}

vector SinCos(float num)
{
	vector vf = v_forward;
	vector vu = v_up;
	vector vr = v_right;

	makevectors('0 1 0' * num);
	vector result; // technically SinCosTan
	result.x = v_forward.y;
	result.y = v_forward.x;
	result.z = v_forward.x / v_forward.y;
	
	v_forward = vf;
	v_up = vu;
	v_right = vr;
	
	return result;
}

#ifndef SVQC
vector lerpVector(vector a, vector b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;
	return (b * mix + a * ( 1 - mix ) );
}
#endif

// for a relaxing lerp: hermite lerp.
float lerpHermite(float a, float b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;
	
	float h01 = mix * mix;
	h01 *= 3 - 2 * mix;
	
	return (b * h01 + a * ( 1 - h01 ) );
}

vector lerpVectorHermite(vector a, vector b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;

	float h01 = mix * mix;
	h01 *= 3 - 2 * mix;
	
	return (b * h01 + a * ( 1 - h01 ) );
}

// even more smooth:
#if 0
float lerpCosine(float a, float b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;

	float cmx = (1 - cos(mix * 180)) / 2;
	
	return (b * cmx + a * ( 1 - cmx ) );
}
#endif

vector lerpVectorCosine(vector a, vector b, float mix)
{
	if(mix <= 0) return a;
	if(mix >= 1) return b;

	float cmx = (1 - cos(mix * 180)) / 2;
	
	return (b * cmx + a * ( 1 - cmx ) );
}


// rotates B around A
vector rotateVectorAround(vector b, vector a, float r)
{
	vector tempcross = crossproduct(a, b);
	float tempdot = (a * b);
	
	vector temp = SinCos(r);
	float tempsin = temp_x;
	float tempcos = temp_y;
	
	return b*tempcos + tempcross*tempsin + a*tempdot*(1-tempcos);
}
/*
float() crandom =
{
	return 2*(random() - 0.5);
}
*/
#ifndef SVQC
vector vabs(vector v)
{
	v.x = fabs(v.x);
	v.y = fabs(v.y);
	v.z = fabs(v.z);
	return v;
}

vector vec_scale(vector a, vector b)
{
	vector output;
	output.x = a.x * b.x;
	output.y = a.y * b.y;
	output.z = a.z * b.z;
	return output;
}
#endif
float cycle(float a, float limit)
{
	a += 1;
	if(a >= limit)
		return 0;
	return a;
}

// ================================

