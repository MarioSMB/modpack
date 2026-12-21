#include "phys_math.qh"

float sign(float f)
{
	return (0 < f) - (f < 0);
}

float anglemod180(float a)
{
	return a - 360*floor((a + 180) / 360);
}

float MoveTowards(float current, float targetang, float maxDelta)
{
	if(fabs(targetang - current) <= maxDelta)
        return targetang;
    return current + sign(targetang - current) * maxDelta;
}

float MoveTowardsAngle(float current, float target, float maxDelta)
{
	float deltaAngle = anglemod180(target - current);
	if (-maxDelta < deltaAngle && deltaAngle < maxDelta)
		return target;
	target = current + deltaAngle;
	return MoveTowards(current, target, maxDelta);
}

float invlerp(float a, float b, float v)
{
	return (v-a)/(b-a);
}

float remap(float v, float ilow, float ihigh, float olow, float ohigh)
{
	float t = invlerp(ilow, ihigh, v);
	return lerpfloat(olow, ohigh, t);
}

// courtesy of bmFbr
// high precision atan2
float atan2_smooth(float y, float x)
{
    float b = 0.596227;

    // Extract the sign bits
    float ux_s  =  x < 0 ? -1 : 1;
    float uy_s  =  y < 0 ? -1 : 1;

    // Determine the quadrant offset
    float q;
    if (ux_s > 0 && uy_s > 0) q = 0;
    else if (ux_s < 0 && uy_s > 0) q = 1;
    else if (ux_s < 0 && uy_s < 0) q = 2;
    else q = 3;

    // Calculate the arctangent in the first quadrant
    float bxy_a = fabs( b * x * y );
    float num = bxy_a + y * y;
    // x and y both 0 (fv_AngleBetweenVectors given a zero vector, as fv_Car_AutoLevel does when a car's forward is
    // straight up or not set yet) divided 0 by 0: the NaN that wrecked cars in TX and Devastator League (2026-12-04)
    float den = x * x + bxy_a + num;
    if (den == 0) return 0;
    float atan_1q =  num / den;

    // Translate it to the proper quadrant
    float uatan_2q = ux_s < 0 ? 1 - atan_1q : atan_1q;
    if (q >= 2) uatan_2q = 1 - uatan_2q;
    return (q + uatan_2q) * 90;
}

// from maths.qc in Copper, thanks Lunaran
// fixed divide by 0
vector SinCos_Trick(float num) { return vec3(sin(num * DEG2RAD), cos(num * DEG2RAD), 0); }
