#include "selection.qh"

#include "weaponsystem.qh"

bool client_hasweapon(entity this, Weapon wpn, .entity weaponentity, float andammo, bool complain)
{
	float f = 0;

	if (time < this.hasweapon_complain_spam)
		complain = 0;

	if (autocvar_g_weaponswitch_debug == 2 && weaponslot(weaponentity) > 0 && !(wpn.spawnflags & WEP_FLAG_DUALWIELD) && !Inventory_have(wpn, this, ITEM_DUALWIELD))
		return false; // no complaints needed

	if (complain)
		this.hasweapon_complain_spam = time + 0.2;

	if (wpn == WEP_Null)
	{
		if (complain)
			sprint(this, "Invalid weapon\n");
		return false;
	}
	if (Inventory_have(wpn, this, ITEM_OWNED))
	{
		if (andammo)
		{
			f = wpn.wr_checkammo1(wpn, this, weaponentity);
			if (!f)
			{
				return false;
			}
		}
		return true;
	}
	return false;
}

float W_GetCycleWeapon(entity this, string weaponorder, float dir, float imp, float complain, float skipmissing, .entity weaponentity)
{
	if(!IS_PLAYER(this))
		return 0;
	// We cannot tokenize in this function, as GiveItems calls this
	// function. Thus we must use car/cdr.
	float weaponwant, first_valid, prev_valid, switchtonext, switchtolast;
	switchtonext = switchtolast = 0;
	first_valid = prev_valid = 0;
	float weaponcur;
	entity wep;

	weaponcur = this.(weaponentity).m_weapon.m_id;

	if(dir == 0)
		switchtonext = 1;

	int c = 0;

	string rest = weaponorder;
	while(rest != "")
	{
		weaponwant = stof(car(rest)); rest = cdr(rest);
		wep = REGISTRY_GET(Weapons, weaponwant);
		if(imp >= 0)
		if(wep.impulse != imp)
			continue;

		bool have_other = false;
		FOREACH(Weapons, it != WEP_Null, {
			if(i != weaponwant)
			if(it.impulse == imp || imp < 0)
			if(Inventory_have(it, this, ITEM_OWNED))
				have_other = true;
		});

		// skip weapons we don't own that aren't normal and aren't in the map
		if(have_other && !Inventory_have(wep, this, ITEM_OWNED))
			continue;

		++c;

		if(!skipmissing || client_hasweapon(this, wep, weaponentity, true, false))
		{
			if(switchtonext)
				return weaponwant;
			if(!first_valid)
				first_valid = weaponwant;
			if(weaponwant == weaponcur)
			{
				if(dir >= 0)
					switchtonext = 1;
				else if(prev_valid)
					return prev_valid;
				else
					switchtolast = 1;
			}
			prev_valid = weaponwant;
		}
	}
	if(first_valid)
	{
		if(switchtolast)
			return prev_valid;
		else
			return first_valid;
	}
	return 0;
}

void W_SwitchWeapon_Force(entity this, Weapon wep, .entity weaponentity)
{
	TC(Weapon, wep);
	entity w_ent = this.(weaponentity);
	Weapon oldwep = w_ent.m_weapon;
	w_ent.cnt = w_ent.m_weapon.m_id;
	w_ent.m_weapon = wep;
	w_ent.m_frame = 0;
	this.parry_time = 0; // TODO: allow weapons to tell when they've been swapped away from
	W_SetCurrentAmmo(this);
	w_ready(w_ent);
	MUTATOR_CALLHOOK(WeaponSwitch, this, oldwep, wep);

	// hack to prevent offhand weapons from continuing to fire
	// TODO: remove this hack when proper switching is implemented
	if(autocvar_g_weaponswitch_debug != 2 || weaponslot(weaponentity) != 0)
		return;

	for(int slot = 1; slot < MAX_WEAPONSLOTS; ++slot)
	{
		.entity wepent = weaponentities[slot];
		entity wep_e = this.(wepent);
		if(this.m_champion && this.m_champion.m_offhand && this.m_champion.m_offhand != WEP_Null && !(w_ent.m_weapon.spawnflags & WEP_FLAG_TWOHANDED))
			continue; // let offhand handle itself in this case
		wep_e.cnt = wep_e.m_weapon.m_id;
		wep_e.m_frame = 0;
		wep_e.m_weapon = w_ent.m_weapon;

		if((wep_e.m_weapon.spawnflags & WEP_FLAG_NODUAL) || (!(wep_e.m_weapon.spawnflags & WEP_FLAG_DUALWIELD) && !Inventory_have(w_ent.m_weapon, this, ITEM_DUALWIELD)))
		{
			wep_e.m_weapon = WEP_Null;
			wep_e.weaponname = "";
		}
		w_ready(wep_e);
	}
}

// perform weapon to attack (weaponstate and attack_finished check is here)
void W_SwitchToOtherWeapon(entity this, .entity weaponentity)
{
	// hack to ensure it switches to an OTHER weapon (in case the other fire mode still has ammo, we want that anyway)
	Weapon ww;
	//WepSet set = WepSet_FromWeapon(this.(weaponentity).m_weapon);
	Weapon wep = this.(weaponentity).m_weapon;
	if (Inventory_have(wep, this, ITEM_OWNED))
	{
		// do it manually since we needn't trigger an update over this
		this.inventory.inv_items[wep.m_id] &= ~ITEM_OWNED;
		ww = w_getbestweapon(this, weaponentity);
		this.inventory.inv_items[wep.m_id] |= ITEM_OWNED;
	}
	else
	{
		ww = w_getbestweapon(this, weaponentity);
	}
	if (ww == WEP_Null) return;
	W_SwitchWeapon_Force(this, ww, weaponentity);
}

bool W_SwitchWeapon(entity this, Weapon w, .entity weaponentity)
{
	if(!IS_PLAYER(this))
		return false;
	if(this.clockwork)
		return false;
	if(STAT(TD_BUILDMODE, this))
		return false;
	if(this.m_transform && this.m_transform.qcc_noselect)
		return false; // TODO
	if(this.m_champion && this.m_champion.qcc_noweaponswap)
		return false;
	if(StatusEffects_active(STATUSEFFECT_Berserk, this))
		return false; // fisticuffs
	if(this.(weaponentity).m_weapon != w)
	{
		if(client_hasweapon(this, w, weaponentity, true, true))
		{
			W_SwitchWeapon_Force(this, w, weaponentity);
			return true;
		}
		else
		{
			return false;
		}
	}

	return true;
}

void W_SwitchWeapon_TryOthers(entity this, Weapon w, .entity weaponentity)
{
	if(!W_SwitchWeapon(this, w, weaponentity) && this.cvar_cl_weapon_switch_fallback_to_impulse)
		W_NextWeaponOnImpulse(this, w.impulse, weaponentity);
}

void W_CycleWeapon(entity this, string weaponorder, float dir, .entity weaponentity)
{
	float w;
	w = W_GetCycleWeapon(this, weaponorder, dir, -1, 1, true, weaponentity);
	if(w > 0)
		W_SwitchWeapon(this, REGISTRY_GET(Weapons, w), weaponentity);
}

void W_NextWeaponOnImpulse(entity this, float imp, .entity weaponentity)
{
	float w;
	w = W_GetCycleWeapon(this, this.cvar_cl_weaponpriority, +1, imp, 1, (this.cvar_cl_weaponimpulsemode == 0), weaponentity);
	if(w > 0)
		W_SwitchWeapon(this, REGISTRY_GET(Weapons, w), weaponentity);
}

// next weapon
void W_NextWeapon(entity this, int list, .entity weaponentity)
{
	if(list == 0)
		W_CycleWeapon(this, weaponorder_byid, -1, weaponentity);
	else if(list == 1)
		W_CycleWeapon(this, this.weaponorder_byimpulse, -1, weaponentity);
	else if(list == 2)
		W_CycleWeapon(this, this.cvar_cl_weaponpriority, -1, weaponentity);
}

// prev weapon
void W_PreviousWeapon(entity this, float list, .entity weaponentity)
{
	if(list == 0)
		W_CycleWeapon(this, weaponorder_byid, +1, weaponentity);
	else if(list == 1)
		W_CycleWeapon(this, this.weaponorder_byimpulse, +1, weaponentity);
	else if(list == 2)
		W_CycleWeapon(this, this.cvar_cl_weaponpriority, +1, weaponentity);
}

// previously used if exists and has ammo, (second) best otherwise
void W_LastWeapon(entity this, .entity weaponentity)
{
	if(this.m_champion && this.m_champion.qcc_noweaponswap)
		return;

	Weapon wep = REGISTRY_GET(Weapons, this.(weaponentity).cnt);
	if (client_hasweapon(this, wep, weaponentity, true, false))
		W_SwitchWeapon(this, wep, weaponentity);
	else
		W_SwitchToOtherWeapon(this, weaponentity);
}

// fix switchweapon (needed when spectating is disabled, as PutClientInServer comes too early)
// not needed with quake
#if 0
REPLICATE_APPLYCHANGE("cl_quake_weaponpriority",
	if(this.weaponentity && this.weaponentity.m_weapon != WEP_Null)
		this.weaponentity.m_weapon = w_getbestweapon(this);
);
#endif
