REGISTER_MINIGAME(chess, "Chess");

const int CHESS_TURN_MOVE  = 0x0100; // player has to click on a piece on the board
const int CHESS_TURN_WIN   = 0x0200; // player has won
const int CHESS_TURN_DRAW  = 0x0400; // player can make no more moves
const int CHESS_TURN_NEXT  = 0x0800; // a player wants to start a new match
const int CHESS_TURN_TYPE  = 0x0f00; // turn type mask

const int CHESS_TURN_TEAM1 = 0x0001;
const int CHESS_TURN_TEAM2 = 0x0002;
const int CHESS_TURN_TEAM  = 0x000f; // turn team mask

const int CHESS_SF_LASTMOVE = MINIG_SF_CUSTOM;
const int CHESS_SF_TEAM     = MINIG_SF_CUSTOM << 1;

const int CHESS_LET_CNT = 8;
const int CHESS_NUM_CNT = 8;

const int CHESS_TILE_SIZE = 8;

const int CHESS_TEAMS = 2;
const int CHESS_SPECTATOR_TEAM = 255; // must be above max teams and equal to or below 255

const int CHESS_FINE = 0;
const int CHESS_CHECK = 1;
const int CHESS_CHECKMATE = 2;

.string chess_last_from;
.string chess_last_to;

.int chess_id;

.int chess_nexteam;

.bool chess_moved;

.bool chess_king_checked;

.bool chess_passant;
.entity chess_ai;

#define board_pieces(X) \
	X(Empty     ,   " ")    \
	X(Pawn      ,   "P")    \
	X(Knight    ,   "K")    \
	X(Bishop    ,   "B")    \
	X(Rook      ,   "R")    \
	X(Queen     ,   "Q")    \
	X(King      ,   "X")    \
	/**/

#define lambda(name, shortname) shortname,
string piece_name[] = {board_pieces(lambda)};
#undef lambda

enum {
#define lambda(name, shortname) piece__##name,
	board_pieces(lambda)
#undef lambda
};

//<editor-fold desc="Move">
#define responses(X) \
	X(NotYourTurn, "Not your turn") \
	X(Illegal, "Illegal move") \
	X(Obstructed, "Illegal move (piece in the way)") \
	X(Ok, "OK") \
	X(Promotion, "Promotion!") \
	X(CastleK, "Castle kingside!") \
	X(CastleQ, "Castle queenside!") \
	/**/

enum {
#define lambda(id, text) response__##id,
	responses(lambda)
#undef lambda
};

#define CHESS_GOOD_MOVE(X) (X == response__Ok || X == response__Promotion || X == response__CastleK || X == response__CastleQ)

entity chess_find_piece(entity minig, string tile, entity ignore)
{
	entity e = NULL;
	while ( ( e = findfloat(e,minigame_id,minig.minigame_id) ) )
		if ( e.classname == "minigame_board_piece" && e.netname == tile && e != ignore )
			return e;
	return NULL;
}

// check if the tile name is valid (5x5 grid)
bool chess_valid_tile(string tile)
{
	if ( !tile )
		return false;
	int number = minigame_tile_number(tile);
	int letter = minigame_tile_letter(tile);
	return 0 <= number && number < CHESS_NUM_CNT && 0 <= letter && letter < CHESS_LET_CNT;
}

bool chess_check(entity minig, entity piece);
int chess_kingstatus(entity minigame, int pteam);
bool chess_king_checkspot(entity minigame, entity king, string topos);
#define sgn(x) (x > 0 ? 1 : x < 0 ? -1 : 0)
int chess_move_try(entity minigame, string thepiece, string pos, bool recurse_king, entity ignore, bool attack_only)
{
	entity p = chess_find_piece(minigame, thepiece, ignore);
	if (!p) return response__Illegal;

	entity to_p = chess_find_piece(minigame, pos, ignore);
	int t = p.team;
	int to_t = (to_p) ? to_p.team : 0;

	int fx = minigame_tile_letter(thepiece);
	int fy = minigame_tile_number(thepiece);

	int tx = minigame_tile_letter(pos);
	int ty = minigame_tile_number(pos);

	int dx = tx - fx, dy = ty - fy;
	if (!dx && !dy) return response__Illegal;

	int sx = sgn(dx), sy = sgn(dy);
	int adx = fabs(dx), ady = fabs(dy);

#define scan() do { \
	int x = fx, y = fy; \
	do { \
		x += sx, y += sy; \
		to_p = chess_find_piece(minigame, minigame_tile_buildname(x, y), ignore); \
		to_t = (to_p) ? to_p.team : 0; \
		bool last = x == tx && y == ty; \
		if (to_p && (!last || t == to_t)) return response__Obstructed; \
	} while (!(x == tx && y == ty)); \
} while (0)

	switch (p.chess_id) {
		case piece__Pawn: {
			const int dir = (t == 1) ? 1 : -1;
			if (sy != dir) return response__Illegal;
			if (ady >= 3) return response__Illegal;

			// Attack-only mode: pawns threaten diagonal squares even when empty
			if (attack_only)
			{
				if (adx == 1 && ady == 1)
					return response__Ok;
				return response__Illegal;
			}

			if (ady == 2) {
				const int home = ((t == 1) ? 1 : 6);
				if (fy != home) return response__Illegal;
				// Check the intermediate square so pawns cannot jump over pieces
				if (chess_find_piece(minigame, minigame_tile_buildname(fx, fy + dir), ignore))
					return response__Obstructed;
			}

			bool want_capture = adx == 1 && ady == 1;
			to_p = chess_find_piece(minigame, pos, ignore);
			if(!to_p && want_capture)
			{
				int p_dir = (sx == -1) ? -1 : 1;
				to_p = chess_find_piece(minigame, minigame_tile_buildname(fx + p_dir, fy), ignore);
				if(!to_p || !to_p.chess_passant)
					to_p = NULL;
			}
			to_t = (to_p) ? to_p.team : 0;

			bool capture = want_capture && to_p && to_t != t;
			if (dx && !capture) return response__Illegal;
			if (to_p && !capture) return response__Obstructed;
			if (ty == ((t == 1) ? 7 : 0)) return response__Promotion;
			break;
		}
		case piece__Knight:
			if (dx && dy && (adx + ady == 3)) {
				to_p = chess_find_piece(minigame, minigame_tile_buildname(tx, ty), ignore);
				to_t = (to_p) ? to_p.team : 0;
				if (to_p && to_t == t) return response__Obstructed;
			} else {
				return response__Illegal;
			}
			break;
		case piece__Bishop:
			if (adx == ady) {
				scan();
			} else {
				return response__Illegal;
			}
			break;
		case piece__Rook:
			if (!dx != !dy) {
				scan();
			} else {
				return response__Illegal;
			}
			break;
		case piece__Queen:
			if (adx == ady || !dx != !dy) {
				scan();
			} else {
				return response__Illegal;
			}
			break;
		case piece__King:
			if(adx == 2 && !ady && !attack_only) // castling
			{
				if(p.chess_moved || chess_check(minigame, p))
					return response__Illegal;

				if(sx == 1)
				{
					if(chess_find_piece(minigame, minigame_tile_buildname(fx + 1, fy), ignore)) return response__Illegal;
					if(chess_find_piece(minigame, minigame_tile_buildname(fx + 2, fy), ignore)) return response__Illegal;

					entity cto = chess_find_piece(minigame, minigame_tile_buildname(fx + 3, fy), ignore);
					if(!cto || cto.chess_id != piece__Rook || cto.team != t || cto.chess_moved)
						return response__Illegal;

					// King cannot pass through or land on an attacked square
					if(chess_king_checkspot(minigame, p, minigame_tile_buildname(fx + 1, fy))) return response__Illegal;
					if(chess_king_checkspot(minigame, p, minigame_tile_buildname(fx + 2, fy))) return response__Illegal;

					return response__CastleK;
				}
				else if(sx == -1)
				{
					if(chess_find_piece(minigame, minigame_tile_buildname(fx - 1, fy), ignore)) return response__Illegal;
					if(chess_find_piece(minigame, minigame_tile_buildname(fx - 2, fy), ignore)) return response__Illegal;
					if(chess_find_piece(minigame, minigame_tile_buildname(fx - 3, fy), ignore)) return response__Illegal;

					entity cto = chess_find_piece(minigame, minigame_tile_buildname(fx - 4, fy), ignore);
					if(!cto || cto.chess_id != piece__Rook || cto.team != t || cto.chess_moved)
						return response__Illegal;

					// King cannot pass through or land on an attacked square
					if(chess_king_checkspot(minigame, p, minigame_tile_buildname(fx - 1, fy))) return response__Illegal;
					if(chess_king_checkspot(minigame, p, minigame_tile_buildname(fx - 2, fy))) return response__Illegal;

					return response__CastleQ;
				}
			}
			else if (adx <= 1 && ady <= 1) {
				scan();
				if(recurse_king)
				if(chess_king_checkspot(minigame, p, pos))
					return response__Illegal;
			} else {
				return response__Illegal;
			}
			break;
		default:
			return response__Illegal;
	}
	return response__Ok;
#undef scan
}
#undef sgn

bool chess_check_with_ignore(entity minig, entity king, entity ignore)
{
	int kteam = king.team;

	entity e = NULL;
	while ( ( e = findfloat(e,minigame_id,minig.minigame_id) ) )
		if ( e.classname == "minigame_board_piece" && e.team != kteam && e != ignore )
		{
			int try = chess_move_try(minig, e.netname, king.netname, false, ignore, true);
			if(CHESS_GOOD_MOVE(try))
				return true;
		}

	return false;
}

bool chess_check(entity minig, entity king)
{
	return chess_check_with_ignore(minig, king, NULL);
}

bool chess_check_king_in_spot(entity minigame, string piece, string topos)
{
	entity thepiece = chess_find_piece(minigame, piece, NULL);
	if(!thepiece || thepiece.chess_id == piece__King) return false;

	// Check both normal capture target and en-passant captured pawn
	entity ignore = chess_find_piece(minigame, topos, NULL);
	if(!ignore && thepiece.chess_id == piece__Pawn)
	{
		int fx = minigame_tile_letter(piece);
		int fy = minigame_tile_number(piece);
		int tx = minigame_tile_letter(topos);
		int ty = minigame_tile_number(topos);
		if(fx != tx && fy != ty)
		{
			entity ep = chess_find_piece(minigame, minigame_tile_buildname(tx, fy), NULL);
			if(ep && ep.chess_passant && ep.team != thepiece.team)
				ignore = ep;
		}
	}

	string thepos = thepiece.netname;
	thepiece.netname = topos;

	bool in_check = false;
	entity e = NULL;
	while ( ( e = findfloat(e,minigame_id,minigame.minigame_id) ) )
		if ( e.classname == "minigame_board_piece" && e.team == thepiece.team && e.chess_id == piece__King )
		{
			if(chess_check_with_ignore(minigame, e, ignore))
			{
				in_check = true;
				break;
			}
		}

	thepiece.netname = thepos;
	return in_check;
}

bool chess_king_checkspot(entity minig, entity king, string topos)
{
	int kteam = king.team;
	string oldpos = king.netname;
	entity oldpiece = chess_find_piece(minig, topos, NULL);

	if(oldpiece && oldpiece.team == kteam)
		return false;

	king.netname = topos;
	bool attacked = chess_check_with_ignore(minig, king, oldpiece);
	king.netname = oldpos;

	return attacked;
}

// renamed, as it would be silly to check other pieces here
bool chess_king_canmove(entity minigame, entity piece)
{
	int i, j;
	for(i = 0; i < CHESS_NUM_CNT; ++i)
		for(j = 0; j < CHESS_LET_CNT; ++j)
		{
			string newpos = minigame_tile_buildname(j, i);
			if(newpos == piece.netname) continue;
			if(chess_king_checkspot(minigame, piece, newpos))
				continue;
			int try = chess_move_try(minigame, piece.netname, newpos, true, NULL, false);

			if(CHESS_GOOD_MOVE(try))
			{
				//LOG_INFO("Can move to ", newpos, ", apparently");
				return true; // don't bother wasting more resources, we have a valid spot
			}
		}

	return false;
}

bool chess_tryallmoves(entity minigame, entity piece)
{
	int i, j;
	for(i = 0; i < CHESS_NUM_CNT; ++i)
	for(j = 0; j < CHESS_LET_CNT; ++j)
	{
		string newpos = minigame_tile_buildname(j, i);
		if(newpos == piece.netname) continue;
		int r = chess_move_try(minigame, piece.netname, newpos, true, NULL, false);

		if(CHESS_GOOD_MOVE(r))
		{
			if(chess_check_king_in_spot(minigame, piece.netname, newpos))
				continue;
			return true;
		}
	}

	return false;
}

bool chess_king_canbesaved(entity minigame, entity king)
{
	entity e = NULL;
	while ( ( e = findfloat(e,minigame_id,minigame.minigame_id) ) )
	{
		if(e.classname != "minigame_board_piece") continue;
		if(e.team != king.team || e == king) continue;

		if(chess_tryallmoves(minigame, e))
			return true;
	}

	return false;
}

bool chess_team_has_moves(entity minigame, int pteam)
{
	entity e = NULL;
	while ( ( e = findfloat(e,minigame_id,minigame.minigame_id) ) )
	{
		if(e.classname != "minigame_board_piece" || e.team != pteam) continue;
		if(e.chess_id == piece__King)
		{
			if(chess_king_canmove(minigame, e))
				return true;
		}
		else if(chess_tryallmoves(minigame, e))
			return true;
	}
	return false;
}

int chess_kingstatus(entity minigame, int pteam)
{
	int status = CHESS_FINE;
	bool has_moves = chess_team_has_moves(minigame, pteam);

	entity e = NULL;
	while ( ( e = findfloat(e,minigame_id,minigame.minigame_id) ) )
		if ( e.classname == "minigame_board_piece" && e.team == pteam && e.chess_id == piece__King )
		{
			int oldstatus = e.chess_king_checked;
			if(chess_check(minigame, e))
			{
				e.chess_king_checked = true;
				status = has_moves ? CHESS_CHECK : CHESS_CHECKMATE;
			}
			else
			{
				e.chess_king_checked = false;
			}

			// let the client know this piece just got checked (or not)
			if(oldstatus != e.chess_king_checked)
				minigame_server_sendflags(e,MINIG_SF_UPDATE);
		}

	return status;
}

// performs a basic clear along with deletion
// ensures there can be no dead references to the piece
void chess_remove_piece(entity piece)
{
	if(!piece)
		return;
	strfree(piece.netname);
	piece.classname = "";
	piece.minigame_id = 0;
	delete(piece);
}

bool chess_move_piece(entity minigame, entity piece, string pos, int promote)
{
	if(!piece) { return false; }

	entity thepiece = chess_find_piece(minigame, pos, NULL);
	if(thepiece.team == piece.team)
	{
		LOG_TRACE("Chess: Trying to move a piece onto an existing piece we own, THIS SHOULD NOT HAPPEN!");
		return false;
	}

	if(thepiece)
	{
		chess_remove_piece(thepiece);
		thepiece = NULL;
	}

	int letter = minigame_tile_letter(piece.netname);
	int number = minigame_tile_number(piece.netname);

	int to_number = minigame_tile_number(pos);
	int to_letter = minigame_tile_letter(pos);

	if(piece.chess_id == piece__Pawn)
	if(to_number != number && to_letter != letter)
	{
		int ang = 0;
		if(letter + 1 == to_letter)
			ang = 1;
		if(letter - 1 == to_letter)
			ang = -1;

		thepiece = chess_find_piece(minigame, minigame_tile_buildname(letter + ang, number), NULL);
		if(!thepiece.chess_passant || thepiece.team == piece.team)
			thepiece = NULL; // revert what we did, it's no use
	}

	if(thepiece)
	{
		chess_remove_piece(thepiece);
		thepiece = NULL;
	}

	FOREACH_ENTITY_FLOAT_ORDERED(minigame_id, minigame.minigame_id,
	{
		if(it.classname != "minigame_board_piece") continue;
		if(it.chess_id != piece__Pawn) continue;
		if(!it.chess_passant) continue;
		it.chess_passant = false;
		minigame_server_sendflags(it,MINIG_SF_UPDATE);
	});

	int num_dir = ((piece.team == 1) ? 2 : -2);

	if(piece.chess_id == piece__Pawn && (number + num_dir) == to_number)
		piece.chess_passant = true;

	strcpy(piece.netname, pos);
	piece.chess_moved = true;
	if(promote)
		piece.chess_id = promote;

	minigame_server_sendflags(piece,MINIG_SF_ALL);

	return true;
}

int chess_get_promotion_piece(string promote)
{
	for(int i = piece__Pawn; i < piece__King; ++i)
	{
		if(strtolower(piece_name[i]) == promote)
			return i;
	}

	return piece__Queen;
}

#ifdef SVQC
void chess_ai_think(entity this);
#endif

// make a move
void chess_move(entity minigame, entity player, string thepiece, string pos, string promotion)
{
	if(minigame.minigame_flags & CHESS_TURN_MOVE)
	if(pos && player.team == (minigame.minigame_flags & CHESS_TURN_TEAM))
	if(chess_valid_tile(pos) && chess_find_piece(minigame, thepiece, NULL))
	{
		entity piece = chess_find_piece(minigame, thepiece, NULL);
		if(piece.team != player.team)
			return; // fail!

		if(piece.chess_id == piece__King)
		if(chess_king_checkspot(minigame, piece, pos))
			return;
		int r = chess_move_try(minigame, thepiece, pos, true, NULL, false);
		int promote = piece__Empty;
		int rletter = 0, rnumber = 0;
		string thepos = string_null;
		entity rook = NULL;
		string thenewpos = string_null;
		if(CHESS_GOOD_MOVE(r))
		{
			if(chess_check_king_in_spot(minigame, thepiece, pos))
				return;
		}

		switch (r)
		{
			default:
				return;
			case response__CastleK:
				rletter = minigame_tile_letter(piece.netname);
				rnumber = minigame_tile_number(piece.netname);
				thepos = minigame_tile_buildname(rletter + 3, rnumber);
				rook = chess_find_piece(minigame, thepos, NULL);
				if(!rook)
					return; // wtf
				thenewpos = minigame_tile_buildname(rletter + 1, rnumber);
				chess_move_piece(minigame, rook, thenewpos, 0);
				chess_move_piece(minigame, piece, pos, 0);
				break;
			case response__CastleQ:
				rletter = minigame_tile_letter(piece.netname);
				rnumber = minigame_tile_number(piece.netname);
				thepos = minigame_tile_buildname(rletter - 4, rnumber);
				rook = chess_find_piece(minigame, thepos, NULL);
				if(!rook)
					return; // wtf
				thenewpos = minigame_tile_buildname(rletter - 1, rnumber);
				chess_move_piece(minigame, rook, thenewpos, 0);
				chess_move_piece(minigame, piece, pos, 0);
				break;
			case response__Promotion:
				promote = chess_get_promotion_piece(promotion);
			case response__Ok:
				chess_move_piece(minigame, piece, pos, promote);
				break;
		}

		minigame.chess_nexteam = minigame_next_team(player.team,CHESS_TEAMS);

		int mypcount = 0, theirpcount = 0;
		FOREACH_ENTITY_FLOAT_ORDERED(minigame_id, minigame.minigame_id,
		{
			if(it.classname != "minigame_board_piece") continue;
			if(it.team == player.team)
				++mypcount;
			else
				++theirpcount;
		});

		int next_status = chess_kingstatus(minigame, minigame.chess_nexteam);
		if(mypcount <= 1 && theirpcount <= 1) // if both sides have no actual pieces, it's a draw (kings can't take eachother)
			minigame.minigame_flags = CHESS_TURN_DRAW; // TODO: also end up in a draw if more than 20 checks have been made
		else if(mypcount >= 1 && !theirpcount) // special rule: enemy has no pieces while we have some, call it a victory!
			minigame.minigame_flags = CHESS_TURN_WIN | player.team;
		else if(next_status == CHESS_CHECKMATE)
			minigame.minigame_flags = CHESS_TURN_WIN | player.team;
		else if(!chess_team_has_moves(minigame, minigame.chess_nexteam))
			minigame.minigame_flags = CHESS_TURN_DRAW; // stalemate!
		else
			minigame.minigame_flags = CHESS_TURN_MOVE | minigame.chess_nexteam;

		strcpy(minigame.chess_last_from, thepiece);
		strcpy(minigame.chess_last_to, pos);
		minigame_server_sendflags(minigame,MINIG_SF_UPDATE | CHESS_SF_LASTMOVE);

#ifdef SVQC
		if(minigame.chess_ai && minigame.minigame_flags == (CHESS_TURN_MOVE | minigame.chess_ai.team))
		{
			setthink(minigame.chess_ai, chess_ai_think);
			minigame.chess_ai.nextthink = time + 0.5;
		}
#endif
	}
}

void chess_spawn_piece(entity minigame, string pos, int pteam, int pid)
{
	entity piece = msle_spawn(minigame,new(minigame_board_piece));
	piece.team = pteam;
	piece.chess_id = pid;
	piece.netname = strzone(pos);
	minigame_server_sendflags(piece,MINIG_SF_ALL);
}

void chess_setup_pieces(entity minigame)
{
	// pawns
	int i;
	for(i = 0; i < CHESS_LET_CNT; ++i)
		chess_spawn_piece(minigame, minigame_tile_buildname(i,1), 1, piece__Pawn);
	for(i = 0; i < CHESS_LET_CNT; ++i)
		chess_spawn_piece(minigame, minigame_tile_buildname(i,6), 2, piece__Pawn);

	// white
	chess_spawn_piece(minigame, "a1", 1, piece__Rook);
	chess_spawn_piece(minigame, "h1", 1, piece__Rook);
	chess_spawn_piece(minigame, "b1", 1, piece__Knight);
	chess_spawn_piece(minigame, "g1", 1, piece__Knight);
	chess_spawn_piece(minigame, "c1", 1, piece__Bishop);
	chess_spawn_piece(minigame, "f1", 1, piece__Bishop);
	chess_spawn_piece(minigame, "d1", 1, piece__Queen);
	chess_spawn_piece(minigame, "e1", 1, piece__King);

	// black
	chess_spawn_piece(minigame, "a8", 2, piece__Rook);
	chess_spawn_piece(minigame, "h8", 2, piece__Rook);
	chess_spawn_piece(minigame, "b8", 2, piece__Knight);
	chess_spawn_piece(minigame, "g8", 2, piece__Knight);
	chess_spawn_piece(minigame, "c8", 2, piece__Bishop);
	chess_spawn_piece(minigame, "f8", 2, piece__Bishop);
	chess_spawn_piece(minigame, "d8", 2, piece__Queen);
	chess_spawn_piece(minigame, "e8", 2, piece__King);

	minigame_server_sendflags(minigame,MINIG_SF_UPDATE);
}

#ifdef SVQC

int chess_ai_piece_value(int pid)
{
	switch(pid)
	{
		case piece__Pawn:   return 100;
		case piece__Knight: return 320;
		case piece__Bishop: return 330;
		case piece__Rook:   return 500;
		case piece__Queen:  return 900;
		case piece__King:   return 20000;
		default:            return 0;
	}
}

// Positional bonus: encourages center control, knight/bishop development, and pawn advancement
int chess_ai_pos_bonus(int pid, int pteam, int x, int y)
{
	int rank = (pteam == 1) ? y : (7 - y);
	int center_dist = fabs(3.5 - x) + fabs(3.5 - y);

	switch(pid)
	{
		case piece__Pawn:
			return rank * 12 + (4 - fabs(3.5 - x)) * 4;
		case piece__Knight:
		case piece__Bishop:
			return (7 - center_dist) * 8 + (rank >= 1 ? 15 : 0);
		case piece__Rook:
			return (rank == 6 ? 25 : 0) + (4 - fabs(3.5 - x)) * 3;
		case piece__Queen:
			return (7 - center_dist) * 3;
		case piece__King:
			// Keep king safe on back rank early/midgame
			return (rank == 0) ? 20 : -rank * 10;
		default:
			return 0;
	}
}

entity chess_ai_grid[64];
entity chess_ai_pieces[32];
int chess_ai_piece_count;

// Populate a fast 64-square lookup table once at the start of the AI's turn
void chess_ai_build_cache(entity minigame)
{
	for(int i = 0; i < 64; ++i)
		chess_ai_grid[i] = NULL;
	chess_ai_piece_count = 0;

	entity e = NULL;
	while ( ( e = findfloat(e, minigame_id, minigame.minigame_id) ) )
	{
		if(e.classname != "minigame_board_piece")
			continue;
		int x = minigame_tile_letter(e.netname);
		int y = minigame_tile_number(e.netname);
		chess_ai_grid[y * 8 + x] = e;
		if(chess_ai_piece_count < 32)
		{
			chess_ai_pieces[chess_ai_piece_count] = e;
			++chess_ai_piece_count;
		}
	}
}

// Fast geometry pre-filter so we don't allocate strings or call chess_move_try for impossible squares
bool chess_ai_can_reach_geom(int pid, int pteam, int fx, int fy, int tx, int ty)
{
	int dx = tx - fx;
	int dy = ty - fy;
	if(!dx && !dy) return false;
	int adx = fabs(dx);
	int ady = fabs(dy);

	switch(pid)
	{
		case piece__Pawn:
		{
			int dir = (pteam == 1) ? 1 : -1;
			if(dy == dir && (adx == 0 || adx == 1)) return true;
			if(dy == dir * 2 && adx == 0) return true;
			return false;
		}
		case piece__Knight:
			return (dx && dy && (adx + ady == 3));
		case piece__Bishop:
			return (adx == ady);
		case piece__Rook:
			return (!dx != !dy);
		case piece__Queen:
			return (adx == ady || !dx != !dy);
		case piece__King:
			return ((adx == 0 || adx == 1) && (ady == 0 || ady == 1)) || (adx == 2 && ady == 0);
		default:
			return false;
	}
}

// Evaluate the worst immediate counter-capture the opponent could make after our move
int chess_ai_best_enemy_capture(entity minigame, int my_team, entity ignore_captured)
{
	int max_loss = 0;

	for(int i = 0; i < chess_ai_piece_count; ++i)
	{
		entity enemy_p = chess_ai_pieces[i];
		if(enemy_p.team == my_team || enemy_p == ignore_captured)
			continue;

		int fx = minigame_tile_letter(enemy_p.netname);
		int fy = minigame_tile_number(enemy_p.netname);

		for(int j = 0; j < chess_ai_piece_count; ++j)
		{
			entity my_p = chess_ai_pieces[j];
			if(my_p.team != my_team)
				continue;

			int val = chess_ai_piece_value(my_p.chess_id);
			if(max_loss >= val)
				continue;

			int tx = minigame_tile_letter(my_p.netname);
			int ty = minigame_tile_number(my_p.netname);

			if(!chess_ai_can_reach_geom(enemy_p.chess_id, enemy_p.team, fx, fy, tx, ty))
				continue;

			int r = chess_move_try(minigame, enemy_p.netname, my_p.netname, false, ignore_captured, false);
			if(CHESS_GOOD_MOVE(r))
			{
				max_loss = val;
			}
		}
	}
	return max_loss;
}

void chess_ai_think(entity this)
{
	entity minigame = this.owner;
	if(!minigame || !(minigame.minigame_flags & CHESS_TURN_MOVE))
		return;

	if((minigame.minigame_flags & CHESS_TURN_TEAM) != this.team)
		return;

	chess_ai_build_cache(minigame);

	// Locate enemy king once instead of looping inside every candidate move
	entity enemy_king = NULL;
	for(int i = 0; i < chess_ai_piece_count; ++i)
	{
		entity kp = chess_ai_pieces[i];
		if(kp.team != this.team && kp.chess_id == piece__King)
		{
			enemy_king = kp;
			break;
		}
	}

	int best_score = -999999;
	RandomSelection_Init();

	for(int i = 0; i < chess_ai_piece_count; ++i)
	{
		entity p = chess_ai_pieces[i];
		if(p.team != this.team)
			continue;

		int fx = minigame_tile_letter(p.netname);
		int fy = minigame_tile_number(p.netname);

		for(int ty = 0; ty < CHESS_NUM_CNT; ++ty)
		for(int tx = 0; tx < CHESS_LET_CNT; ++tx)
		{
			// Fast pre-filter: skip ~85% of squares before building any strings
			if(!chess_ai_can_reach_geom(p.chess_id, this.team, fx, fy, tx, ty))
				continue;

			entity occupant = chess_ai_grid[ty * 8 + tx];
			if(occupant && occupant.team == this.team)
				continue;

			string dest = minigame_tile_buildname(tx, ty);

			if(p.chess_id == piece__King && chess_king_checkspot(minigame, p, dest))
				continue;

			int r = chess_move_try(minigame, p.netname, dest, true, NULL, false);
			if(!CHESS_GOOD_MOVE(r))
				continue;

			if(chess_check_king_in_spot(minigame, p.netname, dest))
				continue;

			int score = 0;

			// 1. Capture value via O(1) grid lookup
			entity victim = occupant;
			if(victim)
				score += chess_ai_piece_value(victim.chess_id);
			else if(p.chess_id == piece__Pawn && fx != tx && fy != ty)
			{
				victim = chess_ai_grid[fy * 8 + tx];
				if(victim)
					score += chess_ai_piece_value(piece__Pawn);
			}

			// 2. Promotion & Castling bonuses
			if(r == response__Promotion)
				score += 800;
			else if(r == response__CastleK || r == response__CastleQ)
				score += 60;

			// 3. Positional delta
			score += chess_ai_pos_bonus(p.chess_id, this.team, tx, ty)
			       - chess_ai_pos_bonus(p.chess_id, this.team, fx, fy);

			// 4. Simulate move temporarily
			string orig_pos = p.netname;
			p.netname = dest;

			score -= chess_ai_best_enemy_capture(minigame, this.team, victim);

			if(enemy_king && chess_check_with_ignore(minigame, enemy_king, victim))
				score += 45;

			p.netname = orig_pos;

			if(score >= best_score + 1)
			{
				best_score = score;
				RandomSelection_Init();
				RandomSelection_AddString(strcat(p.netname, " ", dest), 1, 1);
			}
			else if(score == best_score)
			{
				RandomSelection_AddString(strcat(p.netname, " ", dest), 1, 1);
			}
		}
	}

	if(RandomSelection_chosen_string != "")
	{
		tokenize_console(RandomSelection_chosen_string);
		chess_move(minigame, this, argv(0), argv(1), "q");
	}
}

entity chess_ai_spawn(entity minigame, int pteam)
{
	entity ai = msle_spawn(minigame, new(pong_ai));
	ai.minigame_players = ai;
	ai.team = pteam;
	setthink(ai, chess_ai_think);
	minigame.chess_ai = ai;
	return ai;
}

void chess_next_match(entity minigame, entity player)
{
	// Only allow rematch after a win, draw, or pending rematch confirmation
	if(!(minigame.minigame_flags & (CHESS_TURN_WIN | CHESS_TURN_DRAW | CHESS_TURN_NEXT)))
		return;

	// In multiplayer (no AI), require both players to click Next Match
	if(!minigame.chess_ai)
	{
		if(minigame.minigame_flags & (CHESS_TURN_WIN | CHESS_TURN_DRAW))
		{
			minigame.minigame_flags = CHESS_TURN_NEXT | player.team;
			minigame_server_sendflags(minigame, MINIG_SF_UPDATE);
			return;
		}
		else if((minigame.minigame_flags & CHESS_TURN_NEXT) && (minigame.minigame_flags & player.team))
		{
			// Same player clicked twice; keep waiting for opponent
			return;
		}
	}

	// Clear existing board pieces immediately
	entity e = NULL;
	while( (e = findfloat(e, minigame_id, minigame.minigame_id)) )
	{
		if(e.classname == "minigame_board_piece")
		{
			chess_remove_piece(e);
		}
		else if(e.classname == "minigame_player" && e.team != CHESS_SPECTATOR_TEAM)
		{
			// Swap White (1) and Black (2) for the new match
			e.team = minigame_next_team(e.team, CHESS_TEAMS);
			minigame_server_sendflags(e, CHESS_SF_TEAM);
		}
	}

	if(minigame.chess_ai)
	{
		minigame.chess_ai.team = minigame_next_team(minigame.chess_ai.team, CHESS_TEAMS);
		minigame_server_sendflags(minigame.chess_ai, CHESS_SF_TEAM);
	}

	strfree(minigame.chess_last_from);
	strfree(minigame.chess_last_to);

	// White (Team 1) always moves first in Chess
	minigame.minigame_flags = CHESS_TURN_MOVE | CHESS_TURN_TEAM1;
	chess_setup_pieces(minigame);

	// If the AI is now White (Team 1), trigger its opening move
	if(minigame.chess_ai && minigame.chess_ai.team == CHESS_TURN_TEAM1)
		minigame.chess_ai.nextthink = time + 0.5;
}

// required function, handle server side events
int chess_server_event(entity minigame, string event, ...)
{
	switch(event)
	{
		case "start":
		{
			chess_setup_pieces(minigame);
			minigame.minigame_flags = (CHESS_TURN_MOVE | CHESS_TURN_TEAM1);
			return true;
		}
		case "end":
		{
			entity e = NULL;
			while( (e = findfloat(e, minigame_id, minigame.minigame_id)) )
			if(e.classname == "minigame_board_piece")
			{
				strfree(e.netname);
				delete(e);
			}
			if(minigame.chess_ai)
			{
				delete(minigame.chess_ai);
				minigame.chess_ai = NULL;
			}
			strfree(minigame.chess_last_from);
			strfree(minigame.chess_last_to);
			return false;
		}
		case "join":
		{
			int pl_num = minigame_count_players(minigame);

			// Don't allow joining a singleplayer match as a player (allow spectating)
			if(minigame.chess_ai && pl_num >= 1)
				return CHESS_SPECTATOR_TEAM;

			// Don't allow more than 2 players
			if(pl_num >= CHESS_TEAMS) { return CHESS_SPECTATOR_TEAM; }

			// Get the right team
			if(minigame.minigame_players)
				return minigame_next_team(minigame.minigame_players.team, CHESS_TEAMS);

			// Team 1 by default
			return 1;
		}
		case "cmd":
		{
			entity player = ...(0,entity);
			bool event_blocked = (player.team == CHESS_SPECTATOR_TEAM);
			switch(argv(0))
			{
				case "move":
					if(event_blocked)
						return true;
					chess_move(minigame, ...(0,entity), (...(1,int) >= 3 ? argv(1) : string_null), (...(1,int) >= 3 ? argv(2) : string_null), (...(1,int) >= 4 ? strtolower(argv(3)) : string_null));
					return true;
				case "next":
					if(event_blocked)
						return true;
					chess_next_match(minigame, player);
					return true;
				case "singleplayer":
					if(event_blocked)
						return true;
					if(!minigame.chess_ai && minigame_count_players(minigame) == 1)
					{
						int aiteam = minigame_next_team(minigame.minigame_players.team, CHESS_TEAMS);
						entity ai = chess_ai_spawn(minigame, aiteam);
						if(minigame.minigame_flags == (CHESS_TURN_MOVE | aiteam))
						{
							setthink(ai, chess_ai_think);
							ai.nextthink = time + 0.5;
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
			if(sent.classname == "minigame_board_piece")
			{
				WriteByte(MSG_ENTITY,sent.chess_id);
				if(sf & MINIG_SF_UPDATE)
				{
					int sendf = 0;
					if(sent.chess_passant)
						sendf |= BIT(0);
					if(sent.chess_moved)
						sendf |= BIT(1);
					if(sent.chess_king_checked)
						sendf |= BIT(2);
					WriteByte(MSG_ENTITY,sendf);
				}
			}
			if(sent.classname == "minigame" && (sf & CHESS_SF_LASTMOVE))
			{
				WriteString(MSG_ENTITY, sent.chess_last_from);
				WriteString(MSG_ENTITY, sent.chess_last_to);
			}
			if((sent.classname == "minigame_player" || sent.classname == "pong_ai") && (sf & CHESS_SF_TEAM))
			{
				WriteByte(MSG_ENTITY, sent.team);
			}
			return false;
		}
	}
	
	return false;
}


#elif defined(CSQC)

entity chess_curr_piece; // identifier for the currently selected piece
string chess_curr_pos; // identifier of the tile under the mouse
vector chess_boardpos; // HUD board position
vector chess_boardsize;// HUD board size

LinkedList chess_available_moves;
.int chess_avail_type;

int chess_curr_promotion;

entity chess_spawn_list_item(entity minigame, string pos, int resp)
{
	entity e = new(chess_list_item);
	e.netname = strzone(pos);
	e.chess_avail_type = resp;
	e.enemy = chess_find_piece(minigame, pos, NULL);
	LL_PUSH(chess_available_moves, e);
	return e;
}

void chess_set_curr_piece(entity minigame, entity piece)
{
	// if there was already a current piece, remove what was left of it
	if(chess_curr_piece)
	{
		LL_DELETE(chess_available_moves,
		{
			strfree(it.netname);
		});
	}

	chess_curr_piece = piece;
	if(!chess_curr_piece) return;

	chess_available_moves = LL_NEW();
	minigame.chess_nexteam = minigame_self.team; // may or may not still be needed for the move checks

	string tpos = string_null;

	int i, j;
	for(i = 0; i < CHESS_NUM_CNT; ++i)
	for(j = 0; j < CHESS_LET_CNT; ++j)
	{
		string newpos = minigame_tile_buildname(j, i);
		if(newpos == chess_curr_piece.netname) continue;
		int r = chess_move_try(minigame, chess_curr_piece.netname, newpos, true, NULL, false);

		if(CHESS_GOOD_MOVE(r))
		{
			if(chess_curr_piece.chess_id == piece__King)
			if(chess_king_checkspot(minigame, chess_curr_piece, newpos))
				continue;
			if(chess_check_king_in_spot(minigame, chess_curr_piece.netname, newpos))
				continue;

			switch (r)
			{
				case response__CastleK:
					tpos = minigame_tile_buildname(j + 1, i);

					chess_spawn_list_item(minigame, tpos, r);
					chess_spawn_list_item(minigame, newpos, r);
					break;
				case response__CastleQ:
					tpos = minigame_tile_buildname(j - 2, i);

					chess_spawn_list_item(minigame, tpos, r);
					chess_spawn_list_item(minigame, newpos, r);
					break;
				case response__Promotion:
				case response__Ok:
					chess_spawn_list_item(minigame, newpos, r);

					int letter = minigame_tile_letter(chess_curr_piece.netname);
					int number = minigame_tile_number(chess_curr_piece.netname);

					int to_number = minigame_tile_number(newpos);
					int to_letter = minigame_tile_letter(newpos);

					entity thepiece = NULL;

					if(chess_curr_piece.chess_id == piece__Pawn)
					if(to_number != number && to_letter != letter)
					{
						int ang = 0;
						if(letter + 1 == to_letter)
							ang = 1;
						if(letter - 1 == to_letter)
							ang = -1;

						thepiece = chess_find_piece(minigame, minigame_tile_buildname(letter + ang, number), NULL);
						if(!thepiece.chess_passant || thepiece.team == chess_curr_piece.team)
							thepiece = NULL; // revert what we did, it's no use
					}
					if(thepiece)
						chess_spawn_list_item(minigame, thepiece.netname, r);
					break;
			}
		}
	}
}

// Required function, draw the game board
void chess_hud_board(vector pos, vector mySize)
{
	minigame_hud_fitsqare(pos, mySize);
	chess_boardpos = pos;
	chess_boardsize = mySize;
	
	minigame_hud_simpleboard(pos,mySize,minigame_texture("chess/board"));

	vector tile_size = minigame_hud_denormalize_size('1 1 0' / CHESS_TILE_SIZE,pos,mySize);
	vector tile_pos = '0 0 0';

	entity thepiece = chess_find_piece(active_minigame, chess_curr_pos, NULL);

	if((active_minigame.minigame_flags & CHESS_TURN_TEAM) == minigame_self.team )
	if(chess_valid_tile(chess_curr_pos))
	if(thepiece.team == minigame_self.team || !thepiece)
	{
		tile_pos = minigame_tile_pos(chess_curr_pos,CHESS_NUM_CNT,CHESS_LET_CNT);
		tile_pos = minigame_hud_denormalize(tile_pos,pos,mySize);

		//entity isthere = thepiece;

		//if(isthere)
			minigame_drawpic_centered(tile_pos,
					minigame_texture("chess/tile_available"),
					tile_size, '0.5 0.5 0.5', panel_fg_alpha, DRAWFLAG_NORMAL);
	}

	// Highlight the last move's origin and destination squares
	if(chess_valid_tile(active_minigame.chess_last_from))
	{
		tile_pos = minigame_tile_pos(active_minigame.chess_last_from, CHESS_NUM_CNT, CHESS_LET_CNT);
		tile_pos = minigame_hud_denormalize(tile_pos, pos, mySize);
		minigame_drawpic_centered(tile_pos,
			minigame_texture("chess/tile_selected"),
			tile_size, '1 0.85 0.2', panel_fg_alpha * 0.45, DRAWFLAG_ADDITIVE);
	}
	if(chess_valid_tile(active_minigame.chess_last_to))
	{
		tile_pos = minigame_tile_pos(active_minigame.chess_last_to, CHESS_NUM_CNT, CHESS_LET_CNT);
		tile_pos = minigame_hud_denormalize(tile_pos, pos, mySize);
		minigame_drawpic_centered(tile_pos,
			minigame_texture("chess/tile_selected"),
			tile_size, '1 0.85 0.2', panel_fg_alpha * 0.65, DRAWFLAG_ADDITIVE);
	}

	FOREACH_ENTITY_FLOAT_ORDERED(minigame_id, active_minigame.minigame_id,
	{
		if ( it.classname == "minigame_board_piece" )
		{
			tile_pos = minigame_tile_pos(it.netname,CHESS_NUM_CNT,CHESS_LET_CNT);
			tile_pos = minigame_hud_denormalize(tile_pos,pos,mySize);

			vector tile_color = '1 1 1';

			if(it.netname == chess_curr_pos)
			if(chess_curr_piece || it.team != minigame_self.team)
			if(chess_curr_piece.netname != chess_curr_pos)
			{
				minigame_drawpic_centered( tile_pos,  
						minigame_texture(((it.team != minigame_self.team) ? "chess/tile_active" : "chess/tile_selected")),
						tile_size, tile_color, panel_fg_alpha, DRAWFLAG_NORMAL );
			}
			if(it == chess_curr_piece)
			{
				minigame_drawpic_centered( tile_pos,  
						minigame_texture("chess/tile_selected"),
						tile_size, tile_color, panel_fg_alpha, DRAWFLAG_ADDITIVE );
			}
			else if(it.chess_king_checked)
			{
				minigame_drawpic_centered( tile_pos,  
						minigame_texture("chess/tile_active"),
						tile_size, tile_color, panel_fg_alpha, DRAWFLAG_ADDITIVE );
			}

			minigame_drawpic_centered( tile_pos,  
					minigame_texture(sprintf("chess/piece%d-%s", it.team, strtolower(piece_name[it.chess_id]))),
					tile_size, tile_color, panel_fg_alpha, DRAWFLAG_NORMAL );
		}
	});

	if(chess_curr_piece)
	{
		LL_EACH(chess_available_moves, true,
		{
			string pic = ((it.enemy && it.enemy.team != minigame_self.team) ? "chess/tile_active" : "chess/tile_available");
			if(it.chess_avail_type == response__Promotion)
			{
				tile_pos = minigame_tile_pos(it.netname,CHESS_NUM_CNT,CHESS_LET_CNT);
				tile_pos = minigame_hud_denormalize(tile_pos,pos,mySize);
				minigame_drawpic_centered(tile_pos,
					minigame_texture("chess/tile_promoted"),
					tile_size, '1 1 1', panel_fg_alpha * 0.7, DRAWFLAG_NORMAL);
				pic = sprintf("chess/piece%d-%s", minigame_self.team, strtolower(piece_name[chess_curr_promotion]));
			}
			//LOG_DEBUG("Chess: drawing list item at tile: ", it.netname, "\n");
			tile_pos = minigame_tile_pos(it.netname,CHESS_NUM_CNT,CHESS_LET_CNT);
			tile_pos = minigame_hud_denormalize(tile_pos,pos,mySize);
			minigame_drawpic_centered(tile_pos,
				minigame_texture(pic),
				tile_size, '1 1 1', panel_fg_alpha, DRAWFLAG_NORMAL);
		});
	}

	if ( active_minigame.minigame_flags & CHESS_TURN_WIN )
	{
		vector winfs = hud_fontsize*2;
		string player_name = "";
		FOREACH_ENTITY_FLOAT_ORDERED(minigame_id, active_minigame.minigame_id,
		{
			if ( (it.classname == "minigame_player" || it.classname == "pong_ai") && 
					it.team == (active_minigame.minigame_flags & CHESS_TURN_TEAM) )
				player_name = (it.minigame_playerslot ? entcs_GetName(it.minigame_playerslot-1) : _("AI"));
		});
		
		vector win_pos = pos+eY*(mySize_y-winfs_y)/2;
		vector win_sz;
		win_sz = minigame_drawcolorcodedstring_wrapped(mySize_x,win_pos,
			sprintf("%s^7 won the game!",player_name), 
			winfs, 0, DRAWFLAG_NORMAL, 0.5);
		
		drawfill(win_pos-eY*hud_fontsize_y,win_sz+2*eY*hud_fontsize_y,'1 1 1',0.5,DRAWFLAG_ADDITIVE);
		
		minigame_drawcolorcodedstring_wrapped(mySize_x,win_pos,
			sprintf("%s^7 won the game!",player_name), 
			winfs, panel_fg_alpha, DRAWFLAG_NORMAL, 0.5);
	}
}


// Required function, draw the game status panel
void chess_hud_status(vector pos, vector mySize)
{
	HUD_Panel_DrawBg();
	vector ts;
	ts = minigame_drawstring_wrapped(mySize_x,pos,active_minigame.descriptor.message,
		hud_fontsize * 2, '0.25 0.47 0.72', panel_fg_alpha, DRAWFLAG_NORMAL,0.5);
	
	pos_y += ts_y;
	mySize_y -= ts_y;
	
	vector player_fontsize = hud_fontsize * 1.75;
	ts_y = ( mySize_y - 2*player_fontsize_y ) / 2;
	ts_x = mySize_x;
	vector mypos;
	vector tile_size = '48 48 0';

	if(minigame_self.team != CHESS_SPECTATOR_TEAM)
	{
		mypos = pos;
		if ( (active_minigame.minigame_flags&CHESS_TURN_TEAM) == 2 )
			mypos_y  += player_fontsize_y + ts_y;
		drawfill(mypos,eX*mySize_x+eY*player_fontsize_y,'1 1 1',0.5,DRAWFLAG_ADDITIVE);
		mypos_y += player_fontsize_y;
		drawfill(mypos,eX*mySize_x+eY*tile_size_y,'1 1 1',0.25,DRAWFLAG_ADDITIVE);
	}

	entity e;
	FOREACH_MINIGAME_ENTITY(e)
	{
		if ( (e.classname == "minigame_player" || e.classname == "pong_ai") && e.team != CHESS_SPECTATOR_TEAM )
		{
			mypos = pos;
			if ( e.team == 2 )
				mypos_y  += player_fontsize_y + ts_y;
			minigame_drawcolorcodedstring_trunc(mySize_x,mypos,
				(e.minigame_playerslot ? entcs_GetName(e.minigame_playerslot-1) : _("AI")),
				player_fontsize, panel_fg_alpha, DRAWFLAG_NORMAL);
			
			mypos_y += player_fontsize_y;
			//drawpic( mypos,  
					//minigame_texture(strcat("chess/piece",ftos(e.team))),
					//ftile_size, '1 1 1', panel_fg_alpha, DRAWFLAG_NORMAL );
			
			mypos_x += tile_size_x;
		}
	};
}

// Turn a set of flags into a help message
string chess_turn_to_string(int turnflags)
{
	if(minigame_self.team == CHESS_SPECTATOR_TEAM)
		return _("You are spectating");

	if ( turnflags & CHESS_TURN_WIN )
	{
		if ( (turnflags & CHESS_TURN_TEAM) != minigame_self.team )
			return _("You lost! Select \"^1Next Match^7\" on the menu for a rematch!");
		return _("Well done, you win! Select \"^1Next Match^7\" for a rematch!");
	}

	if ( turnflags & CHESS_TURN_DRAW )
		return _("Stalemate! Select \"^1Next Match^7\" on the menu for a rematch!");

	if ( turnflags & CHESS_TURN_NEXT )
	{
		if ( (turnflags & CHESS_TURN_TEAM) != minigame_self.team )
			return _("Select \"^1Next Match^7\" on the menu to confirm the rematch!");
		return _("Wait for your opponent to confirm the rematch");
	}

	if ( turnflags & CHESS_TURN_MOVE )
	{
		if ( (turnflags & CHESS_TURN_TEAM) != minigame_self.team )
			return _("Wait for your opponent to make their move");
		return _("Strategize!");
	}

	return "";
}

// Make the correct move
void chess_make_move(entity minigame)
{
	if ( minigame.minigame_flags == (CHESS_TURN_MOVE|minigame_self.team) )
	{
		entity piece = chess_find_piece(minigame,chess_curr_pos,NULL);
		if(piece.team == minigame_self.team)
			chess_set_curr_piece(minigame, piece);
		else if(chess_curr_piece)
		{
			minigame_cmd("move ", chess_curr_piece.netname, " ", chess_curr_pos, " ", strtolower(piece_name[chess_curr_promotion]));
			chess_set_curr_piece(minigame, NULL);
		}
	}
}

void chess_set_curr_pos(string s)
{
	strfree(chess_curr_pos);
	if ( s )
		s = strzone(s);
	chess_curr_pos = s;
}

void chess_select_promotion(entity minigame, string pos)
{
	if(chess_curr_piece)
	LL_EACH(chess_available_moves, true,
	{
		if(it.chess_avail_type == response__Promotion && it.netname == pos)
		{
			chess_curr_promotion += 1;
			if(chess_curr_promotion >= piece__King)
				chess_curr_promotion = piece__Pawn;
			break;
		}
	});
}

// Required function, handle client events
int chess_client_event(entity minigame, string event, ...)
{
	switch(event)
	{
		case "activate":
		{
			chess_set_curr_pos("");
			chess_curr_promotion = piece__Queen;
			chess_curr_piece = NULL;
			strcpy(minigame.message, chess_turn_to_string(minigame.minigame_flags));
			return false;
		}
		case "deactivate":
		{
			strfree(minigame.message);
			strfree(minigame.chess_last_from);
			strfree(minigame.chess_last_to);
			return false;
		}
		case "key_pressed":
		case "key_released":
		{
			bool event_blocked = ((event == "key_released")
				|| ((minigame.minigame_flags & CHESS_TURN_TEAM) != minigame_self.team));
			if (!(minigame.minigame_flags & CHESS_TURN_WIN))
			{
				switch ( ...(0,int) )
				{
					case K_RIGHTARROW:
					case K_KP_RIGHTARROW:
						if (event_blocked)
							return true;
						if ( ! chess_curr_pos )
							chess_set_curr_pos("e4");
						else
							chess_set_curr_pos( minigame_relative_tile(chess_curr_pos,1,0,CHESS_NUM_CNT,CHESS_LET_CNT));
						return true;
					case K_LEFTARROW:
					case K_KP_LEFTARROW:
						if (event_blocked)
							return true;
						if ( ! chess_curr_pos )
							chess_set_curr_pos("c4");
						else
							chess_set_curr_pos(minigame_relative_tile(chess_curr_pos,-1,0,CHESS_NUM_CNT,CHESS_LET_CNT));
						return true;
					case K_UPARROW:
					case K_KP_UPARROW:
						if (event_blocked)
							return true;
						if ( ! chess_curr_pos )
							chess_set_curr_pos("d5");
						else
							chess_set_curr_pos(minigame_relative_tile(chess_curr_pos,0,1,CHESS_NUM_CNT,CHESS_LET_CNT));
						return true;
					case K_DOWNARROW:
					case K_KP_DOWNARROW:
						if (event_blocked)
							return true;
						if ( ! chess_curr_pos )
							chess_set_curr_pos("d3");
						else
							chess_set_curr_pos(minigame_relative_tile(chess_curr_pos,0,-1,CHESS_NUM_CNT,CHESS_LET_CNT));
						return true;
					case K_ENTER:
					case K_KP_ENTER:
						if (event_blocked)
							return true;
						chess_make_move(minigame);
						return true;
					case K_SPACE:
						if (event_blocked)
							return true;
						chess_select_promotion(minigame, chess_curr_pos);
						return true;
				}
			}

			return false;
		}
		case "mouse_pressed":
		{
			if(minigame_self.team == CHESS_SPECTATOR_TEAM)
				return false;
			if(...(0,int) == K_MOUSE1)
			{
				chess_make_move(minigame);
				return true;
			}
			else if(...(0,int) == K_MOUSE2)
			{
				chess_select_promotion(minigame, chess_curr_pos);
				return true;
			}

			return false;
		}
		case "mouse_moved":
		{
			vector mouse_pos = minigame_hud_normalize(mousepos,chess_boardpos,chess_boardsize);
			if ( minigame.minigame_flags == (CHESS_TURN_MOVE|minigame_self.team) )
			{
				chess_set_curr_pos(minigame_tile_name(mouse_pos,CHESS_NUM_CNT,CHESS_LET_CNT));
			}
			if ( ! chess_valid_tile(chess_curr_pos) )
				chess_set_curr_pos(string_null);

			return true;
		}
		case "network_receive":
		{
			entity sent = ...(0,entity);
			int sf = ...(1,int);
			if ( sent.classname == "minigame" )
			{
				if ( sf & MINIG_SF_UPDATE )
				{
					strcpy(sent.message, chess_turn_to_string(sent.minigame_flags));
					if ( sent.minigame_flags & minigame_self.team )
					{
						if(sent.minigame_flags & CHESS_TURN_NEXT)
							chess_set_curr_piece(minigame, NULL);
						minigame_prompt();
					}
					else
						chess_set_curr_piece(minigame, NULL);
				}
				if ( sf & CHESS_SF_LASTMOVE )
				{
					strcpy(sent.chess_last_from, ReadString());
					strcpy(sent.chess_last_to, ReadString());
				}
			}
			if(sent.classname == "minigame_board_piece")
			{
				sent.chess_id = ReadByte();

				if(sf & MINIG_SF_UPDATE)
				{
					int sendf = ReadByte();
					sent.chess_passant = (sendf & BIT(0));
					sent.chess_moved = (sendf & BIT(1));
					sent.chess_king_checked = (sendf & BIT(2));
				}
			}
			if((sent.classname == "minigame_player" || sent.classname == "pong_ai") && (sf & CHESS_SF_TEAM))
			{
				sent.team = ReadByte();
			}

			return false;
		}
		case "menu_show":
		{
			HUD_MinigameMenu_CustomEntry(...(0,entity),_("Next Match"),"next");
			HUD_MinigameMenu_CustomEntry(...(0,entity),_("Single Player"),"singleplayer");
			return false;
		}
		case "menu_click":
		{
			string cmd = ...(0,string);
			if(cmd == "next")
				minigame_cmd("next");
			else if(cmd == "singleplayer")
				minigame_cmd("singleplayer");
			return false;
		}
	}

	return false;
}

#endif