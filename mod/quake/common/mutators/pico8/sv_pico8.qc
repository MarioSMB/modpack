#include "pico8.qh"

#ifdef SVQC
#include "../../weapons/all.qh"
#include "../../../server/weapons/selection.qh"

void Gameboy_ForceLower(entity player)
{
	if (!player) return;
	if (STAT(GAMEBOY_ACTIVE, player))
	{
		STAT(GAMEBOY_ACTIVE, player) = false;
		player.gb_raise_cooldown = time + 0.45;
		player.gb_btn2_held = true;
		if (IS_OBSERVER(player))
		{
			player.flags &= ~FL_SPAWNING;
			player.spectate_delay = max(player.spectate_delay, time + 0.5);
			player.rejoin_delay = max(player.rejoin_delay, time + 0.5);
		}
		else
		{
			.entity weaponentity = weaponentities[0];
			ATTACK_FINISHED(player, weaponentity) = max(ATTACK_FINISHED(player, weaponentity), time + 0.45);
		}
	}
}

NET_HANDLE(gameboy_lower, bool)
{
	Gameboy_ForceLower(sender);
	return true;
}

MUTATOR_HOOKFUNCTION(pico8_gameboy, ObserverThink)
{
	entity obs = M_ARGV(0, entity);
	if (STAT(GAMEBOY_ACTIVE, obs))
	{
		// Suppress Space-to-rejoin and fire-to-cycle-camera while spectator is playing PICO-8
		obs.flags &= ~FL_SPAWNING;
		obs.flags |= FL_JUMPRELEASED;
		return true;
	}
	return false;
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

	if (intermission_running)
	{
		Gameboy_ForceLower(player);
		return false;
	}
	if (IS_OBSERVER(player))
		return false; // Spectators can play Game Boy cleanly without disturbing active players

	.entity weaponentity = weaponentities[0];
	entity wepent = player.(weaponentity);
	if (player.health <= 0 || !wepent || wepent.m_weapon != WEP_GAMEBOY)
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
		if (intermission_running)
			return true;
		if (IS_OBSERVER(player))
		{
			if (STAT(GAMEBOY_ACTIVE, player))
				Gameboy_ForceLower(player);
			else
			{
				STAT(GAMEBOY_ACTIVE, player) = true;
				player.gb_raise_cooldown = time + 0.35;
				player.gb_btn2_held = true;
				player.flags &= ~FL_SPAWNING;
				sprint(player, "Game Boy opened (spectator mode). Press P for Corner PiP, Alt-Fire/ESC for Menu, F7/gameboy to close.\n");
			}
			return true;
		}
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
	if (cmd_name == "gameboy_spec_next")
	{
		if (!IS_OBSERVER(player))
			return true;
		entity cur = ((player.clientcamera == player) ? NULL : player.clientcamera);
		entity ent = find(cur, classname, STR_PLAYER);
		if (!ent) ent = find(ent, classname, STR_PLAYER);
		if (ent)
		{
			player.clientcamera = ent;
			centerprint(player, strcat("Spectating ", ent.netname));
		}
		return true;
	}
	if (cmd_name == "gameboy_spec_free")
	{
		if (!IS_OBSERVER(player))
			return true;
		player.clientcamera = player;
		centerprint(player, "Free-fly observer");
		return true;
	}
	return false;
}
#endif
