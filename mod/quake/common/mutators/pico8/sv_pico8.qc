#include "pico8.qh"

#ifdef SVQC
#include "../../weapons/all.qh"
#include "../../../server/weapons/selection.qh"

NET_HANDLE(gameboy_lower, bool)
{
	if (STAT(GAMEBOY_ACTIVE, sender))
	{
		STAT(GAMEBOY_ACTIVE, sender) = false;
		sender.gb_raise_cooldown = time + 0.45;
		sender.gb_btn2_held = true;
		.entity weaponentity = weaponentities[0];
		ATTACK_FINISHED(sender, weaponentity) = max(ATTACK_FINISHED(sender, weaponentity), time + 0.45);
	}
	return true;
}

void Gameboy_ForceLower(entity player)
{
	if (!player) return;
	if (STAT(GAMEBOY_ACTIVE, player))
	{
		STAT(GAMEBOY_ACTIVE, player) = false;
		player.gb_raise_cooldown = time + 0.25;
	}
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, WeaponSwitch)
{
	entity player = M_ARGV(0, entity);
	entity newwep = M_ARGV(2, entity);
	if (newwep != WEP_GAMEBOY)
		Gameboy_ForceLower(player);
	return false;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, PlayerPreThink)
{
	entity player = M_ARGV(0, entity);
	if (!STAT(GAMEBOY_ACTIVE, player))
		return false;

	.entity weaponentity = weaponentities[0];
	entity wepent = player.(weaponentity);
	if (player.health <= 0 || IS_OBSERVER(player) || !wepent || wepent.m_weapon != WEP_GAMEBOY || intermission_running)
		Gameboy_ForceLower(player);
	return false;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, PutClientInServer)
{
	entity player = M_ARGV(0, entity);
	Gameboy_ForceLower(player);
	return false;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, ClientDisconnect)
{
	entity player = M_ARGV(0, entity);
	Gameboy_ForceLower(player);
	return false;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, SV_ParseClientCommand)
{
	entity player = M_ARGV(0, entity);
	string cmd_name = M_ARGV(1, string);

	if (cmd_name == "gameboy")
	{
		if (!IS_PLAYER(player) || player.health <= 0)
			return true;
		if (!Inventory_have(WEP_GAMEBOY, player, ITEM_OWNED))
		{
			Inventory_add(WEP_GAMEBOY, player, ITEM_OWNED);
			Inventory_update(player);
		}
		.entity weaponentity = weaponentities[0];
		W_SwitchWeapon_Force(player, WEP_GAMEBOY, weaponentity);
		return true;
	}
	if (cmd_name == "gameboy_lower")
	{
		Gameboy_ForceLower(player);
		return true;
	}
	return false;
}
#endif
