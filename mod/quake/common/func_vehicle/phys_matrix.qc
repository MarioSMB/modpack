#include "phys_matrix.qh"

#include "phys_defs.qh"
#include "phys_math.qh"

vector crossproduct(vector a, vector b)
{
#if 1
	return cross(a, b);
#else
	vector v;
	v_x = a_y * b_z - a_z * b_y;
	v_y = a_z * b_x - a_x * b_z;
	v_z = a_x * b_y - a_y * b_x;
	return v;
#endif
}

#ifdef SVQC
// Rodriguez vector aka Axis angle rotation, thanks LadyHavoc
void Matrix_RotateByAxisAngle(vector axis, float angle)
{
	vector forward;
	vector left;
	vector up;
	float c, s, mc;
	vector rforward;
	vector rleft;
	vector rup;

	forward = matrix_forward;
	left = matrix_left;
	up = matrix_up;

	//angle = angle * DEG2RAD;

	axis = normalize(axis);
	vector sincos_angle = SinCos_Trick(angle);
	c = sincos_angle.y;
	mc = 1 - c;
	s = sincos_angle.x;

	rforward_x = axis_x * axis_x + c * (1 - axis_x * axis_x);
	rforward_y = axis_x * axis_y * mc - axis_z * s;
	rforward_z = axis_z * axis_x * mc + axis_y * s;
	rleft_x = axis_x * axis_y * mc + axis_z * s;
	rleft_y = axis_y * axis_y + c * (1 - axis_y * axis_y);
	rleft_z = axis_y * axis_z * mc - axis_x * s;
	rup_x = axis_z * axis_x * mc - axis_y * s;
	rup_y = axis_y * axis_z * mc + axis_x * s;
	rup_z = axis_z * axis_z + c * (1 - axis_z * axis_z);

	matrix_forward_x = rforward_x * forward_x + rleft_x * forward_y + rup_x * forward_z;
	matrix_forward_y = rforward_y * forward_x + rleft_y * forward_y + rup_y * forward_z;
	matrix_forward_z = rforward_z * forward_x + rleft_z * forward_y + rup_z * forward_z;
	matrix_left_x = rforward_x * left_x + rleft_x * left_y + rup_x * left_z;
	matrix_left_y = rforward_y * left_x + rleft_y * left_y + rup_y * left_z;
	matrix_left_z = rforward_z * left_x + rleft_z * left_y + rup_z * left_z;
	matrix_up_x = rforward_x * up_x + rleft_x * up_y + rup_x * up_z;
	matrix_up_y = rforward_y * up_x + rleft_y * up_y + rup_y * up_z;
	matrix_up_z = rforward_z * up_x + rleft_z * up_y + rup_z * up_z;

	/*
	// swapped multiply order
	matrix_forward_x = forward_x * rforward_x + left_x * rforward_y + up_x * rforward_z;
	matrix_forward_y = forward_y * rforward_x + left_y * rforward_y + up_y * rforward_z;
	matrix_forward_z = forward_z * rforward_x + left_z * rforward_y + up_z * rforward_z;
	matrix_left_x = forward_x * rleft_x + left_x * rleft_y + up_x * rleft_z;
	matrix_left_y = forward_y * rleft_x + left_y * rleft_y + up_y * rleft_z;
	matrix_left_z = forward_z * rleft_x + left_z * rleft_y + up_z * rleft_z;
	matrix_up_x = forward_x * rup_x + left_x * rup_y + up_x * rup_z;
	matrix_up_y = forward_y * rup_x + left_y * rup_y + up_y * rup_z;
	matrix_up_z = forward_z * rup_x + left_z * rup_y + up_z * rup_z;
	*/
}

void Matrix_TransposeMatrix()
{
	vector oldforward, oldleft, oldup;
	vector newforward, newleft, newup;
	oldforward = matrix_forward;
	oldleft = matrix_left;
	oldup = matrix_up;
	newforward_x = oldforward_x;
	newforward_y = oldleft_x;
	newforward_z = oldup_x;
	newleft_x = oldforward_y;
	newleft_y = oldleft_y;
	newleft_z = oldup_y;
	newup_x = oldforward_z;
	newup_y = oldleft_z;
	newup_z = oldup_z;
	matrix_forward = newforward;
	matrix_left = newleft;
	matrix_up = newup;
}

void Matrix_Multiply(vector m1forward, vector m1left, vector m1up, vector m2forward, vector m2left, vector m2up)
{
	matrix_forward = m1forward_x * m2forward + m1forward_y * m2left + m1forward_z * m2up;
	matrix_left    = m1left_x    * m2forward + m1left_y    * m2left + m1left_z    * m2up;
	matrix_up      = m1up_x      * m2forward + m1up_y      * m2left + m1up_z      * m2up;
}

vector Matrix_MultiplyPoint(vector v)
{
	vector result;
	result_x = matrix_forward_x * v_x + matrix_forward_y * v_y + matrix_forward_z * v_z;
	result_y = matrix_left_x    * v_x + matrix_left_y    * v_y + matrix_left_z    * v_z;
	result_z = matrix_up_x      * v_x + matrix_up_y      * v_y + matrix_up_z      * v_z;
	return result;
}

void Matrix_Adjugate()
{
	vector adjugate_forward, adjugate_left, adjugate_up;

	adjugate_forward.x =	matrix_left.y*matrix_up.z		- matrix_up.y*matrix_left.z;
	adjugate_forward.y =	matrix_up.y*matrix_forward.z	- matrix_forward.y*matrix_up.z;
	adjugate_forward.z =	matrix_forward.y*matrix_left.z	- matrix_left.y*matrix_forward.z;

	adjugate_left.x =		matrix_left.z*matrix_up.x		- matrix_up.z*matrix_left.x;
	adjugate_left.y =		matrix_up.z*matrix_forward.x	- matrix_forward.z*matrix_up.x;
	adjugate_left.z =		matrix_forward.z*matrix_left.x	- matrix_left.z*matrix_forward.x;

	adjugate_up.x =			matrix_left.x*matrix_up.y		- matrix_up.x*matrix_left.y;
	adjugate_up.y =			matrix_up.x*matrix_forward.y	- matrix_forward.x*matrix_up.y;
	adjugate_up.z =			matrix_forward.x*matrix_left.y	- matrix_left.x*matrix_forward.y;

	matrix_forward = adjugate_forward;
	matrix_left = adjugate_left;
	matrix_up = adjugate_up;
}

float Matrix_Determinant()
{
	float det = 0;
	
	det = det + (matrix_forward.x * (matrix_left.y * matrix_up.z - matrix_left.z * matrix_up.y));
	det = det + (matrix_forward.y * (matrix_left.z * matrix_up.x - matrix_left.x * matrix_up.z));
	det = det + (matrix_forward.z * (matrix_left.x * matrix_up.y - matrix_left.y * matrix_up.x));
	return det;
}

void Matrix_Inverse()
{
	float determinant = Matrix_Determinant();
	Matrix_Adjugate();
	matrix_forward /= determinant;
	matrix_left /= determinant;
	matrix_up /= determinant;
}

void Matrix_CalculateObjectMatrix(entity obj)
{
	vector org1, org2, org3;
	vector tpart_forward, tpart_left, tpart_up;

	org1 = obj.physobj_p1.origin;
	org2 = obj.physobj_p2.origin;
	org3 = obj.physobj_p3.origin;
	tpart_forward = normalize(org2-org1);
	tpart_left = normalize(org3-org1);
	tpart_up = normalize(crossproduct(tpart_forward, tpart_left));
	tpart_left = normalize(crossproduct(tpart_forward, tpart_up));

	// LadyHavoc:
	// transform the current particle matrix by transposed basepose particle
	// matrix, which undoes any strangeness in the particle matrix, which
	// makes it face straight forward (as it did when it was loaded)
	// this makes the object face the same as in the editor

	matrix_forward = obj.relative_forward_x * tpart_forward + obj.relative_left_x * tpart_left + obj.relative_up_x * tpart_up;
	matrix_left    = obj.relative_forward_y * tpart_forward + obj.relative_left_y * tpart_left + obj.relative_up_y * tpart_up;
	matrix_up      = obj.relative_forward_z * tpart_forward + obj.relative_left_z * tpart_left + obj.relative_up_z * tpart_up;
}

// every orientation has two euler representations (ignoring multiples of 360)
// 'x y z' == '(180-x) (y+180) (z+180)', for example '53 0 0' == '127 180 180'
// vectoangles2 always returns the one with pitch in -90 <-> 90, so a spinning
// wheel jumps between the two forms whenever its pitch passes +-90 degrees
// the engine interpolates each component separately, so a jump shows up as a
// flip between ticks
// this picks the representation that is closest to the previous angles (with
// per-component wrapping, like the engine does), so interpolation always
// takes the shortest path
vector AnglesNearestPrev(vector ang, vector prev)
{
	vector alt, d1, d2;

	alt.x = 180 - ang.x;
	alt.y = ang.y + 180;
	alt.z = ang.z + 180;

	d1.x = anglemod180(ang.x - prev.x);
	d1.y = anglemod180(ang.y - prev.y);
	d1.z = anglemod180(ang.z - prev.z);

	d2.x = anglemod180(alt.x - prev.x);
	d2.y = anglemod180(alt.y - prev.y);
	d2.z = anglemod180(alt.z - prev.z);

	if(fabs(d2.x) + fabs(d2.y) + fabs(d2.z) < fabs(d1.x) + fabs(d1.y) + fabs(d1.z))
		ang = alt;

	ang.x = anglemod180(ang.x);
	ang.y = anglemod180(ang.y);
	ang.z = anglemod180(ang.z);
	return ang;
}

float AngleBetweenVectors(vector a, vector b, vector axis)
{
	float d, m;

	a = normalize(a); // TODO: mby simply require normalized?
	b = normalize(b); // TODO: mby simply require normalized?

	d = a * b;
	m = vlen(axis);

	return atan2_smooth(m, d);
}

vector RotateVectorAxisAngle(vector v, vector axis, float angle)
{
	float c, s;
	vector sc;

	axis = normalize(axis); // TODO: mby simply require normalized?

	sc = SinCos_Trick(angle);
	s = sc.x;
	c = sc.y;

	return v * c + crossproduct(axis, v) * s + axis * (axis * v) * (1 - c);
}
#endif
