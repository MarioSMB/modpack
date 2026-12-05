#include "mime.qh"

#ifdef SVQC
void BallTouch(entity this, entity toucher)
{
	if(toucher == this.owner)
		return;		// don't explode on owner
	if(toucher.takedamage == DAMAGE_AIM && Damage_ValidTarget(toucher, this.owner))
		T_Damage(toucher, this, this.owner, 30, this.projectiledeathtype);

	if(this.attack_finished < time)
		_sound(this, CH_WEAPON_SINGLE, "player_mime/bounce.wav", 0.7, ATTN_NORM);	// bounce sound
	this.attack_finished = time + 0.1;
	
	if(toucher)
		UpdateCSQCProjectile(this);
}

void Mime_ThrowBall(entity this)
{
	.entity weaponentity = weaponentities[0]; // TODO?
	entity missile = new(ball);
	missile.flags = FL_PROJECTILE;
	missile.owner = this;
	set_movetype(missile, MOVETYPE_BOUNCE);
	missile.solid = SOLID_BBOX;
	missile.projectiledeathtype = DEATH_MIMEBALL.m_id;
	missile.clipgroup = this.clipgroup;
	missile.bouncefactor = 1;
	missile.bouncestop = 0.1;
// set missile speed	

	makevectors(this.v_angle);

	if(autocvar_sv_allow_customplayermodels_silent != "" && PlayerInList(this, autocvar_sv_allow_customplayermodels_silent))
	{
		if(this.v_angle_x)
			missile.velocity = v_forward*700 + v_up * 200 + crandom()*v_right*120 + crandom()*v_up*120;
		else
		{
			missile.velocity = qc_aim(this, 10000);
			missile.velocity = missile.velocity * 700 + randomvec() * 300;
			missile.velocity_z = 500;
		}
	}
	else
	{
		if(this.v_angle_x)
			missile.velocity = v_forward*700 + v_up * 200;
		else
		{
			missile.velocity = qc_aim(this, 700);
			missile.velocity = missile.velocity * 700;
			missile.velocity_z += 200;
		}
	}
		

	missile.avelocity = '300 300 300';

	missile.angles = vectoangles(missile.velocity);

	settouch(missile, BallTouch);
	
// set missile duration
	missile.scale = 0.75; // TODO: resize model!
	//vector mycolor;
	//mycolor.x = max(0.25, random() * 5);
	//mycolor.y = max(0.25, random() * 5);
	//mycolor.z = max(0.25, random() * 5);
	//missile.colormod = mycolor;
	missile.nextthink = time + 7;
	setthink(missile, SUB_Remove);

	setsize(missile, '0 0 0', '0 0 0');		
	setorigin(missile, W_Shotorg(this, weaponentity));

	IL_PUSH(g_projectiles, missile);

	CSQCProjectile(missile, true, PROJECTILE_MIME_BALL, true);
}

METHOD(Mime, m_activate, void(Champions this, entity actor))
{
	player_sound(actor, CH_VOICE, SND_Mime_Start, ATTN_NORM);
}

METHOD(Mime, m_playerthink, void(Champions this, entity actor))
{
	if(PHYS_INPUT_BUTTON_CROUCH(actor) && QCC_CanCastAbility(actor))
	{
		sound(actor, CH_WEAPON_B, SND_Mime_Shoot, 1, ATTN_NORM);
		STAT(QCC_ABILITYTIME, actor) = time + 0.7;
		Mime_ThrowBall(actor);
	}
}

METHOD(Mime, m_cannon_launch, void(Champions this, entity actor, entity cannon))
{
	player_sound(actor, CH_PLAYER_SINGLE, SND_Mime_Death2, ATTN_NORM);
	actor.cannon_fired = true;
}

METHOD(Mime, m_cannon_land, bool(Champions this, entity actor))
{
	if(!actor.cannon_fired)
		return false;
	stopsound(actor, CH_PLAYER_SINGLE);
	actor.cannon_fired = false;
	return false;
}

METHOD(Mime, m_condition, bool(Champions this, entity actor))
{
	if(autocvar_sv_allow_customplayermodels_mime == "")
		return true;
	return !PlayerInList(actor, autocvar_sv_allow_customplayermodels_mime);
}
#endif

#ifdef CSQC
METHOD(Mime, m_drawface, bool(Champions this, vector pos, vector icon_size))
{
	string pic = "gfx/quake/mime_face";
	//Sbar_DrawPic('112 0 0', pic);
	drawpic_aspect(pos, pic, icon_size, '1 1 1', autocvar_sbar_alpha_fg, DRAWFLAG_NORMAL);
	return true;
}
#endif
