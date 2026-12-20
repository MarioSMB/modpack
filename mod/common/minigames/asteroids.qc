#include "asteroids.qh"
REGISTER_MINIGAME(asteroids, _("Asteroids"));

// minigame flags
const int ASTEROIDS_STATUS_WAIT = 0x0010; // waiting for players to join
const int ASTEROIDS_STATUS_PLAY = 0x0020; // playing
const int ASTEROIDS_STATUS_LOST = 0x0040; // game over

const int ASTEROIDS_UFO_SMALL    = BIT(1); // (asteroids_ufo) false = large (200 pts), true = small (1000 pts)
const int ASTEROIDS_TYPE_ROCK    = BIT(2); // piece is a rock
const int ASTEROIDS_TYPE_UFO     = BIT(3); // piece is a UFO
const int ASTEROIDS_TYPE_BULLET  = BIT(4); // piece is a bullet

// send flags
// (minigame_player) sent when reporting scores
const int ASTEROIDS_SF_PLAYERSCORE = MINIG_SF_CUSTOM;

// fields
const int ASTEROIDS_MAX_PLAYERS = 4;
const int ASTEROIDS_SPECTATOR_TEAM = 255; // must be above max teams and equal to or below 255
.int    asteroids_score;                    // (minigame_player) number of goals
.entity asteroids_ships[ASTEROIDS_MAX_PLAYERS];// (minigame) ships
.float  asteroids_ship_speed_accel;       // (asteroids_ship) configured ship speed
.float  asteroids_ship_speed_max;         // (asteroids_ship) configured ship speed
.float  asteroids_ship_speed_turn;        // (asteroids_ship) configured ship speed
.float  asteroids_ship_drag;              // (asteroids_ship) configured ship speed
.float  asteroids_angle;                  // (asteroids_ship/asteroids_rock) current angle
.float  asteroids_invincibility;          // (asteroids_ship) invulnerability grace period
.int    asteroids_lives;                  // (minigame_player) lives remaining
.vector asteroids_size;                   // (asteroids_ship,asteroids_ufo,asteroids_rock,asteroids_bullet) overall size of the entity

.float asteroids_fire_cooldown;
.float asteroids_bullet_expire;

.int asteroids_rock_size;                 // (asteroids_rock) size tier (small, medium, large)
.float asteroids_spin;
.int asteroids_wave;                      // (minigame) current wave of asteroids
.int asteroids_rock_count;                // (minigame) remaining rocks in the wave

#ifdef SVQC
.float asteroids_ufo_fire_time;  // (asteroids_ufo) next shot timestamp
.float asteroids_ufo_turn_time;  // (asteroids_ufo) next vertical course-change timestamp
#endif

#ifdef CSQC
.vector asteroids_server_pos;
.vector asteroids_server_vel;
.vector asteroids_visual_pos; // drawn location

.float asteroids_server_angle;
.float asteroids_visual_angle;

.vector asteroids_pred_vel; // predicted velocity (storage purposes)
.float asteroids_pred_cooldown;

.float asteroids_server_cooldown; // predicted cooldown timer

.vector asteroids_net_pos;
.vector asteroids_net_velocity;
.float asteroids_net_angle;
#endif

vector asteroids_wrap_pos(vector pos)
{
	if(pos.x < 0) pos.x += 1; else if(pos.x >= 1) pos.x -= 1;
	if(pos.y < 0) pos.y += 1; else if(pos.y >= 1) pos.y -= 1;
	return pos;
}

float asteroids_angle_deg(float a)
{
	return a - 360 * floor(a / 360);
}

// Moves the ship
void asteroids_ship_move(entity ship, vector move, float dt)
{
	float turn = 0;
	float deadzone = 10;
	if(move.y < -deadzone) turn -= 1;
	if(move.y > deadzone) turn += 1;
	ship.asteroids_angle = asteroids_angle_deg(ship.asteroids_angle + turn * ship.asteroids_ship_speed_turn * dt);

	if(move.x > deadzone)
	{
		float rad = ship.asteroids_angle * DEG2RAD;
		vector dir = '1 0 0' * cos(rad) + '0 1 0' * sin(rad);
		ship.velocity += dir * (ship.asteroids_ship_speed_accel * dt);
	}

	ship.velocity *= max(0, 1.0 - ship.asteroids_ship_drag * dt);
	if(vdist(ship.velocity, >, ship.asteroids_ship_speed_max))
		ship.velocity = normalize(ship.velocity) * ship.asteroids_ship_speed_max;

	ship.origin = asteroids_wrap_pos(ship.origin + ship.velocity * dt);

	minigame_server_sendflags(ship, MINIG_SF_UPDATE);
}

#ifdef SVQC

float autocvar_sv_minigames_asteroids_ship_size = 0.075;
float autocvar_sv_minigames_asteroids_ship_speed_accel = 0.65;
float autocvar_sv_minigames_asteroids_ship_speed_max = 0.75;
float autocvar_sv_minigames_asteroids_ship_speed_turn = 240;
float autocvar_sv_minigames_asteroids_ship_drag = 0.4;

float autocvar_sv_minigames_asteroids_bullet_speed = 1.25;
float autocvar_sv_minigames_asteroids_bullet_radius = 0.024;
float autocvar_sv_minigames_asteroids_bullet_lifetime = 0.85;
float autocvar_sv_minigames_asteroids_fire_rate = 0.22;

float autocvar_sv_minigames_asteroids_rock_radius_large = 0.13;
float autocvar_sv_minigames_asteroids_rock_radius_medium = 0.080;
float autocvar_sv_minigames_asteroids_rock_radius_small = 0.044;

float autocvar_sv_minigames_asteroids_rock_speed_base = 0.14;
float autocvar_sv_minigames_asteroids_rock_speed_wave = 0.02;
int autocvar_sv_minigames_asteroids_rock_initial_count = 4;

int autocvar_sv_minigames_asteroids_lives = 3;
int autocvar_sv_minigames_asteroids_extralife_score = 10000;
int autocvar_sv_minigames_asteroids_extralife_cap = 5;
float autocvar_sv_minigames_asteroids_respawn_delay = 1.5;
float autocvar_sv_minigames_asteroids_grace_time = 1.5;

float autocvar_sv_minigames_asteroids_ufo_spawn_delay = 18.0;
float autocvar_sv_minigames_asteroids_ufo_radius_large = 0.11;
float autocvar_sv_minigames_asteroids_ufo_radius_small = 0.064;
float autocvar_sv_minigames_asteroids_ufo_speed_large = 0.22;
float autocvar_sv_minigames_asteroids_ufo_speed_small = 0.34;
float autocvar_sv_minigames_asteroids_ufo_fire_rate = 1.35;
int autocvar_sv_minigames_asteroids_ufo_small_score = 10000;

void asteroids_rock_hit(entity minigame, entity rock, entity bullet);

void asteroids_schedule_ufo(entity minigame, float delay);
void asteroids_kill_ship(entity minigame, int player_idx);
void asteroids_ufo_hit(entity minigame, entity ufo, entity bullet);

// Add the score to the given team in the minigame
void asteroids_add_score(entity minigame, entity player, int delta)
{
	if ( !minigame )
		return;

	if ( player )
	{
		int oldscore = player.asteroids_score;
		int newscore = oldscore + delta;

		player.asteroids_score = newscore;
		
		int step = autocvar_sv_minigames_asteroids_extralife_score;
		if(step > 0 && delta > 0 && newscore > 0)
		{
			int old_tier = max(0, oldscore) / step;
			int new_tier = newscore / step;

			if(new_tier > old_tier)
			{
				int gained = new_tier - old_tier;
				if(autocvar_sv_minigames_asteroids_extralife_cap > 0)
					player.asteroids_lives = min(autocvar_sv_minigames_asteroids_extralife_cap, player.asteroids_lives + gained);
				else
					player.asteroids_lives += gained;
			}
		}

		minigame_server_sendflags(player,ASTEROIDS_SF_PLAYERSCORE);
	}
}

void asteroids_set_box(entity e, vector sz)
{
	e.asteroids_size = sz;
	e.m_mins = vec2(-sz.x * 0.5, -sz.y * 0.5);
	e.m_maxs = vec2(sz.x * 0.5, sz.y * 0.5);
}

bool asteroids_boxes_overlap(entity a, entity b)
{
	float dx = a.origin.x - b.origin.x;
	float dy = a.origin.y - b.origin.y;

	dx -= rint(dx);
	dy -= rint(dy);

	bool overlapx = (dx + a.m_maxs.x >= b.m_mins.x) && (dx + a.m_mins.x <= b.m_maxs.x);
	bool overlapy = (dy + a.m_maxs.y >= b.m_mins.y) && (dy + a.m_mins.y <= b.m_maxs.y);

	return (overlapx && overlapy);
}

// Moves the bullet forward until it hits a target or expires
void asteroids_bullet_think(entity this)
{
	if(time >= this.asteroids_bullet_expire)
	{
		strfree(this.netname);
		delete(this);
		return;
	}

	this.nextthink = time;

	this.origin = asteroids_wrap_pos(this.origin + this.velocity * PHYS_INPUT_FRAMETIME);
	minigame_server_sendflags(this, MINIG_SF_UPDATE);

	entity minigame = this.owner;
	entity collided = NULL;
	FOREACH_ENTITY_ENT_ORDERED(owner, minigame,
	{
		if(this.team == 0)
		{
			if(it.classname != "pong_paddle")
				continue;
		}
		else if(!(it.minigame_flags & ASTEROIDS_TYPE_ROCK) && !(it.minigame_flags & ASTEROIDS_TYPE_UFO))
			continue;

		if(asteroids_boxes_overlap(this, it))
		{
			// returning inside a loop like this can cause issues
			collided = it;
			break;
		}
	});

	if(collided)
	{
		if(collided.minigame_flags & ASTEROIDS_TYPE_ROCK)
			asteroids_rock_hit(minigame, collided, this);
		else if(collided.classname == "pong_paddle")
			asteroids_kill_ship(minigame, collided.team - 1);
		else if(collided.minigame_flags & ASTEROIDS_TYPE_UFO)
			asteroids_ufo_hit(minigame, collided, this);
		strfree(this.netname);
		delete(this);
		return;
	}
}

// Launches a bullet from the player's ship
void asteroids_fire_bullet(entity minigame, entity ship)
{
	entity bullet = msle_spawn(minigame, new(minigame_board_piece));
	bullet.minigame_flags = ASTEROIDS_TYPE_BULLET;
	bullet.team = ship.team;
	bullet.realowner = ship.realowner;
	asteroids_set_box(bullet, vec2(autocvar_sv_minigames_asteroids_bullet_radius, autocvar_sv_minigames_asteroids_bullet_radius));

	float rad = ship.asteroids_angle * DEG2RAD;
	vector dir = '1 0 0' * cos(rad) + '0 1 0' * sin(rad);

	bullet.origin = ship.origin;
	bullet.velocity = dir * autocvar_sv_minigames_asteroids_bullet_speed + ship.velocity * 0.35;

	// lag compensation
	if(ship.realowner)
	{
		float half_rtt = bound(0, CS(ship.realowner).ping * 0.0005, 0.12);
		bullet.origin = asteroids_wrap_pos(bullet.origin + bullet.velocity * half_rtt);
	}

	bullet.asteroids_bullet_expire = time + autocvar_sv_minigames_asteroids_bullet_lifetime;
	setthink(bullet, asteroids_bullet_think);
	bullet.nextthink = time;
}

vector asteroids_team_to_box_halfsize(int nteam, float length, float width)
{
	return vec2(width/2, length/2);
}

vector asteroids_random_position()
{
	// prevent ending up at the very edge
	float edge_min = 0.2;
	float edge_max = 0.8;
	return vec2(bound(edge_min, random(), edge_max), bound(edge_min, random(), edge_max));
}

// Spawns a asteroids ship
entity asteroids_ship_spawn(entity minigame, int pl_team, entity real_player)
{
	entity ship = msle_spawn(minigame,new(pong_paddle));
	ship.asteroids_angle = crandom() * 180;
	ship.origin = asteroids_random_position();
	ship.team = pl_team;
	float rad = autocvar_sv_minigames_asteroids_ship_size;
	asteroids_set_box(ship, vec2(rad * 0.65, rad * 0.65));
	ship.asteroids_size = vec2(rad, rad);
	ship.asteroids_ship_speed_turn = autocvar_sv_minigames_asteroids_ship_speed_turn;
	ship.asteroids_ship_speed_accel = autocvar_sv_minigames_asteroids_ship_speed_accel;
	ship.asteroids_ship_speed_max = autocvar_sv_minigames_asteroids_ship_speed_max;
	ship.asteroids_ship_drag = autocvar_sv_minigames_asteroids_ship_drag;
	ship.asteroids_invincibility = time + autocvar_sv_minigames_asteroids_grace_time;

	ship.realowner = real_player;

	minigame.asteroids_ships[pl_team-1] = ship;

	return ship;

}

void asteroids_spawn_wave(entity minigame);
entity asteroids_rock_spawn(entity minigame, vector spawn_pos, int tier, float speed_mult);

float asteroids_size_to_score(int tier)
{
	switch (tier)
	{
		case 3: return 20;
		case 2: return 50;
		default: return 100;
	}
}

void asteroids_ufo_hit(entity minigame, entity ufo, entity bullet)
{
	int points = (ufo.minigame_flags & ASTEROIDS_UFO_SMALL) ? 1000 : 200;
	asteroids_add_score(minigame, bullet.realowner.minigame_players, points);

	asteroids_schedule_ufo(minigame, autocvar_sv_minigames_asteroids_ufo_spawn_delay);

	strfree(ufo.netname);
	delete(ufo);
}

void asteroids_rock_hit(entity minigame, entity rock, entity bullet)
{
	float speed_boost = (rock.asteroids_rock_size == 3) ? 1.35 : 1.75;
	if(rock.asteroids_rock_size > 1)
	{
		for(int i = 0; i < 2; ++i)
		{
			vector jitter = vec2((random() - 0.5) * 0.02, (random() - 0.5) * 0.02);
			asteroids_rock_spawn(minigame, rock.origin + jitter, rock.asteroids_rock_size - 1, speed_boost);
		}
	}

	int points = asteroids_size_to_score(rock.asteroids_rock_size);
	asteroids_add_score(minigame, bullet.realowner.minigame_players, points);

	minigame.asteroids_rock_count -= 1;
	strfree(rock.netname);
	delete(rock);

	// next wave!
	if(minigame.asteroids_rock_count <= 0)
		asteroids_spawn_wave(minigame);
}

float asteroids_size_to_radius(int tier)
{
	switch (tier)
	{
		case 3: return autocvar_sv_minigames_asteroids_rock_radius_large;
		case 2: return autocvar_sv_minigames_asteroids_rock_radius_medium;
		default: return autocvar_sv_minigames_asteroids_rock_radius_small;
	}
}

void asteroids_respawn_player(entity this)
{
	entity minigame = this.owner;
	entity real_player = this.realowner;
	entity player = real_player.minigame_players;

	if(minigame && (minigame.minigame_flags & ASTEROIDS_STATUS_PLAY)
		&& player && player.owner == minigame
		&& player.team != ASTEROIDS_SPECTATOR_TEAM)
	{
		asteroids_ship_spawn(minigame, this.team, real_player);
	}

	delete(this);
}

void asteroids_schedule_respawn(entity minigame, int pl_team, entity player)
{
	// put the respawning of the player on a separate timer (no direct tick functions on minigames)
	entity timer = new_pure(asteroids_respawn_timer);
	timer.owner = minigame;
	timer.minigame_id = minigame.minigame_id;
	timer.descriptor = minigame.descriptor;
	setthink(timer, asteroids_respawn_player);
	timer.nextthink = time + autocvar_sv_minigames_asteroids_respawn_delay;
	timer.realowner = player;
	timer.team = pl_team;
}

void asteroids_check_gameover(entity minigame)
{
	bool have_alive = false;
	FOREACH_ENTITY_ENT_ORDERED(owner, minigame,
	{
		if(it.classname != "minigame_player" || it.team == ASTEROIDS_SPECTATOR_TEAM)
			continue;

		if(it.asteroids_lives > 0)
		{
			have_alive = true;
			break;
		}
	});

	if(!have_alive)
	{
		minigame.minigame_flags &= ~ASTEROIDS_STATUS_PLAY;
		minigame.minigame_flags |= ASTEROIDS_STATUS_LOST;
		minigame_server_sendflags(minigame,MINIG_SF_UPDATE);
	}
}

void asteroids_kill_ship(entity minigame, int player_idx)
{
	entity ship = minigame.asteroids_ships[player_idx];
	entity real_player = ship.realowner;
	entity player = real_player.minigame_players;

	if(player)
	{
		player.asteroids_lives -= 1;
		minigame_server_sendflags(player,ASTEROIDS_SF_PLAYERSCORE);

		if(player.asteroids_lives > 0)
			asteroids_schedule_respawn(minigame, player_idx + 1, real_player);
		else
			asteroids_check_gameover(minigame);
	}

	minigame.asteroids_ships[player_idx] = NULL;

	strfree(ship.netname);
	delete(ship);
}

void asteroids_rock_think(entity this)
{
	this.nextthink = time;

	// Drift and rotate with screen wrap-around
	this.origin = asteroids_wrap_pos(this.origin + this.velocity * PHYS_INPUT_FRAMETIME);
	this.asteroids_angle = asteroids_angle_deg(this.asteroids_angle + this.asteroids_spin * PHYS_INPUT_FRAMETIME);
	minigame_server_sendflags(this, MINIG_SF_UPDATE);

	// Check collision against player ships
	entity minigame = this.owner;
	for (int i = 0; i < ASTEROIDS_MAX_PLAYERS; ++i)
	{
		entity ship = minigame.asteroids_ships[i];
		if (!ship || time < ship.asteroids_invincibility)
			continue;

		if (asteroids_boxes_overlap(this, ship))
			asteroids_kill_ship(minigame, i);
	}
}

entity asteroids_rock_spawn(entity minigame, vector spawn_pos, int tier, float speed_mult)
{
	entity rock = msle_spawn(minigame, new(minigame_board_piece));
	rock.minigame_flags = ASTEROIDS_TYPE_ROCK;
	rock.asteroids_rock_size = tier;
	rock.origin = asteroids_wrap_pos(spawn_pos);
	rock.asteroids_angle = random() * 360;
	rock.asteroids_spin = (random() < 0.5 ? -1 : 1) * (30 + random() * 60);
	float rad = asteroids_size_to_radius(tier);
	asteroids_set_box(rock, vec2(rad, rad));

	float angle = random() * (2 * M_PI);
	float spd = (autocvar_sv_minigames_asteroids_rock_speed_base
			  + minigame.asteroids_wave * autocvar_sv_minigames_asteroids_rock_speed_wave) * speed_mult;
	rock.velocity = vec2(cos(angle) * spd, sin(angle) * spd);

	setthink(rock, asteroids_rock_think);
	rock.nextthink = time;

	minigame.asteroids_rock_count += 1;
	minigame_server_sendflags(rock, MINIG_SF_CREATE | MINIG_SF_UPDATE);
	return rock;
}

// avoid starting collisions with ships
vector asteroids_safe_rock_pos(entity minigame, float min_dist)
{
	vector pos = '0.1 0.1 0';
	for(int attempt = 0; attempt < 16; ++attempt)
	{
		pos = vec2(random(), random());
		bool safe = true;
		for(int i = 0; i < ASTEROIDS_MAX_PLAYERS; ++i)
		{
			entity ship = minigame.asteroids_ships[i];
			if(ship && vdist(ship.origin - pos, <, min_dist))
			{
				safe = false;
				break;
			}
		}
		if(safe)
			return pos;
	}
	return pos;
}

void asteroids_spawn_wave(entity minigame)
{
	minigame.asteroids_wave += 1;
	int count = autocvar_sv_minigames_asteroids_rock_initial_count + (minigame.asteroids_wave - 1);

	for(int i = 0; i < count; ++i)
	{
		vector pos = asteroids_safe_rock_pos(minigame, 0.25);
		asteroids_rock_spawn(minigame, pos, bound(1, ceil(random() * 3), 3), 1);
	}
}

entity asteroids_ufo_find_target(entity minigame, vector ufo_pos)
{
	entity best = NULL;
	float best_dist = 999;

	for (int i = 0; i < ASTEROIDS_MAX_PLAYERS; ++i)
	{
		entity ship = minigame.asteroids_ships[i];
		if (!ship || time < ship.asteroids_invincibility)
			continue;

		float d = vlen(ship.origin - ufo_pos);
		if (d < best_dist)
		{
			best_dist = d;
			best = ship;
		}
	}
	return best;
}

void asteroids_ufo_fire(entity minigame, entity ufo)
{
	float aim_angle = random() * (2 * M_PI);

	if(ufo.minigame_flags & ASTEROIDS_UFO_SMALL)
	{
		entity targ = asteroids_ufo_find_target(minigame, ufo.origin);
		if(targ)
		{
			vector delta = targ.origin - ufo.origin;
			// Account for toroidal wrap-around so the saucer aims across the shortest edge
			delta.x -= rint(delta.x);
			delta.y -= rint(delta.y);

			// Tighten aim spread as player score increases
			float spread = 0.35;
			entity mg_player = targ.realowner ? targ.realowner.minigame_players : NULL;
			if(mg_player)
			{
				float skill = bound(0, mg_player.asteroids_score / max(1, autocvar_sv_minigames_asteroids_ufo_small_score), 1);
				spread = 0.35 * (1.0 - skill * 0.8);
			}

			aim_angle = atan2(delta.y, delta.x) + crandom() * spread;
		}
	}

	vector dir = vec2(cos(aim_angle), sin(aim_angle));

	entity bullet = msle_spawn(minigame, new(minigame_board_piece));
	bullet.minigame_flags = ASTEROIDS_TYPE_BULLET;
	float rad = autocvar_sv_minigames_asteroids_bullet_radius;
	asteroids_set_box(bullet, vec2(rad, rad));
	bullet.team = 0; // Neutral/hostile team (damages players & splits rocks without awarding player score)
	bullet.origin = asteroids_wrap_pos(ufo.origin + dir * rad);
	bullet.velocity = dir * autocvar_sv_minigames_asteroids_bullet_speed * 0.5;
	bullet.asteroids_bullet_expire = time + autocvar_sv_minigames_asteroids_bullet_lifetime;

	setthink(bullet, asteroids_bullet_think);
	bullet.nextthink = time;
	minigame_server_sendflags(bullet, MINIG_SF_CREATE | MINIG_SF_UPDATE);
}

void asteroids_ufo_think(entity this)
{
	entity minigame = this.owner;
	if (!minigame || !(minigame.minigame_flags & ASTEROIDS_STATUS_PLAY))
	{
		strfree(this.netname);
		delete(this);
		return;
	}

	this.nextthink = time;
	float dt = PHYS_INPUT_FRAMETIME;
	float spd = (this.minigame_flags & ASTEROIDS_UFO_SMALL)
		? autocvar_sv_minigames_asteroids_ufo_speed_small
		: autocvar_sv_minigames_asteroids_ufo_speed_large;

	// Periodically shift vertical angle (-45 deg, 0 deg, or +45 deg)
	if (time >= this.asteroids_ufo_turn_time)
	{
		this.asteroids_ufo_turn_time = time + 1.2 + random() * 1.5;
		float dir_x = (this.velocity.x >= 0) ? 1 : -1;
		float choice = floor(random() * 3) - 1;
		this.velocity = vec2(dir_x * spd, choice * spd * 0.7);
	}

	// Move horizontally across the board, wrapping vertically
	this.origin.x += this.velocity.x * dt;
	this.origin.y += this.velocity.y * dt;
	if (this.origin.y < 0) this.origin.y += 1;
	else if (this.origin.y >= 1) this.origin.y -= 1;

	// Despawn once the saucer exits the far horizontal edge
	if (this.origin.x < -this.m_mins.x || this.origin.x > 1 + this.m_maxs.z)
	{
		strfree(this.netname);
		delete(this);
		asteroids_schedule_ufo(minigame, autocvar_sv_minigames_asteroids_ufo_spawn_delay);
		return;
	}

	minigame_server_sendflags(this, MINIG_SF_UPDATE);

	// Fire periodically
	if (time >= this.asteroids_ufo_fire_time)
	{
		this.asteroids_ufo_fire_time = time + autocvar_sv_minigames_asteroids_ufo_fire_rate;
		asteroids_ufo_fire(minigame, this);
	}

	// Check collision with active player ships
	for (int i = 0; i < ASTEROIDS_MAX_PLAYERS; ++i)
	{
		entity ship = minigame.asteroids_ships[i];
		if (!ship || time < ship.asteroids_invincibility)
			continue;

		if (asteroids_boxes_overlap(this, ship))
		{
			asteroids_kill_ship(minigame, i);
			strfree(this.netname);
			delete(this);
			asteroids_schedule_ufo(minigame, autocvar_sv_minigames_asteroids_ufo_spawn_delay);
			return;
		}
	}
}

void asteroids_ufo_spawn(entity minigame)
{
	if (!minigame || !(minigame.minigame_flags & ASTEROIDS_STATUS_PLAY))
		return;

	// Scale Small Saucer probability with the highest active player score
	int highest_score = 0;
	FOREACH_ENTITY_ENT_ORDERED(owner, minigame,
	{
		if (it.classname == "minigame_player" && it.asteroids_score > highest_score)
			highest_score = it.asteroids_score;
	});

	float small_chance = bound(0.15, highest_score / max(1, autocvar_sv_minigames_asteroids_ufo_small_score), 0.85);
	bool is_small = (random() < small_chance);

	entity ufo = msle_spawn(minigame, new(minigame_board_piece));
	ufo.minigame_flags = ASTEROIDS_TYPE_UFO;
	if(is_small)
		ufo.minigame_flags |= ASTEROIDS_UFO_SMALL;
	int rad = (is_small)
		? autocvar_sv_minigames_asteroids_ufo_radius_small
		: autocvar_sv_minigames_asteroids_ufo_radius_large;

	if(is_small)
		asteroids_set_box(ufo, vec2(rad * 0.5, rad));
	else
		asteroids_set_box(ufo, vec2(rad, rad));

	bool from_left = (random() < 0.5);
	float spd = is_small
		? autocvar_sv_minigames_asteroids_ufo_speed_small
		: autocvar_sv_minigames_asteroids_ufo_speed_large;

	ufo.origin = vec2(from_left ? 0.0 : 1.0, 0.15 + random() * 0.7);
	ufo.velocity = vec2(from_left ? spd : -spd, 0);
	ufo.asteroids_ufo_fire_time = time + 1.0;
	ufo.asteroids_ufo_turn_time = time + 1.2;

	setthink(ufo, asteroids_ufo_think);
	ufo.nextthink = time;
}

void asteroids_ufo_timer_think(entity this)
{
	entity minigame = this.owner;
	if (minigame && (minigame.minigame_flags & ASTEROIDS_STATUS_PLAY))
		asteroids_ufo_spawn(minigame);
	delete(this);
}

void asteroids_schedule_ufo(entity minigame, float sdelay)
{
	entity timer = new_pure(asteroids_ufo_timer);
	timer.owner = minigame;
	setthink(timer, asteroids_ufo_timer_think);
	timer.nextthink = time + sdelay;
}

// required function, handle server side events
int asteroids_server_event(entity minigame, string event, ...)
{
	switch (event)
	{
		case "start":
		{
			minigame.minigame_flags |= ASTEROIDS_STATUS_WAIT;
			return true;
		}
		case "join":
		{
			// Don't allow joining a match that is already running
			if ( minigame.minigame_flags & ASTEROIDS_STATUS_PLAY )
				return ASTEROIDS_SPECTATOR_TEAM;

			entity player = ...(0,entity);
			entity player_pointer = ...(1,entity);
			int i;
			for ( i = 0; i < ASTEROIDS_MAX_PLAYERS; ++i )
			{
				if ( minigame.asteroids_ships[i] == NULL )
				{
					asteroids_ship_spawn(minigame,i+1,player);
					player_pointer.asteroids_lives = autocvar_sv_minigames_asteroids_lives;
					minigame_server_sendflags(player_pointer,ASTEROIDS_SF_PLAYERSCORE);
					return i+1;
				}
			}

			return ASTEROIDS_SPECTATOR_TEAM;
		}
		case "part":
		{
			entity player = ...(0,entity);
			entity ship = minigame.asteroids_ships[player.team - 1];
			if(ship)
			{
				strfree(ship.netname);
				delete(ship);

				minigame.asteroids_ships[player.team - 1] = NULL;
			}

			return false;
		}
		case "player_move":
		{
			entity player = ...(0,entity);
			bool event_blocked = (player.team == ASTEROIDS_SPECTATOR_TEAM);
			if (event_blocked)
				return true;

			vector move = vec3(...(1, float), ...(2, float), ...(3, float));
			entity ship = minigame.asteroids_ships[player.team - 1];
			if(ship)
			{
				asteroids_ship_move(ship, move, PHYS_INPUT_TIMELENGTH);
				if(ship.asteroids_fire_cooldown > 0)
					ship.asteroids_fire_cooldown = max(0, ship.asteroids_fire_cooldown - PHYS_INPUT_TIMELENGTH);

				entity client;
				client = ...(4,entity); // working around a compiler bug...
				bool wants_fire = (PHYS_INPUT_BUTTON_JUMP(client) || PHYS_INPUT_BUTTON_ATCK(client));
				if(wants_fire && ship.asteroids_fire_cooldown <= 0 && (minigame.minigame_flags & ASTEROIDS_STATUS_PLAY))
				{
					ship.asteroids_fire_cooldown = autocvar_sv_minigames_asteroids_fire_rate;
					asteroids_fire_bullet(minigame, ship);
				}
			}
			return true;
		}
		case "cmd":
		{
			entity player = ...(0,entity);
			bool event_blocked = (player.team == ASTEROIDS_SPECTATOR_TEAM);
			switch(argv(0))
			{
				case "throw":
					if(event_blocked)
						return true;
					if ( minigame.minigame_flags & ASTEROIDS_STATUS_WAIT )
					{
						minigame.minigame_flags = ASTEROIDS_STATUS_PLAY |
							(minigame.minigame_flags & ~ASTEROIDS_STATUS_WAIT);
						minigame.asteroids_wave = 0;
						minigame.asteroids_rock_count = 0;
						asteroids_spawn_wave(minigame);
						minigame.SendFlags |= MINIG_SF_UPDATE;

						asteroids_schedule_ufo(minigame, autocvar_sv_minigames_asteroids_ufo_spawn_delay);

						for (int i = 0; i < ASTEROIDS_MAX_PLAYERS; ++i)
						{
							entity ship = minigame.asteroids_ships[i];
							if (!ship)
								continue;

							ship.asteroids_invincibility = time + autocvar_sv_minigames_asteroids_grace_time;
						}
					}
					return true;
			}
			return false;
		}
		case "network_send":
		{
			entity sent = ...(0,entity);
			int sf = ...(1,int);
			if ( sent.classname == "minigame_player" && (sf & ASTEROIDS_SF_PLAYERSCORE ) )
			{
				WriteLong(MSG_ENTITY,sent.asteroids_score);
				WriteShort(MSG_ENTITY,sent.asteroids_lives);
			}
			else if(sent.classname == "pong_paddle")
			{
				if(sf & MINIG_SF_CREATE)
				{
					WriteVector2D(MSG_ENTITY,sent.asteroids_size);
					WriteFloat(MSG_ENTITY,sent.asteroids_ship_speed_turn);
					WriteFloat(MSG_ENTITY,sent.asteroids_ship_speed_accel);
					WriteFloat(MSG_ENTITY,sent.asteroids_ship_speed_max);
					WriteFloat(MSG_ENTITY,sent.asteroids_ship_drag);
				}

				if(sf & MINIG_SF_UPDATE)
				{
					WriteVector2D(MSG_ENTITY,sent.velocity);
					WriteFloat(MSG_ENTITY,sent.asteroids_angle);
					WriteFloat(MSG_ENTITY,sent.asteroids_invincibility);
				}
			}
			else if(sent.classname == "minigame_board_piece")
			{
				if(sf & MINIG_SF_CREATE)
				{
					WriteVector2D(MSG_ENTITY,sent.asteroids_size);
				}
				if(sf & MINIG_SF_UPDATE)
				{
					WriteVector2D(MSG_ENTITY,sent.velocity);
					WriteFloat(MSG_ENTITY,sent.asteroids_angle);
				}
			}
			return false;
		}
	}
	return false;
}


#elif defined(CSQC)

void drawrotpic(vector org, float rot, string pic, vector sz, vector hotspot, vector rgb, float a, float f);

vector asteroids_team_to_color(int nteam)
{
	switch(nteam)
	{
		case 1: return '1 0 0';
		case 2: return '0 0 1';
		case 3: return '1 1 0';
		case 4: return '1 0 1';
		default:return '1 1 1';
	}
}

// Required function, draw the game board
void asteroids_hud_board(vector pos, vector mySize)
{
	minigame_hud_fitsqare(pos, mySize);
	minigame_hud_simpleboard(pos,mySize,minigame_texture("asteroids/board"));

	drawsetcliparea(pos.x, pos.y, mySize.x, mySize.y);

	entity e;
	//vector obj_pos;
	vector obj_size;
	FOREACH_MINIGAME_ENTITY(e)
	{
		if(e.classname == "pong_paddle" || (e.minigame_flags & ASTEROIDS_TYPE_BULLET) || (e.minigame_flags & ASTEROIDS_TYPE_ROCK) || (e.minigame_flags & ASTEROIDS_TYPE_UFO))
		{
			bool is_local_ship = (e.classname == "pong_paddle" && e.team == minigame_self.team);
			float lerp_speed = (is_local_ship) ? 30 : 20;
			float lerp = 1.0 - exp(-lerp_speed * frametime);

			if(!is_local_ship)
			{
				float myping = playerslots[player_localnum].ping;
				float half_rtt = bound(0, myping * 0.0005, 0.4);
				vector targ = e.origin + e.velocity * half_rtt;

				vector diff = targ - e.asteroids_visual_pos;
				diff.x -= rint(diff.x); // Wrap-aware shortest delta in [-0.5, 0.5]
				diff.y -= rint(diff.y);

				if (vdist(diff, <, 0.0002))
					e.asteroids_visual_pos = e.origin;
				else
					e.asteroids_visual_pos = asteroids_wrap_pos(e.asteroids_visual_pos + diff * lerp);
			}
			else
			{
				e.asteroids_visual_pos = e.origin;
				e.asteroids_visual_angle = e.asteroids_angle;
			}

			if(!is_local_ship)
			{
				float ang_diff = e.asteroids_angle - e.asteroids_visual_angle;
				ang_diff = ang_diff - 360 * rint(ang_diff / 360);
				if(fabs(ang_diff) < 0.1)
					e.asteroids_visual_angle = e.asteroids_angle;
				else
					e.asteroids_visual_angle = asteroids_angle_deg(e.asteroids_visual_angle + ang_diff * lerp);
			}

			//obj_pos = minigame_hud_denormalize(e.asteroids_visual_pos,pos,mySize);
			obj_size = minigame_hud_denormalize_size(e.asteroids_size,pos,mySize);

			string tex = string_null;
			if(e.classname == "pong_paddle")
				tex = minigame_texture("asteroids/ship");
			else if(e.minigame_flags & ASTEROIDS_TYPE_ROCK)
				tex = minigame_texture("asteroids/rock");
			else if(e.minigame_flags & ASTEROIDS_TYPE_BULLET)
				tex = minigame_texture("asteroids/bullet");
			else if(e.minigame_flags & ASTEROIDS_TYPE_UFO)
				tex = (e.minigame_flags & ASTEROIDS_UFO_SMALL) ? minigame_texture("asteroids/ufo_small") : minigame_texture("asteroids/ufo");

			// NOTE: accounts for sprites facing up
			float alph = panel_fg_alpha;
			float ang = e.asteroids_visual_angle + 90;
			if(e.minigame_flags & ASTEROIDS_TYPE_UFO)
				ang = 0; // TODO: avoid needing the + 90 in the first place

			if(e.classname == "pong_paddle" && time < e.asteroids_invincibility)
			{
				if(sin(time * 50) < 0)
					alph *= 0.25;
			}

			vector base = e.asteroids_visual_pos;
			vector half = e.asteroids_size * 0.5;
			int wrapx = (base.x < half.x) ? 1 : ((base.x > 1 - half.x) ? -1 : 0);
			int wrapy = (base.y < half.y) ? 1 : ((base.y > 1 - half.y) ? -1 : 0);

			vector col = '1 1 1';
			if(e.classname == "pong_paddle" || (e.minigame_flags & ASTEROIDS_TYPE_BULLET))
				col = asteroids_team_to_color(e.team);

			for(int ox = 0; ox != 2; ox = (ox == 0 && wrapx != 0) ? wrapx : 2)
			{
				for(int oy = 0; oy != 2; oy = (oy == 0 && wrapy != 0) ? wrapy : 2)
				{
					vector draw_norm = base + vec2(ox, oy);
					vector screen_pos = minigame_hud_denormalize(draw_norm, pos, mySize);
					drawrotpic(screen_pos, ang * DEG2RAD, tex,
						obj_size, obj_size * 0.5, col, alph, DRAWFLAG_NORMAL);
				}
			}
		}
	}

	drawresetcliparea();

	if(active_minigame.minigame_flags & ASTEROIDS_STATUS_LOST)
	{
		vector winfs = hud_fontsize*2;

		vector win_pos = pos+eY*(mySize_y-winfs_y)/2;
		string s = _("Game over!");
		vector win_sz = minigame_drawcolorcodedstring_wrapped(mySize_x,win_pos,
			s,
			winfs, 0, DRAWFLAG_NORMAL, 0.5);

		drawfill(win_pos-eY*hud_fontsize_y,win_sz+2*eY*hud_fontsize_y,'1 1 1',0.5*panel_fg_alpha,DRAWFLAG_ADDITIVE);

		minigame_drawcolorcodedstring_wrapped(mySize_x,win_pos,
			s,
			winfs, panel_fg_alpha, DRAWFLAG_NORMAL, 0.5);
	}

	minigame_show_allspecs(pos, mySize);
}

// Required function, draw the game status panel
void asteroids_hud_status(vector pos, vector mySize)
{
	HUD_Panel_DrawBg();
	vector ts = minigame_drawstring_wrapped(mySize_x,pos,active_minigame.descriptor.message,
		hud_fontsize * 2, '0.25 0.47 0.72', panel_fg_alpha, DRAWFLAG_NORMAL,0.5);
	ts.y += hud_fontsize_y;
	pos.y += ts.y;
	mySize_y -= ts.y;

	vector player_fontsize = hud_fontsize * 1.75;
	ts.y = ( mySize_y - ASTEROIDS_MAX_PLAYERS*player_fontsize_y ) / ASTEROIDS_MAX_PLAYERS;
	ts.x = mySize_x;
	vector mypos;

	entity e;
	FOREACH_MINIGAME_ENTITY(e)
	{
		if ( e.classname == "minigame_player" && e.team != ASTEROIDS_SPECTATOR_TEAM )
		{
			mypos = pos;
			mypos.y += (e.team-1) * (player_fontsize_y + ts.y);

			vector border_pos = mypos;

			drawfill(mypos, ts, asteroids_team_to_color(e.team), 0.25 * panel_fg_alpha, DRAWFLAG_ADDITIVE);

			minigame_drawcolorcodedstring_trunc(mySize_x,mypos,
				entcs_GetName(e.minigame_playerslot-1),
				player_fontsize, panel_fg_alpha, DRAWFLAG_NORMAL);

			mypos.y += player_fontsize.y;

			// make square based on tile height
			vector obj_size = vec2(ts.y, ts.y) / 3;

			drawstring(mypos,ftos(e.asteroids_score),obj_size,
					   '0.7 0.84 1', panel_fg_alpha, DRAWFLAG_NORMAL);

			mypos.y += obj_size.y;

			int max_shown_lives = 5;
			int lives = min(e.asteroids_lives, max_shown_lives);

			for(int j = 0; j < lives; ++j)
			{
				drawpic( mypos, minigame_texture("asteroids/ship"),
						obj_size, '1 1 1', panel_fg_alpha, DRAWFLAG_NORMAL );
				mypos.x += obj_size.x;
			}

			// let them know they have even more
			if(e.asteroids_lives > max_shown_lives)
				drawstring(mypos,"+",obj_size,
					   '1 1 1', panel_fg_alpha, DRAWFLAG_NORMAL);

			if ( e == minigame_self )
				drawborderlines(1, border_pos, ts, asteroids_team_to_color(e.team), panel_fg_alpha, DRAWFLAG_NORMAL);
		}
	}
}

// convert minigame flags to a message
string asteroids_message(int mgflags)
{
	string rmessage = "";
	if(mgflags & ASTEROIDS_STATUS_LOST)
		rmessage = _("Game over!");
	else if(minigame_self.team == ASTEROIDS_SPECTATOR_TEAM)
		rmessage = _("You are spectating");
	else if (mgflags & ASTEROIDS_STATUS_WAIT)
		rmessage = _("Press ^1Start Match^7 to start the match with the current players");
	return rmessage;
}

// Required function, handle client events
int asteroids_client_event(entity minigame, string event, ...)
{
	switch(event)
	{
		case "activate":
			return false;
		case "deactivate":
		{
			strfree(minigame.message);
			return false;
		}
		case "player_move":
		{
			bool event_blocked = (minigame_self.team == ASTEROIDS_SPECTATOR_TEAM);
			if (event_blocked)
				return true;

			vector move = vec3(...(1, float), ...(2, float), ...(3, float));
			entity ship = NULL; // TODO: cache
			entity e;
			FOREACH_MINIGAME_ENTITY(e)
			{
				if ( e.classname == "pong_paddle" && e.team == minigame_self.team )
				{
					ship = e;
					break;
				}
			}
			if(!ship)
				return true; // nope?

			asteroids_ship_move(ship, move, PHYS_INPUT_TIMELENGTH);
			if(ship.asteroids_fire_cooldown > 0)
				ship.asteroids_fire_cooldown = max(0, ship.asteroids_fire_cooldown - PHYS_INPUT_TIMELENGTH);

			entity client;
			client = ...(4,entity); // working around a compiler bug...
			bool wants_fire = (PHYS_INPUT_BUTTON_JUMP(client) || PHYS_INPUT_BUTTON_ATCK(client));
				if(wants_fire && ship.asteroids_fire_cooldown <= 0 && (minigame.minigame_flags & ASTEROIDS_STATUS_PLAY))
					ship.asteroids_fire_cooldown = 0.22;
			return true;
		}
		case "prediction_save":
		{
			entity e;
			FOREACH_MINIGAME_ENTITY(e)
			{
				if ( e.classname == "pong_paddle" && e.team == minigame_self.team )
				{
					e.asteroids_server_pos = e.origin;
					e.asteroids_server_vel = e.velocity;
					e.asteroids_server_angle = e.asteroids_angle;
					e.asteroids_server_cooldown = e.asteroids_fire_cooldown;
				}
			}
			return true;
		}
		case "prediction_undo":
		{
			entity e;
			FOREACH_MINIGAME_ENTITY(e)
			{
				if ( e.classname == "pong_paddle" && e.team == minigame_self.team )
				{
					e.origin = e.asteroids_server_pos;
					e.velocity = e.asteroids_server_vel;
					e.asteroids_angle = e.asteroids_server_angle;
					e.asteroids_fire_cooldown = e.asteroids_server_cooldown;
				}
			}
			return true;
		}
		case "prediction_fromserver_pre":
		{
			entity e;
			FOREACH_MINIGAME_ENTITY(e)
			{
				if ( e.classname == "pong_paddle" && e.team == minigame_self.team )
				{
					e.asteroids_visual_pos = e.asteroids_net_pos;
					e.asteroids_pred_vel = e.asteroids_net_velocity;
					e.asteroids_visual_angle = e.asteroids_net_angle;
					e.asteroids_pred_cooldown = e.asteroids_fire_cooldown;
				}
			}
			return true;
		}
		case "prediction_fromserver_post":
		{
			entity e;
			FOREACH_MINIGAME_ENTITY(e)
			{
				if ( e.classname == "pong_paddle" && e.team == minigame_self.team )
				{
					e.origin = e.asteroids_visual_pos;
					e.velocity = e.asteroids_pred_vel;
					e.asteroids_angle = e.asteroids_visual_angle;
					e.asteroids_fire_cooldown = e.asteroids_pred_cooldown;
				}
			}
			return true;
		}
		case "network_receive":
		{
			entity sent = ...(0,entity);
			int sf = ...(1,int);
			if ( sent.classname == "minigame_player" && (sf & ASTEROIDS_SF_PLAYERSCORE ) )
			{
				sent.asteroids_score = ReadLong();
				sent.asteroids_lives = ReadShort();
			}
			else if ( sent.classname == "minigame" )
			{
				if ( sf & MINIG_SF_UPDATE )
				{
					strcpy(sent.message, asteroids_message(sent.minigame_flags));
				}
			}
			else if(sent.classname == "pong_paddle")
			{
				if(sf & MINIG_SF_CREATE)
				{
					sent.asteroids_size = ReadVector2D();
					sent.asteroids_ship_speed_turn = ReadFloat();
					sent.asteroids_ship_speed_accel = ReadFloat();
					sent.asteroids_ship_speed_max = ReadFloat();
					sent.asteroids_ship_drag = ReadFloat();

					sent.asteroids_visual_pos = sent.origin;
					sent.asteroids_visual_angle = sent.asteroids_angle;
				}

				if(sf & MINIG_SF_UPDATE)
				{
					sent.velocity = ReadVector2D();
					sent.asteroids_angle = ReadFloat();
					sent.asteroids_invincibility = ReadFloat();
				}

				if(sf & (MINIG_SF_UPDATE | MINIG_SF_CREATE))
				{
					sent.asteroids_net_pos = sent.origin;
					sent.asteroids_net_angle = sent.asteroids_angle;
					sent.asteroids_net_velocity = sent.velocity;
				}
			}
			else if(sent.classname == "minigame_board_piece")
			{
				if(sf & MINIG_SF_CREATE)
				{
					sent.asteroids_size = ReadVector2D();
					sent.asteroids_visual_pos = sent.origin;
					sent.asteroids_visual_angle = sent.asteroids_angle;
				}
				if(sf & MINIG_SF_UPDATE)
				{
					sent.velocity = ReadVector2D();
					sent.asteroids_angle = ReadFloat();
				}
			}
			return false;
		}
		case "menu_show":
		{
			HUD_MinigameMenu_CustomEntry(...(0,entity),_("Start Match"),"asteroids_throw");
			return false;
		}
		case "menu_click":
		{
			string cmd = ...(0,string);
			if( cmd == "asteroids_throw" && ( minigame.minigame_flags & ASTEROIDS_STATUS_WAIT ) )
			{
				minigame_cmd("throw");
			}
			return false;
		}
	}

	return false;
}
#endif
