// A PICO-8 machine in the client's game code: it runs PICO-8 carts, Lua and all, and draws their 128 by 128 screen
// on the HUD. The cart is compiled by the code workshop (web/qc/pico-8.js) into a program of nodes, data/p8/<cart>.txt,
// which this file reads and runs as a tree: each Lua expression and statement a node entity, evaluated by p8_eval
// and p8_exec. tools/pico-8/pico-8.mjs is the reference interpreter, in JavaScript, which this one is checked against: the
// same cart for the same frames with the same buttons gives the same screen (cl_cmd p8_bench, node tools/pico-8/pico-8.mjs
// bench). PICO-8's font and palette are Lexaloffle's, released under CC0.
//
// The buttons are the player's keys: W A S D (or the arrows bound to moving) for PICO-8's arrows, jump (Space) for O
// and fire for X. The player stands still while the machine runs (chip8.qc).
//
// Commands (through cl_cmd):
//   p8_load <cart>         reads data/p8/<cart>.txt and starts it (the template starts the first cart it has)
//   p8_bench <n> [keys]    runs the cart n frames as fast as it can with the buttons given (a hex mask a frame,
//                          space between, the last held: "0 0 2 2 10"), then prints "p8 bench ...", as
//                          node tools/pico-8/pico-8.mjs bench <cart.p8> <n> [keys] does
//   p8_screen              prints the screen as 128 lines of hex digits, "p8| " before each (for tests)
//
// How it is built:
//   - A value is three things: a type (P8_NIL, P8_BOOL, P8_NUM, P8_STR, P8_TAB, P8_FUN, P8_BUI, P8_CELL), a number
//     (a number's value, a boolean's 0 or 1, a builtin's id) and an entity (a string, a table, a closure, a cell, a
//     builtin's state). p8_eval leaves its value in p8_t, p8_n, p8_e.
//   - A call's frame is an entity with 64 slots, each three fields (p8_s0t, p8_s0n, p8_s0e ...); a local's node
//     holds its slot's three fields (p8_ft, p8_fn, p8_fe), so a local is read without a search. Arguments are
//     evaluated straight into the callee's frame: each node of an argument list holds the fields of its place
//     (p8_pt, p8_pn, p8_pe). Frames come from a free list.
//   - A local that a function inside captures lives in a cell, which the closure keeps in its own slot fields.
//   - A table's entries are entities in one hash of 4096 chains (p8_hb), keyed by the table and the key, and in a
//     list per table in the order they were made (pairs goes along it). An entry set to nil stays until the frame
//     ends, so pairs can go on past it, as in the reference.
//   - Numbers use PICO-8's signed 16.16 format, with exact limbs when a QuakeC float cannot hold all the bits.
//   - Garbage: tables, strings, closures and cells made while a cart runs are on one list; between frames (when no
//     Lua code is running, so the globals are all there is) what the globals do not reach is removed.
//   - A Lua error stops the cart and shows its message; p8_flow carries break, return, goto and errors out of the
//     tree. A frame that runs more than 4 million nodes stops with an error, as a frame that never ends would.
#include "pico8.qh"
#ifdef CSQC
#include "trig.qh"
entity p8_sine_rows[32];
float p8_trig(float x, entity exact, bool cosine);
float p8_trig_lo(float lo, bool cosine);

const float P8_NIL = 0, P8_BOOL = 1, P8_NUM = 2, P8_STR = 3, P8_TAB = 4, P8_FUN = 5, P8_BUI = 6, P8_CELL = 7, P8_THR = 8;
const float P8_STEP_LIMIT = 50000;
const float P8_INIT_YIELD = 8000;
const float P8_FRAME_YIELD = 20000;
const float P8_INIT_TOTAL_LIMIT = 8000000;
const float P8_FRAME_TOTAL_LIMIT = 4000000;
const string P8_FONT = "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000007070707070007070700000705070000050205000005000500000505050004060706040103070301070101010000040404070507020702000002000000000001020000000303050500000002050200000000000000020202000205050000000507050705070306070205040201050303060507020100000002010101020204040402050207020500020702000000000201000007000000000000020402020201070505050703020202070704070107070406040705050704040701070407010107050707040404040705070507070507040400020002000002000201040201020400070007000102040201070406000202050501060006050705000303050700060101060003050503000703010600070301010006010507000505070500070202070007020203000503050500010101060007070505000305050500060505030006050701000205030600030503050006010403000702020200050505060005050702000505070700050202050005070403000704010703010101030102020204060404040602050000000000000007020400000007050705050705030507060101010603050505070701030107070103010106010105070505070505070202020707020202030505030505010101010707070505050305050505060505050307050701010205050306070503050506010704030702020202050505050605050507020505050707050502050505050704070704020107060203020602020202020302060203000407010000020502007f7f7f7f7f552a552a55417f5d5d3e3e6363773e1144114411043c1c1e101c2e3e3e1c363e3e1c081c3677361c1c1c3e1c141c3e7f2a3a3e6763673e7f5d7f417f3808080e0e3e636b633e081c3e1c0800005500003e7363733e081c7f3e223e1c081c3e3e7763633e000552200000112a44003e6b776b3e7f007f007f55555555550e041e2d2611212125020c1e20201c081e08241a4e043e4526225f12120a1e083c1106100c020c10227a2222121e2000023c083c10020c020202221c083e080c08123f12021c3c107e043802073202320f020e101c3e404020183e10080810083804023c32071278187a42020a72093e4b6d661a272273323c4a494946123a123a1a236222221c0c00082a4d000c1221407d79113d5d3e3c081e2e06247e2610244e04463c0a3c5a46301e041e4438143e2408083a56523008041c041e0608023e201c22222620183e1824723004362c26643e182442301a272223120e641c28780402062b1900000e1008000a1f120400040f150d00040c060e3e2014040230080e0808083e2220183e0808083e107e181412043e242232083e083e083c24221008047c1210083e2020203e247e242010062026100c3e20101826043e240438222420100c3e222d300c1c083e08042a2a20100c1c003e080404041c2404083e080804001c00003e3e2028102c083e305e08202020100e1024244442021e02021c3e2020100c0c12214000083e082a2a3e201408103c003e001e080424427e40281068061e041e043c043e2404041c1010103e1e101e101e3e003e201824242420101414145432020222120e3e2222223e3e2220100c3e203c2018062020100e001510080600041e140400000c081e001c18101c08046310080810630408";

// the node ops (pico-8.js OP)
const float O_NIL = 1, O_TRUE = 2, O_FALSE = 3, O_NUM = 4, O_STR = 5, O_VARARG = 6, O_LOCAL = 7, O_UPVAL = 8, O_GLOBAL = 9;
const float O_INDEX = 10, O_CALL = 11, O_METHOD = 12, O_FUNC = 13, O_TABLE = 14, O_ITEM = 15, O_KEYITEM = 16, O_PAREN = 17;
const float O_AND = 18, O_OR = 19, O_BIN = 20, O_UN = 21;
const float O_LOCALS = 30, O_ASSIGN = 31, O_CALLST = 32, O_DO = 33, O_WHILE = 34, O_REPEAT = 35, O_IF = 36, O_NUMFOR = 37;
const float O_GENFOR = 38, O_RETURN = 39, O_BREAK = 40, O_OPSET = 41, O_GOTO = 42, O_LABEL = 43;
const float O_SLOT = 50, O_PROTO = 51, O_UPV = 52;

// ---- entities' fields
.float p8_kind;                       // what an entity of the machine is: 1 node, 2 string, 3 table, 4 closure, 5 cell, 6 entry, 7 frame, 8 state, 9 fix32, 10 arrchunk, 11 arrdir
.float p8_op, p8_num, p8_x, p8_src_line;  // a node (p8_src_line = 1-based Lua source line, also caller line on frames)
.entity p8_a, p8_b, p8_c, p8_d, p8_nx, p8_k, p8_sl;   // its nodes; p8_k a string constant it names; p8_sl a for's slot
.float p8_multi;                      // a node whose values all count when it ends a list (a call, ...)
..float p8_ft, p8_fn;                 // a local's, or an upvalue's, slot fields
..entity p8_fe;
..float p8_pt, p8_pn;                 // the fields of a node's place in its list
..entity p8_pe;
..entity p8_ke_f;                     // O_INDEX inline cache key field pointer (distinct from p8_pe arg slot!)
.float p8_i2;                         // O_INDEX secondary polymorphic cache slot
..entity p8_ke_f2;
..float p8_ft2, p8_fn2;
..entity p8_fe2;
.string p8_str;                       // a string (empty when chunked in p8_sbuf)
.float p8_hash, p8_bin, p8_sbuf;      // hash (-1 before needed); p8_sbuf > 0 holds (bufhandle + 1) with exact byte length in p8_bin
.float p8_id, p8_len, p8_maxk, p8_amax, p8_ctab_id;   // table/closure id, length, max numeric key, chunked array page count, lazy ctab slot
.entity p8_first, p8_last, p8_meta, p8_arr;   // a table's entries in order, metatable, chunked array dir (32..16383)
.float p8_tomb;                       // a table with entries set to nil, on the list p8_tombs
.entity p8_tnx;
.entity p8_tab;                       // an entry: its table, key, value (p8_vt, p8_vn, p8_ve, which a cell has too)
.float p8_kt, p8_kn, p8_vt, p8_vn;
.entity p8_ke, p8_ve;
.entity p8_hnx, p8_lnx, p8_lpv;       // its next in the hash chain, the table's next and previous
.entity p8_proto;                     // a closure's function
.entity p8_cl, p8_va, p8_apv;         // a frame's closure, extra args, and call-stack parent link
.float p8_vac;                        // how many
.entity p8_free;                      // the next free frame
.entity p8_gnx;                       // the next on the garbage list
.float p8_mark;
.entity p8_gray;
.float p8_i0, p8_i1;                  // a builtin's state: all()'s place and count
.entity p8_st;
.float p8_vararg;                    // a function's node: it takes ...

// GEN SLOTS BEGIN (64 slots, written by a script)
.float p8_s0t, p8_s0n; .entity p8_s0e;
.float p8_s1t, p8_s1n; .entity p8_s1e;
.float p8_s2t, p8_s2n; .entity p8_s2e;
.float p8_s3t, p8_s3n; .entity p8_s3e;
.float p8_s4t, p8_s4n; .entity p8_s4e;
.float p8_s5t, p8_s5n; .entity p8_s5e;
.float p8_s6t, p8_s6n; .entity p8_s6e;
.float p8_s7t, p8_s7n; .entity p8_s7e;
.float p8_s8t, p8_s8n; .entity p8_s8e;
.float p8_s9t, p8_s9n; .entity p8_s9e;
.float p8_s10t, p8_s10n; .entity p8_s10e;
.float p8_s11t, p8_s11n; .entity p8_s11e;
.float p8_s12t, p8_s12n; .entity p8_s12e;
.float p8_s13t, p8_s13n; .entity p8_s13e;
.float p8_s14t, p8_s14n; .entity p8_s14e;
.float p8_s15t, p8_s15n; .entity p8_s15e;
.float p8_s16t, p8_s16n; .entity p8_s16e;
.float p8_s17t, p8_s17n; .entity p8_s17e;
.float p8_s18t, p8_s18n; .entity p8_s18e;
.float p8_s19t, p8_s19n; .entity p8_s19e;
.float p8_s20t, p8_s20n; .entity p8_s20e;
.float p8_s21t, p8_s21n; .entity p8_s21e;
.float p8_s22t, p8_s22n; .entity p8_s22e;
.float p8_s23t, p8_s23n; .entity p8_s23e;
.float p8_s24t, p8_s24n; .entity p8_s24e;
.float p8_s25t, p8_s25n; .entity p8_s25e;
.float p8_s26t, p8_s26n; .entity p8_s26e;
.float p8_s27t, p8_s27n; .entity p8_s27e;
.float p8_s28t, p8_s28n; .entity p8_s28e;
.float p8_s29t, p8_s29n; .entity p8_s29e;
.float p8_s30t, p8_s30n; .entity p8_s30e;
.float p8_s31t, p8_s31n; .entity p8_s31e;
.float p8_s32t, p8_s32n; .entity p8_s32e;
.float p8_s33t, p8_s33n; .entity p8_s33e;
.float p8_s34t, p8_s34n; .entity p8_s34e;
.float p8_s35t, p8_s35n; .entity p8_s35e;
.float p8_s36t, p8_s36n; .entity p8_s36e;
.float p8_s37t, p8_s37n; .entity p8_s37e;
.float p8_s38t, p8_s38n; .entity p8_s38e;
.float p8_s39t, p8_s39n; .entity p8_s39e;
.float p8_s40t, p8_s40n; .entity p8_s40e;
.float p8_s41t, p8_s41n; .entity p8_s41e;
.float p8_s42t, p8_s42n; .entity p8_s42e;
.float p8_s43t, p8_s43n; .entity p8_s43e;
.float p8_s44t, p8_s44n; .entity p8_s44e;
.float p8_s45t, p8_s45n; .entity p8_s45e;
.float p8_s46t, p8_s46n; .entity p8_s46e;
.float p8_s47t, p8_s47n; .entity p8_s47e;
.float p8_s48t, p8_s48n; .entity p8_s48e;
.float p8_s49t, p8_s49n; .entity p8_s49e;
.float p8_s50t, p8_s50n; .entity p8_s50e;
.float p8_s51t, p8_s51n; .entity p8_s51e;
.float p8_s52t, p8_s52n; .entity p8_s52e;
.float p8_s53t, p8_s53n; .entity p8_s53e;
.float p8_s54t, p8_s54n; .entity p8_s54e;
.float p8_s55t, p8_s55n; .entity p8_s55e;
.float p8_s56t, p8_s56n; .entity p8_s56e;
.float p8_s57t, p8_s57n; .entity p8_s57e;
.float p8_s58t, p8_s58n; .entity p8_s58e;
.float p8_s59t, p8_s59n; .entity p8_s59e;
.float p8_s60t, p8_s60n; .entity p8_s60e;
.float p8_s61t, p8_s61n; .entity p8_s61e;
.float p8_s62t, p8_s62n; .entity p8_s62e;
.float p8_s63t, p8_s63n; .entity p8_s63e;
var .float p8_gft;
var .float p8_gfn;
var .entity p8_gfe;
// slot k's three fields into p8_gft, p8_gfn, p8_gfe (a search of six steps)
void p8_slotf(float k)
{
	if (k < 32)
		if (k < 16)
			if (k < 8)
				if (k < 4)
					if (k < 2)
						if (k < 1)
							{ p8_gft = p8_s0t; p8_gfn = p8_s0n; p8_gfe = p8_s0e; return; }
						else
							{ p8_gft = p8_s1t; p8_gfn = p8_s1n; p8_gfe = p8_s1e; return; }
					else
						if (k < 3)
							{ p8_gft = p8_s2t; p8_gfn = p8_s2n; p8_gfe = p8_s2e; return; }
						else
							{ p8_gft = p8_s3t; p8_gfn = p8_s3n; p8_gfe = p8_s3e; return; }
				else
					if (k < 6)
						if (k < 5)
							{ p8_gft = p8_s4t; p8_gfn = p8_s4n; p8_gfe = p8_s4e; return; }
						else
							{ p8_gft = p8_s5t; p8_gfn = p8_s5n; p8_gfe = p8_s5e; return; }
					else
						if (k < 7)
							{ p8_gft = p8_s6t; p8_gfn = p8_s6n; p8_gfe = p8_s6e; return; }
						else
							{ p8_gft = p8_s7t; p8_gfn = p8_s7n; p8_gfe = p8_s7e; return; }
			else
				if (k < 12)
					if (k < 10)
						if (k < 9)
							{ p8_gft = p8_s8t; p8_gfn = p8_s8n; p8_gfe = p8_s8e; return; }
						else
							{ p8_gft = p8_s9t; p8_gfn = p8_s9n; p8_gfe = p8_s9e; return; }
					else
						if (k < 11)
							{ p8_gft = p8_s10t; p8_gfn = p8_s10n; p8_gfe = p8_s10e; return; }
						else
							{ p8_gft = p8_s11t; p8_gfn = p8_s11n; p8_gfe = p8_s11e; return; }
				else
					if (k < 14)
						if (k < 13)
							{ p8_gft = p8_s12t; p8_gfn = p8_s12n; p8_gfe = p8_s12e; return; }
						else
							{ p8_gft = p8_s13t; p8_gfn = p8_s13n; p8_gfe = p8_s13e; return; }
					else
						if (k < 15)
							{ p8_gft = p8_s14t; p8_gfn = p8_s14n; p8_gfe = p8_s14e; return; }
						else
							{ p8_gft = p8_s15t; p8_gfn = p8_s15n; p8_gfe = p8_s15e; return; }
		else
			if (k < 24)
				if (k < 20)
					if (k < 18)
						if (k < 17)
							{ p8_gft = p8_s16t; p8_gfn = p8_s16n; p8_gfe = p8_s16e; return; }
						else
							{ p8_gft = p8_s17t; p8_gfn = p8_s17n; p8_gfe = p8_s17e; return; }
					else
						if (k < 19)
							{ p8_gft = p8_s18t; p8_gfn = p8_s18n; p8_gfe = p8_s18e; return; }
						else
							{ p8_gft = p8_s19t; p8_gfn = p8_s19n; p8_gfe = p8_s19e; return; }
				else
					if (k < 22)
						if (k < 21)
							{ p8_gft = p8_s20t; p8_gfn = p8_s20n; p8_gfe = p8_s20e; return; }
						else
							{ p8_gft = p8_s21t; p8_gfn = p8_s21n; p8_gfe = p8_s21e; return; }
					else
						if (k < 23)
							{ p8_gft = p8_s22t; p8_gfn = p8_s22n; p8_gfe = p8_s22e; return; }
						else
							{ p8_gft = p8_s23t; p8_gfn = p8_s23n; p8_gfe = p8_s23e; return; }
			else
				if (k < 28)
					if (k < 26)
						if (k < 25)
							{ p8_gft = p8_s24t; p8_gfn = p8_s24n; p8_gfe = p8_s24e; return; }
						else
							{ p8_gft = p8_s25t; p8_gfn = p8_s25n; p8_gfe = p8_s25e; return; }
					else
						if (k < 27)
							{ p8_gft = p8_s26t; p8_gfn = p8_s26n; p8_gfe = p8_s26e; return; }
						else
							{ p8_gft = p8_s27t; p8_gfn = p8_s27n; p8_gfe = p8_s27e; return; }
				else
					if (k < 30)
						if (k < 29)
							{ p8_gft = p8_s28t; p8_gfn = p8_s28n; p8_gfe = p8_s28e; return; }
						else
							{ p8_gft = p8_s29t; p8_gfn = p8_s29n; p8_gfe = p8_s29e; return; }
					else
						if (k < 31)
							{ p8_gft = p8_s30t; p8_gfn = p8_s30n; p8_gfe = p8_s30e; return; }
						else
							{ p8_gft = p8_s31t; p8_gfn = p8_s31n; p8_gfe = p8_s31e; return; }
	else
		if (k < 48)
			if (k < 40)
				if (k < 36)
					if (k < 34)
						if (k < 33)
							{ p8_gft = p8_s32t; p8_gfn = p8_s32n; p8_gfe = p8_s32e; return; }
						else
							{ p8_gft = p8_s33t; p8_gfn = p8_s33n; p8_gfe = p8_s33e; return; }
					else
						if (k < 35)
							{ p8_gft = p8_s34t; p8_gfn = p8_s34n; p8_gfe = p8_s34e; return; }
						else
							{ p8_gft = p8_s35t; p8_gfn = p8_s35n; p8_gfe = p8_s35e; return; }
				else
					if (k < 38)
						if (k < 37)
							{ p8_gft = p8_s36t; p8_gfn = p8_s36n; p8_gfe = p8_s36e; return; }
						else
							{ p8_gft = p8_s37t; p8_gfn = p8_s37n; p8_gfe = p8_s37e; return; }
					else
						if (k < 39)
							{ p8_gft = p8_s38t; p8_gfn = p8_s38n; p8_gfe = p8_s38e; return; }
						else
							{ p8_gft = p8_s39t; p8_gfn = p8_s39n; p8_gfe = p8_s39e; return; }
			else
				if (k < 44)
					if (k < 42)
						if (k < 41)
							{ p8_gft = p8_s40t; p8_gfn = p8_s40n; p8_gfe = p8_s40e; return; }
						else
							{ p8_gft = p8_s41t; p8_gfn = p8_s41n; p8_gfe = p8_s41e; return; }
					else
						if (k < 43)
							{ p8_gft = p8_s42t; p8_gfn = p8_s42n; p8_gfe = p8_s42e; return; }
						else
							{ p8_gft = p8_s43t; p8_gfn = p8_s43n; p8_gfe = p8_s43e; return; }
				else
					if (k < 46)
						if (k < 45)
							{ p8_gft = p8_s44t; p8_gfn = p8_s44n; p8_gfe = p8_s44e; return; }
						else
							{ p8_gft = p8_s45t; p8_gfn = p8_s45n; p8_gfe = p8_s45e; return; }
					else
						if (k < 47)
							{ p8_gft = p8_s46t; p8_gfn = p8_s46n; p8_gfe = p8_s46e; return; }
						else
							{ p8_gft = p8_s47t; p8_gfn = p8_s47n; p8_gfe = p8_s47e; return; }
		else
			if (k < 56)
				if (k < 52)
					if (k < 50)
						if (k < 49)
							{ p8_gft = p8_s48t; p8_gfn = p8_s48n; p8_gfe = p8_s48e; return; }
						else
							{ p8_gft = p8_s49t; p8_gfn = p8_s49n; p8_gfe = p8_s49e; return; }
					else
						if (k < 51)
							{ p8_gft = p8_s50t; p8_gfn = p8_s50n; p8_gfe = p8_s50e; return; }
						else
							{ p8_gft = p8_s51t; p8_gfn = p8_s51n; p8_gfe = p8_s51e; return; }
				else
					if (k < 54)
						if (k < 53)
							{ p8_gft = p8_s52t; p8_gfn = p8_s52n; p8_gfe = p8_s52e; return; }
						else
							{ p8_gft = p8_s53t; p8_gfn = p8_s53n; p8_gfe = p8_s53e; return; }
					else
						if (k < 55)
							{ p8_gft = p8_s54t; p8_gfn = p8_s54n; p8_gfe = p8_s54e; return; }
						else
							{ p8_gft = p8_s55t; p8_gfn = p8_s55n; p8_gfe = p8_s55e; return; }
			else
				if (k < 60)
					if (k < 58)
						if (k < 57)
							{ p8_gft = p8_s56t; p8_gfn = p8_s56n; p8_gfe = p8_s56e; return; }
						else
							{ p8_gft = p8_s57t; p8_gfn = p8_s57n; p8_gfe = p8_s57e; return; }
					else
						if (k < 59)
							{ p8_gft = p8_s58t; p8_gfn = p8_s58n; p8_gfe = p8_s58e; return; }
						else
							{ p8_gft = p8_s59t; p8_gfn = p8_s59n; p8_gfe = p8_s59e; return; }
				else
					if (k < 62)
						if (k < 61)
							{ p8_gft = p8_s60t; p8_gfn = p8_s60n; p8_gfe = p8_s60e; return; }
						else
							{ p8_gft = p8_s61t; p8_gfn = p8_s61n; p8_gfe = p8_s61e; return; }
					else
						if (k < 63)
							{ p8_gft = p8_s62t; p8_gfn = p8_s62n; p8_gfe = p8_s62e; return; }
						else
							{ p8_gft = p8_s63t; p8_gfn = p8_s63n; p8_gfe = p8_s63e; return; }
}
// GEN SLOTS END

// ---- the value p8_eval leaves, and the machine's state
float p8_t, p8_n;
entity p8_e;

// Direct 6-level binary trees for 64-slot entity read/write/type (frames, array chunks, inline table arrays):
// avoids p8_slotf() call and indirect entity.(field) addressing.
#define P8_SR2(a, b, m) if (k < m) { p8_t = ent.p8_s##a##t; p8_n = ent.p8_s##a##n; p8_e = ent.p8_s##a##e; return; } p8_t = ent.p8_s##b##t; p8_n = ent.p8_s##b##n; p8_e = ent.p8_s##b##e; return;
#define P8_SR4(a, b, c2, d, m) if (k < m) { P8_SR2(a, b, m - 1) } else { P8_SR2(c2, d, m + 1) }
#define P8_SR8(s0,s1,s2,s3,s4,s5,s6,s7,m) if (k < m) { P8_SR4(s0,s1,s2,s3, m - 2) } else { P8_SR4(s4,s5,s6,s7, m + 2) }
void p8_slot_read(entity ent, float k)
{
	if (k < 32)
	{
		if (k < 16) { if (k < 8) { P8_SR8(0,1,2,3,4,5,6,7, 4) } else { P8_SR8(8,9,10,11,12,13,14,15, 12) } }
		else        { if (k < 24) { P8_SR8(16,17,18,19,20,21,22,23, 20) } else { P8_SR8(24,25,26,27,28,29,30,31, 28) } }
	}
	else
	{
		if (k < 48) { if (k < 40) { P8_SR8(32,33,34,35,36,37,38,39, 36) } else { P8_SR8(40,41,42,43,44,45,46,47, 44) } }
		else        { if (k < 56) { P8_SR8(48,49,50,51,52,53,54,55, 52) } else { P8_SR8(56,57,58,59,60,61,62,63, 60) } }
	}
}
#undef P8_SR2
#undef P8_SR4
#undef P8_SR8

#define P8_SW2(a, b, m) if (k < m) { ent.p8_s##a##t = vt; ent.p8_s##a##n = vn; ent.p8_s##a##e = ve; return; } ent.p8_s##b##t = vt; ent.p8_s##b##n = vn; ent.p8_s##b##e = ve; return;
#define P8_SW4(a, b, c2, d, m) if (k < m) { P8_SW2(a, b, m - 1) } else { P8_SW2(c2, d, m + 1) }
#define P8_SW8(s0,s1,s2,s3,s4,s5,s6,s7,m) if (k < m) { P8_SW4(s0,s1,s2,s3, m - 2) } else { P8_SW4(s4,s5,s6,s7, m + 2) }
void p8_slot_write(entity ent, float k, float vt, float vn, entity ve)
{
	if (k < 32)
	{
		if (k < 16) { if (k < 8) { P8_SW8(0,1,2,3,4,5,6,7, 4) } else { P8_SW8(8,9,10,11,12,13,14,15, 12) } }
		else        { if (k < 24) { P8_SW8(16,17,18,19,20,21,22,23, 20) } else { P8_SW8(24,25,26,27,28,29,30,31, 28) } }
	}
	else
	{
		if (k < 48) { if (k < 40) { P8_SW8(32,33,34,35,36,37,38,39, 36) } else { P8_SW8(40,41,42,43,44,45,46,47, 44) } }
		else        { if (k < 56) { P8_SW8(48,49,50,51,52,53,54,55, 52) } else { P8_SW8(56,57,58,59,60,61,62,63, 60) } }
	}
}
#undef P8_SW2
#undef P8_SW4
#undef P8_SW8

#define P8_ST2(a, b, m) return ((k < m) ? ent.p8_s##a##t : ent.p8_s##b##t);
#define P8_ST4(a, b, c2, d, m) if (k < m) { P8_ST2(a, b, m - 1) } else { P8_ST2(c2, d, m + 1) }
#define P8_ST8(s0,s1,s2,s3,s4,s5,s6,s7,m) if (k < m) { P8_ST4(s0,s1,s2,s3, m - 2) } else { P8_ST4(s4,s5,s6,s7, m + 2) }
float p8_slot_type(entity ent, float k)
{
	if (k < 32)
	{
		if (k < 16) { if (k < 8) { P8_ST8(0,1,2,3,4,5,6,7, 4) } else { P8_ST8(8,9,10,11,12,13,14,15, 12) } }
		else        { if (k < 24) { P8_ST8(16,17,18,19,20,21,22,23, 20) } else { P8_ST8(24,25,26,27,28,29,30,31, 28) } }
	}
	else
	{
		if (k < 48) { if (k < 40) { P8_ST8(32,33,34,35,36,37,38,39, 36) } else { P8_ST8(40,41,42,43,44,45,46,47, 44) } }
		else        { if (k < 56) { P8_ST8(48,49,50,51,52,53,54,55, 52) } else { P8_ST8(56,57,58,59,60,61,62,63, 60) } }
	}
}
#undef P8_ST2
#undef P8_ST4
#undef P8_ST8
float p8_ex, p8_xhi, p8_xlo;          // exact 32-bit 16.16 hi/lo for expression temporaries that lose bits in 24-bit float
float p8_rc;                          // a call's number of values; past one they are in p8_rf, from slot 0
entity p8_rf;
entity p8_root_frames;                // extra frames rooted across loop bodies (O_GENFOR / B_FOREACH) for mid-frame GC
float p8_safe_gc;                     // 1 at statement boundaries outside expression evaluation (safe for mid-frame GC)
float p8_flow;                        // 0 on, 1 break, 2 return, 3 goto (p8_golab), 4 error, 5 tailcall, 6 yield/slice, 7 cart transfer
entity p8_golab;
float p8_tc_ft, p8_tc_fn, p8_tc_argc; // pending proper tail call handoff (when p8_flow == 5)
entity p8_tc_fe, p8_tc_args, p8_tc_node;
float p8_last_islot;                  // matched inline table slot (0..15) or -1, for O_INDEX inline cache
string p8_errmsg;
string p8_err_reason;
float p8_steps, p8_depth;
entity p8_G;                          // the globals' table
entity p8_freeframes;
entity p8_gall;                       // everything made while running, for the garbage collector
float p8_galloc, p8_gcount, p8_idc, p8_gc_pending, p8_midgc_next;
entity p8_tombs;
entity p8_hb[1024];
entity p8_rows[128];                  // the screen: a row an entity, a pixel a float
entity p8_extra_display_rows[384];     // allocated when a cart first selects displays 1–3
float p8_mapped_display;
entity p8_gfx[128];                   // the sprite sheet
entity p8_maprow[32];                 // the map's upper half (the lower half is the sprite sheet's lower half)
entity p8_ext_rows[128];              // extended RAM 0x8000..0xffff (128 entities x 128 floats x 2 bytes/float = 32KB)
float p8_gff[256];
float p8_dirty[128];
// drawing state
float p8_dpal[16];
float p8_spal[16];
float p8_rpal[16];
float p8_palt[16];                    // raw upper nibble of each draw palette byte
float p8_pmap[16];
float p8_pm0, p8_pm1, p8_pm2, p8_pm3, p8_pm4, p8_pm5, p8_pm6, p8_pm7;
float p8_pm8, p8_pm9, p8_pm10, p8_pm11, p8_pm12, p8_pm13, p8_pm14, p8_pm15;
void p8_pmap_set(float k, float v)
{
	p8_pmap[k] = v;
	if (k < 8)
	{
		if (k < 4) { if (k < 2) { if (k == 0) p8_pm0 = v; else p8_pm1 = v; } else { if (k == 2) p8_pm2 = v; else p8_pm3 = v; } }
		else       { if (k < 6) { if (k == 4) p8_pm4 = v; else p8_pm5 = v; } else { if (k == 6) p8_pm6 = v; else p8_pm7 = v; } }
	}
	else
	{
		if (k < 12) { if (k < 10) { if (k == 8) p8_pm8 = v; else p8_pm9 = v; } else { if (k == 10) p8_pm10 = v; else p8_pm11 = v; } }
		else        { if (k < 14) { if (k == 12) p8_pm12 = v; else p8_pm13 = v; } else { if (k == 14) p8_pm14 = v; else p8_pm15 = v; } }
	}
}
#define P8_PMAP_GET(idx, dst) \
	if ((idx) < 8) { if ((idx) < 4) dst = (((idx) < 2) ? (((idx) == 0) ? p8_pm0 : p8_pm1) : (((idx) == 2) ? p8_pm2 : p8_pm3)); \
	                 else dst = (((idx) < 6) ? (((idx) == 4) ? p8_pm4 : p8_pm5) : (((idx) == 6) ? p8_pm6 : p8_pm7)); } \
	else { if ((idx) < 12) dst = (((idx) < 10) ? (((idx) == 8) ? p8_pm8 : p8_pm9) : (((idx) == 10) ? p8_pm10 : p8_pm11)); \
	       else dst = (((idx) < 14) ? (((idx) == 12) ? p8_pm12 : p8_pm13) : (((idx) == 14) ? p8_pm14 : p8_pm15)); }
const float p8_default_rpal[16] = { 0, 1, 18, 19, 36, 21, 214, 103, 72, 73, 154, 59, 220, 93, 142, 239 };
const float p8_pow2[16] = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768 };
float p8_dpal_id, p8_palt_single, p8_pal_dirty, p8_spal_mod, p8_rpal_mod, p8_dpal_one_from, p8_dpal_one_to;
float p8_dpal_mask, p8_palt_mask, p8_palt_a, p8_palt_b, p8_palt_raw_mod;
float p8_rng_al, p8_rng_ah, p8_rng_bl, p8_rng_bh;
void p8_sync_pal()
{
	float did = 1, psingle = -1, pcnt = 0, dswap = 0, df = -1, dt = 0, dm = 0, pm = 0, pa = -1, pb = -1, rmod = 0;
	for (float k = 0; k < 16; ++k)
	{
		float dv = p8_dpal[k] & 15;
		float bit = p8_pow2[k];
		if (dv != k) { did = 0; dswap += 1; df = k; dt = dv; dm |= bit; }
		float pv = p8_palt[k];
		if (pv)
		{
			if (pv != 16) rmod = 1;
			p8_pmap_set(k, -1);
			if (pcnt == 0) pa = k; else if (pcnt == 1) pb = k;
			psingle = k;
			pcnt += 1;
			pm |= bit;
		}
		else p8_pmap_set(k, dv);
	}
	p8_dpal_id = did;
	p8_dpal_mask = dm;
	p8_palt_mask = pm;
	p8_palt_raw_mod = rmod;
	p8_dpal_one_from = ((dswap == 1) ? df : -1);
	p8_dpal_one_to = dt;
	p8_palt_a = pa;
	p8_palt_b = pb;
	p8_palt_single = ((pcnt == 0) ? 16 : ((pcnt == 1) ? psingle : ((pcnt == 2) ? -2 : -1)));
	p8_pal_dirty = 0;
}
float p8_pal_get(float index, float palette)
{
	if (palette == 2) return p8_rpal[index];
	if (palette == 1) return p8_spal[index];
	return p8_dpal[index] & 15;
}
void p8_pal_set(float index, float color, float palette)
{
	if (palette == 2) { p8_rpal[index] = color & 255; p8_rpal_mod = 1; p8_scr_dirty = 1; }
	else if (palette == 1) { p8_spal[index] = color & 255; p8_spal_mod = 1; p8_scr_dirty = 1; }
	else
	{
		float c = color & 15;
		if (p8_dpal[index] != c)
		{
			p8_dpal[index] = c;
			p8_pmap_set(index, ((p8_palt[index]) ? -1 : c));
			if (!p8_pal_dirty)
			{
				float bit = p8_pow2[index];
				if (c != index) p8_dpal_mask |= bit;
				else p8_dpal_mask -= (p8_dpal_mask & bit);
				if (!p8_dpal_mask) { p8_dpal_id = 1; p8_dpal_one_from = -1; }
				else if (!(p8_dpal_mask & (p8_dpal_mask - 1)))
				{
					p8_dpal_id = 0;
					if (c != index) { p8_dpal_one_from = index; p8_dpal_one_to = c; }
					else p8_pal_dirty = 1;
				}
				else { p8_dpal_id = 0; p8_dpal_one_from = -1; }
			}
		}
	}
}
void p8_pal_reset(float palette)
{
	if (palette == 0)
	{
		if (!p8_pal_dirty && !p8_palt_raw_mod && p8_palt_mask == 1)
		{
			if (!p8_dpal_mask) return;
			if (p8_dpal_one_from >= 0)
			{
				float k1 = p8_dpal_one_from;
				p8_dpal[k1] = k1;
				p8_pmap_set(k1, ((k1 == 0) ? -1 : k1));
				p8_dpal_mask = 0;
				p8_dpal_id = 1;
				p8_dpal_one_from = -1;
				return;
			}
		}
		for (float k = 0; k < 16; ++k)
		{
			p8_dpal[k] = k;
			p8_palt[k] = ((k == 0) ? 16 : 0);
			p8_pmap[k] = ((k == 0) ? -1 : k);
		}
		p8_pm0 = -1; p8_pm1 = 1; p8_pm2 = 2; p8_pm3 = 3; p8_pm4 = 4; p8_pm5 = 5; p8_pm6 = 6; p8_pm7 = 7;
		p8_pm8 = 8; p8_pm9 = 9; p8_pm10 = 10; p8_pm11 = 11; p8_pm12 = 12; p8_pm13 = 13; p8_pm14 = 14; p8_pm15 = 15;
		p8_dpal_id = 1;
		p8_dpal_mask = 0;
		p8_palt_mask = 1;
		p8_palt_raw_mod = 0;
		p8_dpal_one_from = -1;
		p8_palt_single = 0;
		p8_pal_dirty = 0;
		return;
	}
	if (palette == 1)
	{
		if (!p8_spal_mod) return;
		for (float k = 0; k < 16; ++k) p8_spal[k] = k;
		p8_spal_mod = 0;
		p8_scr_dirty = 1;
		return;
	}
	if (palette == 2)
	{
		if (!p8_rpal_mod) return;
		for (float k = 0; k < 16; ++k) p8_rpal[k] = p8_default_rpal[k];
		p8_rpal_mod = 0;
		p8_scr_dirty = 1;
	}
}
void p8_palt_set(float index, float transparent)
{
	float tr = ((transparent) ? 16 : 0);
	if (p8_palt[index] != tr)
	{
		p8_palt[index] = tr;
		p8_pmap_set(index, ((tr) ? -1 : (p8_dpal[index] & 15)));
		if (!p8_pal_dirty)
		{
			float bit = p8_pow2[index];
			if (tr)
			{
				p8_palt_mask |= bit;
				if (p8_palt_mask == bit) p8_palt_single = index;
				else if (p8_palt_single >= 0 && p8_palt_single < 16) { p8_palt_a = p8_palt_single; p8_palt_b = index; p8_palt_single = -2; }
				else p8_palt_single = -1;
			}
			else
			{
				p8_palt_mask -= (p8_palt_mask & bit);
				if (!p8_palt_mask) p8_palt_single = 16;
				else if (p8_palt_mask == 1) p8_palt_single = 0;
				else if (p8_palt_single == -2) p8_palt_single = ((p8_palt_a == index) ? p8_palt_b : p8_palt_a);
				else p8_pal_dirty = 1;
			}
		}
	}
}
// Two 16-bit words per number, low word first, shared by DGET and the memory API.
float p8_dmem[128];
string p8_cartdata_id;
bool p8_save_dirty;
// Benchmarks never touch save files. Keep cartdata in memory instead, so a
// multi-cart game sees what the previous cart wrote, as it would in play.
float p8_bench_dmem[128];
string p8_bench_did;

void p8_flush_cartdata()
{
	if (!p8_save_dirty) return;
	float fh = fopen(strcat("p8_save_", p8_cartdata_id, ".dat"), FILE_WRITE);
	if (fh < 0) return;
	for (float i = 0; i < 128; i += 2)
		fputs(fh, sprintf("%.0f %.0f\n", p8_dmem[i + 1], p8_dmem[i]));
	fclose(fh);
	p8_save_dirty = false;
}
float p8_camx, p8_camy, p8_clx0, p8_cly0, p8_clx1, p8_cly1, p8_pen, p8_curx, p8_cury;
float p8_print_home_x;
float p8_fillp_mask, p8_fillp_flags, p8_draw_misc, p8_line_state, p8_line_x, p8_line_y;
float p8_tline_mx, p8_tline_my, p8_tline_ox, p8_tline_oy, p8_tline_scale;
float p8_gfx_page, p8_scr_page, p8_map_page, p8_map_width, p8_print_attr, p8_btnp_delay, p8_btnp_interval;
float p8_video_mode, p8_bitplane, p8_raster_mode;
float p8_raster_lines[16];
entity p8_screen_row(float y);
entity p8_sprite_row(float y);
float p8_video_get(float page, float x, float y);
void p8_video_set(float page, float x, float y, float color);
void p8_video_dirty(float page);
float p8_video_peek(float page, float offset);
void p8_video_poke(float page, float offset, float value);
float p8_oob_pixel(float reg) { return ((p8_draw_misc & 16) ? p8_hw_ram[reg] : 0); }
entity p8_cur_co, p8_co_stack, p8_co_active; // active coroutine (p8_kind == 12), unwind stack, and live resuming chain (p8_kind == 13)
entity p8_c_fr[16];
entity p8_c_st[16];
entity p8_c_rf[16];
entity p8_c_co[16];
float p8_c_sp;
bool p8_can_flip;                     // the current Lua call sites all support suspension
bool p8_flipped, p8_draw_pending, p8_yield_host, p8_trampoline;
bool p8_print_waiting;
float p8_qc_depth;                    // native QuakeC call recursion depth (trampolines before DarkPlaces' stack limit)
const float P8_TRAMPOLINE_DEPTH = 14;
float p8_list_cnt;
float p8_flip_drawframe;              // engine frame that must be allowed to present before resuming
float p8_target_fps, p8_time_ticks;   // cartridge clock in 1/60 second units
bool p8_skip_draw;                    // live-play 60Hz combined-update hint: skip _draw on odd tick when >100% CPU
float p8_pcm_queued, p8_pcm_frac;     // serial(0x808) PCM audio buffer queue (stat(108)) and 5512.5 Hz drain accumulator
float p8_buttons, p8_live_buttons, p8_held0, p8_held1, p8_held2, p8_held3, p8_held4, p8_held5;
float p8_held6;
float p8_buttons1, p8_live_buttons1, p8_p1_held0, p8_p1_held1, p8_p1_held2, p8_p1_held3, p8_p1_held4, p8_p1_held5;
const float P8_SBUF_MIN = 4096;       // strings with NUL or length >= 4096 bytes use O(1) chunked p8_sbuf storage
string p8_sbuf_enc[256];                  // 2-char ASCII nibble encoding ('0'..'?' per nibble) for O(1) chunked string storage
string p8_clipboard;
float p8_devkit_text[64], p8_devkit_head, p8_devkit_count;
vector p8_devkit_delta;
float p8_devkit_wheel;

void p8_devkit_clear()
{
	p8_devkit_head = p8_devkit_count = 0;
	p8_devkit_mouse = p8_devkit_delta = p8_devkit_pending_delta = '0 0 0';
	p8_devkit_wheel = p8_devkit_pending_wheel = p8_devkit_mouse_buttons = 0;
}

void p8_devkit_queue(float ch)
{
	if (p8_devkit_count >= 64) return;
	p8_devkit_text[(p8_devkit_head + p8_devkit_count) & 63] = ch;
	p8_devkit_count += 1;
}
float p8_outn, p8_outh;               // printh and error lines: how many, a sum of their characters
float p8_started, p8_init_total, p8_frame_total;
float p8_yield_at, p8_midgc_due;
// Split heavy _init, _update, or _draw work across engine ticks using the same continuation stack as flip().
#define P8_SLICE_DUE (p8_steps >= ((p8_started == 1) ? P8_INIT_YIELD : P8_FRAME_YIELD) && p8_can_flip)
#define P8_SYNC_YIELD_AT() (p8_yield_at = ((p8_stopped && p8_started == 1) ? 0 : ((p8_can_flip) ? ((p8_started == 1) ? P8_INIT_YIELD : P8_FRAME_YIELD) : P8_STEP_LIMIT)))
entity p8_main;                       // the top level's function
float p8_strings_buf = -1, p8_nodes_buf = -1;   // while loading: string constants' entities, nodes' entities, by index

// The machine's entities are never handed back to the engine: one freed is kept here (p8_spare, through p8_free)
// and taken again. The client has 32768 entities in all, and the engine reuses one only a second after it was freed,
// so a cart that makes a few thousand tables a second would use them all up
entity p8_spare;
float p8_spare_cnt;
entity p8_oom_ent;
float p8_edicts_spawned;
float p8_max_edict;
entity p8_scache[1024];
float p8_cur_line;
string p8_errtrace;
entity p8_fr;   // the frame of the code running now
string p8_fn_name(entity fr)
{
	if (!fr || !fr.p8_cl || !fr.p8_cl.p8_proto) return "";
	entity pk = fr.p8_cl.p8_proto.p8_k;
	if (pk && pk.p8_str != "") return pk.p8_str;
	return "<anon>";
}
void p8_err(string msg)
{
	if (p8_flow == 4) return;
	p8_flow = 4;
	strcpy(p8_err_reason, msg);
	string loc = "";
	string fn = p8_fn_name(p8_fr);
	if (p8_cur_line > 0)
		loc = ((fn != "" && fn != "<main>") ? sprintf("line %.0f in %s(): ", p8_cur_line, fn) : sprintf("line %.0f: ", p8_cur_line));
	else if (fn != "" && fn != "<main>")
		loc = strcat(fn, "(): ");
	strcpy(p8_errmsg, strcat(loc, msg));
	string tr = "";
	float depth = 0;
	entity cf = p8_fr;
	float ln = p8_cur_line;
	while (cf && depth < 6)
	{
		string cn = p8_fn_name(cf);
		if (cn == "") cn = "<main>";
		string part = ((ln > 0) ? sprintf("line %.0f in %s", ln, cn) : cn);
		tr = ((depth == 0) ? part : strcat(tr, " <- ", part));
		ln = cf.p8_src_line;
		cf = cf.p8_apv;
		depth += 1;
	}
	strcpy(p8_errtrace, ((depth > 1) ? tr : ""));
}
entity p8_new()
{
	entity e = p8_spare;
	if (e) { p8_spare = e.p8_free; e.p8_free = NULL; p8_spare_cnt -= 1; return e; }
	if (p8_max_edict >= 32200) { p8_err("out of memory (edict limit)"); return p8_oom_ent; }
	p8_edicts_spawned += 1;
	e = new_pure(p8_obj);
	float id = etof(e);
	if (id > p8_max_edict) p8_max_edict = id;
	if (p8_max_edict >= 26000 && p8_galloc >= p8_midgc_next) p8_midgc_due = 1;
	return e;
}
void p8_give(entity e) { if (!e || e == p8_oom_ent) return; e.p8_kind = 0; e.p8_free = p8_spare; p8_spare = e; p8_spare_cnt += 1; }
entity p8_alloc(float kind)
{
	entity e = p8_new();
	if (e == p8_oom_ent) { e.p8_kind = kind; return e; }
	e.p8_kind = kind; e.p8_gnx = p8_gall; p8_gall = e; p8_galloc += 1; p8_gcount += 1;
	if (!p8_spare && p8_max_edict >= 26000 && p8_galloc >= p8_midgc_next) p8_midgc_due = 1;
	return e;
}

// ---- numbers (exact 16.16 hi/lo split; expression results use p8_ex/p8_xhi/p8_xlo with zero alloc, boxed into kind==9 only if stored)
float p8_fix(float x)
{
	if (!(x >= -32768 && x < 32768)) { if (x != x) return 0; x = x - 65536 * floor((x + 32768) / 65536); }
	return floor(x * 65536) / 65536;
}
float p8_hi, p8_lo;
// For a non-negative float below 2^24 the bitwise operators truncate, which is
// floor(), without the cost of a builtin call. The hot paths below use that.
void p8_tohilo(float x)
{
	if (x >= 0 && x < 32768)
	{
		float ph = x & 32767;
		p8_hi = ph; p8_lo = ((x - ph) * 65536) & 65535;
		return;
	}
	if (!(x >= -32768 && x < 32768)) x = p8_fix(x);
	float h = floor(x);
	p8_lo = floor((x - h) * 65536) & 65535;
	p8_hi = ((h < 0) ? h + 65536 : h) & 65535;
}
void p8_tohilo_e(float x, entity e)
{
	if (e && e.p8_kind == 9) { p8_hi = e.p8_i0; p8_lo = e.p8_i1; return; }
	if (x >= 0 && x < 32768)
	{
		float ph = x & 32767;
		p8_hi = ph; p8_lo = ((x - ph) * 65536) & 65535;
		return;
	}
	if (!(x >= -32768 && x < 32768)) x = p8_fix(x);
	float h = floor(x);
	p8_lo = floor((x - h) * 65536) & 65535;
	p8_hi = ((h < 0) ? h + 65536 : h) & 65535;
}
float p8_fromhilo(float h, float l)
{
	h = floor(h) & 65535; l = floor(l) & 65535;
	if (h >= 32768) h -= 65536;
	return p8_fix(h + l / 65536);
}
void p8_set_hilo(float h, float l)
{
	h = ((h >= 0 && h < 16777216) ? (h & 65535) : (floor(h) & 65535));
	l = ((l >= 0 && l < 16777216) ? (l & 65535) : (floor(l) & 65535));
	float sh = ((h >= 32768) ? h - 65536 : h);
	if (!l) { p8_t = P8_NUM; p8_n = sh; p8_e = NULL; p8_ex = 0; return; }
	float approx = sh + l / 65536;
	if (h < 256 || h >= 65280) { p8_t = P8_NUM; p8_n = approx; p8_e = NULL; p8_ex = 0; return; }
	// Keep the float approximation in the same integer interval for floor-based APIs.
	if (approx >= sh + 1) approx = sh + 1 - max(1 / 65536, ((sh + 1 < 0) ? -(sh + 1) : (sh + 1)) / 8388608);
	p8_t = P8_NUM; p8_n = approx; p8_e = NULL;
	float rh = ((approx >= 0 && approx < 32768) ? (approx & 32767) : floor(approx));
	float rl = ((approx - rh) * 65536) & 65535;
	if (rh < 0) rh += 65536;
	if (rh == h && rl == l) p8_ex = 0;
	else { p8_ex = 1; p8_xhi = h; p8_xlo = l; }
}
void p8_box_num()
{
	if (p8_t == P8_NUM && p8_ex && !p8_e)
	{
		entity fx = p8_alloc(9);
		fx.p8_i0 = p8_xhi; fx.p8_i1 = p8_xlo;
		p8_e = fx; p8_ex = 0;
	}
}
void p8_shl_hl(float h, float l, float n);
void p8_shr_hl(float h, float l, float n)
{
	n = floor(n); if (n < 0) { p8_shl_hl(h, l, -n); return; } if (n >= 32) n = 31;
	float sign = (h >= 32768);
	if (n == 0) { p8_set_hilo(h, l); return; }
	if (n >= 16)
	{
		float d = p8_pow2[n - 16];
		float sh = ((sign) ? h - 65536 : h);
		float nl = floor(sh / d); nl = nl - 65536 * floor(nl / 65536);
		p8_set_hilo(((sign) ? 65535 : 0), nl);
		return;
	}
	float d = p8_pow2[n], inv = p8_pow2[16 - n], mask = d - 1;
	float sh = ((sign) ? h - 65536 : h);
	float nh = floor(sh / d); nh = nh - 65536 * floor(nh / 65536);
	float nl = (floor(l / d) | ((h & mask) * inv)) & 65535;
	p8_set_hilo(nh, nl);
}
void p8_shl_hl(float h, float l, float n)
{
	n = floor(n); if (n < 0) { p8_shr_hl(h, l, -n); return; } if (n >= 32) { p8_set_hilo(0, 0); return; }
	if (n == 0) { p8_set_hilo(h, l); return; }
	if (n >= 16)
	{
		float mask = ((n == 16) ? 65535 : p8_pow2[32 - n] - 1);
		p8_set_hilo(((l & mask) * p8_pow2[n - 16]) & 65535, 0);
		return;
	}
	float m = p8_pow2[n], d = p8_pow2[16 - n], mask = d - 1;
	float nh = (((h & mask) * m) | ((l / d) & 65535)) & 65535;
	float nl = ((l & mask) * m) & 65535;
	p8_set_hilo(nh, nl);
}
void p8_lshr_hl(float h, float l, float n)
{
	n = floor(n); if (n < 0) { p8_shl_hl(h, l, -n); return; } if (n >= 32) { p8_set_hilo(0, 0); return; }
	if (n == 0) { p8_set_hilo(h, l); return; }
	if (n >= 16) { p8_set_hilo(0, ((h / p8_pow2[n - 16]) & 65535)); return; }
	float d = p8_pow2[n], inv = p8_pow2[16 - n], mask = d - 1;
	float nh = ((h / d) & 65535);
	float nl = (((l / d) & 65535) | ((h & mask) * inv)) & 65535;
	p8_set_hilo(nh, nl);
}
void p8_rotl_hl(float h, float l, float n)
{
	n = floor(n) & 31;
	if (n == 0) { p8_set_hilo(h, l); return; }
	p8_shl_hl(h, l, n);
	float lh = ((p8_ex) ? p8_xhi : 0), ll = ((p8_ex) ? p8_xlo : 0);
	if (!p8_ex) { p8_tohilo(p8_n); lh = p8_hi; ll = p8_lo; }
	p8_lshr_hl(h, l, 32 - n);
	float rh = ((p8_ex) ? p8_xhi : 0), rl = ((p8_ex) ? p8_xlo : 0);
	if (!p8_ex) { p8_tohilo(p8_n); rh = p8_hi; rl = p8_lo; }
	p8_set_hilo(lh | rh, ll | rl);
}
void p8_retn(float v);

// Common unboxed operands can use hardware arithmetic when no required bit is rounded away.
float p8_calc_fast(float op, float a, float b)
{
	if (op <= 2)
	{
		float right = ((op == 1) ? b : -b), r = a + right;
		if (r > -256 && r < 256) { p8_retn(r); return true; }
		// Recover the smaller addend from the rounded sum (FastTwoSum).
		if (((fabs(a) >= fabs(right)) ? r - a != right : r - right != a)) return false;
		if (r >= 32768) r -= 65536;
		else if (r < -32768) r += 65536;
		p8_retn(r); return true;
	}
	else if (op == 3)
	{
		float r = a * b;
		if (r > -256 && r < 256)
		{
			float rp = r * 65536, fp;
			if (rp >= 0)
			{
				fp = rp & 16777215;
				if (fp == rp && r)
				{
					float sc = a * 4097, a1 = sc - (sc - a), a2 = a - a1;
					sc = b * 4097;
					float b1 = sc - (sc - b), b2 = b - b1;
					if (((a1 * b1 - r) + a1 * b2 + a2 * b1) + a2 * b2 < 0) fp -= 1;
				}
			}
			else
			{
				fp = -((-rp) & 16777215);
				if (fp != rp) fp -= 1;
				else
				{
					float sc = a * 4097, a1 = sc - (sc - a), a2 = a - a1;
					sc = b * 4097;
					float b1 = sc - (sc - b), b2 = b - b1;
					if (((a1 * b1 - r) + a1 * b2 + a2 * b1) + a2 * b2 < 0) fp -= 1;
				}
			}
			p8_t = P8_NUM; p8_n = fp / 65536; p8_e = NULL; p8_ex = 0;
			return true;
		}
		if (r > -32768 && r < 32768)
		{
			// Dekker's product: a * b == r + e exactly, from a 12-bit split of
			// each factor. rp is whole here and ep is under 64 in size.
			float sc = a * 4097, a1 = sc - (sc - a), a2 = a - a1;
			sc = b * 4097;
			float b1 = sc - (sc - b), b2 = b - b1;
			float e = ((a1 * b1 - r) + a1 * b2 + a2 * b1) + a2 * b2;
			float hh = ((r >= 0) ? (r & 32767) : floor(r)), ll = r * 65536 - hh * 65536 + floor(e * 65536);
			if (ll < 0) { ll += 65536; hh -= 1; }
			else if (ll >= 65536) { ll -= 65536; hh += 1; }
			p8_set_hilo(hh, ll);
			return true;
		}
		if (r > -16777216 && r < 16777216 && a == floor(a) && b == floor(b))
		{
			p8_set_hilo(r, 0);
			return true;
		}
	}
	else if (op >= 4 && b != 0)
	{
		float d = ((b < 0) ? -b : b);
		if (d == 1)
		{
			if (op == 6) p8_retn(a - floor(a));
			else if (b == 1) p8_retn(((op == 5) ? ((a >= 0) ? (a & 32767) : floor(a)) : a));
			else if (a != -32768) p8_retn(((op == 5) ? floor(-a) : -a));
			else return false;
			return true;
		}
		if (op == 6 && d == floor(d))
		{
			if (a == floor(a)) { p8_retn(a - floor(a / d) * d); return true; }
			if (a > -256 && a < 256 && d <= 256)
			{
				float rq = floor(a / d), rr = a - rq * d;
				if (rr < 0) rr += d; else if (rr >= d) rr -= d;
				p8_retn(rr); return true;
			}
		}
		if (op != 6)
		{
			float aa = ((a < 0) ? -a : a), qf = aa / d;
			if (qf < 256)
			{
				float qs = qf * 65536, fq = qs & 16777215;
				if (fq == qs && qf)
				{
					float dc = qf * 4097, q1 = dc - (dc - qf), q2 = qf - q1;
					dc = d * 4097;
					float d1 = dc - (dc - d), d2 = d - d1;
					float pr = qf * d;
					if (aa - pr < ((q1 * d1 - pr) + q1 * d2 + q2 * d1) + q2 * d2) fq -= 1;
				}
				float qq = fq / 65536;
				if ((a < 0) != (b < 0)) qq = -qq;
				p8_t = P8_NUM; p8_n = ((op == 5) ? ((qq >= 0) ? (qq & 255) : floor(qq)) : qq); p8_e = NULL; p8_ex = 0;
				return true;
			}
			if (d == floor(d) && (aa < 256 || !(d & (d - 1))))
			{
				float q = floor(aa * 65536 / d) / 65536;
				if ((a < 0) != (b < 0)) q = -q;
				p8_retn(((op == 5) ? floor(q) : q));
				return true;
			}
		}
	}
	return false;
}

// The upper half of an unsigned 16-bit product, using byte products that fit in a float.
float p8_mul16_high(float a, float b)
{
	float a0 = a & 255, a1 = (a / 256) & 255, b0 = b & 255, b1 = (b / 256) & 255;
	return a1 * b1 + (((a0 * b1 + a1 * b0 + ((a0 * b0 / 256) & 255)) / 256) & 1023);
}

// Append one byte to the unsigned remainder and divide by the two-limb divisor.
// The float estimate is within one digit of the answer. Correct it with exact products.
float p8_div_digit(float rh, float rl, float digit, float dh, float dl)
{
	// Every limb here is a non-negative whole number below 2^24.
	float nh = rh * 256 + ((rl / 256) & 255);
	float nl = (rl & 255) * 256 + digit;
	float qf = (nh + nl / 65536) / (dh + dl / 65536);
	float q = ((qf >= 255) ? 255 : (qf & 255));
	float prod = q * dl;
	float lo = nl - (prod & 65535);
	float hi = nh - q * dh - ((prod / 65536) & 255) - (lo < 0);
	lo = lo & 65535;
	if (hi < 0)
	{
		q -= 1;
		lo += dl;
		hi += dh + ((lo / 65536) & 1);
	}
	else if (hi > dh || (hi == dh && lo >= dl))
	{
		q += 1;
		lo -= dl;
		hi -= dh + (lo < 0);
	}
	p8_hi = hi; p8_lo = lo & 65535;
	return q;
}

void p8_calc_hilo(float op, float ah, float al, float bh, float bl)
{
	if (op <= 2)
	{
		float hi = ((op == 1) ? ah + bh : ah - bh);
		float lo = ((op == 1) ? al + bl : al - bl);
		p8_set_hilo(hi + floor(lo / 65536), lo);
		return;
	}
	float aneg = (ah >= 32768), bneg = (bh >= 32768);
	if (op == 3)
	{
		float sh = ((aneg) ? ah - 65536 : ah), th = ((bneg) ? bh - 65536 : bh);
		// The two cross products can carry into the integer limb. Signed byte
		// sums stay inside 24 bits even at the endpoints.
		float cross = sh * (bl & 255) + th * (al & 255);
		float mid = sh * ((bl / 256) & 255) + th * ((al / 256) & 255) + floor(cross / 256);
		float lo = p8_mul16_high(al, bl) + (cross & 255) + (mid & 255) * 256;
		float hi = (ah & 255) * (bh & 255) + ((((ah / 256) & 255) * (bh & 255) + ((bh / 256) & 255) * (ah & 255)) & 255) * 256;
		p8_set_hilo(hi + floor(mid / 256) + ((lo / 65536) & 255), lo);
		return;
	}
	if (op != 6 && bh == 1 && bl == 0)
	{
		p8_set_hilo(ah, ((op == 5) ? 0 : al));
		return;
	}
	float neg = (aneg != bneg);
	if (bh == 0 && bl == 0)
	{
		if (op == 6) p8_retn(0);
		else if (op == 5) p8_retn(((neg) ? -32768 : 32767));
		else p8_set_hilo(((neg) ? 32768 : 32767), ((neg) ? 1 : 65535));
		return;
	}
	if (aneg) { ah = -ah - (al != 0); ah = ah & 65535; al = (-al) & 65535; }
	if (bneg) { bh = -bh - (bl != 0); bh = bh & 65535; bl = (-bl) & 65535; }

	// Compute the unsigned integer quotient and remainder before appending
	// fractional zero bytes. An integer divisor needs only one float division.
	float qh, rh, rl;
	if (!bl)
	{
		qh = (ah / bh) & 65535;
		rh = ah - qh * bh;
		rl = al;
	}
	else
	{
		float top = ((!bh) ? ((ah / bl) & 65535) : 0);
		float q1 = p8_div_digit(0, ah - top * bl, (al / 256) & 255, bh, bl);
		float q0 = p8_div_digit(p8_hi, p8_lo, al & 255, bh, bl);
		qh = top * 65536 + q1 * 256 + q0;
		rh = p8_hi; rl = p8_lo;
	}
	if (op == 6)
	{
		if (aneg && (rh || rl)) { rh = bh - rh - (bl < rl); rl = bl - rl; }
		p8_set_hilo(rh, rl);
		return;
	}
	if (qh >= 32768)
	{
		if (op == 5) p8_retn(((neg) ? -32768 : 32767));
		else p8_set_hilo(((neg) ? 32768 : 32767), ((neg) ? 1 : 65535));
		return;
	}
	if (op == 5)
	{
		// Floor the truncated 16.16 quotient. A remainder below one quotient
		// LSB leaves the negative quotient exactly on the integer.
		float fraction = (rh || rl > bh || (rl == bh && !bl));
		p8_retn(((neg) ? -qh - fraction : qh));
		return;
	}
	float ql = 0;
	if (rh || rl)
	{
		float q1 = p8_div_digit(rh, rl, 0, bh, bl);
		ql = q1 * 256 + p8_div_digit(p8_hi, p8_lo, 0, bh, bl);
	}
	if (neg) { qh = -qh - (ql != 0); ql = -ql; }
	p8_set_hilo(qh, ql);
}
// Exact 32-bit signed integer decimal string from (h, l) for tostr(val, 2)
string p8_int32_dec(float h, float l)
{
	float neg = (h >= 32768);
	float uh = h, ul = l;
	if (neg)
	{
		ul = (65536 - ul) & 65535;
		uh = (65535 - uh + ((ul == 0) ? 1 : 0)) & 65535;
	}
	float u2 = floor(uh / 256), u1 = uh & 255;
	float c0 = ul + u1 * 5536 + u2 * 7216;
	float k1 = floor(c0 / 10000), d0 = c0 - k1 * 10000;
	float c1 = k1 + u1 * 6 + u2 * 1677;
	float d2 = floor(c1 / 10000), d1 = c1 - d2 * 10000;
	string s;
	if (d2 > 0)
	{
		string s1 = ftos(d1); while (strlen(s1) < 4) s1 = strcat("0", s1);
		string s0 = ftos(d0); while (strlen(s0) < 4) s0 = strcat("0", s0);
		s = strcat(ftos(d2), s1, s0);
	}
	else if (d1 > 0)
	{
		string s0 = ftos(d0); while (strlen(s0) < 4) s0 = strcat("0", s0);
		s = strcat(ftos(d1), s0);
	}
	else s = ftos(d0);
	if (neg && (d2 || d1 || d0)) s = strcat("-", s);
	return s;
}

// a number as PICO-8 prints it: up to 4 decimals (pico-8.mjs numText)
string p8_numtext(float x)
{
	if (x == floor(x)) return ftos(x);
	float neg = (x < 0), ax = fabs(x), ip = floor(ax), fr = ax - ip, f4 = floor((fr * 10000) + 0.5);
	if (f4 >= 10000) { ip += 1; f4 = 0; }
	string d = ftos(f4); while (strlen(d) < 4) d = strcat("0", d);
	while (strlen(d) && substring(d, strlen(d) - 1, 1) == "0") d = substring(d, 0, strlen(d) - 1);
	string s = ftos(ip); if (d != "") s = strcat(s, ".", d);
	if (neg && (ip || f4)) s = strcat("-", s);
	return s;
}

// ---- strings (collision-free 1024-slot cache for 0..8 char strings: 0..255 hex2, 512..767 "0x??", 768..1023 general)
float p8_digit(float c);
entity p8_newstr(string s)
{
	float sl = strlen(s);
	if (sl <= 8)
	{
		float b;
		if (sl == 2)
		{
			float d0 = p8_digit(str2chr(s, 0)), d1 = p8_digit(str2chr(s, 1));
			if (d0 >= 0 && d1 >= 0) b = d0 * 16 + d1;
			else b = 768 + ((str2chr(s, 0) * 31 + str2chr(s, 1)) & 255);
		}
		else if (sl == 4 && str2chr(s, 0) == 48 && str2chr(s, 1) == 120)
		{
			float d0 = p8_digit(str2chr(s, 2)), d1 = p8_digit(str2chr(s, 3));
			if (d0 >= 0 && d1 >= 0) b = 512 + d0 * 16 + d1;
			else b = 768 + ((str2chr(s, 2) * 31 + str2chr(s, 3)) & 255);
		}
		else if (sl == 0) b = 768;
		else if (sl == 1) b = 768 + (str2chr(s, 0) & 255);
		else
		{
			b = 0;
			for (float i = 0; i < sl; ++i) b = (b * 31 + str2chr(s, i)) & 255;
			b = 768 + b;
		}
		entity ce = p8_scache[b];
		if (ce && ce.p8_kind == 2 && !ce.p8_sbuf && ce.p8_str == s) return ce;
		entity e = p8_alloc(2); e.p8_str = strzone(s); e.p8_hash = -1; e.p8_bin = 0; e.p8_sbuf = 0;
		if (e != p8_oom_ent) p8_scache[b] = e;
		return e;
	}
	entity e = p8_alloc(2); e.p8_str = strzone(s); e.p8_hash = -1; e.p8_bin = 0; e.p8_sbuf = 0; return e;
}
// O(1) chunked string buffer helpers (256 P8SCII bytes/chunk, 2 pure-ASCII chars '0'..'?' per byte).
// Canonical invariant: e.p8_sbuf > 0 (handle = p8_sbuf - 1, length = p8_bin) iff the string contains NUL or has length >= P8_SBUF_MIN.
float p8_sbuf_cbuf = -1, p8_sbuf_cidx = -1, p8_sbuf_live, p8_sbuf_gc_next;
string p8_sbuf_cstr;
void p8_sbuf_cache_drop(float buf)
{
	if (buf < 0 || p8_sbuf_cbuf == buf)
	{
		p8_sbuf_cbuf = -1; p8_sbuf_cidx = -1;
		if (p8_sbuf_cstr != "") { strunzone(p8_sbuf_cstr); p8_sbuf_cstr = ""; }
	}
}
void p8_str_free(entity e)
{
	if (e.p8_sbuf > 0) { p8_sbuf_cache_drop(e.p8_sbuf - 1); buf_del(e.p8_sbuf - 1); e.p8_sbuf = 0; if (p8_sbuf_live > 0) p8_sbuf_live -= 1; }
	if (e.p8_str != "") { strunzone(e.p8_str); e.p8_str = ""; }
	e.p8_bin = 0; e.p8_hash = -1;
}
float p8_sbuf_byte(float buf, float idx)
{
	float ci = (idx / 256) & 65535;
	float off = (idx & 255) * 2;
	if (buf != p8_sbuf_cbuf || ci != p8_sbuf_cidx)
	{
		if (p8_sbuf_cstr != "") strunzone(p8_sbuf_cstr);
		p8_sbuf_cstr = strzone(bufstr_get(buf, ci));
		p8_sbuf_cbuf = buf; p8_sbuf_cidx = ci;
	}
	return (str2chr(p8_sbuf_cstr, off) - 48) * 16 + (str2chr(p8_sbuf_cstr, off + 1) - 48);
}
float p8_strlen(entity e)
{
	return ((e.p8_sbuf > 0) ? e.p8_bin : strlen(e.p8_str));
}
float p8_streq(entity a, entity b)
{
	if (a == b) return 1;
	if (!a.p8_sbuf && !b.p8_sbuf) return a.p8_str == b.p8_str;
	if (!a.p8_sbuf || !b.p8_sbuf || a.p8_bin != b.p8_bin) return 0;
	float ba = a.p8_sbuf - 1, bb = b.p8_sbuf - 1, nc = ceil(a.p8_bin / 256);
	for (float c = 0; c < nc; ++c)
		if (bufstr_get(ba, c) != bufstr_get(bb, c)) return 0;
	return 1;
}
float p8_strcmp(entity a, entity b)
{
	if (!a.p8_sbuf && !b.p8_sbuf) return strcmp(a.p8_str, b.p8_str);
	float la = p8_strlen(a), lb = p8_strlen(b), lim = min(la, lb);
	float ba = a.p8_sbuf - 1, bb = b.p8_sbuf - 1;
	if (ba >= 0 && bb >= 0)
	{
		float nc = ceil(lim / 256);
		for (float c = 0; c < nc; ++c)
		{
			string cha = bufstr_get(ba, c), chb = bufstr_get(bb, c);
			if (cha == chb) continue;
			float nbytes = min(256, lim - c * 256);
			for (float j = 0; j < nbytes; ++j)
			{
				float off = j * 2;
				float ca2 = (str2chr(cha, off) - 48) * 16 + (str2chr(cha, off + 1) - 48);
				float cb2 = (str2chr(chb, off) - 48) * 16 + (str2chr(chb, off + 1) - 48);
				if (ca2 != cb2) return ca2 - cb2;
			}
		}
		return la - lb;
	}
	string sa = a.p8_str, sb = b.p8_str;
	for (float k = 0; k < lim; ++k)
	{
		float ca = ((ba >= 0) ? p8_sbuf_byte(ba, k) : str2chr(sa, k));
		float cb = ((bb >= 0) ? p8_sbuf_byte(bb, k) : str2chr(sb, k));
		if (ca != cb) return ca - cb;
	}
	return la - lb;
}
entity p8_newsbufstr(float buf, float blen)
{
	entity e = p8_alloc(2);
	if (e == p8_oom_ent) { buf_del(buf); return e; }
	e.p8_str = ""; e.p8_hash = -1; e.p8_bin = blen; e.p8_sbuf = buf + 1;
	p8_sbuf_live += 1;
	if (p8_sbuf_live >= p8_sbuf_gc_next) p8_midgc_due = 1;
	return e;
}
void p8_retsbufstr(float buf, float blen) { p8_t = P8_STR; p8_n = 0; p8_e = p8_newsbufstr(buf, blen); p8_ex = 0; }
// Decode NUL-safe \x01-escaped string (from breadcrumbs/params or legacy .txt) into a canonical string entity
entity p8_newbinstr(string enc, float blen)
{
	float buf = buf_create(), elen = strlen(enc), ci = 0, cc = 0, total = 0, has0 = 0;
	string chunk = "", seg = "", raw = "";
	for (float k = 0; k < elen; ++k)
	{
		float ch = str2chr(enc, k);
		if (ch == 1 && k + 1 < elen) { k += 1; ch = str2chr(enc, k) - 1; }
		if (ch == 0) has0 = 1;
		else if (!has0 && total < P8_SBUF_MIN) raw = strcat(raw, chr2str(ch));
		seg = strcat(seg, p8_sbuf_enc[ch & 255]);
		cc += 1; total += 1;
		if ((cc & 15) == 0) { chunk = strcat(chunk, seg); seg = ""; }
		if (cc >= 256) { bufstr_set(buf, ci, chunk); chunk = ""; ci += 1; cc = 0; }
	}
	if (seg != "") chunk = strcat(chunk, seg);
	if (chunk != "") bufstr_set(buf, ci, chunk);
	if (!has0 && total < P8_SBUF_MIN) { buf_del(buf); return p8_newstr(raw); }
	return p8_newsbufstr(buf, total);
}
void p8_retbinstr(string enc, float blen) { p8_t = P8_STR; p8_n = 0; p8_e = p8_newbinstr(enc, blen); p8_ex = 0; }
string p8_str_to_binenc(entity e)
{
	if (!e) return "";
	if (!e.p8_sbuf) return e.p8_str;
	float buf = e.p8_sbuf - 1, n = min(e.p8_bin, 4096);
	string o = "", seg = "";
	for (float k = 0; k < n; ++k)
	{
		float ch = p8_sbuf_byte(buf, k);
		if (ch == 0) seg = strcat(seg, "\x01\x01");
		else if (ch == 1) seg = strcat(seg, "\x01\x02");
		else seg = strcat(seg, chr2str(ch));
		if ((k & 31) == 31) { o = strcat(o, seg); seg = ""; }
	}
	return strcat(o, seg);
}
string p8_sbuf_plain(entity e, float max_bytes)
{
	float buf = e.p8_sbuf - 1, n = min(e.p8_bin, max_bytes);
	string o = "", seg = "";
	for (float k = 0; k < n; ++k)
	{
		float ch = p8_sbuf_byte(buf, k);
		if (ch > 0) seg = strcat(seg, chr2str(ch));
		if ((k & 31) == 31) { o = strcat(o, seg); seg = ""; }
	}
	return strcat(o, seg);
}
string p8_str_for_tonum(entity e)
{
	if (!e.p8_sbuf) return e.p8_str;
	float buf = e.p8_sbuf - 1, n = min(e.p8_bin, 256);
	string o = "", seg = "";
	for (float k = 0; k < n; ++k)
	{
		float ch = p8_sbuf_byte(buf, k);
		if (ch == 0) { seg = strcat(seg, "\x01"); break; }
		seg = strcat(seg, chr2str(ch));
		if ((k & 31) == 31) { o = strcat(o, seg); seg = ""; }
	}
	return strcat(o, seg);
}
float p8_strhash(entity e)
{
	if (e.p8_hash >= 0) return e.p8_hash;
	float h = 0;
	if (e.p8_sbuf > 0)
	{
		float buf = e.p8_sbuf - 1, n = e.p8_bin;
		float step = ((n > 256) ? floor(n / 64) : 1);
		for (float k = 0; k < n; k += step)
		{
			float c = p8_sbuf_byte(buf, k);
			h = (h * 31 + c) - 65521 * floor((h * 31 + c) / 65521);
		}
		h = (h * 31 + n) - 65521 * floor((h * 31 + n) / 65521);
	}
	else
	{
		float n2 = strlen(e.p8_str);
		for (float k2 = 0; k2 < n2; ++k2) h = (h * 31 + str2chr(e.p8_str, k2)) - 65521 * floor((h * 31 + str2chr(e.p8_str, k2)) / 65521);
	}
	e.p8_hash = h; return h;
}
string p8_tostr(float t, float n, entity e)
{
	if (t == P8_NIL) return "[nil]";
	if (t == P8_BOOL) return ((n) ? "true" : "false");
	if (t == P8_NUM) return p8_numtext(n);
	if (t == P8_STR) return ((e.p8_sbuf > 0) ? p8_sbuf_plain(e, 4096) : e.p8_str);
	if (t == P8_TAB) return "[table]";
	if (t == P8_THR) return "[thread]";
	return "[function]";
}
void p8_retstr(string s) { p8_t = P8_STR; p8_n = 0; p8_e = p8_newstr(s); p8_ex = 0; }
float p8_digit(float c) { if (c >= 48 && c <= 57) return c - 48; if (c >= 97 && c <= 102) return c - 87; if (c >= 65 && c <= 70) return c - 55; return -1; }
// Read radix digits directly into the integer and fractional halves of a PICO-8 number.
void p8_radix_number(string s, float i, float n, float base, float neg, float serialized)
{
	float hi = 0, frac = 0, any = 0;
	for (; i < n && str2chr(s, i) != 46; ++i)
	{
		float d = p8_digit(str2chr(s, i));
		if (d < 0 || d >= base) return;
		hi = (hi * base + d) & 65535;
		any = 1;
	}
	// Scale from right to left. Discarding each remainder keeps the integer
	// quotient exact, including for decimal literals longer than a float.
	float tail = 0;
	for (float j = n - 1; j > i; --j)
	{
		float d = p8_digit(str2chr(s, j));
		if (d < 0 || d >= base) return;
		float scaled = d * 65536 + frac;
		frac = floor(scaled / base);
		tail = scaled - frac * base;
		any = 1;
	}
	if (!any) return;
	// Legacy node files use JS's shortest round-trip decimal for an already
	// quantized number. Recover that number even when the text ends below it.
	if (serialized && tail * 2 >= base) frac += 1;
	if (neg) { hi = -hi; frac = -frac; }
	p8_set_hilo(hi + floor(frac / 65536), frac);
}
void p8_number_node(entity n, string raw, float neg, float serialized)
{
	float i = 0, base = 10, len = strlen(raw);
	if (str2chr(raw, 0) == 45) { i = 1; neg = !neg; }
	if (i + 1 < len && str2chr(raw, i) == 48)
	{
		float prefix = str2chr(raw, i + 1);
		if (prefix == 120 || prefix == 88) { base = 16; i += 2; }
		else if (prefix == 98 || prefix == 66) { base = 2; i += 2; }
	}
	p8_n = 0; p8_ex = 0;
	p8_radix_number(raw, i, len, base, neg, serialized);
	n.p8_num = p8_n;
	if (p8_ex)
	{
		// Owned by the AST node until the next cart loads.
		entity exact = p8_new();
		exact.p8_kind = 9; exact.p8_i0 = p8_xhi; exact.p8_i1 = p8_xlo;
		n.p8_k = exact;
		p8_ex = 0;
	}
}
// a string as a number, or nil (p8_t): decimal, 0x hex and 0b binary with fractions (pico-8.mjs tonum)
void p8_tonum(string s)
{
	float n = strlen(s);
	// Fast path for single decimal digit ("0".."9") used heavily by minified PICO-8 string calls like n"1"
	if (n == 1)
	{
		float d0 = str2chr(s, 0) - 48;
		if (d0 >= 0 && d0 <= 9) { p8_t = P8_NUM; p8_n = d0; p8_e = NULL; p8_ex = 0; return; }
	}
	// Fast path for 2-digit hex strings ("0x??") used heavily by compressed PICO-8 level loaders
	if (n == 4 && str2chr(s, 0) == 48 && str2chr(s, 1) == 120)
	{
		float d0 = p8_digit(str2chr(s, 2)), d1 = p8_digit(str2chr(s, 3));
		if (d0 >= 0 && d1 >= 0) { p8_t = P8_NUM; p8_n = d0 * 16 + d1; p8_e = NULL; p8_ex = 0; return; }
	}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0;
	float i = 0, neg = 0, base = 10, c;
	// Only trim true ASCII whitespace (space, tab, LF, VT, FF, CR) — control bytes like 0x04 in binary strings (e.g. smb 1-4 firebars) are NOT whitespace!
	while (i < n) { c = str2chr(s, i); if (c != 32 && (c < 9 || c > 13)) break; ++i; }
	while (n > i) { c = str2chr(s, n - 1); if (c != 32 && (c < 9 || c > 13)) break; --n; }
	if (i < n && str2chr(s, i) == 45) { neg = 1; ++i; }
	if (i + 1 < n && str2chr(s, i) == 48 && (str2chr(s, i + 1) == 120 || str2chr(s, i + 1) == 88)) { base = 16; i += 2; }
	else if (i + 1 < n && str2chr(s, i) == 48 && (str2chr(s, i + 1) == 98 || str2chr(s, i + 1) == 66)) { base = 2; i += 2; }
	p8_radix_number(s, i, n, base, neg, 0);
}
// Parse tonum(s, flags) where flags & 1 = raw hex nibbles (non-hex chars count as 0)
// and flags & 2 = 32-bit signed integer shifted right 16 bits into 16.16 fixed-point.
void p8_tonum_flags(string s, float fl)
{
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0;
	float n = strlen(s), i = 0, neg = 0, c, d, hi = 0, lo = 0;
	if (fl & 1)
	{
		for (i = 0; i < n; ++i)
		{
			d = p8_digit(str2chr(s, i));
			if (d < 0) d = 0;
			hi = ((hi * 16) + floor(lo / 4096)) & 65535;
			lo = ((lo * 16) + d) & 65535;
		}
		if (fl & 2) p8_set_hilo(hi, lo);
		else p8_set_hilo(lo, 0);
		return;
	}
	// flags & 2 without flags & 1: strtol-style signed decimal int32 >> 16
	while (i < n) { c = str2chr(s, i); if (c != 32 && (c < 9 || c > 13)) break; ++i; }
	if (i < n && str2chr(s, i) == 45) { neg = 1; ++i; }
	else if (i < n && str2chr(s, i) == 43) ++i;
	for (; i < n; ++i)
	{
		d = p8_digit(str2chr(s, i));
		if (d < 0 || d >= 10) break;
		float nl = lo * 10 + d;
		float carry = floor(nl / 65536);
		lo = nl - carry * 65536;
		hi = (hi * 10 + carry) & 65535;
	}
	if (neg)
	{
		lo = (65536 - lo) & 65535;
		hi = (65535 - hi + ((lo == 0) ? 1 : 0)) & 65535;
	}
	p8_set_hilo(hi, lo);
}

// ---- tables (O(1) 32-slot direct integer array 0..31 in s32..s63 + 64-element chunked pages for 32..16383 + 16 inline pairs + overflow hash chain)
// Empty table literals ({}) start as lazy compact slots (p8_e == NULL, p8_n == 1..P8_CTAB_MAX-1) stored 64 per page
// entity (64x fewer edicts) until a non-nil key or metatable is written to them. This lets carts with large sparse
// 3D grids (e.g. 32x32x32 in isomine) stay well within DarkPlaces' 32768 CSQC edict ceiling.
const float P8_CTAB_MAX = 65536;
entity p8_ctab_pages[1024];
float p8_ctab_hi, p8_ctab_free_head, p8_ctab_count;
void p8_clear64_t(entity ch);
entity p8_newtable() { entity t = p8_alloc(3); p8_idc += 1; t.p8_id = p8_idc; t.p8_first = t.p8_last = t.p8_meta = t.p8_tnx = t.p8_arr = NULL; t.p8_len = 0; t.p8_maxk = 0; t.p8_amax = 0; t.p8_tomb = 0; t.p8_i0 = 0; t.p8_i1 = 0; t.p8_ctab_id = 0; return t; }
void p8_ctab_reset()
{
	float max_pg = floor(p8_ctab_hi / 64);
	for (float i = 0; i <= max_pg; ++i)
	{
		if (p8_ctab_pages[i]) { p8_give(p8_ctab_pages[i]); p8_ctab_pages[i] = NULL; }
	}
	p8_ctab_hi = 0;
	p8_ctab_free_head = 0;
	p8_ctab_count = 0;
}
float p8_ctab_alloc()
{
	float id = 0;
	if (p8_ctab_free_head > 0)
	{
		id = p8_ctab_free_head;
		entity pg = p8_ctab_pages[floor(id / 64)];
		p8_slotf(id & 63);
		p8_ctab_free_head = pg.(p8_gfn);
		pg.(p8_gft) = 1; pg.(p8_gfn) = 0; pg.(p8_gfe) = NULL;
	}
	else if (p8_ctab_hi < P8_CTAB_MAX - 1)
	{
		id = p8_ctab_hi + 1;
		float pgi = floor(id / 64);
		entity pg2 = p8_ctab_pages[pgi];
		if (!pg2)
		{
			pg2 = p8_new();
			if (pg2 == p8_oom_ent) return 0;
			pg2.p8_kind = 14;
			p8_clear64_t(pg2);
			p8_ctab_pages[pgi] = pg2;
		}
		p8_ctab_hi = id;
		p8_slotf(id & 63);
		pg2.(p8_gft) = 1; pg2.(p8_gfn) = 0; pg2.(p8_gfe) = NULL;
	}
	else
		return 0;
	p8_ctab_count += 1;
	return id;
}
entity p8_tab_ro(float tn, entity te)
{
	if (te) return te;
	if (tn <= 0 || tn > p8_ctab_hi) return NULL;
	entity pg = p8_ctab_pages[floor(tn / 64)];
	if (!pg) return NULL;
	p8_slotf(tn & 63);
	return pg.(p8_gfe);
}
entity p8_tab_rw(float tn, entity te)
{
	if (te) return te;
	if (tn <= 0 || tn > p8_ctab_hi) return NULL;
	entity pg = p8_ctab_pages[floor(tn / 64)];
	if (!pg) return NULL;
	p8_slotf(tn & 63);
	entity e = pg.(p8_gfe);
	if (e) return e;
	e = p8_newtable();
	if (e == p8_oom_ent) return e;
	e.p8_ctab_id = tn;
	p8_slotf(tn & 63);
	pg.(p8_gfe) = e;
	return e;
}
#define P8_Z4E(a,b,c2,d2) ent.p8_s##a##e = NULL; ent.p8_s##b##e = NULL; ent.p8_s##c2##e = NULL; ent.p8_s##d2##e = NULL;
void p8_clear64_e(entity ent)
{
	ent.p8_nx = NULL;
	P8_Z4E(0,1,2,3)     P8_Z4E(4,5,6,7)     P8_Z4E(8,9,10,11)   P8_Z4E(12,13,14,15)
	P8_Z4E(16,17,18,19) P8_Z4E(20,21,22,23) P8_Z4E(24,25,26,27) P8_Z4E(28,29,30,31)
	P8_Z4E(32,33,34,35) P8_Z4E(36,37,38,39) P8_Z4E(40,41,42,43) P8_Z4E(44,45,46,47)
	P8_Z4E(48,49,50,51) P8_Z4E(52,53,54,55) P8_Z4E(56,57,58,59) P8_Z4E(60,61,62,63)
}
#undef P8_Z4E
#define P8_Z4T(a,b,c2,d2) ent.p8_s##a##t = 0; ent.p8_s##a##e = NULL; ent.p8_s##b##t = 0; ent.p8_s##b##e = NULL; ent.p8_s##c2##t = 0; ent.p8_s##c2##e = NULL; ent.p8_s##d2##t = 0; ent.p8_s##d2##e = NULL;
void p8_clear64_t(entity ent)
{
	P8_Z4T(0,1,2,3)     P8_Z4T(4,5,6,7)     P8_Z4T(8,9,10,11)   P8_Z4T(12,13,14,15)
	P8_Z4T(16,17,18,19) P8_Z4T(20,21,22,23) P8_Z4T(24,25,26,27) P8_Z4T(28,29,30,31)
	P8_Z4T(32,33,34,35) P8_Z4T(36,37,38,39) P8_Z4T(40,41,42,43) P8_Z4T(44,45,46,47)
	P8_Z4T(48,49,50,51) P8_Z4T(52,53,54,55) P8_Z4T(56,57,58,59) P8_Z4T(60,61,62,63)
}
#undef P8_Z4T
entity p8_arr_chunk_get(entity t, float off)
{
	entity d = t.p8_arr;
	if (!d) return NULL;
	float pg = (off / 64) & 255;
	if (pg >= t.p8_amax) return NULL;
	if (pg < 32)
	{
		if (pg < 16)
		{
			if (pg < 8)
			{
				if (pg < 4) { if (pg < 2) return ((pg == 0) ? d.p8_s0e : d.p8_s1e); return ((pg == 2) ? d.p8_s2e : d.p8_s3e); }
				if (pg < 6) return ((pg == 4) ? d.p8_s4e : d.p8_s5e);
				return ((pg == 6) ? d.p8_s6e : d.p8_s7e);
			}
			if (pg < 12) { if (pg < 10) return ((pg == 8) ? d.p8_s8e : d.p8_s9e); return ((pg == 10) ? d.p8_s10e : d.p8_s11e); }
			if (pg < 14) return ((pg == 12) ? d.p8_s12e : d.p8_s13e);
			return ((pg == 14) ? d.p8_s14e : d.p8_s15e);
		}
		if (pg < 24)
		{
			if (pg < 20) { if (pg < 18) return ((pg == 16) ? d.p8_s16e : d.p8_s17e); return ((pg == 18) ? d.p8_s18e : d.p8_s19e); }
			if (pg < 22) return ((pg == 20) ? d.p8_s20e : d.p8_s21e);
			return ((pg == 22) ? d.p8_s22e : d.p8_s23e);
		}
		if (pg < 28) { if (pg < 26) return ((pg == 24) ? d.p8_s24e : d.p8_s25e); return ((pg == 26) ? d.p8_s26e : d.p8_s27e); }
		if (pg < 30) return ((pg == 28) ? d.p8_s28e : d.p8_s29e);
		return ((pg == 30) ? d.p8_s30e : d.p8_s31e);
	}
	while (pg >= 64) { d = d.p8_nx; if (!d) return NULL; pg -= 64; }
	p8_slotf(pg);
	return d.(p8_gfe);
}
entity p8_arr_chunk_ensure(entity t, float off)
{
	float pg0 = floor(off / 64), pg = pg0;
	if (!t.p8_arr)
	{
		entity nd = p8_new();
		if (nd == p8_oom_ent) return NULL;
		nd.p8_kind = 11; p8_clear64_e(nd); t.p8_arr = nd; p8_galloc += 1;
	}
	entity d = t.p8_arr;
	while (pg >= 64)
	{
		if (!d.p8_nx)
		{
			entity nd2 = p8_new();
			if (nd2 == p8_oom_ent) return NULL;
			nd2.p8_kind = 11; p8_clear64_e(nd2); d.p8_nx = nd2; p8_galloc += 1;
		}
		d = d.p8_nx; pg -= 64;
	}
	p8_slotf(pg);
	entity ch = d.(p8_gfe);
	if (!ch)
	{
		ch = p8_new();
		if (ch == p8_oom_ent) return NULL;
		ch.p8_kind = 10; ch.p8_x = 0; p8_clear64_t(ch);
		p8_slotf(pg); d.(p8_gfe) = ch; p8_galloc += 1;
	}
	if (pg0 + 1 > t.p8_amax) t.p8_amax = pg0 + 1;
	return ch;
}
void p8_arr_free(entity t)
{
	entity d = t.p8_arr;
	if (!d) return;
	float rem = t.p8_amax;
	while (d)
	{
		entity dnx = d.p8_nx;
		float lim = min(64, rem);
		for (float p = 0; p < lim; ++p)
		{
			p8_slotf(p);
			entity ch = d.(p8_gfe);
			if (ch) { d.(p8_gfe) = NULL; p8_give(ch); }
		}
		d.p8_nx = NULL;
		p8_give(d);
		rem = max(0, rem - 64);
		d = dnx;
	}
	t.p8_arr = NULL; t.p8_amax = 0;
}
float p8_khash(float kt, float kn, entity ke)
{
	if (kt == P8_NUM) { float fl = floor(kn); return fl * 31 + floor((kn - fl) * 256); }
	if (kt == P8_STR) return p8_strhash(ke);
	if (kt == P8_BOOL) return kn + 1;
	if (kt == P8_BUI) return kn * 7 + ((ke) ? ke.p8_id : 0);
	if (kt == P8_TAB && !ke) return kn;
	return ke.p8_id;
}
float p8_bucket(entity t, float kt, float kn, entity ke) { float v = t.p8_id * 7 + p8_khash(kt, kn, ke); return floor(v) & 1023; }
float p8_keyeq_raw(float akt, float akn, entity ake, float kt, float kn, entity ke)
{
	if (akt != kt) return false;
	if (kt == P8_STR) return p8_streq(ake, ke);
	if (kt == P8_NUM || kt == P8_BOOL) return akn == kn;
	if (kt == P8_BUI || kt == P8_TAB) return akn == kn && ake == ke;
	return ake == ke;
}
float p8_keyeq(entity en, float kt, float kn, entity ke)
{
	return p8_keyeq_raw(en.p8_kt, en.p8_kn, en.p8_ke, kt, kn, ke);
}
float p8_g_ver;
float p8_ifind(entity t, float kt, float kn, entity ke)
{
	float ic = t.p8_i0;
	if (ic <= 0) return -1;
	if (kt == P8_STR && !ke.p8_sbuf)
	{
		string ks = ke.p8_str;
		if (t.p8_s0e == ke || (t.p8_s0t == P8_STR && !t.p8_s0e.p8_sbuf && t.p8_s0e.p8_str == ks)) return 0;
		if (ic <= 1) return -1;
		if (t.p8_s1e == ke || (t.p8_s1t == P8_STR && !t.p8_s1e.p8_sbuf && t.p8_s1e.p8_str == ks)) return 1;
		if (ic <= 2) return -1;
		if (t.p8_s2e == ke || (t.p8_s2t == P8_STR && !t.p8_s2e.p8_sbuf && t.p8_s2e.p8_str == ks)) return 2;
		if (ic <= 3) return -1;
		if (t.p8_s3e == ke || (t.p8_s3t == P8_STR && !t.p8_s3e.p8_sbuf && t.p8_s3e.p8_str == ks)) return 3;
		if (ic <= 4) return -1;
		if (t.p8_s4e == ke || (t.p8_s4t == P8_STR && !t.p8_s4e.p8_sbuf && t.p8_s4e.p8_str == ks)) return 4;
		if (ic <= 5) return -1;
		if (t.p8_s5e == ke || (t.p8_s5t == P8_STR && !t.p8_s5e.p8_sbuf && t.p8_s5e.p8_str == ks)) return 5;
		if (ic <= 6) return -1;
		if (t.p8_s6e == ke || (t.p8_s6t == P8_STR && !t.p8_s6e.p8_sbuf && t.p8_s6e.p8_str == ks)) return 6;
		if (ic <= 7) return -1;
		if (t.p8_s7e == ke || (t.p8_s7t == P8_STR && !t.p8_s7e.p8_sbuf && t.p8_s7e.p8_str == ks)) return 7;
		if (ic <= 8) return -1;
		if (t.p8_s8e == ke || (t.p8_s8t == P8_STR && !t.p8_s8e.p8_sbuf && t.p8_s8e.p8_str == ks)) return 8;
		if (ic <= 9) return -1;
		if (t.p8_s9e == ke || (t.p8_s9t == P8_STR && !t.p8_s9e.p8_sbuf && t.p8_s9e.p8_str == ks)) return 9;
		if (ic <= 10) return -1;
		if (t.p8_s10e == ke || (t.p8_s10t == P8_STR && !t.p8_s10e.p8_sbuf && t.p8_s10e.p8_str == ks)) return 10;
		if (ic <= 11) return -1;
		if (t.p8_s11e == ke || (t.p8_s11t == P8_STR && !t.p8_s11e.p8_sbuf && t.p8_s11e.p8_str == ks)) return 11;
		if (ic <= 12) return -1;
		if (t.p8_s12e == ke || (t.p8_s12t == P8_STR && !t.p8_s12e.p8_sbuf && t.p8_s12e.p8_str == ks)) return 12;
		if (ic <= 13) return -1;
		if (t.p8_s13e == ke || (t.p8_s13t == P8_STR && !t.p8_s13e.p8_sbuf && t.p8_s13e.p8_str == ks)) return 13;
		if (ic <= 14) return -1;
		if (t.p8_s14e == ke || (t.p8_s14t == P8_STR && !t.p8_s14e.p8_sbuf && t.p8_s14e.p8_str == ks)) return 14;
		if (ic <= 15) return -1;
		if (t.p8_s15e == ke || (t.p8_s15t == P8_STR && !t.p8_s15e.p8_sbuf && t.p8_s15e.p8_str == ks)) return 15;
		return -1;
	}
	if (p8_keyeq_raw(t.p8_s0t, t.p8_s0n, t.p8_s0e, kt, kn, ke)) return 0;
	if (ic <= 1) return -1;
	if (p8_keyeq_raw(t.p8_s1t, t.p8_s1n, t.p8_s1e, kt, kn, ke)) return 1;
	if (ic <= 2) return -1;
	if (p8_keyeq_raw(t.p8_s2t, t.p8_s2n, t.p8_s2e, kt, kn, ke)) return 2;
	if (ic <= 3) return -1;
	if (p8_keyeq_raw(t.p8_s3t, t.p8_s3n, t.p8_s3e, kt, kn, ke)) return 3;
	for (float i = 4; i < ic; ++i)
	{
		p8_slotf(i);
		if (p8_keyeq_raw(t.(p8_gft), t.(p8_gfn), t.(p8_gfe), kt, kn, ke)) return i;
	}
	return -1;
}
entity p8_find(entity t, float kt, float kn, entity ke)
{
	if (!t.p8_first) return NULL;
	if (kt == P8_NUM)
	{
		if (kn == 0) kn = 0;
		float fl = floor(kn);
		float b = floor(t.p8_id * 7 + fl * 31 + ((kn == fl) ? 0 : floor((kn - fl) * 256))) & 1023;
		for (entity en = p8_hb[b]; en; en = en.p8_hnx) if (en.p8_tab == t && en.p8_kt == P8_NUM && en.p8_kn == kn) return en;
		return NULL;
	}
	if (kt == P8_STR && !ke.p8_sbuf)
	{
		float h = ke.p8_hash; if (h < 0) h = p8_strhash(ke);
		string ks = ke.p8_str;
		for (entity en = p8_hb[floor(t.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx) if (en.p8_tab == t && en.p8_kt == P8_STR && !en.p8_ke.p8_sbuf && en.p8_ke.p8_str == ks) return en;
		return NULL;
	}
	for (entity en = p8_hb[p8_bucket(t, kt, kn, ke)]; en; en = en.p8_hnx) if (en.p8_tab == t && p8_keyeq(en, kt, kn, ke)) return en;
	return NULL;
}
// Fast O(1) global lookup with inline entry cache on O_GLOBAL AST nodes (p8_G is hash-only)
void p8_getglobal(entity ke)
{
	float h = ke.p8_hash;
	if (h < 0) h = p8_strhash(ke);
	if (!ke.p8_sbuf)
	{
		string ks = ke.p8_str;
		for (entity en = p8_hb[floor(p8_G.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx)
			if (en.p8_tab == p8_G && en.p8_kt == P8_STR && !en.p8_ke.p8_sbuf && en.p8_ke.p8_str == ks)
			{
				if (en.p8_vt) { p8_t = en.p8_vt; p8_n = en.p8_vn; p8_e = en.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
				return;
			}
	}
	else
	{
		for (entity en = p8_hb[floor(p8_G.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx)
			if (en.p8_tab == p8_G && en.p8_kt == P8_STR && p8_streq(en.p8_ke, ke))
			{
				if (en.p8_vt) { p8_t = en.p8_vt; p8_n = en.p8_vn; p8_e = en.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
				return;
			}
	}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
}
void p8_getglobal_node(entity n)
{
	if (n.p8_i0 == p8_g_ver)
	{
		entity ge = n.p8_sl;
		if (ge.p8_vt) { p8_t = ge.p8_vt; p8_n = ge.p8_vn; p8_e = ge.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
		return;
	}
	entity ke = n.p8_k;
	string ks = ke.p8_str;
	float h = ke.p8_hash;
	if (h < 0) h = p8_strhash(ke);
	for (entity en = p8_hb[floor(p8_G.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx)
		if (en.p8_tab == p8_G && en.p8_kt == P8_STR && !en.p8_ke.p8_sbuf && en.p8_ke.p8_str == ks)
		{
			n.p8_sl = en; n.p8_i0 = p8_g_ver;
			if (en.p8_vt) { p8_t = en.p8_vt; p8_n = en.p8_vn; p8_e = en.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
			return;
		}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
}
void p8_rawset(entity t, float kt, float kn, entity ke, float vt, float vn, entity ve);
void p8_setglobal_node(entity n, float t, float nv, entity e)
{
	if (n.p8_i0 == p8_g_ver && t != P8_NIL)
	{
		entity ge = n.p8_sl;
		ge.p8_vt = t; ge.p8_vn = nv; ge.p8_ve = e;
		return;
	}
	entity ke = n.p8_k;
	p8_rawset(p8_G, P8_STR, 0, ke, t, nv, e);
	if (t != P8_NIL)
	{
		string ks = ke.p8_str;
		float h = ke.p8_hash;
		if (h < 0) h = p8_strhash(ke);
		for (entity en = p8_hb[floor(p8_G.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx)
			if (en.p8_tab == p8_G && en.p8_kt == P8_STR && !en.p8_ke.p8_sbuf && en.p8_ke.p8_str == ks)
			{
				n.p8_sl = en; n.p8_i0 = p8_g_ver;
				return;
			}
	}
}
// t[k] into p8_t, p8_n, p8_e, without metatables
void p8_rawget(entity t, float kt, float kn, entity ke)
{
	p8_last_islot = -1;
	if (kt == P8_NUM)
	{
		if (kn == 0) kn = 0;
		if (kn >= 0 && kn < 32 && (kn & 31) == kn)
		{
			if (kn >= t.p8_i1) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
			if (kn == 1) { if (t.p8_s33t) { p8_t = t.p8_s33t; p8_n = t.p8_s33n; p8_e = t.p8_s33e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 2) { if (t.p8_s34t) { p8_t = t.p8_s34t; p8_n = t.p8_s34n; p8_e = t.p8_s34e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			p8_slot_read(t, 32 + kn);
			if (!p8_t) { p8_n = 0; p8_e = NULL; }
			return;
		}
		if (kn >= 32 && kn < 16384 && (kn & 16383) == kn)
		{
			entity d = t.p8_arr;
			if (!d) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
			entity ch = ((kn < 96) ? d.p8_s0e : ((kn < 160) ? d.p8_s1e : p8_arr_chunk_get(t, kn - 32)));
			if (!ch) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
			p8_slot_read(ch, (kn - 32) & 63);
			if (!p8_t) { p8_n = 0; p8_e = NULL; }
			return;
		}
		if (t.p8_i1 >= 32 && t.p8_i0 == 0)
		{
			entity en0 = p8_find(t, P8_NUM, kn, NULL);
			if (en0 && en0.p8_vt) { p8_t = en0.p8_vt; p8_n = en0.p8_vn; p8_e = en0.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
			return;
		}
	}
	float ic = t.p8_i0;
	if (ic > 0)
	{
		if (kt == P8_STR && !ke.p8_sbuf)
		{
			string ks = ke.p8_str;
			if (t.p8_s0t == P8_STR && (t.p8_s0e == ke || (!t.p8_s0e.p8_sbuf && t.p8_s0e.p8_str == ks))) { p8_last_islot = 0; if (t.p8_s16t) { p8_t = t.p8_s16t; p8_n = t.p8_s16n; p8_e = t.p8_s16e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (ic > 1)
			{
				if (t.p8_s1t == P8_STR && (t.p8_s1e == ke || (!t.p8_s1e.p8_sbuf && t.p8_s1e.p8_str == ks))) { p8_last_islot = 1; if (t.p8_s17t) { p8_t = t.p8_s17t; p8_n = t.p8_s17n; p8_e = t.p8_s17e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
				if (ic > 2)
				{
					if (t.p8_s2t == P8_STR && (t.p8_s2e == ke || (!t.p8_s2e.p8_sbuf && t.p8_s2e.p8_str == ks))) { p8_last_islot = 2; if (t.p8_s18t) { p8_t = t.p8_s18t; p8_n = t.p8_s18n; p8_e = t.p8_s18e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
					if (ic > 3)
					{
						if (t.p8_s3t == P8_STR && (t.p8_s3e == ke || (!t.p8_s3e.p8_sbuf && t.p8_s3e.p8_str == ks))) { p8_last_islot = 3; if (t.p8_s19t) { p8_t = t.p8_s19t; p8_n = t.p8_s19n; p8_e = t.p8_s19e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
						if (ic > 4)
						{
							if (t.p8_s4t == P8_STR && (t.p8_s4e == ke || (!t.p8_s4e.p8_sbuf && t.p8_s4e.p8_str == ks))) { p8_last_islot = 4; if (t.p8_s20t) { p8_t = t.p8_s20t; p8_n = t.p8_s20n; p8_e = t.p8_s20e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
							if (ic > 5)
							{
								if (t.p8_s5t == P8_STR && (t.p8_s5e == ke || (!t.p8_s5e.p8_sbuf && t.p8_s5e.p8_str == ks))) { p8_last_islot = 5; if (t.p8_s21t) { p8_t = t.p8_s21t; p8_n = t.p8_s21n; p8_e = t.p8_s21e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
								if (ic > 6)
								{
									if (t.p8_s6t == P8_STR && (t.p8_s6e == ke || (!t.p8_s6e.p8_sbuf && t.p8_s6e.p8_str == ks))) { p8_last_islot = 6; if (t.p8_s22t) { p8_t = t.p8_s22t; p8_n = t.p8_s22n; p8_e = t.p8_s22e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
									if (ic > 7)
									{
										if (t.p8_s7t == P8_STR && (t.p8_s7e == ke || (!t.p8_s7e.p8_sbuf && t.p8_s7e.p8_str == ks))) { p8_last_islot = 7; if (t.p8_s23t) { p8_t = t.p8_s23t; p8_n = t.p8_s23n; p8_e = t.p8_s23e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
										if (ic > 8)
										{
											if (t.p8_s8t == P8_STR && (t.p8_s8e == ke || (!t.p8_s8e.p8_sbuf && t.p8_s8e.p8_str == ks))) { p8_last_islot = 8; if (t.p8_s24t) { p8_t = t.p8_s24t; p8_n = t.p8_s24n; p8_e = t.p8_s24e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
											if (ic > 9)
											{
												if (t.p8_s9t == P8_STR && (t.p8_s9e == ke || (!t.p8_s9e.p8_sbuf && t.p8_s9e.p8_str == ks))) { p8_last_islot = 9; if (t.p8_s25t) { p8_t = t.p8_s25t; p8_n = t.p8_s25n; p8_e = t.p8_s25e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
												if (ic > 10)
												{
													if (t.p8_s10t == P8_STR && (t.p8_s10e == ke || (!t.p8_s10e.p8_sbuf && t.p8_s10e.p8_str == ks))) { p8_last_islot = 10; if (t.p8_s26t) { p8_t = t.p8_s26t; p8_n = t.p8_s26n; p8_e = t.p8_s26e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
													if (ic > 11)
													{
														if (t.p8_s11t == P8_STR && (t.p8_s11e == ke || (!t.p8_s11e.p8_sbuf && t.p8_s11e.p8_str == ks))) { p8_last_islot = 11; if (t.p8_s27t) { p8_t = t.p8_s27t; p8_n = t.p8_s27n; p8_e = t.p8_s27e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
														if (ic > 12)
														{
															if (t.p8_s12t == P8_STR && (t.p8_s12e == ke || (!t.p8_s12e.p8_sbuf && t.p8_s12e.p8_str == ks))) { p8_last_islot = 12; if (t.p8_s28t) { p8_t = t.p8_s28t; p8_n = t.p8_s28n; p8_e = t.p8_s28e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
															if (ic > 13)
															{
																if (t.p8_s13t == P8_STR && (t.p8_s13e == ke || (!t.p8_s13e.p8_sbuf && t.p8_s13e.p8_str == ks))) { p8_last_islot = 13; if (t.p8_s29t) { p8_t = t.p8_s29t; p8_n = t.p8_s29n; p8_e = t.p8_s29e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
																if (ic > 14)
																{
																	if (t.p8_s14t == P8_STR && (t.p8_s14e == ke || (!t.p8_s14e.p8_sbuf && t.p8_s14e.p8_str == ks))) { p8_last_islot = 14; if (t.p8_s30t) { p8_t = t.p8_s30t; p8_n = t.p8_s30n; p8_e = t.p8_s30e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
																	if (ic > 15 && t.p8_s15t == P8_STR && (t.p8_s15e == ke || (!t.p8_s15e.p8_sbuf && t.p8_s15e.p8_str == ks))) { p8_last_islot = 15; if (t.p8_s31t) { p8_t = t.p8_s31t; p8_n = t.p8_s31n; p8_e = t.p8_s31e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
																}
															}
														}
													}
												}
											}
										}
									}
								}
							}
						}
					}
				}
			}
		}
		else
		{
			if (p8_keyeq_raw(t.p8_s0t, t.p8_s0n, t.p8_s0e, kt, kn, ke)) { if (t.p8_s16t) { p8_t = t.p8_s16t; p8_n = t.p8_s16n; p8_e = t.p8_s16e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (ic > 1)
			{
				if (p8_keyeq_raw(t.p8_s1t, t.p8_s1n, t.p8_s1e, kt, kn, ke)) { if (t.p8_s17t) { p8_t = t.p8_s17t; p8_n = t.p8_s17n; p8_e = t.p8_s17e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
				if (ic > 2)
				{
					if (p8_keyeq_raw(t.p8_s2t, t.p8_s2n, t.p8_s2e, kt, kn, ke)) { if (t.p8_s18t) { p8_t = t.p8_s18t; p8_n = t.p8_s18n; p8_e = t.p8_s18e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
					if (ic > 3)
					{
						if (p8_keyeq_raw(t.p8_s3t, t.p8_s3n, t.p8_s3e, kt, kn, ke)) { if (t.p8_s19t) { p8_t = t.p8_s19t; p8_n = t.p8_s19n; p8_e = t.p8_s19e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
						for (float i = 4; i < ic; ++i)
						{
							p8_slotf(i);
							if (p8_keyeq_raw(t.(p8_gft), t.(p8_gfn), t.(p8_gfe), kt, kn, ke))
							{
								p8_slotf(16 + i);
								float ivt = t.(p8_gft);
								if (ivt) { p8_t = ivt; p8_n = t.(p8_gfn); p8_e = t.(p8_gfe); } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
								return;
							}
						}
					}
				}
			}
		}
	}
	entity en = p8_find(t, kt, kn, ke);
	if (en && en.p8_vt) { p8_t = en.p8_vt; p8_n = en.p8_vn; p8_e = en.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
}
float p8_hasnum(entity t, float k)
{
	if (k >= 0 && k < 32 && (k & 31) == k)
	{
		if (k >= t.p8_i1) return false;
		return p8_slot_type(t, 32 + k) != 0;
	}
	if (k >= 32 && k < 16384 && (k & 16383) == k)
	{
		entity d = t.p8_arr;
		if (!d) return false;
		entity ch = ((k < 96) ? d.p8_s0e : ((k < 160) ? d.p8_s1e : p8_arr_chunk_get(t, k - 32)));
		if (!ch) return false;
		return p8_slot_type(ch, (k - 32) & 63) != 0;
	}
	float ii = p8_ifind(t, P8_NUM, k, NULL);
	if (ii >= 0) return p8_slot_type(t, 16 + ii) != 0;
	entity en = p8_find(t, P8_NUM, k, NULL);
	return en && en.p8_vt;
}
void p8_rawset(entity t, float kt, float kn, entity ke, float vt, float vn, entity ve)
{
	p8_last_islot = -1;
	if (kt == P8_NIL) { p8_err("table index is nil"); return; }
	if (kt == P8_NUM)
	{
		if (kn == 0) kn = 0;
		if (kn >= 0 && kn < 32 && (kn & 31) == kn)
		{
			if (vt == P8_NIL)
			{
				if (kn >= t.p8_i1) return;
				if (!p8_slot_type(t, 32 + kn)) return;
				p8_slot_write(t, 32 + kn, P8_NIL, 0, NULL);
				if (!t.p8_tomb) { t.p8_tomb = 1; t.p8_tnx = p8_tombs; p8_tombs = t; }
				if (kn == t.p8_len) { t.p8_len -= 1; while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1; }
				return;
			}
			if (kn >= t.p8_i1)
			{
				for (float j = t.p8_i1; j < kn; ++j) p8_slot_write(t, 32 + j, P8_NIL, 0, NULL);
				t.p8_i1 = kn + 1;
			}
			if (kn == 1) { t.p8_s33t = vt; t.p8_s33n = vn; t.p8_s33e = ve; }
			else if (kn == 2) { t.p8_s34t = vt; t.p8_s34n = vn; t.p8_s34e = ve; }
			else p8_slot_write(t, 32 + kn, vt, vn, ve);
			if (kn > t.p8_maxk) t.p8_maxk = kn;
			if (kn == t.p8_len + 1)
			{
				t.p8_len += 1;
				if (t.p8_len < t.p8_maxk)
					while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1;
			}
			return;
		}
		if (kn >= 32 && kn < 16384 && (kn & 16383) == kn)
		{
			if (vt == P8_NIL)
			{
				entity d0 = t.p8_arr;
				if (!d0) return;
				entity ch0 = ((kn < 96) ? d0.p8_s0e : ((kn < 160) ? d0.p8_s1e : p8_arr_chunk_get(t, kn - 32)));
				if (!ch0) return;
				float s0 = (kn - 32) & 63;
				if (!p8_slot_type(ch0, s0)) return;
				p8_slot_write(ch0, s0, P8_NIL, 0, NULL);
				if (kn == t.p8_len) { t.p8_len -= 1; while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1; }
				return;
			}
			entity d1 = t.p8_arr;
			entity ch1 = ((d1 && kn < 96) ? d1.p8_s0e : ((d1 && kn < 160) ? d1.p8_s1e : NULL));
			if (!ch1) ch1 = p8_arr_chunk_ensure(t, kn - 32);
			if (!ch1) return;
			if (ve || vt == P8_TAB) ch1.p8_x = 1;
			p8_slot_write(ch1, (kn - 32) & 63, vt, vn, ve);
			if (kn > t.p8_maxk) t.p8_maxk = kn;
			if (kn == t.p8_len + 1)
			{
				t.p8_len += 1;
				if (t.p8_len < t.p8_maxk)
					while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1;
			}
			return;
		}
	}
	if (t.p8_i0 == 0 && !t.p8_first && t != p8_G && !(kt == P8_NUM && t.p8_i1 >= 32))
	{
		if (vt == P8_NIL) return;
		t.p8_i0 = 1; t.p8_s0t = kt; t.p8_s0n = kn; t.p8_s0e = ke;
		t.p8_s16t = vt; t.p8_s16n = vn; t.p8_s16e = ve;
		p8_last_islot = 0;
		if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
		return;
	}
	float ii = p8_ifind(t, kt, kn, ke);
	if (ii >= 0)
	{
		p8_last_islot = ii;
		if (vt != P8_NIL)
		{
			if (ii < 8)
			{
				if (ii < 4)
				{
					if (ii < 2) { if (ii == 0) { t.p8_s16t = vt; t.p8_s16n = vn; t.p8_s16e = ve; } else { t.p8_s17t = vt; t.p8_s17n = vn; t.p8_s17e = ve; } }
					else { if (ii == 2) { t.p8_s18t = vt; t.p8_s18n = vn; t.p8_s18e = ve; } else { t.p8_s19t = vt; t.p8_s19n = vn; t.p8_s19e = ve; } }
				}
				else
				{
					if (ii < 6) { if (ii == 4) { t.p8_s20t = vt; t.p8_s20n = vn; t.p8_s20e = ve; } else { t.p8_s21t = vt; t.p8_s21n = vn; t.p8_s21e = ve; } }
					else { if (ii == 6) { t.p8_s22t = vt; t.p8_s22n = vn; t.p8_s22e = ve; } else { t.p8_s23t = vt; t.p8_s23n = vn; t.p8_s23e = ve; } }
				}
			}
			else
			{
				if (ii < 12)
				{
					if (ii < 10) { if (ii == 8) { t.p8_s24t = vt; t.p8_s24n = vn; t.p8_s24e = ve; } else { t.p8_s25t = vt; t.p8_s25n = vn; t.p8_s25e = ve; } }
					else { if (ii == 10) { t.p8_s26t = vt; t.p8_s26n = vn; t.p8_s26e = ve; } else { t.p8_s27t = vt; t.p8_s27n = vn; t.p8_s27e = ve; } }
				}
				else
				{
					if (ii < 14) { if (ii == 12) { t.p8_s28t = vt; t.p8_s28n = vn; t.p8_s28e = ve; } else { t.p8_s29t = vt; t.p8_s29n = vn; t.p8_s29e = ve; } }
					else { if (ii == 14) { t.p8_s30t = vt; t.p8_s30n = vn; t.p8_s30e = ve; } else { t.p8_s31t = vt; t.p8_s31n = vn; t.p8_s31e = ve; } }
				}
			}
			if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
			return;
		}
		p8_slotf(16 + ii);
		if (!t.(p8_gft)) return;
		t.(p8_gft) = P8_NIL; t.(p8_gfn) = 0; t.(p8_gfe) = NULL;
		if (!t.p8_tomb) { t.p8_tomb = 1; t.p8_tnx = p8_tombs; p8_tombs = t; }
		if (kt == P8_NUM && kn == t.p8_len) { t.p8_len -= 1; while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1; }
		return;
	}
	entity en = p8_find(t, kt, kn, ke);
	if (vt == P8_NIL)
	{
		if (!en || !en.p8_vt) return;
		en.p8_vt = P8_NIL; en.p8_vn = 0; en.p8_ve = NULL;
		if (!t.p8_tomb) { t.p8_tomb = 1; t.p8_tnx = p8_tombs; p8_tombs = t; }
		if (kt == P8_NUM && kn == t.p8_len) { t.p8_len -= 1; while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1; }
		return;
	}
	if (!en)
	{
		if (t != p8_G && t.p8_i0 < 16 && !(kt == P8_NUM && t.p8_i1 >= 32))
		{
			float s = t.p8_i0; t.p8_i0 = s + 1; p8_last_islot = s;
			if (s < 8)
			{
				if (s < 4)
				{
					if (s < 2) { if (s == 0) { t.p8_s0t = kt; t.p8_s0n = kn; t.p8_s0e = ke; t.p8_s16t = vt; t.p8_s16n = vn; t.p8_s16e = ve; } else { t.p8_s1t = kt; t.p8_s1n = kn; t.p8_s1e = ke; t.p8_s17t = vt; t.p8_s17n = vn; t.p8_s17e = ve; } }
					else { if (s == 2) { t.p8_s2t = kt; t.p8_s2n = kn; t.p8_s2e = ke; t.p8_s18t = vt; t.p8_s18n = vn; t.p8_s18e = ve; } else { t.p8_s3t = kt; t.p8_s3n = kn; t.p8_s3e = ke; t.p8_s19t = vt; t.p8_s19n = vn; t.p8_s19e = ve; } }
				}
				else
				{
					if (s < 6) { if (s == 4) { t.p8_s4t = kt; t.p8_s4n = kn; t.p8_s4e = ke; t.p8_s20t = vt; t.p8_s20n = vn; t.p8_s20e = ve; } else { t.p8_s5t = kt; t.p8_s5n = kn; t.p8_s5e = ke; t.p8_s21t = vt; t.p8_s21n = vn; t.p8_s21e = ve; } }
					else { if (s == 6) { t.p8_s6t = kt; t.p8_s6n = kn; t.p8_s6e = ke; t.p8_s22t = vt; t.p8_s22n = vn; t.p8_s22e = ve; } else { t.p8_s7t = kt; t.p8_s7n = kn; t.p8_s7e = ke; t.p8_s23t = vt; t.p8_s23n = vn; t.p8_s23e = ve; } }
				}
			}
			else
			{
				if (s < 12)
				{
					if (s < 10) { if (s == 8) { t.p8_s8t = kt; t.p8_s8n = kn; t.p8_s8e = ke; t.p8_s24t = vt; t.p8_s24n = vn; t.p8_s24e = ve; } else { t.p8_s9t = kt; t.p8_s9n = kn; t.p8_s9e = ke; t.p8_s25t = vt; t.p8_s25n = vn; t.p8_s25e = ve; } }
					else { if (s == 10) { t.p8_s10t = kt; t.p8_s10n = kn; t.p8_s10e = ke; t.p8_s26t = vt; t.p8_s26n = vn; t.p8_s26e = ve; } else { t.p8_s11t = kt; t.p8_s11n = kn; t.p8_s11e = ke; t.p8_s27t = vt; t.p8_s27n = vn; t.p8_s27e = ve; } }
				}
				else
				{
					if (s < 14) { if (s == 12) { t.p8_s12t = kt; t.p8_s12n = kn; t.p8_s12e = ke; t.p8_s28t = vt; t.p8_s28n = vn; t.p8_s28e = ve; } else { t.p8_s13t = kt; t.p8_s13n = kn; t.p8_s13e = ke; t.p8_s29t = vt; t.p8_s29n = vn; t.p8_s29e = ve; } }
					else { if (s == 14) { t.p8_s14t = kt; t.p8_s14n = kn; t.p8_s14e = ke; t.p8_s30t = vt; t.p8_s30n = vn; t.p8_s30e = ve; } else { t.p8_s15t = kt; t.p8_s15n = kn; t.p8_s15e = ke; t.p8_s31t = vt; t.p8_s31n = vn; t.p8_s31e = ve; } }
				}
			}
			if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
			return;
		}
		en = p8_new();
		if (en == p8_oom_ent) return;
		en.p8_kind = 6; en.p8_lnx = NULL; p8_galloc += 1; en.p8_tab = t; en.p8_kt = kt; en.p8_kn = kn; en.p8_ke = ke;
		float b = p8_bucket(t, kt, kn, ke); en.p8_hash = b; en.p8_hnx = p8_hb[b]; p8_hb[b] = en;
		en.p8_lpv = t.p8_last; if (t.p8_last) t.p8_last.p8_lnx = en; else t.p8_first = en; t.p8_last = en;
	}
	en.p8_vt = vt; en.p8_vn = vn; en.p8_ve = ve;
	if (kt == P8_NUM)
	{
		if (kn > t.p8_maxk) t.p8_maxk = kn;
		if (kn == t.p8_len + 1)
		{
			t.p8_len += 1;
			if (t.p8_len < t.p8_maxk)
				while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1;
		}
	}
}
void p8_unlink(entity en)   // an entry out of its hash chain and its table's list, and gone
{
	entity t = en.p8_tab;
	if (t == p8_G) p8_g_ver += 1;
	// Use the bucket recorded at insert time: during GC sweep, en.p8_ke (e.g. a dead dynamic string)
	// may already have been freed and cleared before its owning table is swept.
	float b = en.p8_hash;
	if (p8_hb[b] == en) p8_hb[b] = en.p8_hnx;
	else for (entity h = p8_hb[b]; h; h = h.p8_hnx) if (h.p8_hnx == en) { h.p8_hnx = en.p8_hnx; break; }
	if (en.p8_lpv) en.p8_lpv.p8_lnx = en.p8_lnx; else t.p8_first = en.p8_lnx;
	if (en.p8_lnx) en.p8_lnx.p8_lpv = en.p8_lpv; else t.p8_last = en.p8_lpv;
	en.p8_hnx = NULL; en.p8_lnx = NULL; en.p8_lpv = NULL; en.p8_tab = NULL;
	p8_give(en);
}
void p8_droptombs()   // at the frame's end: entries set to nil go (pico-8.mjs guarded)
{
	for (entity t = p8_tombs; t; )
	{
		entity nt = t.p8_tnx;
		while (t.p8_i1 > 0)
		{
			p8_slotf(32 + t.p8_i1 - 1);
			if (t.(p8_gft)) break;
			t.p8_i1 -= 1;
		}
		float ic = t.p8_i0, w = 0;
		for (float i = 0; i < ic; ++i)
		{
			p8_slotf(16 + i);
			float vt = t.(p8_gft);
			if (!vt) continue;
			if (w != i)
			{
				float vn = t.(p8_gfn); entity ve = t.(p8_gfe);
				p8_slotf(i); float kt = t.(p8_gft), kn = t.(p8_gfn); entity ke = t.(p8_gfe);
				p8_slotf(w); t.(p8_gft) = kt; t.(p8_gfn) = kn; t.(p8_gfe) = ke;
				p8_slotf(16 + w); t.(p8_gft) = vt; t.(p8_gfn) = vn; t.(p8_gfe) = ve;
			}
			w += 1;
		}
		t.p8_i0 = w;
		for (entity en = t.p8_first; en; ) { entity nx = en.p8_lnx; if (!en.p8_vt) p8_unlink(en); en = nx; }
		t.p8_tomb = 0; t.p8_tnx = NULL; t = nt;
	}
	p8_tombs = NULL;
}
// a field by name: t.name, for the machine's own lookups (metatables' __index ...)
entity p8_names_n, p8_names_index, p8_names_newindex, p8_names_call, p8_names_eq, p8_names_lt, p8_names_le, p8_names_concat, p8_names_unm, p8_names_len, p8_names_tostring, p8_names_pairs, p8_names_ipairs, p8_names_metatable;
entity p8_binnames[23];
void p8_metaget(float t, float n, entity e, entity name)
{
	if (t != P8_TAB) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
	entity te = p8_tab_ro(n, e);
	if (!te || !te.p8_meta) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
	p8_rawget(te.p8_meta, P8_STR, 0, name);
}

// ---- frames: from the free list; p8_slotf(k) puts slot k's fields in p8_gft, p8_gfn, p8_gfe (slow path: lists that
// are not known when compiled, as a call's values spread into another list)
entity p8_frame()
{
	entity fr = p8_freeframes;
	if (fr) p8_freeframes = fr.p8_free;
	else
	{
		if (p8_max_edict >= 32200) { p8_err("out of memory (frame limit)"); return p8_oom_ent; }
		p8_edicts_spawned += 1;
		fr = new_pure(p8_framee); fr.p8_kind = 7;
		float id = etof(fr);
		if (id > p8_max_edict) p8_max_edict = id;
	}
	fr.p8_free = NULL; fr.p8_cl = NULL; fr.p8_va = NULL; fr.p8_vac = 0; fr.p8_apv = NULL; fr.p8_i1 = 0; fr.p8_nx = NULL;
	return fr;
}
void p8_release(entity fr) { if (!fr || fr == p8_oom_ent) return; if (fr.p8_nx) { p8_release(fr.p8_nx); fr.p8_nx = NULL; } if (fr.p8_va) { p8_release(fr.p8_va); fr.p8_va = NULL; } fr.p8_apv = NULL; fr.p8_i1 = 0; fr.p8_free = p8_freeframes; p8_freeframes = fr; }
void p8_getslot(entity fr, float k)
{
	while (k >= 64) { fr = fr.p8_nx; if (!fr) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; } k -= 64; }
	p8_slot_read(fr, k);
}
void p8_setslot(entity fr, float k, float t, float n, entity e)
{
	while (k >= 64)
	{
		if (!fr.p8_nx) fr.p8_nx = p8_frame();
		fr = fr.p8_nx;
		k -= 64;
	}
	p8_slot_write(fr, k, t, n, e);
}

void p8_eval(entity n);
void p8_evmulti(entity n);
void p8_execblock(entity s, entity fr);
void p8_call(float ft, float fn, entity fe, entity args, float argc);
void p8_invoke(float ft, float fn, entity fe, entity args, float argc);
entity p8_co_push(float op, entity fr, entity nb, entity nc, entity nd, float vnum, float vi0, float vi1, float vx);
void p8_co_save(entity cn, float slot, float t, float n, entity e);
const float P8_CO_PRINT = 9;
const float P8_CO_LIST = 10;
const float P8_CO_EVAL = 11;
const float P8_CO_TABLE = 12;
const float P8_CO_CALLSITE = 13;
const float P8_CO_STMT = 14;
const float P8_CO_FOREACH = 15;
const float P8_CO_CORESUME = 16;
const float P8_CO_CMP = 17;
const float P8_CO_TRAMPOLINE = 18;

float p8_truthy(float t, float n) { return !(t == P8_NIL || (t == P8_BOOL && n == 0)); }
string p8_typename(float t) { if (t == P8_NIL) return "nil"; if (t == P8_BOOL) return "boolean"; if (t == P8_NUM) return "number"; if (t == P8_STR) return "string"; if (t == P8_TAB) return "table"; if (t == P8_THR) return "thread"; return "function"; }

// a list's values into dest from place base on: each node at its own place (its p8_pt fields), the last one's values
// all counted when it gives many; returns how many
entity p8_fr_of(entity fr, float k);
entity p8_upvalue_cell(entity closure, entity ref)
{
	if (ref.p8_num >= 64) closure = p8_fr_of(closure, ref.p8_num);
	return closure.(ref.p8_fe);
}
float p8_evlist_from(entity first, entity dest, float base, bool resumed)
{
	float cnt = base, k;
	float was_safe = p8_safe_gc; p8_safe_gc = 0;
	entity fr = p8_fr;
	entity segment = ((cnt > 0) ? p8_fr_of(dest, cnt - 1) : dest);
	for (entity e = first; e; e = e.p8_nx)
	{
		if (cnt && !(cnt & 63))
		{
			if (!segment.p8_nx) segment.p8_nx = p8_frame();
			segment = segment.p8_nx;
			if (segment == p8_oom_ent) { dest.p8_i1 = cnt; p8_list_cnt = cnt; p8_safe_gc = was_safe; return cnt; }
		}
		float eop = e.p8_op;
		if (!resumed)
		{
			if (eop == O_LOCAL && !e.p8_x)
			{
				segment.(e.p8_pt) = fr.(e.p8_ft); segment.(e.p8_pn) = fr.(e.p8_fn); segment.(e.p8_pe) = fr.(e.p8_fe); cnt += 1;
				continue;
			}
			if (eop == O_NUM)
			{
				segment.(e.p8_pt) = P8_NUM; segment.(e.p8_pn) = e.p8_num; segment.(e.p8_pe) = e.p8_k; cnt += 1;
				continue;
			}
			if (eop == O_STR)
			{
				segment.(e.p8_pt) = P8_STR; segment.(e.p8_pn) = 0; segment.(e.p8_pe) = e.p8_k; cnt += 1;
				continue;
			}
			if (eop == O_UPVAL)
			{
				entity uc = p8_upvalue_cell(fr.p8_cl, e);
				segment.(e.p8_pt) = uc.p8_vt; segment.(e.p8_pn) = uc.p8_vn; segment.(e.p8_pe) = uc.p8_ve; cnt += 1;
				continue;
			}
		}
		if (!e.p8_nx && e.p8_multi)
		{
			if (!resumed) p8_evmulti(e);
			resumed = false;
			if (p8_flow)
			{
				dest.p8_i1 = cnt;
				if (p8_flow == 6) p8_co_push(P8_CO_LIST, fr, e, dest, NULL, cnt, 0, 0, 0);
				p8_list_cnt = cnt; p8_safe_gc = was_safe; return cnt;
			}
			if (p8_ex) p8_box_num();
			if (p8_rc == 1) { p8_setslot(dest, cnt, p8_t, p8_n, p8_e); cnt += 1; }
			else if (p8_rc > 1)
			{
				entity src = p8_rf;
				for (k = 0; k < p8_rc; ++k) { p8_getslot(src, k); p8_setslot(dest, cnt + k, p8_t, p8_n, p8_e); }
				cnt += p8_rc;
			}
			dest.p8_i1 = cnt; p8_list_cnt = cnt; p8_safe_gc = was_safe; return cnt;
		}
		if (!resumed) p8_eval(e);
		resumed = false;
		if (p8_flow)
		{
			dest.p8_i1 = cnt;
			if (p8_flow == 6) p8_co_push(P8_CO_LIST, fr, e, dest, NULL, cnt, 0, 0, 0);
			p8_list_cnt = cnt; p8_safe_gc = was_safe; return cnt;
		}
		if (p8_ex) p8_box_num();
		segment.(e.p8_pt) = p8_t; segment.(e.p8_pn) = p8_n; segment.(e.p8_pe) = p8_e; cnt += 1;
	}
	dest.p8_i1 = cnt; p8_list_cnt = cnt; p8_safe_gc = was_safe; return cnt;
}
float p8_evlist(entity first, entity dest, float base)
{
	return p8_evlist_from(first, dest, base, false);
}
// a call's results as many values: p8_rc and the first in p8_t; with more than one, all of them in p8_rf
void p8_result_frame(entity tmp, float cnt)
{
	if (p8_rf && p8_rf != tmp) p8_release(p8_rf);
	p8_rf = tmp; p8_rc = cnt;
	if (cnt) p8_getslot(tmp, 0); else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
}

// ---- indexing, with __index and __newindex
void p8_index(float ot, float on, entity oe, float kt, float kn, entity ke)
{
	for (float depth = 0; depth < 100; ++depth)
	{
		if (ot != P8_TAB)
		{
			if (ot == P8_STR)
			{
				if (kt == P8_NUM)
				{
					float L = p8_strlen(oe), idx = floor(kn);
					if (idx < 0) idx = L + idx + 1;
					if (idx >= 1 && idx <= L)
					{
						if (!oe.p8_sbuf) { p8_retstr(substring(oe.p8_str, idx - 1, 1)); return; }
						float ch = p8_sbuf_byte(oe.p8_sbuf - 1, idx - 1);
						if (ch == 0)
						{
							float nb = buf_create();
							bufstr_set(nb, 0, p8_sbuf_enc[0]);
							p8_retsbufstr(nb, 1);
						}
						else p8_retstr(chr2str(ch));
						return;
					}
				}
				p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
			}
			p8_err(strcat("attempt to index a ", p8_typename(ot), " value")); return;
		}
		entity ote = p8_tab_ro(on, oe);
		if (!ote) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
		p8_rawget(ote, kt, kn, ke); if (p8_t) return;
		p8_metaget(ot, on, oe, p8_names_index); if (!p8_t) return;
		if (p8_t == P8_TAB) { on = p8_n; oe = p8_e; continue; }
		entity args = p8_frame();
		args.p8_s0t = ot; args.p8_s0n = on; args.p8_s0e = oe; args.p8_s1t = kt; args.p8_s1n = kn; args.p8_s1e = ke;
		p8_call(p8_t, p8_n, p8_e, args, 2); return;
	}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
}
void p8_setindex(float ot, float on, entity oe, float kt, float kn, entity ke, float vt, float vn, entity ve)
{
	if (ot != P8_TAB) { p8_err(strcat("attempt to index a ", p8_typename(ot), " value")); return; }
	entity ote = p8_tab_ro(on, oe);
	if (ote && ote.p8_meta)
	{
		p8_rawget(ote, kt, kn, ke);
		if (!p8_t)
		{
			p8_metaget(ot, on, oe, p8_names_newindex);
			if (p8_t == P8_TAB) { p8_setindex(P8_TAB, p8_n, p8_e, kt, kn, ke, vt, vn, ve); return; }
			if (p8_t)
			{
				entity args = p8_frame();
				args.p8_s0t = ot; args.p8_s0n = on; args.p8_s0e = oe; args.p8_s1t = kt; args.p8_s1n = kn; args.p8_s1e = ke; args.p8_s2t = vt; args.p8_s2n = vn; args.p8_s2e = ve;
				p8_call(p8_t, p8_n, p8_e, args, 3); return;
			}
		}
	}
	if (!ote && vt == P8_NIL)
	{
		if (kt == P8_NIL) p8_err("table index is nil");
		return;
	}
	ote = p8_tab_rw(on, oe);
	p8_rawset(ote, kt, kn, ke, vt, vn, ve);
}

// ---- operators (pico-8.mjs binop, unop)
float p8_arith_ok;
float p8_arith(float t, float n, entity e)   // a number, or a string that reads as one; p8_arith_ok says which
{
	p8_arith_ok = 1;
	if (t == P8_NUM) return n;
	if (t == P8_STR)
	{
		float st = p8_t, sn = p8_n, sx = p8_ex, sh = p8_xhi, sl = p8_xlo;
		entity se = p8_e;
		p8_tonum(p8_str_for_tonum(e));
		float ok = (p8_t == P8_NUM), v = p8_n;
		p8_t = st; p8_n = sn; p8_e = se; p8_ex = sx; p8_xhi = sh; p8_xlo = sl;
		if (ok) return v;
	}
	p8_arith_ok = 0; return 0;
}
float p8_arith_hilo(float t, float n, entity e)
{
	if (t == P8_NUM) { p8_tohilo_e(n, e); return true; }
	if (t != P8_STR) return false;
	p8_tonum(p8_str_for_tonum(e));
	if (p8_t != P8_NUM) return false;
	if (p8_ex) { p8_hi = p8_xhi; p8_lo = p8_xlo; }
	else p8_tohilo(p8_n);
	return true;
}
float p8_metabin(float op, float at, float an, entity ae, float bt, float bn, entity be)   // true when a metamethod ran
{
	if (op < 1 || op >= 23) return false;
	entity name = p8_binnames[op];
	if (!name) return false;
	p8_metaget(at, an, ae, name); if (!p8_t) p8_metaget(bt, bn, be, name);
	if (!p8_t) return false;
	entity args = p8_frame();
	args.p8_s0t = at; args.p8_s0n = an; args.p8_s0e = ae; args.p8_s1t = bt; args.p8_s1n = bn; args.p8_s1e = be;
	p8_call(p8_t, p8_n, p8_e, args, 2);
	return true;
}
void p8_retb(float v) { p8_t = P8_BOOL; p8_n = ((v) ? 1 : 0); p8_e = NULL; p8_ex = 0; }
void p8_retn(float v) { p8_t = P8_NUM; p8_n = v; p8_e = NULL; p8_ex = 0; }
float p8_numcmp(float a, entity ae, float b, entity be)
{
	if (!ae && !be) return a - b;
	p8_tohilo_e(a, ae);
	float ah = p8_hi, al = p8_lo;
	p8_tohilo_e(b, be);
	if (ah == p8_hi) return al - p8_lo;
	return ((ah + 32768) & 65535) - ((p8_hi + 32768) & 65535);
}
void p8_binop(float op, float at, float an, entity ae, float bt, float bn, entity be)
{
	p8_ex = 0;
	if (op >= 1 && op <= 6)
	{
		if (at == P8_NUM && bt == P8_NUM && !ae && !be && p8_calc_fast(op, an, bn)) return;
		float oka = p8_arith_hilo(at, an, ae), ah = p8_hi, al = p8_lo;
		float okb = p8_arith_hilo(bt, bn, be);
		if (oka && okb) p8_calc_hilo(op, ah, al, p8_hi, p8_lo);
		else if (!p8_metabin(op, at, an, ae, bt, bn, be))
		{
			p8_err(strcat("attempt to perform arithmetic on a ", p8_typename(((!oka) ? at : bt)), " value"));
		}
		return;
	}
	if (at == P8_NUM && bt == P8_NUM && !ae && !be)
	{
		if (op == 9) { p8_t = P8_BOOL; p8_n = (an == bn); p8_e = NULL; return; }
		if (op == 10) { p8_t = P8_BOOL; p8_n = (an != bn); p8_e = NULL; return; }
		if (op == 11) { p8_t = P8_BOOL; p8_n = (an < bn); p8_e = NULL; return; }
		if (op == 12) { p8_t = P8_BOOL; p8_n = (an <= bn); p8_e = NULL; return; }
		if (op == 13) { p8_t = P8_BOOL; p8_n = (an > bn); p8_e = NULL; return; }
		if (op == 14) { p8_t = P8_BOOL; p8_n = (an >= bn); p8_e = NULL; return; }
	}
	float x, y, eq, tt;
	if (op == 9 || op == 10)
	{
		eq = (at == bt && (at == P8_NIL || (an == bn && ae == be)));
		if (!eq && at == P8_STR && bt == P8_STR) eq = p8_streq(ae, be);
		if (at == P8_NUM && bt == P8_NUM) eq = (p8_numcmp(an, ae, bn, be) == 0);
		if (!eq && at == P8_TAB && bt == P8_TAB)
		{
			p8_metaget(at, an, ae, p8_names_eq); if (!p8_t) p8_metaget(bt, bn, be, p8_names_eq);
			if (p8_t)
			{
				entity args = p8_frame(); args.p8_s0t = at; args.p8_s0n = an; args.p8_s0e = ae; args.p8_s1t = bt; args.p8_s1n = bn; args.p8_s1e = be;
				p8_call(p8_t, p8_n, p8_e, args, 2);
				if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_CMP, p8_fr, NULL, NULL, NULL, op, 0, 0, 0); return; }
				eq = p8_truthy(p8_t, p8_n);
			}
		}
		p8_retb(((op == 9) ? eq : !eq)); return;
	}
	if (op >= 11 && op <= 14)
	{
		if (op == 13 || op == 14) { tt = at; at = bt; bt = tt; tt = an; an = bn; bn = tt; entity te = ae; ae = be; be = te; }
		float lt = (op == 11 || op == 13);
		if (at == P8_NUM && bt == P8_NUM) { float c = p8_numcmp(an, ae, bn, be); p8_retb(((lt) ? c < 0 : c <= 0)); return; }
		if (at == P8_STR && bt == P8_STR) { float c = p8_strcmp(ae, be); p8_retb(((lt) ? c < 0 : c <= 0)); return; }
		if (p8_metabin(op, at, an, ae, bt, bn, be))
		{
			if (p8_flow == 6) p8_co_push(P8_CO_CMP, p8_fr, NULL, NULL, NULL, op, 0, 0, 0);
			else if (!p8_flow) p8_retb(p8_truthy(p8_t, p8_n));
			return;
		}
		if (!lt && p8_metabin(11, bt, bn, be, at, an, ae))
		{
			if (p8_flow == 6) p8_co_push(P8_CO_CMP, p8_fr, NULL, NULL, NULL, 10, 0, 0, 0);
			else if (!p8_flow) p8_retb(!p8_truthy(p8_t, p8_n));
			return;
		}
		p8_err(strcat("attempt to compare ", p8_typename(at), " with ", p8_typename(bt))); return;
	}
	if (op == 8)
	{
		if ((at == P8_STR || at == P8_NUM) && (bt == P8_STR || bt == P8_NUM))
		{
			float ab = (at == P8_STR && ae.p8_sbuf > 0), bb = (bt == P8_STR && be.p8_sbuf > 0);
			string sa = ((ab) ? "" : p8_tostr(at, an, ae));
			string sb = ((bb) ? "" : p8_tostr(bt, bn, be));
			float la = ((ab) ? ae.p8_bin : strlen(sa));
			float lb = ((bb) ? be.p8_bin : strlen(sb));
			if (!ab && !bb && la + lb < P8_SBUF_MIN) { p8_retstr(strcat(sa, sb)); return; }
			float nb = buf_create(), ci = 0, cc = 0;
			string chunk = "", seg = "";
			float ba = ((ab) ? ae.p8_sbuf - 1 : -1), bb2 = ((bb) ? be.p8_sbuf - 1 : -1);
			if (ba >= 0)
			{
				float full_a = floor(la / 256);
				for (ci = 0; ci < full_a; ++ci) bufstr_set(nb, ci, bufstr_get(ba, ci));
				float rem_a = la - full_a * 256;
				if (rem_a > 0) { chunk = bufstr_get(ba, full_a); cc = rem_a; }
			}
			else
			{
				for (float ka = 0; ka < la; ++ka)
				{
					seg = strcat(seg, p8_sbuf_enc[str2chr(sa, ka) & 255]); cc += 1;
					if ((cc & 15) == 0) { chunk = strcat(chunk, seg); seg = ""; }
					if (cc >= 256) { bufstr_set(nb, ci, chunk); chunk = ""; ci += 1; cc = 0; }
				}
			}
			float b_whole = (bb2 >= 0 && cc == 0);
			if (b_whole)
			{
				float nc_b = ceil(lb / 256);
				for (float cb_i = 0; cb_i < nc_b; ++cb_i) { bufstr_set(nb, ci, bufstr_get(bb2, cb_i)); ci += 1; }
			}
			else
			{
				for (float kb = 0; kb < lb; ++kb)
				{
					float cb = ((bb2 >= 0) ? p8_sbuf_byte(bb2, kb) : str2chr(sb, kb));
					seg = strcat(seg, p8_sbuf_enc[cb & 255]); cc += 1;
					if ((cc & 15) == 0) { chunk = strcat(chunk, seg); seg = ""; }
					if (cc >= 256) { bufstr_set(nb, ci, chunk); chunk = ""; ci += 1; cc = 0; }
				}
				if (seg != "") chunk = strcat(chunk, seg);
				if (chunk != "") bufstr_set(nb, ci, chunk);
			}
			p8_steps += ((ba >= 0) ? floor(la / 256) : floor(la / 16)) + ((b_whole) ? floor(lb / 256) : floor(lb / 16));
			p8_retsbufstr(nb, la + lb); return;
		}
		if (p8_metabin(op, at, an, ae, bt, bn, be)) return;
		p8_err(strcat("attempt to concatenate a ", p8_typename(((at == P8_STR || at == P8_NUM) ? bt : at)), " value")); return;
	}
	x = p8_arith(at, an, ae); float okx = p8_arith_ok; y = p8_arith(bt, bn, be);
	if (!okx || !p8_arith_ok)
	{
		if (p8_metabin(op, at, an, ae, bt, bn, be)) return;
		p8_err(strcat("attempt to perform arithmetic on a ", p8_typename(((!okx) ? at : bt)), " value")); return;
	}
	if (op >= 15 && op <= 22)
	{
		p8_tohilo_e(x, ((at == P8_NUM) ? ae : NULL)); float ah = p8_hi, al = p8_lo;
		if (op == 18) { p8_shl_hl(ah, al, y); return; }
		if (op == 19) { p8_shr_hl(ah, al, y); return; }
		if (op == 20) { p8_lshr_hl(ah, al, y); return; }
		if (op == 21) { p8_rotl_hl(ah, al, y); return; }
		if (op == 22) { p8_rotl_hl(ah, al, 32 - (floor(y) & 31)); return; }
		p8_tohilo_e(y, ((bt == P8_NUM) ? be : NULL));
		if (op == 15) { p8_set_hilo(ah & p8_hi, al & p8_lo); return; }
		if (op == 16) { p8_set_hilo(ah | p8_hi, al | p8_lo); return; }
		p8_set_hilo((ah | p8_hi) - (ah & p8_hi), (al | p8_lo) - (al & p8_lo)); return;
	}
	if (op == 7)
	{
		entity xe = ((at == P8_NUM) ? ae : NULL), ye = ((bt == P8_NUM) ? be : NULL);
		if (y == 0 && !ye) { p8_retn(1); return; }
		p8_tohilo_e(y, ye);
		float yhi = p8_hi, ylo = p8_lo;
		if (ylo == 0)
		{
			float pexp = ((yhi >= 32768) ? yhi - 65536 : yhi);
			if (pexp == 0) { p8_retn(1); return; }
			p8_tohilo_e(x, xe);
			float bh = p8_hi, bl = p8_lo;
			if (pexp < 0)
			{
				p8_calc_hilo(4, 1, 0, bh, bl);
				if (p8_ex) { bh = p8_xhi; bl = p8_xlo; p8_ex = 0; }
				else { p8_tohilo(p8_n); bh = p8_hi; bl = p8_lo; }
				pexp = -pexp;
			}
			float rh = 1, rl = 0;
			while (pexp > 0)
			{
				if (pexp & 1)
				{
					p8_calc_hilo(3, rh, rl, bh, bl);
					if (p8_ex) { rh = p8_xhi; rl = p8_xlo; p8_ex = 0; }
					else { p8_tohilo(p8_n); rh = p8_hi; rl = p8_lo; }
				}
				pexp = floor(pexp / 2);
				if (pexp > 0)
				{
					p8_calc_hilo(3, bh, bl, bh, bl);
					if (p8_ex) { bh = p8_xhi; bl = p8_xlo; p8_ex = 0; }
					else { p8_tohilo(p8_n); bh = p8_hi; bl = p8_lo; }
				}
			}
			p8_set_hilo(rh, rl);
			return;
		}
		if (x < 0) { p8_retn(0); return; }
		if (x == 0)
		{
			if (y < 0) { x = 32768; y = -y; }
			else { p8_retn(0); return; }
		}
		float r = pow(x, y);
		if (r != r || r > 1000000000 || r < -1000000000) { p8_retn(0); return; }
		p8_retn(p8_fix(r));
		return;
	}
	p8_t = P8_NUM; p8_e = NULL;
}
float p8_peek(float a);
void p8_unop(float op, float at, float an, entity ae)
{
	float x;
	float uex = (at == P8_NUM && p8_ex), uhi = p8_xhi, ulo = p8_xlo;
	p8_ex = 0;
	if (op == 2) { p8_retb(!p8_truthy(at, an)); return; }
	if (op == 1)
	{
		if (uex || (at == P8_NUM && ae))
		{
			if (!uex) { p8_tohilo_e(an, ae); uhi = p8_hi; ulo = p8_lo; }
			p8_set_hilo(-uhi - (ulo != 0), -ulo);
			return;
		}
		x = p8_arith(at, an, ae);
		if (!p8_arith_ok)
		{
			p8_metaget(at, an, ae, p8_names_unm);
			if (p8_t) { entity args = p8_frame(); args.p8_s0t = at; args.p8_s0n = an; args.p8_s0e = ae; args.p8_s1t = at; args.p8_s1n = an; args.p8_s1e = ae; p8_call(p8_t, p8_n, p8_e, args, 2); return; }
			p8_err(strcat("attempt to perform arithmetic on a ", p8_typename(at), " value")); return;
		}
		p8_retn(p8_fix(-x)); return;
	}
	if (op == 3)
	{
		if (at == P8_STR) { p8_retn(p8_strlen(ae)); return; }
		if (at == P8_TAB)
		{
			p8_metaget(at, an, ae, p8_names_len);
			if (p8_t) { entity a1 = p8_frame(); a1.p8_s0t = at; a1.p8_s0n = an; a1.p8_s0e = ae; p8_call(p8_t, p8_n, p8_e, a1, 1); return; }
			entity ate = p8_tab_ro(an, ae);
			p8_retn(((ate) ? ate.p8_len : 0)); return;
		}
		p8_err(strcat("attempt to get length of a ", p8_typename(at), " value")); return;
	}
	x = p8_arith(at, an, ae);
	if (op == 4)
	{
		if (!p8_arith_ok) { p8_err(strcat("attempt to perform arithmetic on a ", p8_typename(at), " value")); return; }
		if (!uex) { p8_tohilo_e(x, ((at == P8_NUM) ? ae : NULL)); uhi = p8_hi; ulo = p8_lo; }
		p8_set_hilo(65535 - uhi, 65535 - ulo); return;
	}
	if (op == 5) { p8_retn(p8_peek(x)); return; }
	if (op == 6) { float v16 = p8_peek(x) + p8_peek(x + 1) * 256; p8_retn(((v16 >= 32768) ? v16 - 65536 : v16)); return; }
	if (op == 7) { p8_set_hilo(p8_peek(x + 2) + p8_peek(x + 3) * 256, p8_peek(x) + p8_peek(x + 1) * 256); return; }
}

// ---- running the tree
entity p8_fr_of(entity fr, float k)
{
	while (k >= 64) { fr = fr.p8_nx; k -= 64; }
	return fr;
}
void p8_declare(entity fr, entity sl, float t, float n, entity e)
{
	entity lf = ((sl.p8_x & 2) ? p8_fr_of(fr, sl.p8_num) : fr);
	if (sl.p8_x & 1) { entity c = p8_alloc(5); c.p8_vt = t; c.p8_vn = n; c.p8_ve = e; lf.(sl.p8_ft) = P8_CELL; lf.(sl.p8_fn) = 0; lf.(sl.p8_fe) = c; }
	else { lf.(sl.p8_ft) = t; lf.(sl.p8_fn) = n; lf.(sl.p8_fe) = e; }
}
void p8_assignto(entity tg, float t, float n, entity e, entity fr)
{
	if (tg.p8_op == O_LOCAL)
	{
		if (tg.p8_x)
		{
			entity lf = ((tg.p8_x & 2) ? p8_fr_of(fr, tg.p8_num) : fr);
			if (tg.p8_x & 1) { entity c = lf.(tg.p8_fe); c.p8_vt = t; c.p8_vn = n; c.p8_ve = e; }
			else { lf.(tg.p8_ft) = t; lf.(tg.p8_fn) = n; lf.(tg.p8_fe) = e; }
		}
		else { fr.(tg.p8_ft) = t; fr.(tg.p8_fn) = n; fr.(tg.p8_fe) = e; }
	}
	else if (tg.p8_op == O_UPVAL) { entity u = p8_upvalue_cell(fr.p8_cl, tg); u.p8_vt = t; u.p8_vn = n; u.p8_ve = e; }
	else if (tg.p8_op == O_GLOBAL)
	{
		if (tg.p8_i0 == p8_g_ver && t != P8_NIL)
		{
			entity ge = tg.p8_sl;
			ge.p8_vt = t; ge.p8_vn = n; ge.p8_ve = e;
		}
		else p8_setglobal_node(tg, t, n, e);
	}
	else p8_err("cannot assign");
}
void p8_gc();
void p8_table_run_fast(entity t, entity first)
{
	entity fr = p8_fr;
	float idx = 0;
	for (entity it = first; it; it = it.p8_nx)
	{
		entity ke = it.p8_a.p8_k, vb = it.p8_b;
		float vop = vb.p8_op;
		if (vop == O_LOCAL && !vb.p8_x) { p8_t = fr.(vb.p8_ft); p8_n = fr.(vb.p8_fn); p8_e = fr.(vb.p8_fe); p8_ex = 0; }
		else if (vop == O_NUM) { p8_t = P8_NUM; p8_n = vb.p8_num; p8_e = vb.p8_k; p8_ex = 0; }
		else if (vop == O_STR) { p8_t = P8_STR; p8_n = 0; p8_e = vb.p8_k; p8_ex = 0; }
		else if (vop == O_FALSE) { p8_t = P8_BOOL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
		else if (vop == O_TRUE) { p8_t = P8_BOOL; p8_n = 1; p8_e = NULL; p8_ex = 0; }
		else if (vop == O_NIL) { continue; }
		else
		{
			p8_eval(vb);
			if (p8_flow)
			{
				t.p8_i0 = idx;
				if (p8_flow == 6)
				{
					entity cn = p8_co_push(P8_CO_TABLE, fr, it, NULL, NULL, 1, 2, 0, 0);
					p8_co_save(cn, 0, P8_TAB, 0, t); p8_co_save(cn, 1, P8_STR, 0, ke);
				}
				return;
			}
			if (p8_ex) p8_box_num();
		}
		if (p8_t == P8_NIL) continue;
		if (idx < 8)
		{
			if (idx < 4)
			{
				if (idx < 2) { if (idx == 0) { t.p8_s0t = P8_STR; t.p8_s0n = 0; t.p8_s0e = ke; t.p8_s16t = p8_t; t.p8_s16n = p8_n; t.p8_s16e = p8_e; } else { t.p8_s1t = P8_STR; t.p8_s1n = 0; t.p8_s1e = ke; t.p8_s17t = p8_t; t.p8_s17n = p8_n; t.p8_s17e = p8_e; } }
				else { if (idx == 2) { t.p8_s2t = P8_STR; t.p8_s2n = 0; t.p8_s2e = ke; t.p8_s18t = p8_t; t.p8_s18n = p8_n; t.p8_s18e = p8_e; } else { t.p8_s3t = P8_STR; t.p8_s3n = 0; t.p8_s3e = ke; t.p8_s19t = p8_t; t.p8_s19n = p8_n; t.p8_s19e = p8_e; } }
			}
			else
			{
				if (idx < 6) { if (idx == 4) { t.p8_s4t = P8_STR; t.p8_s4n = 0; t.p8_s4e = ke; t.p8_s20t = p8_t; t.p8_s20n = p8_n; t.p8_s20e = p8_e; } else { t.p8_s5t = P8_STR; t.p8_s5n = 0; t.p8_s5e = ke; t.p8_s21t = p8_t; t.p8_s21n = p8_n; t.p8_s21e = p8_e; } }
				else { if (idx == 6) { t.p8_s6t = P8_STR; t.p8_s6n = 0; t.p8_s6e = ke; t.p8_s22t = p8_t; t.p8_s22n = p8_n; t.p8_s22e = p8_e; } else { t.p8_s7t = P8_STR; t.p8_s7n = 0; t.p8_s7e = ke; t.p8_s23t = p8_t; t.p8_s23n = p8_n; t.p8_s23e = p8_e; } }
			}
		}
		else
		{
			if (idx < 12)
			{
				if (idx < 10) { if (idx == 8) { t.p8_s8t = P8_STR; t.p8_s8n = 0; t.p8_s8e = ke; t.p8_s24t = p8_t; t.p8_s24n = p8_n; t.p8_s24e = p8_e; } else { t.p8_s9t = P8_STR; t.p8_s9n = 0; t.p8_s9e = ke; t.p8_s25t = p8_t; t.p8_s25n = p8_n; t.p8_s25e = p8_e; } }
				else { if (idx == 10) { t.p8_s10t = P8_STR; t.p8_s10n = 0; t.p8_s10e = ke; t.p8_s26t = p8_t; t.p8_s26n = p8_n; t.p8_s26e = p8_e; } else { t.p8_s11t = P8_STR; t.p8_s11n = 0; t.p8_s11e = ke; t.p8_s27t = p8_t; t.p8_s27n = p8_n; t.p8_s27e = p8_e; } }
			}
			else
			{
				if (idx < 14) { if (idx == 12) { t.p8_s12t = P8_STR; t.p8_s12n = 0; t.p8_s12e = ke; t.p8_s28t = p8_t; t.p8_s28n = p8_n; t.p8_s28e = p8_e; } else { t.p8_s13t = P8_STR; t.p8_s13n = 0; t.p8_s13e = ke; t.p8_s29t = p8_t; t.p8_s29n = p8_n; t.p8_s29e = p8_e; } }
				else { if (idx == 14) { t.p8_s14t = P8_STR; t.p8_s14n = 0; t.p8_s14e = ke; t.p8_s30t = p8_t; t.p8_s30n = p8_n; t.p8_s30e = p8_e; } else { t.p8_s15t = P8_STR; t.p8_s15n = 0; t.p8_s15e = ke; t.p8_s31t = p8_t; t.p8_s31n = p8_n; t.p8_s31e = p8_e; } }
			}
		}
		idx += 1;
	}
	t.p8_i0 = idx;
	p8_t = P8_TAB; p8_n = 0; p8_e = t; p8_ex = 0;
}
void p8_table_run(entity t, entity first, float k, float stage, float kt, float kn, entity ke, bool resumed)
{
	float j;
	entity fr = p8_fr;
	for (entity it = first; it; it = it.p8_nx)
	{
		if (it.p8_op == O_KEYITEM)
		{
			if (stage <= 1)
			{
				if (!resumed && it.p8_a.p8_op == O_STR) { kt = P8_STR; kn = 0; ke = it.p8_a.p8_k; }
				else
				{
					if (!resumed) p8_eval(it.p8_a);
					resumed = false;
					if (p8_flow)
					{
						if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_TABLE, fr, it, NULL, NULL, k, 1, 0, 0); p8_co_save(cn, 0, P8_TAB, 0, t); }
						return;
					}
					if (p8_ex) p8_box_num();
					kt = p8_t; kn = p8_n; ke = p8_e;
				}
			}
			if (!resumed) p8_eval(it.p8_b);
			resumed = false; stage = 0;
			if (p8_flow)
			{
				if (p8_flow == 6)
				{
					entity cn = p8_co_push(P8_CO_TABLE, fr, it, NULL, NULL, k, 2, 0, 0);
					p8_co_save(cn, 0, P8_TAB, 0, t); p8_co_save(cn, 1, kt, kn, ke);
				}
				return;
			}
			if (p8_ex) p8_box_num();
			p8_rawset(t, kt, kn, ke, p8_t, p8_n, p8_e);
			if (p8_flow) return;
		}
		else if (!it.p8_nx && it.p8_a.p8_multi)
		{
			if (!resumed) p8_evmulti(it.p8_a);
			resumed = false; stage = 0;
			if (p8_flow)
			{
				if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_TABLE, fr, it, NULL, NULL, k, 3, 0, 0); p8_co_save(cn, 0, P8_TAB, 0, t); }
				return;
			}
			if (p8_ex) p8_box_num();
			if (p8_rc == 1) { p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); k += 1; }
			else
			{
				entity rfcur = p8_rf; float rfrem = p8_rc;
				while (rfcur && rfrem > 0)
				{
					float rflim = min(64, rfrem);
					for (j = 0; j < rflim; ++j)
					{
						p8_slotf(j);
						p8_rawset(t, P8_NUM, k, NULL, rfcur.(p8_gft), rfcur.(p8_gfn), rfcur.(p8_gfe));
						k += 1;
					}
					rfrem -= 64;
					rfcur = rfcur.p8_nx;
				}
			}
		}
		else
		{
			if (!resumed) p8_eval(it.p8_a);
			resumed = false; stage = 0;
			if (p8_flow)
			{
				if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_TABLE, fr, it, NULL, NULL, k, 3, 0, 0); p8_co_save(cn, 0, P8_TAB, 0, t); }
				return;
			}
			if (p8_ex) p8_box_num();
			p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); k += 1;
		}
	}
	if (k - 1 > t.p8_len)
	{
		float tl = k - 1;
		while (tl > t.p8_len && !p8_hasnum(t, tl)) tl -= 1;
		t.p8_len = tl;
	}
	p8_t = P8_TAB; p8_n = 0; p8_e = t; p8_ex = 0;
}
float p8_eval_fused(entity n, entity fr)
{
	float m = n.p8_i0;
	float a, b, p1, p2, s1, r, rp, fp, sc, a1, a2, b1, b2;
	entity na, nb;
	#define P8_FMUL(out) \
		r = a * b; \
		if (!(r > -256 && r < 256)) return 0; \
		rp = r * 65536; \
		if (rp >= 0) { \
			fp = rp & 16777215; \
			if (fp == rp && r) { \
				sc = a * 4097; a1 = sc - (sc - a); a2 = a - a1; \
				sc = b * 4097; b1 = sc - (sc - b); b2 = b - b1; \
				if (((a1 * b1 - r) + a1 * b2 + a2 * b1) + a2 * b2 < 0) fp -= 1; \
			} \
		} else { \
			fp = -((-rp) & 16777215); \
			if (fp != rp) fp -= 1; \
			else { \
				sc = a * 4097; a1 = sc - (sc - a); a2 = a - a1; \
				sc = b * 4097; b1 = sc - (sc - b); b2 = b - b1; \
				if (((a1 * b1 - r) + a1 * b2 + a2 * b1) + a2 * b2 < 0) fp -= 1; \
			} \
		} \
		out = fp / 65536;
	#define P8_FADD(is_sub, out) \
		rp = ((is_sub) ? -b : b); r = a + rp; \
		if (!(r > -256 && r < 256)) { \
			if (!(((((a < 0) ? -a : a) >= ((rp < 0) ? -rp : rp)) ? r - a == rp : r - rp == a))) return 0; \
			if (r >= 32768) r -= 65536; else if (r < -32768) r += 65536; \
		} \
		out = r;
	#define P8_FDIV(out) \
		if (b == 0) return 0; \
		a1 = ((a < 0) ? -a : a); b1 = ((b < 0) ? -b : b); r = a1 / b1; \
		if (!(r < 256)) return 0; \
		rp = r * 65536; fp = rp & 16777215; \
		if (fp == rp && r) { \
			sc = r * 4097; a2 = sc - (sc - r); p1 = r - a2; \
			sc = b1 * 4097; b2 = sc - (sc - b1); p2 = b1 - b2; \
			s1 = r * b1; \
			if (a1 - s1 < ((a2 * b2 - s1) + a2 * p2 + p1 * b2) + p1 * p2) fp -= 1; \
		} \
		r = fp / 65536; \
		if ((a < 0) != (b < 0)) r = -r; \
		out = r;
	if (m == 1)
	{
		if (n.p8_op == O_OR) // O_OR ternary: (local cmp const) and local or fused/local/num
		{
			if (fr.(n.p8_ft) != P8_NUM) return 0;
			if (fr.(n.p8_fe)) return 0;
			a = fr.(n.p8_fn); b = n.p8_i2; r = n.p8_i1;
			if (r == 13) fp = (a > b);
			else if (r == 11) fp = (a < b);
			else if (r == 10) fp = (a != b);
			else if (r == 9) fp = (a == b);
			else if (r == 12) fp = (a <= b);
			else fp = (a >= b);
			if (fp)
			{
				a = fr.(n.p8_ft2);
				if (!(a == P8_NIL || (a == P8_BOOL && fr.(n.p8_fn2) == 0)))
				{
					p8_t = a; p8_n = fr.(n.p8_fn2); p8_e = fr.(n.p8_fe2); p8_ex = 0; return 1;
				}
			}
			nb = n.p8_b;
			if (nb.p8_op == O_LOCAL) { p8_t = fr.(nb.p8_ft); p8_n = fr.(nb.p8_fn); p8_e = fr.(nb.p8_fe); p8_ex = 0; return 1; }
			if (nb.p8_op == O_NUM) { p8_t = P8_NUM; p8_n = nb.p8_num; p8_e = NULL; p8_ex = 0; return 1; }
			n = nb; m = n.p8_i0;
		}
		else if (n.p8_num == 3) // local * local (for p8_ev_tline / fast arg eval)
		{
			if (fr.(n.p8_ft) != P8_NUM) return 0;
			if (fr.(n.p8_fe)) return 0;
			if (fr.(n.p8_ft2) != P8_NUM) return 0;
			if (fr.(n.p8_fe2)) return 0;
			a = fr.(n.p8_fn); b = fr.(n.p8_fn2);
			P8_FMUL(r)
			p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
		}
		else return 0;
	}
	if (m == 3) // const / local (e.g. 1 / wc)
	{
		if (n.p8_num != 4 || fr.(n.p8_ft) != P8_NUM || fr.(n.p8_fe)) return 0;
		a = n.p8_i2; b = fr.(n.p8_fn);
		P8_FDIV(r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 15) // (local * local) \ const
	{
		na = n.p8_a;
		if (fr.(na.p8_ft) != P8_NUM) return 0;
		if (fr.(na.p8_fe)) return 0;
		if (fr.(na.p8_ft2) != P8_NUM) return 0;
		if (fr.(na.p8_fe2)) return 0;
		a = fr.(na.p8_fn); b = fr.(na.p8_fn2);
		P8_FMUL(p1)
		if (n.p8_i1)
		{
			r = p1 * n.p8_i1;
			if (r >= 0 && r < 32768) { p8_t = P8_NUM; p8_n = r & 32767; p8_e = NULL; p8_ex = 0; return 1; }
			if (r >= -32768 && r < 0) { p8_t = P8_NUM; p8_n = floor(r); p8_e = NULL; p8_ex = 0; return 1; }
			return 0;
		}
		a = p1; b = n.p8_i2;
		P8_FDIV(r)
		p8_t = P8_NUM; p8_n = ((r >= 0) ? (r & 255) : floor(r)); p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 16) // (local +/- (local * local)) / (local >> const)
	{
		na = n.p8_a; nb = n.p8_b; entity mn = na.p8_b;
		if (fr.(na.p8_ft) != P8_NUM) return 0;
		if (fr.(na.p8_fe)) return 0;
		if (fr.(mn.p8_ft) != P8_NUM) return 0;
		if (fr.(mn.p8_fe)) return 0;
		if (fr.(mn.p8_ft2) != P8_NUM) return 0;
		if (fr.(mn.p8_fe2)) return 0;
		if (fr.(nb.p8_ft) != P8_NUM) return 0;
		if (fr.(nb.p8_fe)) return 0;
		a = fr.(mn.p8_fn); b = fr.(mn.p8_fn2); P8_FMUL(b)
		a = fr.(na.p8_fn); P8_FADD(na.p8_num == 2, p1)
		a = fr.(nb.p8_fn); r = a * nb.p8_i1;
		if (r >= 0 && r < 16777216) b = (r & 16777215) / 65536;
		else if (r < 0 && r > -16777216) { fp = -((-r) & 16777215); if (fp != r) fp -= 1; b = fp / 65536; }
		else return 0;
		a = p1; P8_FDIV(r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 4) // local +/- (local * local)
	{
		nb = n.p8_b;
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		if (fr.(nb.p8_ft) != P8_NUM) return 0;
		if (fr.(nb.p8_fe)) return 0;
		if (fr.(nb.p8_ft2) != P8_NUM) return 0;
		if (fr.(nb.p8_fe2)) return 0;
		a = fr.(nb.p8_fn); b = fr.(nb.p8_fn2);
		P8_FMUL(b)
		a = fr.(n.p8_fn);
		P8_FADD(n.p8_num == 2, r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 5) // (local - local) / local
	{
		na = n.p8_a;
		if (fr.(na.p8_ft) != P8_NUM) return 0;
		if (fr.(na.p8_fe)) return 0;
		if (fr.(na.p8_ft2) != P8_NUM) return 0;
		if (fr.(na.p8_fe2)) return 0;
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		a = fr.(na.p8_fn); b = fr.(na.p8_fn2);
		P8_FADD(1, a)
		b = fr.(n.p8_fn);
		P8_FDIV(r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 6) // (local \ 1) +/- const
	{
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		b = fr.(n.p8_fn);
		a = ((b >= 0) ? (b & 32767) : floor(b));
		b = n.p8_i2;
		P8_FADD(0, r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 9) // ((local * local) +/- (local * local)) +/- local
	{
		na = n.p8_a; entity la = na.p8_a, lb = na.p8_b;
		if (fr.(la.p8_ft) != P8_NUM) return 0;
		if (fr.(la.p8_fe)) return 0;
		if (fr.(la.p8_ft2) != P8_NUM) return 0;
		if (fr.(la.p8_fe2)) return 0;
		if (fr.(lb.p8_ft) != P8_NUM) return 0;
		if (fr.(lb.p8_fe)) return 0;
		if (fr.(lb.p8_ft2) != P8_NUM) return 0;
		if (fr.(lb.p8_fe2)) return 0;
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		a = fr.(la.p8_fn); b = fr.(la.p8_fn2); P8_FMUL(p1)
		a = fr.(lb.p8_fn); b = fr.(lb.p8_fn2); P8_FMUL(p2)
		a = p1; b = p2; P8_FADD(na.p8_num == 2, a)
		b = fr.(n.p8_fn); P8_FADD(n.p8_num == 2, r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 14) // ((local - local) / local) +/- local
	{
		na = n.p8_a; entity la2 = na.p8_a;
		if (fr.(la2.p8_ft) != P8_NUM) return 0;
		if (fr.(la2.p8_fe)) return 0;
		if (fr.(la2.p8_ft2) != P8_NUM) return 0;
		if (fr.(la2.p8_fe2)) return 0;
		if (fr.(na.p8_ft) != P8_NUM) return 0;
		if (fr.(na.p8_fe)) return 0;
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		a = fr.(la2.p8_fn); b = fr.(la2.p8_fn2); P8_FADD(1, a)
		b = fr.(na.p8_fn); P8_FDIV(a)
		b = fr.(n.p8_fn); P8_FADD(n.p8_num == 2, r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 10) // (-local) * local
	{
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		if (fr.(n.p8_ft2) != P8_NUM) return 0;
		if (fr.(n.p8_fe2)) return 0;
		a = fr.(n.p8_fn); if (a == -32768) return 0;
		a = -a; b = fr.(n.p8_fn2);
		P8_FMUL(r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 12) // local * ((local \ 1) +/- const)
	{
		nb = n.p8_b;
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		if (fr.(nb.p8_ft) != P8_NUM) return 0;
		if (fr.(nb.p8_fe)) return 0;
		b = fr.(nb.p8_fn);
		a = ((b >= 0) ? (b & 32767) : floor(b));
		b = nb.p8_i2;
		P8_FADD(0, b)
		a = fr.(n.p8_fn);
		P8_FMUL(r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 13) // local / (local +/- const)
	{
		nb = n.p8_b;
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		if (fr.(nb.p8_ft) != P8_NUM) return 0;
		if (fr.(nb.p8_fe)) return 0;
		a = fr.(nb.p8_fn); b = nb.p8_i2;
		P8_FADD(nb.p8_num == 2, b)
		a = fr.(n.p8_fn);
		P8_FDIV(r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 7) // int_const | (local << int_const)
	{
		if (fr.(n.p8_ft) != P8_NUM) return 0;
		if (fr.(n.p8_fe)) return 0;
		a = fr.(n.p8_fn);
		if (a >= 0 && a < 32768 && (a & 32767) == a)
		{
			r = a * n.p8_i1;
			if (r < 32768) { p8_t = P8_NUM; p8_n = n.p8_i2 | r; p8_e = NULL; p8_ex = 0; return 1; }
		}
		return 0;
	}
	if (m == 8) // (local * local) +/- (local * local)
	{
		na = n.p8_a; nb = n.p8_b;
		if (fr.(na.p8_ft) != P8_NUM) return 0;
		if (fr.(na.p8_fe)) return 0;
		if (fr.(na.p8_ft2) != P8_NUM) return 0;
		if (fr.(na.p8_fe2)) return 0;
		if (fr.(nb.p8_ft) != P8_NUM) return 0;
		if (fr.(nb.p8_fe)) return 0;
		if (fr.(nb.p8_ft2) != P8_NUM) return 0;
		if (fr.(nb.p8_fe2)) return 0;
		a = fr.(na.p8_fn); b = fr.(na.p8_fn2); P8_FMUL(p1)
		a = fr.(nb.p8_fn); b = fr.(nb.p8_fn2); P8_FMUL(p2)
		a = p1; b = p2; P8_FADD(n.p8_num == 2, r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	if (m == 11) // const +/- (local * local)
	{
		nb = n.p8_b;
		if (fr.(nb.p8_ft) != P8_NUM) return 0;
		if (fr.(nb.p8_fe)) return 0;
		if (fr.(nb.p8_ft2) != P8_NUM) return 0;
		if (fr.(nb.p8_fe2)) return 0;
		a = fr.(nb.p8_fn); b = fr.(nb.p8_fn2);
		P8_FMUL(b)
		a = n.p8_i2;
		P8_FADD(n.p8_num == 2, r)
		p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return 1;
	}
	#undef P8_FMUL
	#undef P8_FADD
	#undef P8_FDIV
	return 0;
}
// Keep both unboxed 16.16 operands and suspension state out of the
// common evaluator frame. Fused expressions only come here on a miss.
void p8_eval_binary(entity n, entity fr)
{
	entity c, ae, ke;
	float at, an, kt, kn;
	float bin = n.p8_num, bm = n.p8_i0;
	float aex = 0, bex = 0, ahi = 0, alo = 0, bhi = 0, blo = 0;
	float was_safe_b;
	if (bm == 1)
	{
		at = fr.(n.p8_ft); an = fr.(n.p8_fn); ae = fr.(n.p8_fe);
		kt = fr.(n.p8_ft2); kn = fr.(n.p8_fn2); ke = fr.(n.p8_fe2);
	}
	else if (bm == 2)
	{
		at = fr.(n.p8_ft); an = fr.(n.p8_fn); ae = fr.(n.p8_fe);
		kt = P8_NUM; kn = n.p8_i2; ke = NULL;
	}
	else if (bm == 3)
	{
		at = P8_NUM; an = n.p8_i2; ae = NULL;
		kt = fr.(n.p8_ft); kn = fr.(n.p8_fn); ke = fr.(n.p8_fe);
	}
	else
	{
		entity na = n.p8_a, nb = n.p8_b;
		float aop = na.p8_op;
		if (aop == O_LOCAL && !na.p8_x) { at = fr.(na.p8_ft); an = fr.(na.p8_fn); ae = fr.(na.p8_fe); }
		else if (aop == O_NUM) { at = P8_NUM; an = na.p8_num; ae = na.p8_k; }
		else if (aop == O_UPVAL && na.p8_num < 64) { c = fr.p8_cl.(na.p8_fe); at = c.p8_vt; an = c.p8_vn; ae = c.p8_ve; }
		else if (aop == O_INDEX && na.p8_a.p8_op == O_LOCAL && !na.p8_a.p8_x && fr.(na.p8_a.p8_ft) == P8_TAB && fr.(na.p8_a.p8_fe))
		{
			entity ia0 = na.p8_a, ib0 = na.p8_b, iat0 = fr.(ia0.p8_fe);
			if (na.p8_i0 > 0 && ib0.p8_op == O_STR && na.p8_i0 <= iat0.p8_i0 && iat0.(na.p8_ke_f) == ib0.p8_k && iat0.(na.p8_ft))
			{
				at = iat0.(na.p8_ft); an = iat0.(na.p8_fn); ae = iat0.(na.p8_fe);
			}
			else if (na.p8_i2 > 0 && ib0.p8_op == O_STR && na.p8_i2 <= iat0.p8_i0 && iat0.(na.p8_ke_f2) == ib0.p8_k && iat0.(na.p8_ft2))
			{
				at = iat0.(na.p8_ft2); an = iat0.(na.p8_fn2); ae = iat0.(na.p8_fe2);
			}
			else if (ib0.p8_op == O_NUM && ib0.p8_num == 1 && iat0.p8_i1 > 1 && iat0.p8_s33t)
			{
				at = iat0.p8_s33t; an = iat0.p8_s33n; ae = iat0.p8_s33e;
			}
			else if (ib0.p8_op == O_NUM && ib0.p8_num == 2 && iat0.p8_i1 > 2 && iat0.p8_s34t)
			{
				at = iat0.p8_s34t; an = iat0.p8_s34n; ae = iat0.p8_s34e;
			}
			else
			{
				was_safe_b = p8_safe_gc; p8_safe_gc = 0;
				p8_eval(na);
				p8_safe_gc = was_safe_b;
				if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 1, 0, 0); return; }
				at = p8_t; an = p8_n; ae = p8_e; if (at == P8_NUM && p8_ex) { aex = 1; ahi = p8_xhi; alo = p8_xlo; p8_ex = 0; }
			}
		}
		else if (aop == O_GLOBAL)
		{
			if (na.p8_i0 == p8_g_ver)
			{
				entity ga = na.p8_sl;
				if (ga.p8_vt) { at = ga.p8_vt; an = ga.p8_vn; ae = ga.p8_ve; } else { at = P8_NIL; an = 0; ae = NULL; }
			}
			else { p8_getglobal_node(na); at = p8_t; an = p8_n; ae = p8_e; }
		}
		else if (aop == O_STR) { at = P8_STR; an = 0; ae = na.p8_k; }
		else
		{
			was_safe_b = p8_safe_gc; p8_safe_gc = 0;
			p8_eval(na);
			p8_safe_gc = was_safe_b;
			if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 1, 0, 0); return; }
			at = p8_t; an = p8_n; ae = p8_e; if (at == P8_NUM && p8_ex) { aex = 1; ahi = p8_xhi; alo = p8_xlo; p8_ex = 0; }
		}
		float bop = nb.p8_op;
		if (bop == O_LOCAL && !nb.p8_x) { kt = fr.(nb.p8_ft); kn = fr.(nb.p8_fn); ke = fr.(nb.p8_fe); }
		else if (bop == O_NUM) { kt = P8_NUM; kn = nb.p8_num; ke = nb.p8_k; }
		else if (bop == O_UPVAL && nb.p8_num < 64) { c = fr.p8_cl.(nb.p8_fe); kt = c.p8_vt; kn = c.p8_vn; ke = c.p8_ve; }
		else if (bop == O_INDEX && nb.p8_a.p8_op == O_LOCAL && !nb.p8_a.p8_x && fr.(nb.p8_a.p8_ft) == P8_TAB && fr.(nb.p8_a.p8_fe))
		{
			entity ia1 = nb.p8_a, ib1 = nb.p8_b, iat1 = fr.(ia1.p8_fe);
			if (nb.p8_i0 > 0 && ib1.p8_op == O_STR && nb.p8_i0 <= iat1.p8_i0 && iat1.(nb.p8_ke_f) == ib1.p8_k && iat1.(nb.p8_ft))
			{
				kt = iat1.(nb.p8_ft); kn = iat1.(nb.p8_fn); ke = iat1.(nb.p8_fe);
			}
			else if (nb.p8_i2 > 0 && ib1.p8_op == O_STR && nb.p8_i2 <= iat1.p8_i0 && iat1.(nb.p8_ke_f2) == ib1.p8_k && iat1.(nb.p8_ft2))
			{
				kt = iat1.(nb.p8_ft2); kn = iat1.(nb.p8_fn2); ke = iat1.(nb.p8_fe2);
			}
			else if (ib1.p8_op == O_NUM && ib1.p8_num == 1 && iat1.p8_i1 > 1 && iat1.p8_s33t)
			{
				kt = iat1.p8_s33t; kn = iat1.p8_s33n; ke = iat1.p8_s33e;
			}
			else if (ib1.p8_op == O_NUM && ib1.p8_num == 2 && iat1.p8_i1 > 2 && iat1.p8_s34t)
			{
				kt = iat1.p8_s34t; kn = iat1.p8_s34n; ke = iat1.p8_s34e;
			}
			else
			{
				was_safe_b = p8_safe_gc; p8_safe_gc = 0;
				p8_eval(nb);
				p8_safe_gc = was_safe_b;
				if (p8_flow) { if (p8_flow == 6) { if (aex && !ae) { ae = p8_alloc(9); ae.p8_i0 = ahi; ae.p8_i1 = alo; } entity cn = p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 2, 0, 0); p8_co_save(cn, 0, at, an, ae); } return; }
				kt = p8_t; kn = p8_n; ke = p8_e; if (kt == P8_NUM && p8_ex) { bex = 1; bhi = p8_xhi; blo = p8_xlo; p8_ex = 0; }
			}
		}
		else if (bop == O_GLOBAL)
		{
			if (nb.p8_i0 == p8_g_ver)
			{
				entity gb = nb.p8_sl;
				if (gb.p8_vt) { kt = gb.p8_vt; kn = gb.p8_vn; ke = gb.p8_ve; } else { kt = P8_NIL; kn = 0; ke = NULL; }
			}
			else { p8_getglobal_node(nb); kt = p8_t; kn = p8_n; ke = p8_e; }
		}
		else if (bop == O_STR) { kt = P8_STR; kn = 0; ke = nb.p8_k; }
		else
		{
			was_safe_b = p8_safe_gc; p8_safe_gc = 0;
			p8_eval(nb);
			p8_safe_gc = was_safe_b;
			if (p8_flow) { if (p8_flow == 6) { if (aex && !ae) { ae = p8_alloc(9); ae.p8_i0 = ahi; ae.p8_i1 = alo; } entity cn = p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 2, 0, 0); p8_co_save(cn, 0, at, an, ae); } return; }
			kt = p8_t; kn = p8_n; ke = p8_e; if (kt == P8_NUM && p8_ex) { bex = 1; bhi = p8_xhi; blo = p8_xlo; p8_ex = 0; }
		}
	}
	if (at == P8_NUM && kt == P8_NUM)
	{
		if (bin <= 6)
		{
			if (!aex && !bex && !ae && !ke)
			{
				if (bin <= 2)
				{
					float rn = ((bin == 1) ? kn : -kn), r = an + rn;
					if (r > -256 && r < 256) { p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return; }
					if (((((an < 0) ? -an : an) >= ((rn < 0) ? -rn : rn)) ? r - an == rn : r - rn == an))
					{
						if (r >= 32768) r -= 65536;
						else if (r < -32768) r += 65536;
						p8_t = P8_NUM; p8_n = r; p8_e = NULL; p8_ex = 0; return;
					}
				}
				else if (bin == 3)
				{
					float r3 = an * kn;
					if (r3 > -256 && r3 < 256)
					{
						float rp3 = r3 * 65536, fp3;
						if (rp3 >= 0)
						{
							fp3 = rp3 & 16777215;
							if (fp3 == rp3 && r3)
							{
								float sc3 = an * 4097, a13 = sc3 - (sc3 - an), a23 = an - a13;
								sc3 = kn * 4097;
								float b13 = sc3 - (sc3 - kn), b23 = kn - b13;
								if (((a13 * b13 - r3) + a13 * b23 + a23 * b13) + a23 * b23 < 0) fp3 -= 1;
							}
						}
						else
						{
							fp3 = -((-rp3) & 16777215);
							if (fp3 != rp3) fp3 -= 1;
							else
							{
								float sc3 = an * 4097, a13 = sc3 - (sc3 - an), a23 = an - a13;
								sc3 = kn * 4097;
								float b13 = sc3 - (sc3 - kn), b23 = kn - b13;
								if (((a13 * b13 - r3) + a13 * b23 + a23 * b13) + a23 * b23 < 0) fp3 -= 1;
							}
						}
						p8_t = P8_NUM; p8_n = fp3 / 65536; p8_e = NULL; p8_ex = 0; return;
					}
				}
				else if (bin != 6 && kn != 0)
				{
					if (bin == 5 && kn == 1)
					{
						p8_t = P8_NUM; p8_n = ((an >= 0) ? (an & 32767) : floor(an)); p8_e = NULL; p8_ex = 0; return;
					}
					float aa4 = ((an < 0) ? -an : an), dd4 = ((kn < 0) ? -kn : kn), qf4 = aa4 / dd4;
					if (qf4 < 256)
					{
						float qs4 = qf4 * 65536, fq4 = qs4 & 16777215;
						if (fq4 == qs4 && qf4)
						{
							float dc4 = qf4 * 4097, q14 = dc4 - (dc4 - qf4), q24 = qf4 - q14;
							dc4 = dd4 * 4097;
							float d14 = dc4 - (dc4 - dd4), d24 = dd4 - d14;
							float pr4 = qf4 * dd4;
							if (aa4 - pr4 < ((q14 * d14 - pr4) + q14 * d24 + q24 * d14) + q24 * d24) fq4 -= 1;
						}
						float qq4 = fq4 / 65536;
						if ((an < 0) != (kn < 0)) qq4 = -qq4;
						p8_t = P8_NUM; p8_n = ((bin == 5) ? ((qq4 >= 0) ? (qq4 & 255) : floor(qq4)) : qq4); p8_e = NULL; p8_ex = 0; return;
					}
				}
				if (p8_calc_fast(bin, an, kn)) return;
			}
			if (!aex) { if (ae) { ahi = ae.p8_i0; alo = ae.p8_i1; } else { p8_tohilo(an); ahi = p8_hi; alo = p8_lo; } }
			if (!bex) { if (ke) { bhi = ke.p8_i0; blo = ke.p8_i1; } else { p8_tohilo(kn); bhi = p8_hi; blo = p8_lo; } }
			if (bin <= 2)
			{
				float rhi, rlo;
				if (bin == 1)
				{
					float sl = alo + blo;
					if (sl >= 65536) { rlo = sl - 65536; rhi = ahi + bhi + 1; } else { rlo = sl; rhi = ahi + bhi; }
					if (rhi >= 65536) rhi -= 65536;
				}
				else
				{
					float dl = alo - blo;
					if (dl < 0) { rlo = dl + 65536; rhi = ahi - bhi - 1; } else { rlo = dl; rhi = ahi - bhi; }
					if (rhi < 0) rhi += 65536;
				}
				p8_t = P8_NUM; p8_e = NULL;
				float srh = ((rhi >= 32768) ? rhi - 65536 : rhi);
				if (!rlo) { p8_n = srh; p8_ex = 0; }
				else if (rhi < 256 || rhi >= 65280) { p8_n = srh + rlo / 65536; p8_ex = 0; }
				else { p8_n = srh + rlo / 65536; p8_ex = 1; p8_xhi = rhi; p8_xlo = rlo; }
				return;
			}
			p8_calc_hilo(bin, ahi, alo, bhi, blo);
			return;
		}
		if (bin >= 9 && bin <= 14)
		{
			p8_t = P8_BOOL; p8_e = NULL; p8_ex = 0;
			if (!aex && !bex && !ae && !ke)
			{
				if (bin == 9) p8_n = (an == kn);
				else if (bin == 10) p8_n = (an != kn);
				else if (bin == 11) p8_n = (an < kn);
				else if (bin == 12) p8_n = (an <= kn);
				else if (bin == 13) p8_n = (an > kn);
				else p8_n = (an >= kn);
			}
			else
			{
				if (!aex) { if (ae) { ahi = ae.p8_i0; alo = ae.p8_i1; } else { p8_tohilo(an); ahi = p8_hi; alo = p8_lo; } }
				if (!bex) { if (ke) { bhi = ke.p8_i0; blo = ke.p8_i1; } else { p8_tohilo(kn); bhi = p8_hi; blo = p8_lo; } }
				float sah = ((ahi >= 32768) ? ahi - 65536 : ahi), sbh = ((bhi >= 32768) ? bhi - 65536 : bhi);
				float cmp = ((sah != sbh) ? ((sah < sbh) ? -1 : 1) : ((alo < blo) ? -1 : ((alo > blo) ? 1 : 0)));
				if (bin == 9) p8_n = (cmp == 0);
				else if (bin == 10) p8_n = (cmp != 0);
				else if (bin == 11) p8_n = (cmp < 0);
				else if (bin == 12) p8_n = (cmp <= 0);
				else if (bin == 13) p8_n = (cmp > 0);
				else p8_n = (cmp >= 0);
			}
			return;
		}
		if (bin >= 15 && bin <= 22)
		{
			if (!aex && !bex && !ae && !ke)
			{
				if (bin <= 17)
				{
					if (an >= 0 && an < 32768 && kn >= 0 && kn < 32768 && (an & 32767) == an && (kn & 32767) == kn)
					{
						p8_t = P8_NUM; p8_e = NULL; p8_ex = 0;
						if (bin == 15) p8_n = an & kn;
						else if (bin == 16) p8_n = an | kn;
						else p8_n = (an | kn) - (an & kn);
						return;
					}
				}
				else if (bin == 19 && kn >= 1 && kn <= 15 && (kn & 15) == kn)
				{
					float sh_inv;
					if (kn < 8) { if (kn < 4) sh_inv = ((kn == 1) ? 32768 : ((kn == 2) ? 16384 : 8192)); else sh_inv = ((kn == 4) ? 4096 : ((kn == 5) ? 2048 : ((kn == 6) ? 1024 : 512))); }
					else { if (kn < 12) sh_inv = ((kn == 8) ? 256 : ((kn == 9) ? 128 : ((kn == 10) ? 64 : 32))); else sh_inv = ((kn == 12) ? 16 : ((kn == 13) ? 8 : ((kn == 14) ? 4 : 2))); }
					float sh_s = an * sh_inv;
					if (sh_s >= 0 && sh_s < 16777216) { p8_t = P8_NUM; p8_n = (sh_s & 16777215) / 65536; p8_e = NULL; p8_ex = 0; return; }
					if (sh_s < 0 && sh_s > -16777216) { float sh_f = -((-sh_s) & 16777215); if (sh_f != sh_s) sh_f -= 1; p8_t = P8_NUM; p8_n = sh_f / 65536; p8_e = NULL; p8_ex = 0; return; }
				}
				else if (bin == 18 && kn >= 1 && kn <= 15 && (kn & 15) == kn)
				{
					float sh_m;
					if (kn < 8) { if (kn < 4) sh_m = ((kn == 1) ? 2 : ((kn == 2) ? 4 : 8)); else sh_m = ((kn == 4) ? 16 : ((kn == 5) ? 32 : ((kn == 6) ? 64 : 128))); }
					else { if (kn < 12) sh_m = ((kn == 8) ? 256 : ((kn == 9) ? 512 : ((kn == 10) ? 1024 : 2048))); else sh_m = ((kn == 12) ? 4096 : ((kn == 13) ? 8192 : ((kn == 14) ? 16384 : 32768))); }
					float sh_r = an * sh_m;
					if (sh_r >= -32768 && sh_r < 32768)
					{
						p8_t = P8_NUM; p8_n = sh_r; p8_e = NULL; p8_ex = 0; return;
					}
				}
			}
			if (!aex) { p8_tohilo_e(an, ae); ahi = p8_hi; alo = p8_lo; }
			if (bin == 18) p8_shl_hl(ahi, alo, kn);
			else if (bin == 19) p8_shr_hl(ahi, alo, kn);
			else if (bin == 20) p8_lshr_hl(ahi, alo, kn);
			else if (bin == 21) p8_rotl_hl(ahi, alo, kn);
			else if (bin == 22) p8_rotl_hl(ahi, alo, 32 - (floor(kn) & 31));
			else
			{
				if (!bex) { p8_tohilo_e(kn, ke); bhi = p8_hi; blo = p8_lo; }
				if (bin == 15) p8_set_hilo(ahi & bhi, alo & blo);
				else if (bin == 16) p8_set_hilo(ahi | bhi, alo | blo);
				else p8_set_hilo((ahi | bhi) - (ahi & bhi), (alo | blo) - (alo & blo));
			}
			return;
		}
		if (bin == 7 && kn == 2 && !bex && !ke)
		{
			if (!aex && !ae && an > -181 && an < 181 && an == floor(an))
			{
				p8_t = P8_NUM; p8_n = an * an; p8_e = NULL; p8_ex = 0; return;
			}
			if (!aex) { if (ae) { ahi = ae.p8_i0; alo = ae.p8_i1; } else { p8_tohilo(an); ahi = p8_hi; alo = p8_lo; } }
			p8_calc_hilo(3, ahi, alo, ahi, alo);
			return;
		}
	}
	else if (bin == 9 || bin == 10)
	{
		if (at != kt) { p8_t = P8_BOOL; p8_n = (bin == 10); p8_e = NULL; p8_ex = 0; return; }
		if (at == P8_NIL) { p8_t = P8_BOOL; p8_n = (bin == 9); p8_e = NULL; p8_ex = 0; return; }
		if (at == P8_BOOL) { p8_t = P8_BOOL; p8_n = ((bin == 9) ? (an == kn) : (an != kn)); p8_e = NULL; p8_ex = 0; return; }
		if (at == P8_STR)
		{
			float eqs = ((ae == ke) ? 1 : ((!ae.p8_sbuf && !ke.p8_sbuf) ? (ae.p8_str == ke.p8_str) : p8_streq(ae, ke)));
			p8_t = P8_BOOL; p8_n = ((bin == 9) ? eqs : !eqs); p8_e = NULL; p8_ex = 0; return;
		}
		if (at == P8_TAB && ae && ke && !ae.p8_meta && !ke.p8_meta)
		{
			float eqt = (ae == ke);
			p8_t = P8_BOOL; p8_n = ((bin == 9) ? eqt : !eqt); p8_e = NULL; p8_ex = 0; return;
		}
	}
	if (aex && !ae) { ae = p8_alloc(9); ae.p8_i0 = ahi; ae.p8_i1 = alo; }
	if (bex && !ke) { ke = p8_alloc(9); ke.p8_i0 = bhi; ke.p8_i1 = blo; }
	was_safe_b = p8_safe_gc; p8_safe_gc = 0;
	p8_binop(bin, at, an, ae, kt, kn, ke);
	p8_safe_gc = was_safe_b; return;
}

// Only uncached or nontrivial keys require both operand triples to survive a call.
void p8_eval_index(entity n, entity fr)
{
	entity c, ae, ke;
	float at, an, kt, kn;
	float was_safe_i = p8_safe_gc; p8_safe_gc = 0;
	entity na = n.p8_a, nb = n.p8_b;
	float aop = na.p8_op;
	if (aop == O_LOCAL && !na.p8_x) { at = fr.(na.p8_ft); an = fr.(na.p8_fn); ae = fr.(na.p8_fe); }
	else if (aop == O_GLOBAL)
	{
		if (na.p8_i0 == p8_g_ver)
		{
			entity ga = na.p8_sl;
			if (ga.p8_vt) { at = ga.p8_vt; an = ga.p8_vn; ae = ga.p8_ve; } else { at = P8_NIL; an = 0; ae = NULL; }
		}
		else { p8_getglobal_node(na); at = p8_t; an = p8_n; ae = p8_e; }
	}
	else if (aop == O_UPVAL) { c = ((na.p8_num < 64) ? fr.p8_cl.(na.p8_fe) : p8_upvalue_cell(fr.p8_cl, na)); at = c.p8_vt; an = c.p8_vn; ae = c.p8_ve; }
	else { p8_eval(na); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 1, 0, 0); p8_safe_gc = was_safe_i; return; } if (p8_ex) p8_box_num(); at = p8_t; an = p8_n; ae = p8_e; }
	float bop = nb.p8_op;
	if (bop == O_STR) { kt = P8_STR; kn = 0; ke = nb.p8_k; }
	else if (bop == O_LOCAL && !nb.p8_x) { kt = fr.(nb.p8_ft); kn = fr.(nb.p8_fn); ke = fr.(nb.p8_fe); }
	else if (bop == O_NUM) { kt = P8_NUM; kn = nb.p8_num; ke = nb.p8_k; }
	else if (bop == O_UPVAL && nb.p8_num < 64) { c = fr.p8_cl.(nb.p8_fe); kt = c.p8_vt; kn = c.p8_vn; ke = c.p8_ve; }
	else if (bop == O_GLOBAL)
	{
		if (nb.p8_i0 == p8_g_ver)
		{
			entity gb = nb.p8_sl;
			if (gb.p8_vt) { kt = gb.p8_vt; kn = gb.p8_vn; ke = gb.p8_ve; } else { kt = P8_NIL; kn = 0; ke = NULL; }
		}
		else { p8_getglobal_node(nb); kt = p8_t; kn = p8_n; ke = p8_e; }
	}
	else { p8_eval(nb); if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 2, 0, 0); p8_co_save(cn, 0, at, an, ae); } p8_safe_gc = was_safe_i; return; } if (p8_ex) p8_box_num(); kt = p8_t; kn = p8_n; ke = p8_e; }
	p8_ex = 0;
	if (at == P8_TAB)
	{
		entity ate = ((ae) ? ae : p8_tab_ro(an, NULL));
		if (!ate) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_safe_gc = was_safe_i; return; }
		if (kt == P8_STR && !ke.p8_sbuf)
		{
			float ci = n.p8_i0, ic_at = ate.p8_i0;
			if (ci > 0 && ci <= ic_at)
			{
				entity ck = ate.(n.p8_ke_f);
				if (ck == ke || (ck && ck.p8_kind == 2 && !ck.p8_sbuf && ck.p8_str == ke.p8_str))
				{
					float cvt = ate.(n.p8_ft);
					if (cvt) { p8_t = cvt; p8_n = ate.(n.p8_fn); p8_e = ate.(n.p8_fe); p8_safe_gc = was_safe_i; return; }
					if (!ate.p8_meta) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_safe_gc = was_safe_i; return; }
				}
			}
			float ci2 = n.p8_i2;
			if (ci2 > 0 && ci2 <= ic_at)
			{
				entity ck2 = ate.(n.p8_ke_f2);
				if (ck2 == ke || (ck2 && ck2.p8_kind == 2 && !ck2.p8_sbuf && ck2.p8_str == ke.p8_str))
				{
					float cvt2 = ate.(n.p8_ft2);
					if (cvt2) { p8_t = cvt2; p8_n = ate.(n.p8_fn2); p8_e = ate.(n.p8_fe2); p8_safe_gc = was_safe_i; return; }
					if (!ate.p8_meta) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_safe_gc = was_safe_i; return; }
				}
			}
			p8_rawget(ate, kt, kn, ke);
			if (p8_last_islot >= 0 && ci >= 0)
			{
				float slot1 = p8_last_islot + 1;
				if (ci == 0)
				{
					n.p8_i0 = slot1;
					p8_slotf(p8_last_islot); n.p8_ke_f = p8_gfe;
					p8_slotf(16 + p8_last_islot); n.p8_ft = p8_gft; n.p8_fn = p8_gfn; n.p8_fe = p8_gfe;
				}
				else if (ci != slot1 && ci2 == 0)
				{
					n.p8_i2 = slot1;
					p8_slotf(p8_last_islot); n.p8_ke_f2 = p8_gfe;
					p8_slotf(16 + p8_last_islot); n.p8_ft2 = p8_gft; n.p8_fn2 = p8_gfn; n.p8_fe2 = p8_gfe;
				}
				else if (ci != slot1 && ci2 != slot1 && (n.p8_x += 1) > 8) { n.p8_i0 = -1; n.p8_i2 = -1; }
			}
			if (p8_t || !ate.p8_meta) { p8_safe_gc = was_safe_i; return; }
		}
		else if (kt == P8_NUM && kn >= 0 && kn < 160 && (kn & 255) == kn)
		{
			if (kn < 32)
			{
				if (kn < ate.p8_i1)
				{
					if (kn == 1) { p8_t = ate.p8_s33t; if (p8_t) { p8_n = ate.p8_s33n; p8_e = ate.p8_s33e; p8_safe_gc = was_safe_i; return; } }
					else if (kn == 2) { p8_t = ate.p8_s34t; if (p8_t) { p8_n = ate.p8_s34n; p8_e = ate.p8_s34e; p8_safe_gc = was_safe_i; return; } }
					else { p8_slot_read(ate, 32 + kn); if (p8_t) { p8_safe_gc = was_safe_i; return; } }
				}
			}
			else
			{
				entity ad = ate.p8_arr;
				if (ad)
				{
					entity ach = ((kn < 96) ? ad.p8_s0e : ad.p8_s1e);
					if (ach) { p8_slot_read(ach, (kn - 32) & 63); if (p8_t) { p8_safe_gc = was_safe_i; return; } }
				}
			}
			if (!ate.p8_meta) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_safe_gc = was_safe_i; return; }
		}
		else
		{
			p8_rawget(ate, kt, kn, ke);
			if (p8_t || !ate.p8_meta) { p8_safe_gc = was_safe_i; return; }
		}
	}
	p8_index(at, an, ae, kt, kn, ke); p8_safe_gc = was_safe_i; return;
}

void p8_eval(entity n)
{
	entity fr = p8_fr, c;
	float op = n.p8_op;
	if (op == O_BIN)
	{
		float mode = n.p8_i0;
		if (mode >= 4)
		{
			if (p8_eval_fused(n, fr)) return;
		}
		else if (mode == 1 && n.p8_num == 3)
		{
			if (p8_eval_fused(n, fr)) return;
		}
		else if (mode == 2 && n.p8_i1 && fr.(n.p8_ft) == P8_NUM && !fr.(n.p8_fe))
		{
			float shifted = fr.(n.p8_fn) * n.p8_i1;
			if (n.p8_num == 18)
			{
				if (shifted >= -32768 && shifted < 32768)
				{ p8_t = P8_NUM; p8_n = shifted; p8_e = NULL; p8_ex = 0; return; }
			}
			else if (shifted > -16777216 && shifted < 16777216)
			{
				p8_t = P8_NUM; p8_n = ((shifted < 0) ? floor(shifted) : (shifted & 16777215)) / 65536;
				p8_e = NULL; p8_ex = 0; return;
			}
		}
		p8_eval_binary(n, fr);
		return;
	}
	if (op < O_INDEX)
	{
		p8_ex = 0;
		if (op == O_LOCAL)
		{
			if (n.p8_x)
			{
				entity lf = ((n.p8_x & 2) ? p8_fr_of(fr, n.p8_num) : fr);
				if (n.p8_x & 1) { c = lf.(n.p8_fe); p8_t = c.p8_vt; p8_n = c.p8_vn; p8_e = c.p8_ve; }
				else { p8_t = lf.(n.p8_ft); p8_n = lf.(n.p8_fn); p8_e = lf.(n.p8_fe); }
			}
			else { p8_t = fr.(n.p8_ft); p8_n = fr.(n.p8_fn); p8_e = fr.(n.p8_fe); }
			return;
		}
		if (op == O_NUM) { p8_t = P8_NUM; p8_n = n.p8_num; p8_e = n.p8_k; return; }
		if (op == O_GLOBAL)
		{
			if (n.p8_i0 == p8_g_ver)
			{
				entity ge = n.p8_sl;
				if (ge.p8_vt) { p8_t = ge.p8_vt; p8_n = ge.p8_vn; p8_e = ge.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
				return;
			}
			p8_getglobal_node(n); return;
		}
		if (op == O_STR) { p8_t = P8_STR; p8_n = 0; p8_e = n.p8_k; return; }
		if (op == O_UPVAL) { c = ((n.p8_num < 64) ? fr.p8_cl.(n.p8_fe) : p8_upvalue_cell(fr.p8_cl, n)); p8_t = c.p8_vt; p8_n = c.p8_vn; p8_e = c.p8_ve; return; }
		if (op == O_NIL) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
		if (op == O_TRUE) { p8_t = P8_BOOL; p8_n = 1; p8_e = NULL; return; }
		if (op == O_FALSE) { p8_t = P8_BOOL; p8_n = 0; p8_e = NULL; return; }
		if (fr.p8_vac > 0) p8_getslot(fr.p8_va, 0); else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
		return;
	}
	if (op == O_INDEX)
	{
		float i1m = n.p8_i1;
		if (i1m == 1)
		{
			entity iaf = n.p8_a;
			if (fr.(iaf.p8_ft) == P8_TAB)
			{
				entity atef = fr.(iaf.p8_fe);
				if (atef)
				{
					float cif = n.p8_i0, iat_c = atef.p8_i0;
					entity kbf = n.p8_b.p8_k;
					if (cif > 0 && cif <= iat_c && atef.(n.p8_ke_f) == kbf)
					{
						float cvtf = atef.(n.p8_ft);
						if (cvtf) { p8_t = cvtf; p8_n = atef.(n.p8_fn); p8_e = atef.(n.p8_fe); p8_ex = 0; return; }
						if (!atef.p8_meta) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
					}
					float cif2 = n.p8_i2;
					if (cif2 > 0 && cif2 <= iat_c && atef.(n.p8_ke_f2) == kbf)
					{
						float cvtf2 = atef.(n.p8_ft2);
						if (cvtf2) { p8_t = cvtf2; p8_n = atef.(n.p8_fn2); p8_e = atef.(n.p8_fe2); p8_ex = 0; return; }
						if (!atef.p8_meta) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
					}
				}
			}
		}
		else if (i1m == 2)
		{
			entity iaf2 = n.p8_a;
			if (fr.(iaf2.p8_ft) == P8_TAB)
			{
				entity atef2 = fr.(iaf2.p8_fe);
				if (atef2 && atef2.p8_i1 > 1 && atef2.p8_s33t) { p8_t = atef2.p8_s33t; p8_n = atef2.p8_s33n; p8_e = atef2.p8_s33e; p8_ex = 0; return; }
			}
		}
		else if (i1m == 3)
		{
			entity iaf3 = n.p8_a;
			if (fr.(iaf3.p8_ft) == P8_TAB)
			{
				entity atef3 = fr.(iaf3.p8_fe);
				if (atef3 && atef3.p8_i1 > 2 && atef3.p8_s34t) { p8_t = atef3.p8_s34t; p8_n = atef3.p8_s34n; p8_e = atef3.p8_s34e; p8_ex = 0; return; }
			}
		}
		else if (i1m == 4)
		{
			entity iaf4 = n.p8_a, ibf4 = n.p8_b;
			if (fr.(iaf4.p8_ft) == P8_TAB && fr.(ibf4.p8_ft) == P8_NUM && !fr.(ibf4.p8_fe))
			{
				entity atef4 = fr.(iaf4.p8_fe);
				float kf4 = fr.(ibf4.p8_fn);
				if (atef4 && !atef4.p8_meta && kf4 >= 0 && kf4 < 160 && (kf4 & 255) == kf4)
				{
					p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0;
					if (kf4 < 32) { if (kf4 < atef4.p8_i1) p8_slot_read(atef4, 32 + kf4); }
					else if (atef4.p8_arr)
					{
						entity ach4 = ((kf4 < 96) ? atef4.p8_arr.p8_s0e : atef4.p8_arr.p8_s1e);
						if (ach4) p8_slot_read(ach4, (kf4 - 32) & 63);
					}
					return;
				}
			}
		}
		p8_eval_index(n, fr);
		return;
	}
	float was_safe = p8_safe_gc; p8_safe_gc = 0;
	if (op == O_CALL || op == O_METHOD) { p8_evmulti(n); p8_safe_gc = was_safe; return; }
	if (op == O_AND)
	{
		p8_eval(n.p8_a); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 1, 0, 0); p8_safe_gc = was_safe; return; }
		if (!(p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0)))
		{
			entity ab = n.p8_b;
			if (ab.p8_op == O_LOCAL && !ab.p8_x) { p8_t = fr.(ab.p8_ft); p8_n = fr.(ab.p8_fn); p8_e = fr.(ab.p8_fe); p8_ex = 0; }
			else if (ab.p8_op == O_NUM) { p8_t = P8_NUM; p8_n = ab.p8_num; p8_e = ab.p8_k; p8_ex = 0; }
			else p8_eval(ab);
		}
		p8_safe_gc = was_safe; return;
	}
	if (op == O_OR)
	{
		if (n.p8_i0 == 1 && p8_eval_fused(n, fr)) { p8_safe_gc = was_safe; return; }
		p8_eval(n.p8_a); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 1, 0, 0); p8_safe_gc = was_safe; return; }
		if (p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0))
		{
			entity ob = n.p8_b;
			if (ob.p8_op == O_LOCAL && !ob.p8_x) { p8_t = fr.(ob.p8_ft); p8_n = fr.(ob.p8_fn); p8_e = fr.(ob.p8_fe); p8_ex = 0; }
			else if (ob.p8_op == O_NUM) { p8_t = P8_NUM; p8_n = ob.p8_num; p8_e = ob.p8_k; p8_ex = 0; }
			else p8_eval(ob);
		}
		p8_safe_gc = was_safe; return;
	}
	if (op == O_UN)
	{
		entity ua = n.p8_a;
		if (ua.p8_op == O_LOCAL && !ua.p8_x) { p8_t = fr.(ua.p8_ft); p8_n = fr.(ua.p8_fn); p8_e = fr.(ua.p8_fe); p8_ex = 0; }
		else
		{
			p8_eval(ua); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_EVAL, fr, n, NULL, NULL, 0, 1, 0, 0); p8_safe_gc = was_safe; return; }
		}
		float uop = n.p8_num;
		if (uop == 1 && p8_t == P8_NUM && !p8_ex && !p8_e && p8_n != -32768) { p8_n = -p8_n; p8_safe_gc = was_safe; return; }
		if (uop == 2) { float tr = (p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0)); p8_t = P8_BOOL; p8_n = tr; p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
		if (uop == 3 && p8_t == P8_TAB && p8_e && !p8_e.p8_meta) { p8_t = P8_NUM; p8_n = p8_e.p8_len; p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
		p8_unop(uop, p8_t, p8_n, p8_e); p8_safe_gc = was_safe; return;
	}
	if (op == O_PAREN) { p8_safe_gc = was_safe; p8_eval(n.p8_a); return; }
	if (op == O_TABLE)
	{
		if (!n.p8_a)
		{
			if (p8_gcount >= 10000)
			{
				float cid = p8_ctab_alloc();
				if (cid > 0) { p8_t = P8_TAB; p8_n = cid; p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
			}
			entity t0 = p8_newtable();
			p8_t = P8_TAB; p8_n = 0; p8_e = t0; p8_ex = 0; p8_safe_gc = was_safe; return;
		}
		if (n.p8_x == 0)
		{
			float ok_fast = 1, fcnt = 0;
			for (entity it0 = n.p8_a; it0; it0 = it0.p8_nx)
			{
				fcnt += 1;
				if (fcnt > 16 || it0.p8_op != O_KEYITEM || it0.p8_a.p8_op != O_STR || it0.p8_a.p8_k.p8_sbuf) { ok_fast = 0; break; }
				entity k0 = it0.p8_a.p8_k;
				for (entity it1 = n.p8_a; it1 != it0; it1 = it1.p8_nx)
				{
					entity k1 = it1.p8_a.p8_k;
					if (k0 == k1 || k0.p8_str == k1.p8_str) { ok_fast = 0; break; }
				}
				if (!ok_fast) break;
			}
			n.p8_x = ((ok_fast) ? 1 : 2);
		}
		entity t = p8_newtable();
		if (n.p8_x == 1) p8_table_run_fast(t, n.p8_a);
		else p8_table_run(t, n.p8_a, 1, 0, P8_NIL, 0, NULL, false);
		p8_safe_gc = was_safe; return;
	}
	if (op == O_FUNC)
	{
		entity P = n.p8_a, cl = p8_alloc(4); p8_idc += 1; cl.p8_id = p8_idc; cl.p8_proto = P;
		entity segment = cl;
		float slot = 0;
		for (entity u = P.p8_b; u; u = u.p8_nx)
		{
			if (slot == 64)
			{
				segment.p8_nx = p8_alloc(4);
				segment = segment.p8_nx; slot = 0;
				if (segment == p8_oom_ent) { p8_safe_gc = was_safe; return; }
			}
			entity source = u.p8_x ? fr.p8_cl : fr;
			segment.(u.p8_pe) = p8_upvalue_cell(source, u);
			++slot;
		}
		p8_t = P8_FUN; p8_n = 0; p8_e = cl; p8_ex = 0; p8_safe_gc = was_safe; return;
	}
	p8_safe_gc = was_safe;
	p8_err(strcat("node ", ftos(op)));
}
entity p8_co_push(float op, entity fr, entity nb, entity nc, entity nd, float vnum, float vi0, float vi1, float vx)
{
	entity cn = p8_alloc(13);
	if (cn == p8_oom_ent) return NULL;
	cn.p8_op = op; cn.p8_a = fr; cn.p8_b = nb; cn.p8_c = nc; cn.p8_d = nd;
	cn.p8_num = vnum; cn.p8_i0 = vi0; cn.p8_i1 = vi1; cn.p8_x = vx; cn.p8_src_line = vx;
	cn.p8_vac = 0; cn.p8_st = NULL; cn.p8_ve = NULL;
	cn.p8_nx = p8_co_stack; p8_co_stack = cn;
	return cn;
}
void p8_co_save(entity cn, float slot, float t, float n, entity e)
{
	if (!cn) return;
	p8_slotf(slot);
	cn.(p8_gft) = t; cn.(p8_gfn) = n; cn.(p8_gfe) = e;
	if (slot + 1 > cn.p8_vac) cn.p8_vac = slot + 1;
}
void p8_co_free_chain(entity cn)
{
	while (cn)
	{
		entity nx = cn.p8_nx; cn.p8_nx = NULL;
		float cop = cn.p8_op;
		if (cop == 1 && cn.p8_a) { p8_release(cn.p8_a); cn.p8_a = NULL; }
		else if ((cop == 6 || cop == 7 || cop == 8 || cop == P8_CO_CALLSITE || cop == P8_CO_TRAMPOLINE || (cop == P8_CO_STMT && cn.p8_i0 == 3)) && cn.p8_c)
		{
			p8_release(cn.p8_c); cn.p8_c = NULL;
		}
		if (cop == 8 && cn.p8_d) { p8_release(cn.p8_d); cn.p8_d = NULL; }
		else if (cop == P8_CO_CORESUME && cn.p8_d) { entity sub_co = cn.p8_d; cn.p8_d = NULL; p8_co_free_chain(sub_co); }
		cn = nx;
	}
}
void p8_print_resume(entity state);
void p8_sample_buttons(float mask, float mask1);
void p8_builtin(float id, entity st, entity a, float argc);
void p8_math_unary(float id, float hi, float lo);
vector p8_math_words(float t, float n, entity e);
void p8_math_minmax(vector a, vector b, bool upper);
void p8_math_mid(vector a, vector b, vector c);
void p8_pset_fill(float x, float y, float c);
void p8_rectfill(float x0, float y0, float x1, float y1, float c, float invert);
float p8_set_pen(float color, entity exact);
void p8_spr(float n, float x, float y, float w, float h, float fx, float fy);
float p8_pget(float x, float y);
float p8_sget(float x, float y);
float p8_mget(float x, float y);
void p8_mset(float x, float y, float v);
float p8_pressed(float i);
float p8_peek(float a);
void p8_poke(float a, float v);
void p8_math_atan2(vector a, vector b);
void p8_circle(float cx, float cy, float r, float c, float fill, float invert);
void p8_line(float x0, float y0, float x1, float y1, float c);
void p8_tline(float x0, float y0, float x1, float y1, float mx, float my, float mdx, float mdy, float layers);
float p8_N(float t, float n, entity e);
void p8_memcpy_pal16(float src);
void p8_poke4_gfx(float a, float lo, float hi);
void p8_rng_advance();
void p8_rnd(float rangehi, float rangelo);
float p8_stmt_call;
void p8_finish_call(entity n, float ft, float fn, entity fe, entity args, float argc)
{
	if (ft == P8_BUI)
	{
		p8_rc = 1; p8_builtin(fn, fe, args, argc);
		if (p8_rf != args) p8_release(args);
		return;
	}
	if (ft == P8_NIL)
	{
		p8_release(args);
		if (n.p8_op == O_METHOD) p8_err(strcat("attempt to call a nil value (method '", n.p8_k.p8_str, "')"));
		else p8_err(strcat("attempt to call a nil value", ((n.p8_a.p8_op == O_GLOBAL) ? strcat(" (global '", n.p8_a.p8_k.p8_str, "')") : "")));
		return;
	}
	p8_invoke(ft, fn, fe, args, argc);
}
void p8_call_suspend_args(entity n, float ft, float fn, entity fe, entity e, entity args, float cnt)
{
	args.p8_i1 = cnt;
	p8_co_push(P8_CO_LIST, p8_fr, e, args, NULL, cnt, 0, 0, 0);
	entity cn = p8_co_push(P8_CO_CALLSITE, p8_fr, n, args, NULL, 0, 2, 0, 0);
	p8_co_save(cn, 0, ft, fn, fe);
}
void p8_tline_suspend(entity n, float fn, entity ax, float idx, vector va, vector vb, vector vc)
{
	entity args = p8_frame();
	if (idx > 0) { args.p8_s0t = P8_NUM; args.p8_s0n = va.x; args.p8_s0e = NULL; }
	if (idx > 1) { args.p8_s1t = P8_NUM; args.p8_s1n = va.y; args.p8_s1e = NULL; }
	if (idx > 2) { args.p8_s2t = P8_NUM; args.p8_s2n = va.z; args.p8_s2e = NULL; }
	if (idx > 3) { args.p8_s3t = P8_NUM; args.p8_s3n = vb.x; args.p8_s3e = NULL; }
	if (idx > 4) { args.p8_s4t = P8_NUM; args.p8_s4n = vb.y; args.p8_s4e = NULL; }
	if (idx > 5) { args.p8_s5t = P8_NUM; args.p8_s5n = vb.z; args.p8_s5e = NULL; }
	if (idx > 6) { args.p8_s6t = P8_NUM; args.p8_s6n = vc.x; args.p8_s6e = NULL; }
	if (idx > 7) { args.p8_s7t = P8_NUM; args.p8_s7n = vc.y; args.p8_s7e = NULL; }
	p8_call_suspend_args(n, P8_BUI, fn, NULL, ax, args, idx);
}
float p8_ev_tline(entity n, entity fr, float fn)
{
	entity a0 = n.p8_b; if (!a0) return false;
	entity a1 = a0.p8_nx; if (!a1) return false;
	entity a2 = a1.p8_nx; if (!a2) return false;
	entity a3 = a2.p8_nx; if (!a3) return false;
	entity a4 = a3.p8_nx; if (!a4) return false;
	entity a5 = a4.p8_nx; if (!a5) return false;
	entity a6 = a5.p8_nx, a7 = ((a6) ? a6.p8_nx : NULL), a8 = ((a7) ? a7.p8_nx : NULL);
	if (a8) { if (a8.p8_nx || a8.p8_multi) return false; }
	else if (a7) { if (a7.p8_multi) return false; }
	else if (a6) { if (a6.p8_multi) return false; }
	else if (a5.p8_multi) return false;
	float wst = p8_safe_gc; p8_safe_gc = 0;
	float v0 = 0, v1 = 0, v2 = 0, v3 = 0, v4 = 0, v5 = 0, v6 = 0.125, v7 = 0, v8 = 0, _t;
	#define P8_TL_ARG(ax, dst, defv, idx) \
		if (ax.p8_op == O_LOCAL && !ax.p8_x) { _t = fr.(ax.p8_ft); dst = ((_t == P8_NUM) ? fr.(ax.p8_fn) : ((_t == P8_NIL) ? defv : p8_N(_t, fr.(ax.p8_fn), fr.(ax.p8_fe)))); } \
		else if (ax.p8_op == O_NUM) { dst = ax.p8_num; } \
		else if (ax.p8_op == O_BIN && (ax.p8_i0 >= 4 || (ax.p8_i0 == 1 && ax.p8_num == 3) || (ax.p8_i0 == 3 && ax.p8_num == 4)) && p8_eval_fused(ax, fr)) { dst = p8_n; } \
		else { \
			p8_eval(ax); \
			if (p8_flow) { p8_safe_gc = wst; if (p8_flow == 6) { vector _va = vec3(v0, v1, v2); vector _vb = vec3(v3, v4, v5); vector _vc = vec3(v6, v7, 0); p8_tline_suspend(n, fn, ax, idx, _va, _vb, _vc); } return true; } \
			p8_ex = 0; \
			dst = ((p8_t == P8_NUM) ? p8_n : ((p8_t == P8_NIL) ? defv : p8_N(p8_t, p8_n, p8_e))); \
		}
	P8_TL_ARG(a0, v0, 0, 0)
	P8_TL_ARG(a1, v1, 0, 1)
	P8_TL_ARG(a2, v2, 0, 2)
	P8_TL_ARG(a3, v3, 0, 3)
	P8_TL_ARG(a4, v4, 0, 4)
	P8_TL_ARG(a5, v5, 0, 5)
	if (a6) { P8_TL_ARG(a6, v6, 0.125, 6) }
	if (a7) { P8_TL_ARG(a7, v7, 0, 7) }
	if (a8) { P8_TL_ARG(a8, v8, 0, 8) }
	#undef P8_TL_ARG
	p8_safe_gc = wst;
	p8_tline(v0, v1, v2, v3, v4, v5, v6, v7, v8);
	p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0;
	return true;
}
void p8_ord_byte(entity e0, float oi)
{
	p8_rc = 1; p8_e = NULL; p8_ex = 0;
	if (e0.p8_sbuf > 0)
	{
		if (oi >= 1 && oi <= e0.p8_bin) { p8_t = P8_NUM; p8_n = p8_sbuf_byte(e0.p8_sbuf - 1, oi - 1); }
		else { p8_t = P8_NIL; p8_n = 0; }
	}
	else
	{
		if (oi >= 1 && oi <= strlen(e0.p8_str)) { p8_t = P8_NUM; p8_n = str2chr(e0.p8_str, oi - 1); }
		else { p8_t = P8_NIL; p8_n = 0; }
	}
	return;
}
void p8_ev_bui2(entity n, entity fr, float ft, float fn, entity fe, entity a0)
{
	entity args, a1 = a0.p8_nx;
	float t0, n0; entity e0;
	float ws2 = p8_safe_gc;
	// Literal address and simple value. Neither operand can call Lua or yield.
	if (n.p8_i1 && (fn == 101 || fn == 85))
	{
		t0 = P8_NUM; n0 = a0.p8_num; e0 = NULL;
		if (n.p8_i1 == 1) { p8_t = fr.(a1.p8_ft); p8_n = fr.(a1.p8_fn); p8_e = fr.(a1.p8_fe); }
		else { p8_t = P8_NUM; p8_n = a1.p8_num; p8_e = a1.p8_k; }
		p8_ex = 0;
	}
	else
	{
		p8_safe_gc = 0;
		float need_ex2 = (fn == 38 || fn == 39 || fn == 37 || (fn >= 41 && fn <= 43) || fn == 56 || fn == 101);
		float a0op2 = a0.p8_op;
		if (a0op2 == O_LOCAL && !a0.p8_x) { t0 = fr.(a0.p8_ft); n0 = fr.(a0.p8_fn); e0 = fr.(a0.p8_fe); }
		else if (a0op2 == O_NUM) { t0 = P8_NUM; n0 = a0.p8_num; e0 = a0.p8_k; }
		else if (a0op2 == O_INDEX && a0.p8_i0 > 0 && a0.p8_a.p8_op == O_LOCAL && !a0.p8_a.p8_x && a0.p8_b.p8_op == O_STR && fr.(a0.p8_a.p8_ft) == P8_TAB && fr.(a0.p8_a.p8_fe) && a0.p8_i0 <= fr.(a0.p8_a.p8_fe).p8_i0 && fr.(a0.p8_a.p8_fe).(a0.p8_ke_f) == a0.p8_b.p8_k && fr.(a0.p8_a.p8_fe).(a0.p8_ft))
		{
			entity it20 = fr.(a0.p8_a.p8_fe); t0 = it20.(a0.p8_ft); n0 = it20.(a0.p8_fn); e0 = it20.(a0.p8_fe);
		}
		else
		{
			p8_eval(a0); if (p8_flow) { p8_safe_gc = ws2; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, a0, p8_frame(), 0); return; }
			t0 = p8_t;
			if (p8_ex) { if (need_ex2) { p8_box_num(); n0 = p8_n; e0 = p8_e; } else { n0 = ((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536; e0 = NULL; p8_ex = 0; } }
			else { n0 = p8_n; e0 = p8_e; }
		}
		float a1op2 = a1.p8_op;
		if (a1op2 == O_LOCAL && !a1.p8_x) { p8_t = fr.(a1.p8_ft); p8_n = fr.(a1.p8_fn); p8_e = fr.(a1.p8_fe); p8_ex = 0; }
		else if (a1op2 == O_NUM) { p8_t = P8_NUM; p8_n = a1.p8_num; p8_e = a1.p8_k; p8_ex = 0; }
		else if (a1op2 == O_INDEX && a1.p8_i0 > 0 && a1.p8_a.p8_op == O_LOCAL && !a1.p8_a.p8_x && a1.p8_b.p8_op == O_STR && fr.(a1.p8_a.p8_ft) == P8_TAB && fr.(a1.p8_a.p8_fe) && a1.p8_i0 <= fr.(a1.p8_a.p8_fe).p8_i0 && fr.(a1.p8_a.p8_fe).(a1.p8_ke_f) == a1.p8_b.p8_k && fr.(a1.p8_a.p8_fe).(a1.p8_ft))
		{
			entity it21 = fr.(a1.p8_a.p8_fe); p8_t = it21.(a1.p8_ft); p8_n = it21.(a1.p8_fn); p8_e = it21.(a1.p8_fe); p8_ex = 0;
		}
		else if (a1op2 == O_FALSE) { p8_t = P8_BOOL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
		else if (a1op2 == O_TRUE) { p8_t = P8_BOOL; p8_n = 1; p8_e = NULL; p8_ex = 0; }
		else
		{
			p8_eval(a1);
			if (p8_flow)
			{
				p8_safe_gc = ws2;
				if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = t0; args.p8_s0n = n0; args.p8_s0e = e0; p8_call_suspend_args(n, ft, fn, fe, a1, args, 1); }
				return;
			}
			if (p8_ex) { if (need_ex2) p8_box_num(); else { p8_n = ((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536; p8_e = NULL; p8_ex = 0; } }
		}
	}
	if (fn == 56) // B_ADD(t, v)
	{
		if (t0 == P8_TAB)
		{
			float avt = p8_t, avn = p8_n; entity ave = p8_e;
			entity addt = ((e0) ? e0 : p8_tab_rw(n0, NULL));
			if (addt && addt != p8_oom_ent) p8_rawset(addt, P8_NUM, addt.p8_len + 1, NULL, avt, avn, ave);
			p8_t = avt; p8_n = avn; p8_e = ave; p8_rc = 1; p8_ex = 0; p8_safe_gc = ws2; return;
		}
		p8_rc = 1; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; p8_safe_gc = ws2; return;
	}
	p8_safe_gc = ws2;
	if (fn == 53 && t0 == P8_STR && p8_t == P8_NUM) // B_ORD(s, i)
	{
		float oi = ((p8_n >= 0 && p8_n < 32768) ? (p8_n & 32767) : floor(p8_n));
		p8_ord_byte(e0, oi);
		return;
	}
	if (fn == 24 && t0 == P8_NUM) // B_PALT(c, t)
	{
		float cip = floor(n0) & 15;
		float prevt = p8_palt[cip];
		p8_palt_set(cip, p8_truthy(p8_t, p8_n));
		p8_rc = 1; p8_retb(prevt); return;
	}
	if (fn == 85 && t0 == P8_NUM && (p8_t == P8_NUM || p8_t == P8_NIL))
	{
		float pvy2 = ((p8_t == P8_NUM) ? p8_n : 0);
		if (n0 == 24320 && pvy2 >= 0 && pvy2 < 256)
		{
			float pv0 = pvy2 & 255, ptr0 = pv0 & 240, pc0 = pv0 & 15;
			p8_palt[0] = ptr0; p8_dpal[0] = pc0; p8_pmap[0] = p8_pm0 = ((ptr0) ? -1 : pc0);
			p8_pal_dirty = 1;
		}
		else p8_poke(n0, pvy2);
		p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
	}
	if (t0 == P8_NUM && p8_t == P8_NUM)
	{
		float vx2 = n0, vy2 = p8_n;
		if (fn == 101) // B_POKE4(a, v)
		{
			p8_tohilo_e(vy2, p8_e);
			if (vx2 == 24376)
			{
				p8_tline_mx = p8_lo & 255; p8_tline_my = (p8_lo / 256) & 255;
				p8_tline_ox = p8_hi & 255; p8_tline_oy = (p8_hi / 256) & 255;
			}
			else if (p8_gfx_page == 0 && vx2 >= 0 && vx2 <= 8188 && (vx2 & 3) == 0 && (vx2 & 8191) == vx2)
				p8_poke4_gfx(vx2, p8_lo, p8_hi);
			else
			{
				p8_poke(vx2, p8_lo & 255); p8_poke(vx2 + 1, (p8_lo / 256) & 255);
				p8_poke(vx2 + 2, p8_hi & 255); p8_poke(vx2 + 3, (p8_hi / 256) & 255);
			}
			p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
		}
		if (fn == 23) // B_PAL(c0, c1)
		{
			float c0p = floor(vx2) & 15;
			float prevp = p8_dpal[c0p] & 15;
			p8_pal_set(c0p, floor(vy2), 0);
			p8_rc = 1; p8_retn(prevp); return;
		}
		if (fn == 21) { p8_camx = floor(vx2); p8_camy = floor(vy2); p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
		if (fn == 38 || fn == 39)
		{
			p8_rc = 1;
			entity ey = p8_e;
			if (!e0 && !ey) p8_retn(((fn == 38) ? min(vx2, vy2) : max(vx2, vy2)));
			else p8_math_minmax(p8_math_words(t0, vx2, e0), p8_math_words(P8_NUM, vy2, ey), fn == 39);
			return;
		}
		if (fn == 37) { p8_rc = 1; p8_math_atan2(p8_math_words(P8_NUM, vx2, e0), p8_math_words(P8_NUM, vy2, p8_e)); return; }
		if (fn >= 41 && fn <= 43)
		{
			p8_tohilo_e(vx2, e0); float ah = p8_hi, al = p8_lo;
			p8_tohilo_e(vy2, p8_e);
			p8_rc = 1;
			if (fn == 41) p8_set_hilo(ah & p8_hi, al & p8_lo);
			else if (fn == 42) p8_set_hilo(ah | p8_hi, al | p8_lo);
			else p8_set_hilo((ah | p8_hi) - (ah & p8_hi), (al | p8_lo) - (al & p8_lo));
			return;
		}
		if (fn == 14) { p8_rc = 1; p8_retb((p8_gff[floor(vx2) & 255] & p8_pow2[floor(vy2) & 7]) != 0); return; }
		p8_rc = 1; p8_t = P8_NUM; p8_e = NULL; p8_ex = 0;
		if (fn == 16) { p8_n = p8_sget(floor(vx2), floor(vy2)); return; }
		if (fn == 3)  { p8_n = p8_pget(floor(vx2) - p8_camx, floor(vy2) - p8_camy); return; }
		p8_n = p8_mget(vx2, vy2); return;
	}
	args = p8_frame();
	args.p8_s0t = t0; args.p8_s0n = n0; args.p8_s0e = e0;
	args.p8_s1t = p8_t; args.p8_s1n = p8_n; args.p8_s1e = p8_e;
	p8_rc = 1; p8_builtin(fn, fe, args, 2);
	if (p8_rf != args) p8_release(args);
	return;
}
void p8_ev_bui3(entity n, entity fr, float ft, float fn, entity fe, entity a0)
{
	entity args, a1 = a0.p8_nx, a2 = a1.p8_nx;
	float ws3 = p8_safe_gc; p8_safe_gc = 0;
	float need_ex3 = (fn == 40);
	float t0b, n0b; entity e0b;
	float a0op3 = a0.p8_op;
	if (a0op3 == O_LOCAL && !a0.p8_x) { t0b = fr.(a0.p8_ft); n0b = fr.(a0.p8_fn); e0b = fr.(a0.p8_fe); }
	else if (a0op3 == O_NUM) { t0b = P8_NUM; n0b = a0.p8_num; e0b = a0.p8_k; }
	else
	{
		p8_eval(a0); if (p8_flow) { p8_safe_gc = ws3; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, a0, p8_frame(), 0); return; }
		t0b = p8_t;
		if (p8_ex) { if (need_ex3) { p8_box_num(); n0b = p8_n; e0b = p8_e; } else { n0b = ((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536; e0b = NULL; p8_ex = 0; } }
		else { n0b = p8_n; e0b = p8_e; }
	}
	float t1b, n1b; entity e1b;
	float a1op3 = a1.p8_op;
	if (a1op3 == O_LOCAL && !a1.p8_x) { t1b = fr.(a1.p8_ft); n1b = fr.(a1.p8_fn); e1b = fr.(a1.p8_fe); }
	else if (a1op3 == O_NUM) { t1b = P8_NUM; n1b = a1.p8_num; e1b = a1.p8_k; }
	else if (a1op3 == O_BIN && a1.p8_i0 >= 4 && p8_eval_fused(a1, fr)) { t1b = P8_NUM; n1b = p8_n; e1b = NULL; }
	else
	{
		p8_eval(a1); if (p8_flow) { p8_safe_gc = ws3; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = t0b; args.p8_s0n = n0b; args.p8_s0e = e0b; p8_call_suspend_args(n, ft, fn, fe, a1, args, 1); } return; }
		t1b = p8_t;
		if (p8_ex) { if (need_ex3) { p8_box_num(); n1b = p8_n; e1b = p8_e; } else { n1b = ((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536; e1b = NULL; p8_ex = 0; } }
		else { n1b = p8_n; e1b = p8_e; }
	}
	float a2op3 = a2.p8_op;
	if (a2op3 == O_LOCAL && !a2.p8_x) { p8_t = fr.(a2.p8_ft); p8_n = fr.(a2.p8_fn); p8_e = fr.(a2.p8_fe); p8_ex = 0; }
	else if (a2op3 == O_NUM) { p8_t = P8_NUM; p8_n = a2.p8_num; p8_e = a2.p8_k; p8_ex = 0; }
	else
	{
		p8_eval(a2); if (p8_flow) { p8_safe_gc = ws3; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = t0b; args.p8_s0n = n0b; args.p8_s0e = e0b; args.p8_s1t = t1b; args.p8_s1n = n1b; args.p8_s1e = e1b; p8_call_suspend_args(n, ft, fn, fe, a2, args, 2); } return; }
		if (p8_ex) { if (need_ex3 || (fn == 2 && p8_hw_ram[0x34])) p8_box_num(); else { p8_n = ((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536; p8_e = NULL; p8_ex = 0; } }
	}
	p8_safe_gc = ws3;
	if (t0b == P8_NUM && t1b == P8_NUM && p8_t == P8_NUM)
	{
		float vx3 = n0b, vy3 = n1b, vz3 = p8_n;
		if (fn == 88) // B_MEMCPY(d, s, n)
		{
			if (vx3 == 24320 && vz3 == 16 && vy3 >= 17152 && vy3 + 16 <= 24064 && (vy3 & 15) == 0)
			{
				p8_memcpy_pal16(vy3);
				p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
			}
			args = p8_frame();
			args.p8_s0t = t0b; args.p8_s0n = n0b; args.p8_s0e = e0b;
			args.p8_s1t = t1b; args.p8_s1n = n1b; args.p8_s1e = e1b;
			args.p8_s2t = p8_t; args.p8_s2n = p8_n; args.p8_s2e = p8_e;
			p8_rc = 1; p8_builtin(fn, fe, args, 3);
			if (p8_rf != args) p8_release(args);
			return;
		}
		if (fn == 23) // B_PAL(c0, c1, p)
		{
			float c0p3 = floor(vx3) & 15, pal3 = floor(vz3);
			float prevp3 = p8_pal_get(c0p3, pal3);
			p8_pal_set(c0p3, floor(vy3), pal3);
			p8_rc = 1; p8_retn(prevp3); return;
		}
		if (fn == 13)
		{
			p8_mset(vx3, vy3, vz3);
			p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
		}
		if (fn == 2)
		{
			p8_set_pen(vz3, p8_e); p8_pset_fill(vx3, vy3, p8_pen);
			p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
		}
		if (fn == 9)
		{
			p8_spr(vx3, vy3, vz3, 1, 1, 0, 0);
			p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
		}
		p8_rc = 1;
		entity ez = p8_e;
		if (e0b || e1b || ez)
			p8_math_mid(p8_math_words(t0b, vx3, e0b), p8_math_words(t1b, vy3, e1b), p8_math_words(P8_NUM, vz3, ez));
		else if (vx3 > vy3) p8_retn(((vy3 > vz3) ? vy3 : ((vx3 < vz3) ? vx3 : vz3)));
		else p8_retn(((vx3 > vz3) ? vx3 : ((vy3 < vz3) ? vy3 : vz3)));
		return;
	}
	args = p8_frame();
	args.p8_s0t = t0b; args.p8_s0n = n0b; args.p8_s0e = e0b;
	args.p8_s1t = t1b; args.p8_s1n = n1b; args.p8_s1e = e1b;
	args.p8_s2t = p8_t; args.p8_s2n = p8_n; args.p8_s2e = p8_e;
	p8_rc = 1; p8_builtin(fn, fe, args, 3);
	if (p8_rf != args) p8_release(args);
	return;
}
void p8_ev_bui4(entity n, entity fr, float ft, float fn, entity fe, entity a0)
{
	entity a1 = a0.p8_nx, a2 = a1.p8_nx, a3 = a2.p8_nx, args;
	float ws4 = p8_safe_gc; p8_safe_gc = 0;
	p8_eval(a0); if (p8_flow) { p8_safe_gc = ws4; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, a0, p8_frame(), 0); return; }
	float ct0 = p8_t, cn0 = ((p8_ex) ? (((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536) : p8_n); entity ce0 = ((p8_ex) ? NULL : p8_e); p8_ex = 0;
	p8_eval(a1); if (p8_flow) { p8_safe_gc = ws4; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = ct0; args.p8_s0n = cn0; args.p8_s0e = ce0; p8_call_suspend_args(n, ft, fn, fe, a1, args, 1); } return; }
	float ct1 = p8_t, cn1 = ((p8_ex) ? (((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536) : p8_n); entity ce1 = ((p8_ex) ? NULL : p8_e); p8_ex = 0;
	p8_eval(a2); if (p8_flow) { p8_safe_gc = ws4; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = ct0; args.p8_s0n = cn0; args.p8_s0e = ce0; args.p8_s1t = ct1; args.p8_s1n = cn1; args.p8_s1e = ce1; p8_call_suspend_args(n, ft, fn, fe, a2, args, 2); } return; }
	float ct2 = p8_t, cn2 = ((p8_ex) ? (((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536) : p8_n); entity ce2 = ((p8_ex) ? NULL : p8_e); p8_ex = 0;
	p8_eval(a3); if (p8_flow) { p8_safe_gc = ws4; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = ct0; args.p8_s0n = cn0; args.p8_s0e = ce0; args.p8_s1t = ct1; args.p8_s1n = cn1; args.p8_s1e = ce1; args.p8_s2t = ct2; args.p8_s2n = cn2; args.p8_s2e = ce2; p8_call_suspend_args(n, ft, fn, fe, a3, args, 3); } return; }
	p8_safe_gc = ws4;
	if (p8_ex) { if (fn == 8 && p8_hw_ram[0x34]) p8_box_num(); else { p8_n = ((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536; p8_e = NULL; p8_ex = 0; } }
	if (ct0 == P8_NUM && ct1 == P8_NUM && ct2 == P8_NUM && p8_t == P8_NUM)
	{
		if (fn == 8) { float invc = p8_set_pen(p8_n, p8_e); p8_circle(cn0, cn1, cn2, p8_pen, 1, invc); }
		else if (fn == 4) p8_rectfill(cn0, cn1, cn2, p8_n, p8_pen, 0);
		else
		{
			float clx = floor(cn0), cly = floor(cn1), clw = floor(cn2), clh = floor(p8_n);
			p8_clx0 = bound(0, clx, 128); p8_cly0 = bound(0, cly, 128);
			p8_clx1 = bound(0, clx + clw, 128); p8_cly1 = bound(0, cly + clh, 128);
		}
		p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
	}
	args = p8_frame();
	args.p8_s0t = ct0; args.p8_s0n = cn0; args.p8_s0e = ce0;
	args.p8_s1t = ct1; args.p8_s1n = cn1; args.p8_s1e = ce1;
	args.p8_s2t = ct2; args.p8_s2n = cn2; args.p8_s2e = ce2;
	args.p8_s3t = p8_t; args.p8_s3n = p8_n; args.p8_s3e = p8_e;
	p8_rc = 1; p8_builtin(fn, fe, args, 4);
	if (p8_rf != args) p8_release(args);
}
void p8_ev_bui5(entity n, entity fr, float ft, float fn, entity fe, entity a0)
{
	entity a1 = a0.p8_nx, a2 = a1.p8_nx, a3 = a2.p8_nx, a4 = a3.p8_nx, args;
	float ws5 = p8_safe_gc; p8_safe_gc = 0;
	float rt0, rn0; entity re0;
	float o50 = a0.p8_op;
	if (o50 == O_LOCAL && !a0.p8_x) { rt0 = fr.(a0.p8_ft); rn0 = fr.(a0.p8_fn); re0 = fr.(a0.p8_fe); }
	else if (o50 == O_NUM) { rt0 = P8_NUM; rn0 = a0.p8_num; re0 = a0.p8_k; }
	else { p8_eval(a0); if (p8_flow) { p8_safe_gc = ws5; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, a0, p8_frame(), 0); return; } rt0 = p8_t; rn0 = ((p8_ex) ? (((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536) : p8_n); re0 = ((p8_ex) ? NULL : p8_e); p8_ex = 0; }
	float rt1, rn1; entity re1;
	float o51 = a1.p8_op;
	if (o51 == O_LOCAL && !a1.p8_x) { rt1 = fr.(a1.p8_ft); rn1 = fr.(a1.p8_fn); re1 = fr.(a1.p8_fe); }
	else if (o51 == O_NUM) { rt1 = P8_NUM; rn1 = a1.p8_num; re1 = a1.p8_k; }
	else { p8_eval(a1); if (p8_flow) { p8_safe_gc = ws5; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = rt0; args.p8_s0n = rn0; args.p8_s0e = re0; p8_call_suspend_args(n, ft, fn, fe, a1, args, 1); } return; } rt1 = p8_t; rn1 = ((p8_ex) ? (((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536) : p8_n); re1 = ((p8_ex) ? NULL : p8_e); p8_ex = 0; }
	float rt2, rn2; entity re2;
	float o52 = a2.p8_op;
	if (o52 == O_LOCAL && !a2.p8_x) { rt2 = fr.(a2.p8_ft); rn2 = fr.(a2.p8_fn); re2 = fr.(a2.p8_fe); }
	else if (o52 == O_NUM) { rt2 = P8_NUM; rn2 = a2.p8_num; re2 = a2.p8_k; }
	else if (o52 == O_INDEX && a2.p8_i0 > 0 && a2.p8_a.p8_op == O_LOCAL && !a2.p8_a.p8_x && a2.p8_b.p8_op == O_STR && fr.(a2.p8_a.p8_ft) == P8_TAB && fr.(a2.p8_a.p8_fe) && a2.p8_i0 <= fr.(a2.p8_a.p8_fe).p8_i0 && fr.(a2.p8_a.p8_fe).(a2.p8_ke_f) == a2.p8_b.p8_k && fr.(a2.p8_a.p8_fe).(a2.p8_ft))
	{
		entity it52 = fr.(a2.p8_a.p8_fe); rt2 = it52.(a2.p8_ft); rn2 = it52.(a2.p8_fn); re2 = it52.(a2.p8_fe);
	}
	else { p8_eval(a2); if (p8_flow) { p8_safe_gc = ws5; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = rt0; args.p8_s0n = rn0; args.p8_s0e = re0; args.p8_s1t = rt1; args.p8_s1n = rn1; args.p8_s1e = re1; p8_call_suspend_args(n, ft, fn, fe, a2, args, 2); } return; } rt2 = p8_t; rn2 = ((p8_ex) ? (((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536) : p8_n); re2 = ((p8_ex) ? NULL : p8_e); p8_ex = 0; }
	float rt3, rn3; entity re3;
	float o53 = a3.p8_op;
	if (o53 == O_LOCAL && !a3.p8_x) { rt3 = fr.(a3.p8_ft); rn3 = fr.(a3.p8_fn); re3 = fr.(a3.p8_fe); }
	else if (o53 == O_NUM) { rt3 = P8_NUM; rn3 = a3.p8_num; re3 = a3.p8_k; }
	else if (o53 == O_INDEX && a3.p8_i0 > 0 && a3.p8_a.p8_op == O_LOCAL && !a3.p8_a.p8_x && a3.p8_b.p8_op == O_STR && fr.(a3.p8_a.p8_ft) == P8_TAB && fr.(a3.p8_a.p8_fe) && a3.p8_i0 <= fr.(a3.p8_a.p8_fe).p8_i0 && fr.(a3.p8_a.p8_fe).(a3.p8_ke_f) == a3.p8_b.p8_k && fr.(a3.p8_a.p8_fe).(a3.p8_ft))
	{
		entity it53 = fr.(a3.p8_a.p8_fe); rt3 = it53.(a3.p8_ft); rn3 = it53.(a3.p8_fn); re3 = it53.(a3.p8_fe);
	}
	else { p8_eval(a3); if (p8_flow) { p8_safe_gc = ws5; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = rt0; args.p8_s0n = rn0; args.p8_s0e = re0; args.p8_s1t = rt1; args.p8_s1n = rn1; args.p8_s1e = re1; args.p8_s2t = rt2; args.p8_s2n = rn2; args.p8_s2e = re2; p8_call_suspend_args(n, ft, fn, fe, a3, args, 3); } return; } rt3 = p8_t; rn3 = ((p8_ex) ? (((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536) : p8_n); re3 = ((p8_ex) ? NULL : p8_e); p8_ex = 0; }
	float o54 = a4.p8_op;
	if (o54 == O_LOCAL && !a4.p8_x) { p8_t = fr.(a4.p8_ft); p8_n = fr.(a4.p8_fn); p8_e = fr.(a4.p8_fe); p8_ex = 0; }
	else if (o54 == O_NUM) { p8_t = P8_NUM; p8_n = a4.p8_num; p8_e = a4.p8_k; p8_ex = 0; }
	else if (o54 == O_INDEX && a4.p8_i0 > 0 && a4.p8_a.p8_op == O_LOCAL && !a4.p8_a.p8_x && a4.p8_b.p8_op == O_STR && fr.(a4.p8_a.p8_ft) == P8_TAB && fr.(a4.p8_a.p8_fe) && a4.p8_i0 <= fr.(a4.p8_a.p8_fe).p8_i0 && fr.(a4.p8_a.p8_fe).(a4.p8_ke_f) == a4.p8_b.p8_k && fr.(a4.p8_a.p8_fe).(a4.p8_ft))
	{
		entity it54 = fr.(a4.p8_a.p8_fe); p8_t = it54.(a4.p8_ft); p8_n = it54.(a4.p8_fn); p8_e = it54.(a4.p8_fe); p8_ex = 0;
	}
	else
	{
		p8_eval(a4); if (p8_flow) { p8_safe_gc = ws5; if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = rt0; args.p8_s0n = rn0; args.p8_s0e = re0; args.p8_s1t = rt1; args.p8_s1n = rn1; args.p8_s1e = re1; args.p8_s2t = rt2; args.p8_s2n = rn2; args.p8_s2e = re2; args.p8_s3t = rt3; args.p8_s3n = rn3; args.p8_s3e = re3; p8_call_suspend_args(n, ft, fn, fe, a4, args, 4); } return; }
		if (p8_ex) { if (fn != 9 && p8_hw_ram[0x34]) p8_box_num(); else { p8_n = ((p8_xhi >= 32768) ? p8_xhi - 65536 : p8_xhi) + p8_xlo / 65536; p8_e = NULL; p8_ex = 0; } }
	}
	p8_safe_gc = ws5;
	if (rt0 == P8_NUM && rt1 == P8_NUM && rt2 == P8_NUM && rt3 == P8_NUM && p8_t == P8_NUM)
	{
		if (fn == 4) { float inv = p8_set_pen(p8_n, p8_e); p8_rectfill(rn0, rn1, rn2, rn3, p8_pen, inv); }
		else if (fn == 5) { p8_set_pen(p8_n, p8_e); p8_rectfill(rn0, rn1, rn2, rn1, p8_pen, 0); p8_rectfill(rn0, rn3, rn2, rn3, p8_pen, 0); p8_rectfill(rn0, rn1, rn0, rn3, p8_pen, 0); p8_rectfill(rn2, rn1, rn2, rn3, p8_pen, 0); }
		else if (fn == 6) { p8_set_pen(p8_n, p8_e); p8_line(rn0, rn1, rn2, rn3, p8_pen); }
		else p8_spr(rn0, rn1, rn2, rn3, p8_n, 0, 0);
		p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
	}
	args = p8_frame();
	args.p8_s0t = rt0; args.p8_s0n = rn0; args.p8_s0e = re0;
	args.p8_s1t = rt1; args.p8_s1n = rn1; args.p8_s1e = re1;
	args.p8_s2t = rt2; args.p8_s2n = rn2; args.p8_s2e = re2;
	args.p8_s3t = rt3; args.p8_s3n = rn3; args.p8_s3e = re3;
	args.p8_s4t = p8_t; args.p8_s4n = p8_n; args.p8_s4e = p8_e;
	p8_rc = 1; p8_builtin(fn, fe, args, 5);
	if (p8_rf != args) p8_release(args);
}
void p8_ev_method(entity n, entity fr)
{
	float ft = 0, fn = 0, argc;
	entity fe = NULL, args;
	// a method: o:name(...)
	entity ma = n.p8_a;
	float ot, on; entity oe;
	if (ma.p8_op == O_LOCAL && !ma.p8_x) { ot = fr.(ma.p8_ft); on = fr.(ma.p8_fn); oe = fr.(ma.p8_fe); }
	else
	{
		p8_eval(ma);
		if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_CALLSITE, fr, n, NULL, NULL, 0, 3, 0, 0); return; }
		if (p8_ex) p8_box_num();
		ot = p8_t; on = p8_n; oe = p8_e;
	}
	float mhit = 0;
	if (ot == P8_TAB && oe)
	{
		float mci = n.p8_i0;
		if (mci > 0 && mci <= oe.p8_i0 && oe.(n.p8_ke_f) == n.p8_k && oe.(n.p8_ft))
		{
			ft = oe.(n.p8_ft); fn = oe.(n.p8_fn); fe = oe.(n.p8_fe); mhit = 1;
		}
		else if (n.p8_i2 > 0 && n.p8_i2 <= oe.p8_i0 && oe.(n.p8_ke_f2) == n.p8_k && oe.(n.p8_ft2))
		{
			ft = oe.(n.p8_ft2); fn = oe.(n.p8_fn2); fe = oe.(n.p8_fe2); mhit = 1;
		}
	}
	if (!mhit)
	{
		p8_index(ot, on, oe, P8_STR, 0, n.p8_k);
		if (p8_flow)
		{
			if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_CALLSITE, fr, n, NULL, NULL, 0, 4, 0, 0); p8_co_save(cn, 0, ot, on, oe); }
			return;
		}
		ft = p8_t; fn = p8_n; fe = p8_e;
		if (ot == P8_TAB && oe && p8_last_islot >= 0 && n.p8_i0 >= 0)
		{
			float ms1 = p8_last_islot + 1;
			if (n.p8_i0 == 0)
			{
				n.p8_i0 = ms1; p8_slotf(p8_last_islot); n.p8_ke_f = p8_gfe;
				p8_slotf(16 + p8_last_islot); n.p8_ft = p8_gft; n.p8_fn = p8_gfn; n.p8_fe = p8_gfe;
			}
			else if (n.p8_i0 != ms1 && n.p8_i2 == 0)
			{
				n.p8_i2 = ms1; p8_slotf(p8_last_islot); n.p8_ke_f2 = p8_gfe;
				p8_slotf(16 + p8_last_islot); n.p8_ft2 = p8_gft; n.p8_fn2 = p8_gfn; n.p8_fe2 = p8_gfe;
			}
		}
	}
	args = p8_frame(); args.p8_s0t = ot; args.p8_s0n = on; args.p8_s0e = oe; args.p8_i1 = 1;
	if (!n.p8_b) { p8_finish_call(n, ft, fn, fe, args, 1); return; }
	argc = p8_evlist(n.p8_b, args, 1);
	if (p8_flow)
	{
		if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_CALLSITE, fr, n, args, NULL, 0, 2, 0, 0); p8_co_save(cn, 0, ft, fn, fe); return; }
		p8_release(args); return;
	}
	p8_finish_call(n, ft, fn, fe, args, argc);
}
// a call, a method call or ...: all its values (p8_rc; p8_t the first; p8_rf all when more than one)
void p8_evmulti(entity n)
{
	float stmt = p8_stmt_call; p8_stmt_call = 0;
	float ft = 0, fn = 0, argc;
	entity fe = NULL, args, fr = p8_fr;
	if (n.p8_op == O_CALL)
	{
		entity na = n.p8_a;
		if (na.p8_op == O_GLOBAL)
		{
			if (na.p8_i0 == p8_g_ver)
			{
				entity ge = na.p8_sl;
				if (ge.p8_vt) { ft = ge.p8_vt; fn = ge.p8_vn; fe = ge.p8_ve; } else { ft = P8_NIL; fn = 0; fe = NULL; }
			}
			else { p8_getglobal_node(na); ft = p8_t; fn = p8_n; fe = p8_e; }
		}
		else if (na.p8_op == O_LOCAL && !na.p8_x) { ft = fr.(na.p8_ft); fn = fr.(na.p8_fn); fe = fr.(na.p8_fe); }
		else if (na.p8_op == O_UPVAL) { entity uc = p8_upvalue_cell(fr.p8_cl, na); ft = uc.p8_vt; fn = uc.p8_vn; fe = uc.p8_ve; }
		else
		{
			p8_eval(na);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_CALLSITE, fr, n, NULL, NULL, 0, 1, 0, 0); return; }
			ft = p8_t; fn = p8_n; fe = p8_e;
		}
		// Zero-frame-allocation inline fast paths for hottest PICO-8 builtins
		if (ft == P8_BUI)
		{
			entity a0 = n.p8_b;
			if (fn == 102) { if (p8_ev_tline(n, fr, fn)) return; }
			if (!a0)
			{
				if (fn == 28) { p8_rc = 1; p8_rnd(1, 0); return; } // B_RND()
				if (fn == 68) // B_TIME()
				{
					float ticks = p8_time_ticks;
					if (p8_started == 2) ticks += ((p8_target_fps == 60) ? 1 : 2);
					float secs = floor(ticks / 60);
					p8_rc = 1; p8_set_hilo(secs & 65535, floor((ticks - secs * 60) * 65536 / 60));
					return;
				}
				if (fn == 23) { p8_pal_reset(0); p8_pal_reset(1); p8_pal_reset(2); p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; } // B_PAL()
				if (fn == 24) // B_PALT()
				{
					float pm0 = 0;
					for (float pk0 = 0; pk0 < 16; ++pk0) { if (p8_palt[pk0]) pm0 += p8_pow2[15 - pk0]; p8_palt_set(pk0, pk0 == 0); }
					p8_rc = 1; p8_set_hilo(pm0, 0); return;
				}
				if (stmt && fn == 22) { p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128; p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; } // B_CLIP()
				if (stmt && fn == 21) { p8_camx = p8_camy = 0; p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; } // B_CAMERA()
			}
			else
			{
				entity a1 = a0.p8_nx;
				if (!a1 && !a0.p8_multi)
				{
					if ((fn >= 23 && fn <= 36) || fn == 60 || fn == 84 || fn == 85) // B_PAL(23), B_PALT(24), B_FILLP(25), B_BTN(26), B_BTNP(27), B_RND(28), B_SRAND(29), B_FLR..B_COS(30..36), B_ALL(60), B_PEEK(84), B_POKE(85)
					{
						float a0op = a0.p8_op;
						if (a0op == O_LOCAL && !a0.p8_x) { p8_t = fr.(a0.p8_ft); p8_n = fr.(a0.p8_fn); p8_e = fr.(a0.p8_fe); p8_ex = 0; }
						else if (a0op == O_NUM) { p8_t = P8_NUM; p8_n = a0.p8_num; p8_e = a0.p8_k; p8_ex = 0; }
						else
						{
							p8_eval(a0);
							if (p8_flow) { if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, a0, p8_frame(), 0); return; }
						}
						if (fn == 28) // B_RND(x)
						{
							if (p8_t == P8_NUM)
							{
								p8_rc = 1;
								if (p8_ex) p8_rnd(p8_xhi, p8_xlo);
								else { p8_tohilo_e(p8_n, p8_e); p8_rnd(p8_hi, p8_lo); }
								return;
							}
							if (p8_t == P8_TAB)
							{
								entity rt = p8_tab_ro(p8_n, p8_e);
								if (!rt || !rt.p8_len) { p8_rc = 1; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
								p8_rng_advance();
								float rbits = p8_hi * 256 + floor(p8_lo / 256);
								p8_rawget(rt, P8_NUM, rbits - rt.p8_len * floor(rbits / rt.p8_len) + 1, NULL);
								p8_rc = 1; p8_ex = 0; return;
							}
						}
						else if (fn == 60) // B_ALL(t)
						{
							if (p8_ex) p8_box_num();
							entity ns = p8_alloc(8); ns.p8_i0 = ns.p8_i1 = 0;
							if (p8_t == P8_TAB) { entity at0 = p8_tab_ro(p8_n, p8_e); if (at0) { ns.p8_st = at0; ns.p8_i1 = at0.p8_len; } else ns.p8_st = NULL; }
							else ns.p8_st = NULL;
							p8_rc = 1; p8_t = P8_BUI; p8_n = 61; p8_e = ns; p8_ex = 0; return;
						}
						else if (p8_t == P8_NUM && (fn == 30 || fn == 31 || fn == 32 || fn == 34))
						{
							p8_rc = 1;
							if (!p8_ex && !p8_e && fn != 34 && p8_n != -32768)
							{
								if (fn == 30) p8_retn(floor(p8_n));
								else if (fn == 31) p8_retn(((p8_n > 32767) ? -32768 : ceil(p8_n)));
								else p8_retn(fabs(p8_n));
							}
							else if (p8_ex) p8_math_unary(fn, p8_xhi, p8_xlo);
							else
							{
								p8_tohilo_e(p8_n, p8_e);
								p8_math_unary(fn, p8_hi, p8_lo);
							}
							return;
						}
						else if (fn == 25 && p8_t == P8_NUM) // B_FILLP(p)
						{
							float pm_f = p8_fillp_mask;
							float pf_f = ((p8_fillp_flags & 1) ? 32768 : 0) + ((p8_fillp_flags & 2) ? 16384 : 0);
							if (p8_ex) { p8_hi = p8_xhi; p8_lo = p8_xlo; } else p8_tohilo_e(p8_n, p8_e);
							p8_fillp_mask = p8_hi;
							p8_fillp_flags = ((p8_lo & 32768) ? 1 : 0) + ((p8_lo & 16384) ? 2 : 0) + ((p8_lo & 8192) ? 4 : 0);
							p8_rc = 1; p8_set_hilo(pm_f, pf_f); return;
						}
						else if ((fn == 35 || fn == 36) && p8_t == P8_NUM) // B_SIN / B_COS (unboxed fast path even when p8_ex == 1)
						{
							p8_rc = 1; p8_t = P8_NUM;
							if (p8_ex) { p8_ex = 0; p8_e = NULL; p8_n = p8_trig_lo(p8_xlo, fn == 36); }
							else { entity tex = p8_e; p8_e = NULL; p8_n = p8_trig(p8_n, tex, fn == 36); }
							return;
						}
						else if (fn == 23 && p8_t == P8_NIL) { p8_pal_reset(0); p8_pal_reset(1); p8_pal_reset(2); p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
						else if (p8_t == P8_NUM && !p8_ex && fn != 29)
						{
							float vx = p8_n;
							if (fn == 23) { p8_pal_reset(floor(vx)); p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
							if (fn == 24)
							{
								float pm1 = floor(vx), prevm = 0;
								for (float pk1 = 0; pk1 < 16; ++pk1) { float pb = p8_pow2[15 - pk1]; if (p8_palt[pk1]) prevm += pb; p8_palt_set(pk1, pm1 & pb); }
								p8_rc = 1; p8_set_hilo(prevm, 0); return;
							}
							if (fn == 85) { p8_poke(vx, 0); p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
							p8_rc = 1; p8_e = NULL; p8_ex = 0;
							if (fn == 26 || fn == 27)
							{
								float bi = floor(vx);
								p8_t = P8_BOOL;
								if (bi < 0 || bi > 7) p8_n = 0;
								else if (fn == 26) p8_n = ((p8_buttons & p8_pow2[bi]) != 0);
								else p8_n = ((bi <= 6) ? p8_pressed(bi) : 0);
								return;
							}
							p8_t = P8_NUM;
							if (fn == 84) { p8_n = p8_peek(vx); return; }
							p8_n = ((vx < 0) ? -1 : 1); return;
						}
						if (p8_ex) p8_box_num();
						args = p8_frame(); args.p8_s0t = p8_t; args.p8_s0n = p8_n; args.p8_s0e = p8_e;
						p8_rc = 1; p8_builtin(fn, fe, args, 1);
						if (p8_rf != args) p8_release(args);
						return;
					}
				}
				else if (a1)
				{
					entity a2 = a1.p8_nx;
					if (!a2 && !a1.p8_multi)
					{
						// ord(string, i + 1) is common when unpacking binary data.
						// Only skip arithmetic for exact, non-wrapping integer indices.
						if (fn == 53 && a0.p8_op == O_LOCAL && !a0.p8_x && fr.(a0.p8_ft) == P8_STR
							&& a1.p8_op == O_BIN && a1.p8_i0 == 2 && a1.p8_num == 1 && a1.p8_i2 == 1
							&& fr.(a1.p8_ft) == P8_NUM && !fr.(a1.p8_fe))
						{
							float index0 = fr.(a1.p8_fn);
							if (index0 >= 0 && index0 < 32767 && (index0 & 32767) == index0)
							{
								p8_ord_byte(fr.(a0.p8_fe), index0 + 1);
								return;
							}
						}
						if (fn == 101 || fn == 85 || fn == 38 || fn == 39 || fn == 16 || fn == 3 || fn == 12 || fn == 14 || fn == 23 || fn == 24 || fn == 37 || (fn >= 41 && fn <= 43) || fn == 53 || fn == 56 || (stmt && fn == 21))
						{
							p8_ev_bui2(n, fr, ft, fn, fe, a0);
							return;
						}
					}
					else if (!a2 && fn == 85 && a0.p8_op == O_LOCAL && !a0.p8_x) // B_POKE(local, multi_expr) e.g. poke(addr, ord(src, i+1))
					{
						float pk_t0 = fr.(a0.p8_ft), pk_n0 = fr.(a0.p8_fn); entity pk_e0 = fr.(a0.p8_fe);
						float wspk = p8_safe_gc; p8_safe_gc = 0;
						p8_evmulti(a1);
						p8_safe_gc = wspk;
						if (p8_flow)
						{
							if (p8_flow == 6) { args = p8_frame(); args.p8_s0t = pk_t0; args.p8_s0n = pk_n0; args.p8_s0e = pk_e0; p8_call_suspend_args(n, ft, fn, fe, a1, args, 1); }
							return;
						}
						if (p8_rc == 1 && pk_t0 == P8_NUM && p8_t == P8_NUM)
						{
							p8_ex = 0;
							if (pk_n0 == 24320 && p8_n >= 0 && p8_n < 256)
							{
								float pv0m = p8_n & 255, ptr0m = pv0m & 240, pc0m = pv0m & 15;
								p8_palt[0] = ptr0m; p8_dpal[0] = pc0m; p8_pmap[0] = p8_pm0 = ((ptr0m) ? -1 : pc0m);
								p8_pal_dirty = 1;
							}
							else p8_poke(pk_n0, p8_n);
							p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
						}
						args = p8_frame();
						args.p8_s0t = pk_t0; args.p8_s0n = pk_n0; args.p8_s0e = pk_e0;
						float pk_cnt = 1;
						if (p8_rc == 1) { if (p8_ex) p8_box_num(); args.p8_s1t = p8_t; args.p8_s1n = p8_n; args.p8_s1e = p8_e; pk_cnt = 2; }
						else if (p8_rc > 1)
						{
							for (float pki = 0; pki < p8_rc; ++pki) { p8_getslot(p8_rf, pki); p8_setslot(args, 1 + pki, p8_t, p8_n, p8_e); }
							pk_cnt = 1 + p8_rc;
						}
						p8_rc = 1; p8_builtin(fn, fe, args, pk_cnt);
						if (p8_rf != args) p8_release(args);
						return;
					}
					else if (a2)
					{
						entity a3 = a2.p8_nx;
						if (!a3 && !a2.p8_multi && (fn == 2 || fn == 9 || fn == 13 || fn == 23 || fn == 40 || fn == 88)) // B_PSET(2), B_SPR(9), B_MSET(13), B_PAL(23), B_MID(40), B_MEMCPY(88)
						{
							p8_ev_bui3(n, fr, ft, fn, fe, a0);
							return;
						}
						if (a3 && !a3.p8_nx && !a3.p8_multi && (fn == 4 || fn == 8 || (stmt && fn == 22))) { p8_ev_bui4(n, fr, ft, fn, fe, a0); return; }
						if (a3 && (fn == 4 || fn == 5 || fn == 6 || fn == 9) && a3.p8_nx && !a3.p8_nx.p8_nx && !a3.p8_nx.p8_multi) { p8_ev_bui5(n, fr, ft, fn, fe, a0); return; }
					}
				}
			}
		}
		args = p8_frame();
		entity fa0 = n.p8_b;
		if (!fa0) { p8_finish_call(n, ft, fn, fe, args, 0); return; }
		entity fa1 = fa0.p8_nx;
		if (!fa1 && !fa0.p8_multi)
		{
			if (fa0.p8_op == O_LOCAL && !fa0.p8_x) { args.p8_s0t = fr.(fa0.p8_ft); args.p8_s0n = fr.(fa0.p8_fn); args.p8_s0e = fr.(fa0.p8_fe); }
			else if (fa0.p8_op == O_NUM) { args.p8_s0t = P8_NUM; args.p8_s0n = fa0.p8_num; args.p8_s0e = fa0.p8_k; }
			else
			{
				p8_eval(fa0);
				if (p8_flow) { if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, fa0, args, 0); else p8_release(args); return; }
				if (p8_ex) p8_box_num();
				args.p8_s0t = p8_t; args.p8_s0n = p8_n; args.p8_s0e = p8_e;
			}
			p8_finish_call(n, ft, fn, fe, args, 1); return;
		}
		if (fa1 && !fa1.p8_nx && !fa1.p8_multi)
		{
			float wsf2 = p8_safe_gc; p8_safe_gc = 0;
			if (fa0.p8_op == O_LOCAL && !fa0.p8_x) { args.p8_s0t = fr.(fa0.p8_ft); args.p8_s0n = fr.(fa0.p8_fn); args.p8_s0e = fr.(fa0.p8_fe); }
			else if (fa0.p8_op == O_NUM) { args.p8_s0t = P8_NUM; args.p8_s0n = fa0.p8_num; args.p8_s0e = fa0.p8_k; }
			else
			{
				p8_eval(fa0);
				if (p8_flow) { p8_safe_gc = wsf2; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, fa0, args, 0); else p8_release(args); return; }
				if (p8_ex) p8_box_num();
				args.p8_s0t = p8_t; args.p8_s0n = p8_n; args.p8_s0e = p8_e;
			}
			if (fa1.p8_op == O_LOCAL && !fa1.p8_x) { args.p8_s1t = fr.(fa1.p8_ft); args.p8_s1n = fr.(fa1.p8_fn); args.p8_s1e = fr.(fa1.p8_fe); }
			else if (fa1.p8_op == O_NUM) { args.p8_s1t = P8_NUM; args.p8_s1n = fa1.p8_num; args.p8_s1e = fa1.p8_k; }
			else
			{
				p8_eval(fa1);
				if (p8_flow) { p8_safe_gc = wsf2; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, fa1, args, 1); else p8_release(args); return; }
				if (p8_ex) p8_box_num();
				args.p8_s1t = p8_t; args.p8_s1n = p8_n; args.p8_s1e = p8_e;
			}
			p8_safe_gc = wsf2;
			p8_finish_call(n, ft, fn, fe, args, 2); return;
		}
		if (fa1 && fa1.p8_nx && !fa1.p8_nx.p8_nx && !fa1.p8_nx.p8_multi)
		{
			entity fa2 = fa1.p8_nx;
			float wsf3 = p8_safe_gc; p8_safe_gc = 0;
			if (fa0.p8_op == O_LOCAL && !fa0.p8_x) { args.p8_s0t = fr.(fa0.p8_ft); args.p8_s0n = fr.(fa0.p8_fn); args.p8_s0e = fr.(fa0.p8_fe); }
			else if (fa0.p8_op == O_NUM) { args.p8_s0t = P8_NUM; args.p8_s0n = fa0.p8_num; args.p8_s0e = fa0.p8_k; }
			else
			{
				p8_eval(fa0);
				if (p8_flow) { p8_safe_gc = wsf3; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, fa0, args, 0); else p8_release(args); return; }
				if (p8_ex) p8_box_num();
				args.p8_s0t = p8_t; args.p8_s0n = p8_n; args.p8_s0e = p8_e;
			}
			if (fa1.p8_op == O_LOCAL && !fa1.p8_x) { args.p8_s1t = fr.(fa1.p8_ft); args.p8_s1n = fr.(fa1.p8_fn); args.p8_s1e = fr.(fa1.p8_fe); }
			else if (fa1.p8_op == O_NUM) { args.p8_s1t = P8_NUM; args.p8_s1n = fa1.p8_num; args.p8_s1e = fa1.p8_k; }
			else
			{
				p8_eval(fa1);
				if (p8_flow) { p8_safe_gc = wsf3; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, fa1, args, 1); else p8_release(args); return; }
				if (p8_ex) p8_box_num();
				args.p8_s1t = p8_t; args.p8_s1n = p8_n; args.p8_s1e = p8_e;
			}
			if (fa2.p8_op == O_LOCAL && !fa2.p8_x) { args.p8_s2t = fr.(fa2.p8_ft); args.p8_s2n = fr.(fa2.p8_fn); args.p8_s2e = fr.(fa2.p8_fe); }
			else if (fa2.p8_op == O_NUM) { args.p8_s2t = P8_NUM; args.p8_s2n = fa2.p8_num; args.p8_s2e = fa2.p8_k; }
			else
			{
				p8_eval(fa2);
				if (p8_flow) { p8_safe_gc = wsf3; if (p8_flow == 6) p8_call_suspend_args(n, ft, fn, fe, fa2, args, 2); else p8_release(args); return; }
				if (p8_ex) p8_box_num();
				args.p8_s2t = p8_t; args.p8_s2n = p8_n; args.p8_s2e = p8_e;
			}
			p8_safe_gc = wsf3;
			p8_finish_call(n, ft, fn, fe, args, 3); return;
		}
		argc = p8_evlist(fa0, args, 0);
		if (p8_flow)
		{
			if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_CALLSITE, fr, n, args, NULL, 0, 2, 0, 0); p8_co_save(cn, 0, ft, fn, fe); return; }
			p8_release(args); return;
		}
		p8_finish_call(n, ft, fn, fe, args, argc); return;
	}
	if (n.p8_op == O_VARARG)
	{
		entity tmp = p8_frame();
		for (float k = 0; k < fr.p8_vac; ++k) { p8_getslot(fr.p8_va, k); p8_setslot(tmp, k, p8_t, p8_n, p8_e); }
		p8_result_frame(tmp, fr.p8_vac); return;
	}
	p8_ev_method(n, fr);
}
void p8_sample_buttons(float mask, float mask1);
void p8_builtin(float id, entity st, entity a, float argc);
void p8_execblock_from(entity start, entity first, entity fr);
// call a function with its arguments in a frame (which the call uses as its own and then frees)
void p8_call(float ft, float fn, entity fe, entity args, float argc)
{
	p8_invoke(ft, fn, fe, args, argc);
}
void p8_invoke(float ft, float fn, entity fe, entity args, float argc)
{
	float k;
	if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_release(args); p8_err("the frame ran too long"); return; }
	if (ft == P8_BUI)
	{
		p8_rc = 1; p8_builtin(fn, fe, args, argc);
		if (p8_rf != args) p8_release(args);
		return;
	}
	if (ft == P8_FUN)
	{
		if (p8_depth >= 200) { p8_depth = 0; p8_release(args); p8_err("stack overflow"); return; }
		if (p8_qc_depth >= P8_TRAMPOLINE_DEPTH && p8_can_flip)
		{
			args.p8_i1 = argc;
			entity tr = p8_co_push(P8_CO_TRAMPOLINE, p8_fr, NULL, args, NULL, argc, 0, 0, p8_cur_line);
			if (!tr) { p8_release(args); return; }
			p8_co_save(tr, 0, ft, fn, fe);
			p8_yield_host = true; p8_trampoline = true; p8_flow = 6;
			return;
		}
		p8_depth += 1;
		p8_qc_depth += 1;
		float caller_line = p8_cur_line;
		for (;;)
		{
			entity P = fe.p8_proto;
			float fslots = max(argc, P.p8_x);
			if (fslots <= 8)
			{
				if (argc < 1 && fslots > 0) { args.p8_s0t = P8_NIL; args.p8_s0n = 0; args.p8_s0e = NULL; }
				if (argc < 2 && fslots > 1) { args.p8_s1t = P8_NIL; args.p8_s1n = 0; args.p8_s1e = NULL; }
				if (argc < 3 && fslots > 2) { args.p8_s2t = P8_NIL; args.p8_s2n = 0; args.p8_s2e = NULL; }
				if (argc < 4 && fslots > 3) { args.p8_s3t = P8_NIL; args.p8_s3n = 0; args.p8_s3e = NULL; }
				if (argc < 5 && fslots > 4) { args.p8_s4t = P8_NIL; args.p8_s4n = 0; args.p8_s4e = NULL; }
				if (argc < 6 && fslots > 5) { args.p8_s5t = P8_NIL; args.p8_s5n = 0; args.p8_s5e = NULL; }
				if (argc < 7 && fslots > 6) { args.p8_s6t = P8_NIL; args.p8_s6n = 0; args.p8_s6e = NULL; }
				if (argc < 8 && fslots > 7) { args.p8_s7t = P8_NIL; args.p8_s7n = 0; args.p8_s7e = NULL; }
			}
			else for (k = argc; k < fslots; ++k) p8_setslot(args, k, P8_NIL, 0, NULL);
			if (P.p8_vararg && argc > P.p8_num)
			{
				entity va = p8_frame();
				for (k = P.p8_num; k < argc; ++k) { p8_getslot(args, k); p8_setslot(va, k - P.p8_num, p8_t, p8_n, p8_e); }
				args.p8_va = va; args.p8_vac = argc - P.p8_num;
			}
			for (entity cp = P.p8_c; cp; cp = cp.p8_nx)   // parameters a function inside captures: into cells
			{
				entity cf = ((cp.p8_num >= 64) ? p8_fr_of(args, cp.p8_num) : args);
				entity cell = p8_alloc(5); cell.p8_vt = cf.(cp.p8_ft); cell.p8_vn = cf.(cp.p8_fn); cell.p8_ve = cf.(cp.p8_fe);
				cf.(cp.p8_ft) = P8_CELL; cf.(cp.p8_fn) = 0; cf.(cp.p8_fe) = cell;
			}
			args.p8_cl = fe; args.p8_i1 = fslots;
			args.p8_src_line = caller_line;
			if (P.p8_src_line) p8_cur_line = P.p8_src_line;
			args.p8_apv = p8_fr; p8_fr = args;
			p8_execblock_from(P.p8_a, P.p8_a, args);
			p8_fr = args.p8_apv; args.p8_apv = NULL;
			if (p8_flow == 5)
			{
				// Proper tail call: discard finished frame and reuse current stack slot in O(1) depth.
				p8_flow = 0;
				p8_cur_line = caller_line;
				p8_release(args);
				ft = p8_tc_ft; fn = p8_tc_fn; fe = p8_tc_fe; args = p8_tc_args; argc = p8_tc_argc;
				entity tnode = p8_tc_node;
				p8_tc_fe = NULL; p8_tc_args = NULL; p8_tc_node = NULL;
				if (ft == P8_FUN)
				{
					if ((p8_steps += 1) > P8_STEP_LIMIT)
					{
						if (p8_qc_depth > 0) p8_qc_depth -= 1;
						if (p8_depth > 0) p8_depth -= 1;
						p8_release(args); p8_err("the frame ran too long"); return;
					}
					if (P8_SLICE_DUE)
					{
						if (p8_qc_depth > 0) p8_qc_depth -= 1;
						if (p8_depth > 0) p8_depth -= 1;
						args.p8_i1 = argc;
						entity tr2 = p8_co_push(P8_CO_TRAMPOLINE, p8_fr, NULL, args, NULL, argc, 0, 0, caller_line);
						if (!tr2) { p8_release(args); return; }
						p8_co_save(tr2, 0, ft, fn, fe);
						p8_yield_host = true; p8_trampoline = false; p8_flow = 6;
						return;
					}
					continue;
				}
				if (p8_qc_depth > 0) p8_qc_depth -= 1;
				if (p8_depth > 0) p8_depth -= 1;
				p8_finish_call(tnode, ft, fn, fe, args, argc);
				return;
			}
			if (p8_qc_depth > 0) p8_qc_depth -= 1;
			if (p8_flow != 4) p8_cur_line = caller_line;
			if (p8_flow == 6)
			{
				p8_co_push(1, args, NULL, NULL, NULL, 0, 0, 0, caller_line);
				if (p8_depth > 0) p8_depth -= 1;
				return;
			}
			if (p8_flow == 2) p8_flow = 0;
			else if (p8_flow == 1 || p8_flow == 3) { p8_flow = 0; p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
			else if (!p8_flow) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
			if (p8_depth > 0) p8_depth -= 1;
			if (p8_rf != args) p8_release(args);
			return;
		}
	}
	// __call: the value itself first
	p8_metaget(ft, fn, fe, p8_names_call);
	if (p8_t)
	{
		float ht = p8_t, hn = p8_n; entity he = p8_e, a2 = p8_frame();
		a2.p8_s0t = ft; a2.p8_s0n = fn; a2.p8_s0e = fe;
		for (k = 0; k < argc; ++k) { p8_getslot(args, k); p8_setslot(a2, k + 1, p8_t, p8_n, p8_e); }
		p8_release(args); p8_invoke(ht, hn, he, a2, argc + 1); return;
	}
	p8_release(args);
	p8_err(strcat("attempt to call a ", p8_typename(ft), " value"));
}

void p8_exec(entity n, entity fr);
void p8_exec_if_chain(entity cur_if, entity fr);
void p8_exec_locals_fast(entity n, entity fr);
void p8_exec_setindex1(entity n, entity fr);
void p8_foreach_run(float ft, float fn, entity fe, entity fst, bool resumed);
void p8_coresume_resume(entity co, entity inner_stk, float prev_depth, float prev_line);
void p8_execblock_from(entity start, entity first, entity fr)
{
	entity s = start, ec;
	float fop, fa, fb, fc;
	while (s)
	{
		if (p8_steps >= p8_yield_at)
		{
			if (p8_stopped && p8_started == 1) return;
			if (P8_SLICE_DUE)
			{
				p8_yield_host = true; p8_flow = 6;
				p8_co_push(2, fr, s, first, NULL, 0, 0, 0, 0);
				return;
			}
			if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); return; }
		}
		p8_steps += 1;
		if (s.p8_src_line) p8_cur_line = s.p8_src_line;
		fop = s.p8_i1;
		if (fop <= 8)
		{
			if (fop <= 4)
			{
				if (fop == 3) // FOP_SET_FUSED (1-var uncaptured O_LOCALS / O_ASSIGN from fused O_BIN or O_OR)
				{
					if (p8_eval_fused(s.p8_b, fr))
					{
						fr.(s.p8_ft) = p8_t; fr.(s.p8_fn) = p8_n; fr.(s.p8_fe) = p8_e;
					}
					else
					{
						p8_eval(s.p8_b);
						if (p8_flow == 6) p8_co_push(((s.p8_op == O_LOCALS) ? 7 : 8), fr, s, NULL, NULL, 0, 0, 0, 0);
						else if (!p8_flow) { if (p8_ex) p8_box_num(); fr.(s.p8_ft) = p8_t; fr.(s.p8_fn) = p8_n; fr.(s.p8_fe) = p8_e; }
					}
				}
				else if (fop == 4) // FOP_SET_EXPR (1-var uncaptured O_LOCALS / O_ASSIGN)
				{
					p8_eval(s.p8_b);
					if (p8_flow == 6) p8_co_push(((s.p8_op == O_LOCALS) ? 7 : 8), fr, s, NULL, NULL, 0, 0, 0, 0);
					else if (!p8_flow) { if (p8_ex) p8_box_num(); fr.(s.p8_ft) = p8_t; fr.(s.p8_fn) = p8_n; fr.(s.p8_fe) = p8_e; }
				}
				else if (fop == 1) { fr.(s.p8_ft) = fr.(s.p8_ft2); fr.(s.p8_fn) = fr.(s.p8_fn2); fr.(s.p8_fe) = fr.(s.p8_fe2); } // FOP_SET_LOCAL
				else if (fop == 2) { fr.(s.p8_ft) = P8_NUM; fr.(s.p8_fn) = s.p8_i2; fr.(s.p8_fe) = NULL; } // FOP_SET_NUM
				else p8_exec(s, fr); // fop == 0
			}
			else if (fop == 5) { p8_stmt_call = 1; p8_evmulti(s.p8_a); } // FOP_CALLST
			else if (fop == 7) // FOP_IF_CMP_LN
			{
				fa = fr.(s.p8_ft); fc = s.p8_i0;
				if (fa == P8_NUM && !fr.(s.p8_fe))
				{
					fa = fr.(s.p8_fn); fb = s.p8_i2;
					if (fc == 13) fa = (fa > fb);
					else if (fc == 10) fa = (fa != fb);
					else if (fc == 11) fa = (fa < fb);
					else if (fc == 9) fa = (fa == fb);
					else if (fc == 12) fa = (fa <= fb);
					else fa = (fa >= fb);
				}
				else if (fc == 10 && fa != P8_NUM) fa = 1;
				else if (fc == 9 && fa != P8_NUM) fa = 0;
				else fa = -1;
				if (fa < 0) p8_exec_if_chain(s, fr);
				else if (fa) p8_execblock_from(s.p8_b, s.p8_b, fr);
				else if (s.p8_x) { ec = s.p8_c; if (ec && ec.p8_op == O_IF && !ec.p8_nx) p8_exec_if_chain(ec, fr); else p8_execblock_from(ec, ec, fr); }
			}
			else if (fop == 6) // FOP_IF_CMP_LL
			{
				fa = fr.(s.p8_ft); fb = fr.(s.p8_ft2); fc = s.p8_i0;
				if (fa == P8_NUM && fb == P8_NUM && !fr.(s.p8_fe) && !fr.(s.p8_fe2))
				{
					fa = fr.(s.p8_fn); fb = fr.(s.p8_fn2);
					if (fc == 10) fa = (fa != fb);
					else if (fc == 13) fa = (fa > fb);
					else if (fc == 11) fa = (fa < fb);
					else if (fc == 9) fa = (fa == fb);
					else if (fc == 12) fa = (fa <= fb);
					else fa = (fa >= fb);
				}
				else if (fc == 10 && fa != fb) fa = 1;
				else if (fc == 9 && fa != fb) fa = 0;
				else fa = -1;
				if (fa < 0) p8_exec_if_chain(s, fr);
				else if (fa) p8_execblock_from(s.p8_b, s.p8_b, fr);
				else if (s.p8_x) { ec = s.p8_c; if (ec && ec.p8_op == O_IF && !ec.p8_nx) p8_exec_if_chain(ec, fr); else p8_execblock_from(ec, ec, fr); }
			}
			else // fop == 8: FOP_IF_LOCAL (s.p8_i0 == 1 means `if not local`)
			{
				fa = fr.(s.p8_ft);
				fa = !(fa == P8_NIL || (fa == P8_BOOL && fr.(s.p8_fn) == 0));
				if (s.p8_i0) fa = !fa;
				if (fa) p8_execblock_from(s.p8_b, s.p8_b, fr);
				else if (s.p8_x) { ec = s.p8_c; if (ec && ec.p8_op == O_IF && !ec.p8_nx) p8_exec_if_chain(ec, fr); else p8_execblock_from(ec, ec, fr); }
			}
		}
		else if (fop <= 13)
		{
			if (fop == 10) // FOP_OPSET_LL (+=, -=, &=, |=)
			{
				if (fr.(s.p8_ft) == P8_NUM && !fr.(s.p8_fe) && fr.(s.p8_ft2) == P8_NUM && !fr.(s.p8_fe2))
				{
					fa = fr.(s.p8_fn); fb = fr.(s.p8_fn2); fc = s.p8_num;
					if (fc <= 2)
					{
						if (fc == 2) fb = -fb;
						fc = fa + fb;
						if ((fc > -256 && fc < 256) || (fc >= -32768 && fc < 32768 && ((((fa < 0) ? -fa : fa) >= ((fb < 0) ? -fb : fb)) ? fc - fa == fb : fc - fb == fa)))
							fr.(s.p8_fn) = fc;
						else p8_exec(s, fr);
					}
					else if (fa >= 0 && fa < 32768 && (fa & 32767) == fa && fb >= 0 && fb < 32768 && (fb & 32767) == fb)
						fr.(s.p8_fn) = ((fc == 15) ? (fa & fb) : (fa | fb));
					else p8_exec(s, fr);
				}
				else p8_exec(s, fr);
			}
			else if (fop == 13) p8_exec_locals_fast(s, fr); // FOP_LOCALS_MULTI
			else if (fop == 9) p8_exec_if_chain(s, fr);      // FOP_IF_GEN
			else if (fop == 11) // FOP_OPSET_LN (+=, -=, &=, |=, <<=, >>=)
			{
				if (fr.(s.p8_ft) == P8_NUM && !fr.(s.p8_fe))
				{
					fa = fr.(s.p8_fn); fb = s.p8_i2; fc = s.p8_num;
					if (fc <= 2)
					{
						if (fc == 2) fb = -fb;
						fc = fa + fb;
						if ((fc > -256 && fc < 256) || (fc >= -32768 && fc < 32768 && ((((fa < 0) ? -fa : fa) >= ((fb < 0) ? -fb : fb)) ? fc - fa == fb : fc - fb == fa)))
							fr.(s.p8_fn) = fc;
						else p8_exec(s, fr);
					}
					else if (fc == 18 && s.p8_i0)
					{
						fc = fa * s.p8_i0;
						if (fc >= -32768 && fc < 32768) fr.(s.p8_fn) = fc;
						else p8_exec(s, fr);
					}
					else if (fc == 19 && s.p8_i0)
					{
						fc = fa * s.p8_i0;
						if (fc >= 0 && fc < 16777216) fr.(s.p8_fn) = (fc & 16777215) / 65536;
						else if (fc < 0 && fc > -16777216) { fb = -((-fc) & 16777215); if (fb != fc) fb -= 1; fr.(s.p8_fn) = fb / 65536; }
						else p8_exec(s, fr);
					}
					else if ((fc == 15 || fc == 16) && fa >= 0 && fa < 32768 && (fa & 32767) == fa && fb >= 0 && fb < 32768 && (fb & 32767) == fb)
						fr.(s.p8_fn) = ((fc == 15) ? (fa & fb) : (fa | fb));
					else p8_exec(s, fr);
				}
				else p8_exec(s, fr);
			}
			else // fop == 12: FOP_OPSET_LEXPR (local +=/-= expr)
			{
				ec = s.p8_b;
				if (!(ec.p8_op == O_BIN && ec.p8_i0 >= 4 && p8_eval_fused(ec, fr))) p8_eval(ec);
				if (p8_flow == 6) { ec = p8_co_push(P8_CO_STMT, fr, s, NULL, NULL, 0, 8, 0, 0); p8_co_save(ec, 0, fr.(s.p8_ft), fr.(s.p8_fn), fr.(s.p8_fe)); }
				else if (!p8_flow)
				{
					if (fr.(s.p8_ft) == P8_NUM && !fr.(s.p8_fe) && p8_t == P8_NUM && !p8_ex && !p8_e)
					{
						fa = fr.(s.p8_fn); fb = ((s.p8_num == 1) ? p8_n : -p8_n); fc = fa + fb;
						if ((fc > -256 && fc < 256) || (fc >= -32768 && fc < 32768 && ((((fa < 0) ? -fa : fa) >= ((fb < 0) ? -fb : fb)) ? fc - fa == fb : fc - fb == fa)))
							fr.(s.p8_fn) = fc;
						else
						{
							p8_binop(s.p8_num, P8_NUM, fa, NULL, P8_NUM, p8_n, NULL);
							if (!p8_flow) { if (p8_ex) p8_box_num(); fr.(s.p8_ft) = p8_t; fr.(s.p8_fn) = p8_n; fr.(s.p8_fe) = p8_e; }
						}
					}
					else
					{
						if (p8_ex) p8_box_num();
						p8_binop(s.p8_num, fr.(s.p8_ft), fr.(s.p8_fn), fr.(s.p8_fe), p8_t, p8_n, p8_e);
						if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, s, NULL, NULL, 0, 9, 0, 0);
						else if (!p8_flow) { if (p8_ex) p8_box_num(); fr.(s.p8_ft) = p8_t; fr.(s.p8_fn) = p8_n; fr.(s.p8_fe) = p8_e; }
					}
				}
			}
		}
		else if (fop == 17) // FOP_SET_IDX_FAST: local/assign = local.str / local[1] / local[2] / local[local]
		{
			ec = s.p8_b;
			fb = 0;
			if (fr.(ec.p8_a.p8_ft) == P8_TAB)
			{
				entity te = fr.(ec.p8_a.p8_fe);
				if (te)
				{
					fc = ec.p8_i1;
					if (fc == 1)
					{
						fa = ec.p8_i0;
						if (fa > 0 && fa <= te.p8_i0 && te.(ec.p8_ke_f) == ec.p8_b.p8_k)
						{
							fa = te.(ec.p8_ft);
							if (fa) { fr.(s.p8_ft) = fa; fr.(s.p8_fn) = te.(ec.p8_fn); fr.(s.p8_fe) = te.(ec.p8_fe); fb = 1; }
							else if (!te.p8_meta) { fr.(s.p8_ft) = P8_NIL; fr.(s.p8_fn) = 0; fr.(s.p8_fe) = NULL; fb = 1; }
						}
						if (!fb)
						{
							fa = ec.p8_i2;
							if (fa > 0 && fa <= te.p8_i0 && te.(ec.p8_ke_f2) == ec.p8_b.p8_k)
							{
								fa = te.(ec.p8_ft2);
								if (fa) { fr.(s.p8_ft) = fa; fr.(s.p8_fn) = te.(ec.p8_fn2); fr.(s.p8_fe) = te.(ec.p8_fe2); fb = 1; }
								else if (!te.p8_meta) { fr.(s.p8_ft) = P8_NIL; fr.(s.p8_fn) = 0; fr.(s.p8_fe) = NULL; fb = 1; }
							}
						}
					}
					else if (fc == 2) { if (te.p8_i1 > 1 && te.p8_s33t) { fr.(s.p8_ft) = te.p8_s33t; fr.(s.p8_fn) = te.p8_s33n; fr.(s.p8_fe) = te.p8_s33e; fb = 1; } }
					else if (fc == 3) { if (te.p8_i1 > 2 && te.p8_s34t) { fr.(s.p8_ft) = te.p8_s34t; fr.(s.p8_fn) = te.p8_s34n; fr.(s.p8_fe) = te.p8_s34e; fb = 1; } }
					else if (!te.p8_meta && fr.(ec.p8_b.p8_ft) == P8_NUM && !fr.(ec.p8_b.p8_fe))
					{
						fa = fr.(ec.p8_b.p8_fn);
						if (fa >= 0 && fa < 160 && (fa & 255) == fa)
						{
							p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
							if (fa < 32) { if (fa < te.p8_i1) p8_slot_read(te, 32 + fa); }
							else if (te.p8_arr)
							{
								te = ((fa < 96) ? te.p8_arr.p8_s0e : te.p8_arr.p8_s1e);
								if (te) p8_slot_read(te, (fa - 32) & 63);
							}
							fr.(s.p8_ft) = p8_t; fr.(s.p8_fn) = p8_n; fr.(s.p8_fe) = p8_e; fb = 1;
						}
					}
				}
			}
			if (!fb)
			{
				p8_eval(ec);
				if (p8_flow == 6) p8_co_push(((s.p8_op == O_LOCALS) ? 7 : 8), fr, s, NULL, NULL, 0, 0, 0, 0);
				else if (!p8_flow) { if (p8_ex) p8_box_num(); fr.(s.p8_ft) = p8_t; fr.(s.p8_fn) = p8_n; fr.(s.p8_fe) = p8_e; }
			}
		}
		else if (fop == 14) p8_exec_setindex1(s, fr);   // FOP_ASSIGN_IDX
		else if (fop == 16) // FOP_RETURN_FAST
		{
			if (!s.p8_a) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; p8_flow = 2; }
			else
			{
				p8_eval(s.p8_a);
				if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, s, NULL, NULL, 0, 2, 0, 0);
				else if (!p8_flow) { p8_rc = 1; p8_flow = 2; }
			}
		}
		else if (fop == 15) // FOP_ASSIGN_GLOB
		{
			p8_eval(s.p8_b);
			if (p8_flow == 6) p8_co_push(8, fr, s, NULL, NULL, 0, 0, 0, 0);
			else if (!p8_flow)
			{
				if (p8_ex) p8_box_num();
				ec = s.p8_a;
				if (ec.p8_i0 == p8_g_ver && p8_t != P8_NIL) { ec = ec.p8_sl; ec.p8_vt = p8_t; ec.p8_vn = p8_n; ec.p8_ve = p8_e; }
				else p8_setglobal_node(ec, p8_t, p8_n, p8_e);
			}
		}
		else p8_exec(s, fr);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(2, fr, s.p8_nx, first, NULL, 0, 0, 0, 0); return; }
			if (p8_flow != 3) return;
			ec = first; while (ec && !(ec.p8_op == O_LABEL && ec.p8_k == p8_golab)) ec = ec.p8_nx;
			if (!ec) return;
			p8_flow = 0; s = ec; continue;
		}
		// Safe mid-frame GC between statements when free pool is empty + edict pressure is high, or transient sbuf buffers pile up
		if (p8_midgc_due)
		{
			if (p8_safe_gc)
			{
				if ((!p8_spare && p8_max_edict >= 26000 && p8_galloc >= p8_midgc_next) || p8_sbuf_live >= p8_sbuf_gc_next)
				{
					p8_gc();
					p8_sbuf_gc_next = max(256, p8_sbuf_live + 256);
					p8_steps += 4000;
				}
				else p8_midgc_due = 0;
			}
		}
		s = s.p8_nx;
	}
}
void p8_execblock(entity first, entity fr)
{
	p8_execblock_from(first, first, fr);
}

vector p8_numfor_value()
{
	if (p8_t == P8_STR) p8_tonum(p8_str_for_tonum(p8_e));
	if (p8_t != P8_NUM) return '0 0 0';
	if (!p8_ex && !p8_e)
	{
		float hi = floor(p8_n);
		return vec3(hi, (p8_n - hi) * 65536, 0);
	}
	if (p8_ex) { p8_hi = p8_xhi; p8_lo = p8_xlo; }
	else p8_tohilo_e(p8_n, p8_e);
	return vec3(((p8_hi >= 32768) ? p8_hi - 65536 : p8_hi), p8_lo, 0);
}

void p8_numfor_suspend(entity n, entity fr, vector index, vector limit, vector step, float done)
{
	entity cn = p8_co_push(3, fr, n, NULL, NULL, index.x, limit.x, step.x, done);
	if (!cn) return;
	// These slots hold the fractional limbs of a numeric-for continuation (p8_vac stays 0).
	cn.p8_s0t = index.y;
	cn.p8_s0n = limit.y;
	cn.p8_s1t = step.y;
}

void p8_numfor_run(entity n, entity fr, vector index, vector limit, vector step)
{
	if (!index.y && !step.y && step.x == 1 && !n.p8_sl.p8_x && limit.x < 32767 && index.x >= -32768)
	{
		entity sl = n.p8_sl, body = n.p8_d;
		.float sft = sl.p8_ft, sfn = sl.p8_fn; .entity sfe = sl.p8_fe;
		float ix = index.x, lim = limit.x;
		while (ix <= lim)
		{
			if (p8_steps >= p8_yield_at)
			{
				if (P8_SLICE_DUE) { p8_numfor_suspend(n, fr, vec3(ix, 0, 0), limit, step, 0); p8_yield_host = true; p8_flow = 6; return; }
				if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); return; }
			}
			p8_steps += 1;
			fr.(sft) = P8_NUM; fr.(sfn) = ix; fr.(sfe) = NULL;
			p8_execblock_from(body, body, fr);
			if (p8_flow)
			{
				if (p8_flow == 6) { p8_numfor_suspend(n, fr, vec3(ix + 1, 0, 0), limit, step, 0); return; }
				if (p8_flow == 1) p8_flow = 0;
				return;
			}
			ix += 1;
		}
		return;
	}
	float up = (step.x >= 0);
	while (true)
	{
		float cmp = ((index.x == limit.x) ? index.y - limit.y : index.x - limit.x);
		if ((up && cmp > 0) || (!up && cmp < 0)) return;
		if (p8_steps >= p8_yield_at)
		{
			if (P8_SLICE_DUE)
			{
				p8_numfor_suspend(n, fr, index, limit, step, 0);
				p8_yield_host = true; p8_flow = 6; return;
			}
			if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); return; }
		}
		p8_steps += 1;
		if (!index.y || (index.x >= -256 && index.x < 256))
			p8_declare(fr, n.p8_sl, P8_NUM, index.x + index.y / 65536, NULL);
		else
		{
			p8_set_hilo(index.x, index.y);
			if (p8_ex) p8_box_num();
			p8_declare(fr, n.p8_sl, P8_NUM, p8_n, p8_e);
		}
		p8_execblock_from(n.p8_d, n.p8_d, fr);
		if (p8_flow && p8_flow != 6)
		{
			if (p8_flow == 1) p8_flow = 0;
			return;
		}
		index.y += step.y;
		index.x += step.x + floor(index.y / 65536);
		index.y = index.y & 65535;
		// PICO-8 permits starting at MAX but stops an increasing loop that
		// reaches MAX during an increment.
		float done = (index.x >= 32768 || (index.x == 32767 && index.y == 65535) || index.x < -32768);
		if (p8_flow == 6) { p8_numfor_suspend(n, fr, index, limit, step, done); return; }
		if (done) return;
	}
}

void p8_numfor_bounds(entity n, entity fr, float stage, vector from, vector to, float oka, float okb, bool resumed)
{
	vector step = '1 0 0';
	float okc = 1;
	if (stage <= 4)
	{
		if (!resumed) p8_eval(n.p8_a);
		resumed = false;
		if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 4, 0, 0); return; }
		from = p8_numfor_value(); oka = (p8_t == P8_NUM);
	}
	if (stage <= 5)
	{
		if (!resumed) p8_eval(n.p8_b);
		resumed = false;
		if (p8_flow)
		{
			if (p8_flow == 6)
			{
				entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, oka, 5, 0, 0);
				if (cn) { cn.p8_s0t = from.x; cn.p8_s0n = from.y; }
			}
			return;
		}
		to = p8_numfor_value(); okb = (p8_t == P8_NUM);
	}
	if (n.p8_c)
	{
		if (!resumed) p8_eval(n.p8_c);
		resumed = false;
		if (p8_flow)
		{
			if (p8_flow == 6)
			{
				entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, oka, 6, okb, 0);
				if (cn) { cn.p8_s0t = from.x; cn.p8_s0n = from.y; cn.p8_s1t = to.x; cn.p8_s1n = to.y; }
			}
			return;
		}
		step = p8_numfor_value(); okc = (p8_t == P8_NUM);
	}
	if (!oka || !okb || !okc) { p8_err("'for' values must be numbers"); return; }
	if (!step.x && !step.y) { p8_err("'for' step is zero"); return; }
	p8_numfor_run(n, fr, from, to, step);
}

void p8_assign_run(entity n, entity fr, entity tg, entity tmp, float stage, entity cur_s, float j, float cnt, bool resumed)
{
	if (stage <= 1)
	{
		for (; cur_s; cur_s = cur_s.p8_nx, j += 1)
		{
			if (cur_s.p8_op != O_INDEX)
			{
				p8_setslot(tg, 2 * j, P8_NIL, 0, NULL);
				p8_setslot(tg, 2 * j + 1, P8_NIL, 0, NULL);
				tg.p8_i1 = 2 * j + 2;
				continue;
			}
			if (stage == 0)
			{
				if (!resumed) p8_eval(cur_s.p8_a);
				resumed = false;
				if (p8_flow)
				{
					tg.p8_i1 = 2 * j;
					if (p8_flow == 6) { entity cn = p8_co_push(8, fr, n, NULL, tg, j, 2, 0, 0); if (cn) cn.p8_st = cur_s; return; }
					p8_release(tg); return;
				}
				if (p8_ex) p8_box_num();
				p8_setslot(tg, 2 * j, p8_t, p8_n, p8_e);
				tg.p8_i1 = 2 * j + 1;
			}
			if (!resumed) p8_eval(cur_s.p8_b);
			resumed = false; stage = 0;
			if (p8_flow)
			{
				if (p8_flow == 6) { entity cn = p8_co_push(8, fr, n, NULL, tg, j, 2, 1, 0); if (cn) cn.p8_st = cur_s; return; }
				p8_release(tg); return;
			}
			if (p8_ex) p8_box_num();
			p8_setslot(tg, 2 * j + 1, p8_t, p8_n, p8_e);
			tg.p8_i1 = 2 * j + 2;
		}
		stage = 2;
	}
	if (stage == 2)
	{
		if (!tmp) { tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0); }
		else cnt = p8_list_cnt;
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(8, fr, n, tmp, tg, 0, 3, 0, 0); return; }
			p8_release(tg); p8_release(tmp); return;
		}
		j = n.p8_x - 1; stage = 3;
	}
	// Lua 5.2 assigns multi-assignment targets right-to-left.
	for (; j >= 0; j -= 1)
	{
		cur_s = n.p8_a;
		for (float step = 0; step < j; ++step) cur_s = cur_s.p8_nx;
		float vt = P8_NIL, vn = 0; entity ve = NULL;
		if (j < cnt) { p8_getslot(tmp, j); vt = p8_t; vn = p8_n; ve = p8_e; }
		if (cur_s.p8_op == O_INDEX)
		{
			p8_getslot(tg, 2 * j); float at2 = p8_t, an2 = p8_n; entity ae2 = p8_e;
			p8_getslot(tg, 2 * j + 1);
			p8_setindex(at2, an2, ae2, p8_t, p8_n, p8_e, vt, vn, ve);
		}
		else p8_assignto(cur_s, vt, vn, ve, fr);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(8, fr, n, tmp, tg, j - 1, 4, cnt, 0); return; }
			break;
		}
	}
	p8_release(tg); p8_release(tmp);
}

void p8_genfor_run(entity n, entity fr, entity tmp, bool from_iter)
{
	tmp.p8_i1 = 3; tmp.p8_apv = p8_root_frames; p8_root_frames = tmp;
	float suspend_stage = 0;
	if (!from_iter && tmp.p8_s0t == P8_BUI && tmp.p8_s0n == 61 && n.p8_a && !n.p8_a.p8_nx) // B_ALLIT(61)
	{
		entity st = tmp.p8_s0e;
		entity t = ((st) ? st.p8_st : NULL);
		if (t)
		{
			entity gs = n.p8_a, body = n.p8_d;
			float gs_simple = !gs.p8_x;
			.float gs_ft = gs.p8_ft, gs_fn = gs.p8_fn;
			.entity gs_fe = gs.p8_fe;
			entity cached_ch = NULL;
			float cached_pg = -1;
			for (;;)
			{
				if (p8_steps >= p8_yield_at)
				{
					if (P8_SLICE_DUE) { p8_yield_host = true; p8_flow = 6; suspend_stage = 0; break; }
					if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); break; }
				}
				p8_steps += 1;
				float tlen = t.p8_len;
				if (tlen < st.p8_i1) st.p8_i0 -= st.p8_i1 - tlen;
				st.p8_i1 = tlen;
				float idx = st.p8_i0 + 1;
				float vt = P8_NIL, vn = 0; entity ve = NULL;
				while (idx <= tlen)
				{
					if (idx >= 1 && idx < 32)
					{
						if (idx < t.p8_i1)
						{
							p8_slot_read(t, 32 + idx);
							vt = p8_t;
							if (vt) { vn = p8_n; ve = p8_e; break; }
						}
					}
					else if (idx >= 32 && idx < 16384)
					{
						float off = idx - 32;
						float pg = (off / 64) & 255;
						if (pg != cached_pg) { cached_pg = pg; cached_ch = p8_arr_chunk_get(t, off); }
						if (cached_ch)
						{
							p8_slot_read(cached_ch, off & 63);
							vt = p8_t;
							if (vt) { vn = p8_n; ve = p8_e; break; }
						}
					}
					else
					{
						p8_rawget(t, P8_NUM, idx, NULL);
						if (p8_t) { vt = p8_t; vn = p8_n; ve = p8_e; break; }
					}
					idx += 1;
				}
				st.p8_i0 = idx;
				if (!vt) break;
				tmp.p8_s2t = vt; tmp.p8_s2n = vn; tmp.p8_s2e = ve;
				if (gs_simple) { fr.(gs_ft) = vt; fr.(gs_fn) = vn; fr.(gs_fe) = ve; }
				else p8_declare(fr, gs, vt, vn, ve);
				p8_execblock_from(body, body, fr);
				if (p8_flow)
				{
					if (p8_flow == 1) { p8_flow = 0; break; }
					suspend_stage = 0; break;
				}
				if (!cached_ch || t.p8_len != tlen) { cached_pg = -1; cached_ch = NULL; }
			}
		}
		p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
		if (p8_flow == 6) { p8_co_push(6, fr, n, tmp, NULL, 0, suspend_stage, 0, 0); return; }
		p8_release(tmp); return;
	}
	if (!from_iter && tmp.p8_s0t == P8_BUI && tmp.p8_s0n == 66 && tmp.p8_s1t == P8_TAB && n.p8_a && (!n.p8_a.p8_nx || !n.p8_a.p8_nx.p8_nx)) // B_IPAIRSIT(66)
	{
		entity t = p8_tab_ro(tmp.p8_s1n, tmp.p8_s1e);
		if (t)
		{
			entity gs0 = n.p8_a, gs1 = gs0.p8_nx, body = n.p8_d;
			float s0_simple = !gs0.p8_x, s1_simple = (gs1 && !gs1.p8_x);
			.float f0t = gs0.p8_ft, f0n = gs0.p8_fn; .entity f0e = gs0.p8_fe;
			.float f1t = ((gs1) ? gs1.p8_ft : gs0.p8_ft), f1n = ((gs1) ? gs1.p8_fn : gs0.p8_fn);
			.entity f1e = ((gs1) ? gs1.p8_fe : gs0.p8_fe);
			entity cached_ch = NULL;
			float cached_pg = -1;
			for (;;)
			{
				if (p8_steps >= p8_yield_at)
				{
					if (P8_SLICE_DUE) { p8_yield_host = true; p8_flow = 6; suspend_stage = 0; break; }
					if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); break; }
				}
				p8_steps += 1;
				float idx = tmp.p8_s2n + 1;
				float vt = P8_NIL, vn = 0; entity ve = NULL;
				if (idx >= 1 && idx < 32 && (idx & 31) == idx)
				{
					if (idx < t.p8_i1)
					{
						p8_slot_read(t, 32 + idx);
						vt = p8_t;
						if (vt) { vn = p8_n; ve = p8_e; }
					}
				}
				else if (idx >= 32 && idx < 16384 && (idx & 16383) == idx)
				{
					float off = idx - 32;
					float pg = (off / 64) & 255;
					if (pg != cached_pg) { cached_pg = pg; cached_ch = p8_arr_chunk_get(t, off); }
					if (cached_ch)
					{
						p8_slot_read(cached_ch, off & 63);
						vt = p8_t;
						if (vt) { vn = p8_n; ve = p8_e; }
					}
				}
				else
				{
					p8_rawget(t, P8_NUM, idx, NULL);
					if (p8_t) { vt = p8_t; vn = p8_n; ve = p8_e; }
				}
				if (!vt) break;
				tmp.p8_s2t = P8_NUM; tmp.p8_s2n = idx; tmp.p8_s2e = NULL;
				if (s0_simple) { fr.(f0t) = P8_NUM; fr.(f0n) = idx; fr.(f0e) = NULL; }
				else p8_declare(fr, gs0, P8_NUM, idx, NULL);
				if (gs1)
				{
					if (s1_simple) { fr.(f1t) = vt; fr.(f1n) = vn; fr.(f1e) = ve; }
					else p8_declare(fr, gs1, vt, vn, ve);
				}
				p8_execblock_from(body, body, fr);
				if (p8_flow)
				{
					if (p8_flow == 1) { p8_flow = 0; break; }
					suspend_stage = 0; break;
				}
				if (!cached_ch) cached_pg = -1;
			}
		}
		p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
		if (p8_flow == 6) { p8_co_push(6, fr, n, tmp, NULL, 0, suspend_stage, 0, 0); return; }
		p8_release(tmp); return;
	}
	if (!from_iter && tmp.p8_s0t == P8_BUI && tmp.p8_s0n == 63 && tmp.p8_s1t == P8_TAB && n.p8_a && (!n.p8_a.p8_nx || !n.p8_a.p8_nx.p8_nx)) // B_NEXT(63)
	{
		entity t = p8_tab_ro(tmp.p8_s1n, tmp.p8_s1e);
		if (t)
		{
			entity gs0 = n.p8_a, gs1 = gs0.p8_nx, body = n.p8_d;
			float s0_simple = !gs0.p8_x, s1_simple = (gs1 && !gs1.p8_x);
			.float f0t = gs0.p8_ft, f0n = gs0.p8_fn; .entity f0e = gs0.p8_fe;
			.float f1t = ((gs1) ? gs1.p8_ft : gs0.p8_ft), f1n = ((gs1) ? gs1.p8_fn : gs0.p8_fn);
			.entity f1e = ((gs1) ? gs1.p8_fe : gs0.p8_fe);
			float phase = 0, idx = 0, cached_pg = -1;
			entity cur_en = NULL, cached_ch = NULL;
			if (tmp.p8_s2t != P8_NIL)
			{
				float s2t = tmp.p8_s2t, s2n = tmp.p8_s2n; entity s2e = tmp.p8_s2e;
				if (s2t == P8_NUM && s2n >= 0 && s2n < 32 && s2n == floor(s2n))
				{
					if (s2n < t.p8_i1) { phase = 0; idx = s2n + 1; }
					else phase = 4;
				}
				else if (s2t == P8_NUM && s2n >= 32 && s2n < 16384 && s2n == floor(s2n))
				{
					float off0 = s2n - 32;
					if (off0 < t.p8_amax * 64) { phase = 1; idx = off0 + 1; }
					else phase = 4;
				}
				else
				{
					float ii = p8_ifind(t, s2t, s2n, s2e);
					if (ii >= 0) { phase = 2; idx = ii + 1; }
					else
					{
						cur_en = p8_find(t, s2t, s2n, s2e);
						if (cur_en) { phase = 3; cur_en = cur_en.p8_lnx; }
						else phase = 4;
					}
				}
			}
			while (phase < 4)
			{
				if (p8_steps >= p8_yield_at)
				{
					if (P8_SLICE_DUE) { p8_yield_host = true; p8_flow = 6; suspend_stage = 0; break; }
					if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); break; }
				}
				p8_steps += 1;
				float kt = P8_NIL, kn = 0, vt = P8_NIL, vn = 0;
				entity ke = NULL, ve = NULL, yielded_en = NULL;
				if (phase == 0)
				{
					float ac = t.p8_i1;
					while (idx < ac)
					{
						p8_slot_read(t, 32 + idx);
						if (p8_t) { kt = P8_NUM; kn = idx; vt = p8_t; vn = p8_n; ve = p8_e; idx += 1; break; }
						idx += 1;
					}
					if (!vt) { phase = 1; idx = 0; }
				}
				if (!vt && phase == 1)
				{
					if (t.p8_arr && t.p8_amax > 0)
					{
						float alim = t.p8_amax * 64;
						while (idx < alim)
						{
							float pg = (idx / 64) & 255;
							if (pg != cached_pg) { cached_pg = pg; cached_ch = p8_arr_chunk_get(t, pg * 64); }
							if (!cached_ch) { idx = (pg + 1) * 64; continue; }
							p8_slot_read(cached_ch, idx & 63);
							if (p8_t) { kt = P8_NUM; kn = 32 + idx; vt = p8_t; vn = p8_n; ve = p8_e; idx += 1; break; }
							idx += 1;
						}
					}
					if (!vt) { phase = 2; idx = 0; }
				}
				if (!vt && phase == 2)
				{
					float ic = t.p8_i0;
					while (idx < ic)
					{
						p8_slot_read(t, 16 + idx);
						if (p8_t)
						{
							vt = p8_t; vn = p8_n; ve = p8_e;
							p8_slot_read(t, idx);
							kt = p8_t; kn = p8_n; ke = p8_e;
							idx += 1; break;
						}
						idx += 1;
					}
					if (!vt) { phase = 3; cur_en = t.p8_first; }
				}
				if (!vt && phase == 3)
				{
					while (cur_en && !cur_en.p8_vt) cur_en = cur_en.p8_lnx;
					if (cur_en)
					{
						kt = cur_en.p8_kt; kn = cur_en.p8_kn; ke = cur_en.p8_ke;
						vt = cur_en.p8_vt; vn = cur_en.p8_vn; ve = cur_en.p8_ve;
						yielded_en = cur_en;
					}
					else phase = 4;
				}
				if (!vt) break;
				tmp.p8_s2t = kt; tmp.p8_s2n = kn; tmp.p8_s2e = ke;
				if (s0_simple) { fr.(f0t) = kt; fr.(f0n) = kn; fr.(f0e) = ke; }
				else p8_declare(fr, gs0, kt, kn, ke);
				if (gs1)
				{
					if (s1_simple) { fr.(f1t) = vt; fr.(f1n) = vn; fr.(f1e) = ve; }
					else p8_declare(fr, gs1, vt, vn, ve);
				}
				p8_execblock_from(body, body, fr);
				if (p8_flow)
				{
					if (p8_flow == 1) { p8_flow = 0; break; }
					suspend_stage = 0; break;
				}
				if (yielded_en) cur_en = yielded_en.p8_lnx;
				if (!cached_ch) cached_pg = -1;
			}
		}
		p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
		if (p8_flow == 6) { p8_co_push(6, fr, n, tmp, NULL, 0, suspend_stage, 0, 0); return; }
		p8_release(tmp); return;
	}
	for (;;)
	{
		if (!from_iter)
		{
			if (P8_SLICE_DUE) { p8_yield_host = true; p8_flow = 6; suspend_stage = 0; break; }
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); break; }
			entity args = p8_frame();
			args.p8_s0t = tmp.p8_s1t; args.p8_s0n = tmp.p8_s1n; args.p8_s0e = tmp.p8_s1e;
			args.p8_s1t = tmp.p8_s2t; args.p8_s1n = tmp.p8_s2n; args.p8_s1e = tmp.p8_s2e;
			p8_call(tmp.p8_s0t, tmp.p8_s0n, tmp.p8_s0e, args, 2);
			if (p8_flow) { suspend_stage = 1; break; }
		}
		from_iter = false;
		if (p8_rc == 0 || p8_t == P8_NIL) break;
		if (p8_ex) p8_box_num();
		tmp.p8_s2t = p8_t; tmp.p8_s2n = p8_n; tmp.p8_s2e = p8_e;
		float rc = p8_rc, gk = 0;
		for (entity gs = n.p8_a; gs; gs = gs.p8_nx)
		{
			if (gk == 0) p8_declare(fr, gs, tmp.p8_s2t, tmp.p8_s2n, tmp.p8_s2e);
			else if (gk < rc) { p8_getslot(p8_rf, gk); p8_declare(fr, gs, p8_t, p8_n, p8_e); }
			else p8_declare(fr, gs, P8_NIL, 0, NULL);
			gk += 1;
		}
		p8_execblock(n.p8_d, fr);
		if (p8_flow)
		{
			if (p8_flow == 1) { p8_flow = 0; break; }
			suspend_stage = 0; break;
		}
	}
	p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
	if (p8_flow == 6) { p8_co_push(6, fr, n, tmp, NULL, 0, suspend_stage, 0, 0); return; }
	p8_release(tmp);
}

void p8_exec_if_chain(entity cur_if, entity fr)
{
	for (;;)
	{
		entity ic = cur_if.p8_a;
		float cond_ok = -1, fop = cur_if.p8_i1;
		if (fop == 8)
		{
			float it0 = fr.(cur_if.p8_ft);
			cond_ok = !(it0 == P8_NIL || (it0 == P8_BOOL && fr.(cur_if.p8_fn) == 0));
			if (cur_if.p8_i0) cond_ok = !cond_ok;
		}
		else if (fop == 6)
		{
			float t0 = fr.(cur_if.p8_ft), t1 = fr.(cur_if.p8_ft2), cop = cur_if.p8_i0;
			if (t0 == P8_NUM && t1 == P8_NUM && !fr.(cur_if.p8_fe) && !fr.(cur_if.p8_fe2))
			{
				float a = fr.(cur_if.p8_fn), b = fr.(cur_if.p8_fn2);
				if (cop == 9) cond_ok = (a == b);
				else if (cop == 10) cond_ok = (a != b);
				else if (cop == 11) cond_ok = (a < b);
				else if (cop == 12) cond_ok = (a <= b);
				else if (cop == 13) cond_ok = (a > b);
				else cond_ok = (a >= b);
			}
			else if (cop == 10 && t0 != t1) cond_ok = 1;
			else if (cop == 9 && t0 != t1) cond_ok = 0;
		}
		else if (fop == 7)
		{
			float t0 = fr.(cur_if.p8_ft), cop = cur_if.p8_i0;
			if (t0 == P8_NUM && !fr.(cur_if.p8_fe))
			{
				float a = fr.(cur_if.p8_fn), b = cur_if.p8_i2;
				if (cop == 9) cond_ok = (a == b);
				else if (cop == 10) cond_ok = (a != b);
				else if (cop == 11) cond_ok = (a < b);
				else if (cop == 12) cond_ok = (a <= b);
				else if (cop == 13) cond_ok = (a > b);
				else cond_ok = (a >= b);
			}
			else if (cop == 10 && t0 != P8_NUM) cond_ok = 1;
			else if (cop == 9 && t0 != P8_NUM) cond_ok = 0;
		}
		if (cond_ok < 0)
		{
			p8_eval(ic);
			if (p8_flow == 6) { p8_co_push(P8_CO_STMT, fr, cur_if, NULL, NULL, 0, 1, 0, 0); return; }
			if (p8_flow) return;
			cond_ok = !(p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0));
		}
		if (cond_ok) { p8_execblock_from(cur_if.p8_b, cur_if.p8_b, fr); return; }
		if (!cur_if.p8_x) return;
		entity ec = cur_if.p8_c;
		if (ec && ec.p8_op == O_IF && !ec.p8_nx) { cur_if = ec; continue; }
		p8_execblock_from(ec, ec, fr);
		return;
	}
}
void p8_exec_locals_fast(entity n, entity fr)
{
	entity ls = n.p8_a, le = n.p8_b;
	float lk0 = 0;
	while (le)
	{
		float leop = le.p8_op;
		if (leop == O_LOCAL && !le.p8_x) { fr.(ls.p8_ft) = fr.(le.p8_ft); fr.(ls.p8_fn) = fr.(le.p8_fn); fr.(ls.p8_fe) = fr.(le.p8_fe); }
		else if (leop == O_NUM) { fr.(ls.p8_ft) = P8_NUM; fr.(ls.p8_fn) = le.p8_num; fr.(ls.p8_fe) = le.p8_k; }
		else if (((leop == O_BIN && le.p8_i0 >= 4) || (leop == O_OR && le.p8_i0 == 1)) && p8_eval_fused(le, fr)) { fr.(ls.p8_ft) = p8_t; fr.(ls.p8_fn) = p8_n; fr.(ls.p8_fe) = p8_e; }
		else
		{
			p8_eval(le);
			if (p8_flow)
			{
				if (p8_flow == 6)
				{
					entity tmp = p8_frame(), cp = n.p8_a;
					for (float ci = 0; ci < lk0; ++ci)
					{
						p8_setslot(tmp, ci, fr.(cp.p8_ft), fr.(cp.p8_fn), fr.(cp.p8_fe));
						cp = cp.p8_nx;
					}
					tmp.p8_i1 = lk0;
					p8_co_push(P8_CO_LIST, fr, le, tmp, NULL, lk0, 0, 0, 0);
					p8_co_push(7, fr, n, tmp, NULL, 0, 1, 0, 0);
				}
				return;
			}
			if (p8_ex) p8_box_num();
			fr.(ls.p8_ft) = p8_t; fr.(ls.p8_fn) = p8_n; fr.(ls.p8_fe) = p8_e;
		}
		ls = ls.p8_nx; le = le.p8_nx; lk0 += 1;
	}
	while (ls) { fr.(ls.p8_ft) = P8_NIL; fr.(ls.p8_fn) = 0; fr.(ls.p8_fe) = NULL; ls = ls.p8_nx; }
}
void p8_exec_setindex1(entity n, entity fr)
{
	entity T = n.p8_a;
	entity ta = T.p8_a, tb = T.p8_b, nb = n.p8_b;
	float at, an, kt, kn; entity ae, ke;
	if (ta.p8_op == O_LOCAL && !ta.p8_x) { at = fr.(ta.p8_ft); an = fr.(ta.p8_fn); ae = fr.(ta.p8_fe); }
	else if (ta.p8_op == O_GLOBAL)
	{
		if (ta.p8_i0 == p8_g_ver) { entity ga = ta.p8_sl; if (ga.p8_vt) { at = ga.p8_vt; an = ga.p8_vn; ae = ga.p8_ve; } else { at = P8_NIL; an = 0; ae = NULL; } }
		else { p8_getglobal_node(ta); at = p8_t; an = p8_n; ae = p8_e; }
	}
	else if (ta.p8_op == O_UPVAL) { entity cc = p8_upvalue_cell(fr.p8_cl, ta); at = cc.p8_vt; an = cc.p8_vn; ae = cc.p8_ve; }
	else { p8_eval(ta); if (p8_flow) { if (p8_flow == 6) p8_co_push(8, fr, n, NULL, NULL, 0, 1, 1, 0); return; } if (p8_ex) p8_box_num(); at = p8_t; an = p8_n; ae = p8_e; }
	if (tb.p8_op == O_STR) { kt = P8_STR; kn = 0; ke = tb.p8_k; }
	else if (tb.p8_op == O_LOCAL && !tb.p8_x) { kt = fr.(tb.p8_ft); kn = fr.(tb.p8_fn); ke = fr.(tb.p8_fe); }
	else if (tb.p8_op == O_NUM) { kt = P8_NUM; kn = tb.p8_num; ke = tb.p8_k; }
	else { p8_eval(tb); if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(8, fr, n, NULL, NULL, 0, 1, 2, 0); p8_co_save(cn, 0, at, an, ae); } return; } if (p8_ex) p8_box_num(); kt = p8_t; kn = p8_n; ke = p8_e; }
	if (nb.p8_op == O_LOCAL && !nb.p8_x) { p8_t = fr.(nb.p8_ft); p8_n = fr.(nb.p8_fn); p8_e = fr.(nb.p8_fe); p8_ex = 0; }
	else if (nb.p8_op == O_NUM) { p8_t = P8_NUM; p8_n = nb.p8_num; p8_e = nb.p8_k; p8_ex = 0; }
	else { p8_eval(nb); if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(8, fr, n, NULL, NULL, 0, 1, 3, 0); p8_co_save(cn, 0, at, an, ae); p8_co_save(cn, 1, kt, kn, ke); } return; } if (p8_ex) p8_box_num(); }
	if (at == P8_TAB)
	{
		entity ate = ((ae) ? ae : p8_tab_ro(an, NULL));
		if (!ate)
		{
			if (p8_t == P8_NIL) { if (kt == P8_NIL) p8_err("table index is nil"); return; }
			ate = p8_tab_rw(an, ae);
			p8_rawset(ate, kt, kn, ke, p8_t, p8_n, p8_e); return;
		}
		if (!ate.p8_meta)
		{
			if (kt == P8_STR && !ke.p8_sbuf && p8_t != P8_NIL)
			{
				float ci = T.p8_i0;
				if (ci > 0 && ci <= ate.p8_i0)
				{
					entity ck = ate.(T.p8_ke_f);
					if (ck && ck.p8_kind == 2 && (ck == ke || (!ck.p8_sbuf && ck.p8_str == ke.p8_str)))
					{
						ate.(T.p8_ft) = p8_t; ate.(T.p8_fn) = p8_n; ate.(T.p8_fe) = p8_e; return;
					}
				}
				p8_rawset(ate, kt, kn, ke, p8_t, p8_n, p8_e);
				if (ci >= 0 && p8_last_islot >= 0 && ci != p8_last_islot + 1)
				{
					if (ci > 0 && (T.p8_x += 1) > 4) T.p8_i0 = -1;
					else
					{
						T.p8_i0 = p8_last_islot + 1;
						p8_slotf(p8_last_islot); T.p8_ke_f = p8_gfe;
						p8_slotf(16 + p8_last_islot); T.p8_ft = p8_gft; T.p8_fn = p8_gfn; T.p8_fe = p8_gfe;
					}
				}
				return;
			}
			p8_rawset(ate, kt, kn, ke, p8_t, p8_n, p8_e); return;
		}
	}
	p8_setindex(at, an, ae, kt, kn, ke, p8_t, p8_n, p8_e);
}
void p8_exec_assign2(entity n, entity fr)
{
	entity T0 = n.p8_a, T1 = T0.p8_nx, R0 = n.p8_b, R1 = R0.p8_nx, tmp;
	float o0t = 0, o0n = 0, k0t = 0, k0n = 0, o1t = 0, o1n = 0, k1t = 0, k1n = 0;
	entity o0e = NULL, k0e = NULL, o1e = NULL, k1e = NULL;
	if (T0.p8_op == O_INDEX)
	{
		entity t0a = T0.p8_a, t0b = T0.p8_b;
		if (t0a.p8_op == O_LOCAL && !t0a.p8_x) { o0t = fr.(t0a.p8_ft); o0n = fr.(t0a.p8_fn); o0e = fr.(t0a.p8_fe); }
		else { p8_eval(t0a); if (p8_flow) { if (p8_flow == 6) { entity tg0 = p8_frame(); tg0.p8_i1 = 0; entity cn = p8_co_push(8, fr, n, NULL, tg0, 0, 2, 0, 0); if (cn) cn.p8_st = T0; } return; } if (p8_ex) p8_box_num(); o0t = p8_t; o0n = p8_n; o0e = p8_e; }
		if (t0b.p8_op == O_LOCAL && !t0b.p8_x) { k0t = fr.(t0b.p8_ft); k0n = fr.(t0b.p8_fn); k0e = fr.(t0b.p8_fe); }
		else { p8_eval(t0b); if (p8_flow) { if (p8_flow == 6) { entity tg0 = p8_frame(); tg0.p8_s0t = o0t; tg0.p8_s0n = o0n; tg0.p8_s0e = o0e; tg0.p8_i1 = 1; entity cn = p8_co_push(8, fr, n, NULL, tg0, 0, 2, 1, 0); if (cn) cn.p8_st = T0; } return; } if (p8_ex) p8_box_num(); k0t = p8_t; k0n = p8_n; k0e = p8_e; }
	}
	if (T1.p8_op == O_INDEX)
	{
		entity t1a = T1.p8_a, t1b = T1.p8_b;
		if (t1a.p8_op == O_LOCAL && !t1a.p8_x) { o1t = fr.(t1a.p8_ft); o1n = fr.(t1a.p8_fn); o1e = fr.(t1a.p8_fe); }
		else { p8_eval(t1a); if (p8_flow) { if (p8_flow == 6) { entity tg0 = p8_frame(); tg0.p8_s0t = o0t; tg0.p8_s0n = o0n; tg0.p8_s0e = o0e; tg0.p8_s1t = k0t; tg0.p8_s1n = k0n; tg0.p8_s1e = k0e; tg0.p8_i1 = 2; entity cn = p8_co_push(8, fr, n, NULL, tg0, 1, 2, 0, 0); if (cn) cn.p8_st = T1; } return; } if (p8_ex) p8_box_num(); o1t = p8_t; o1n = p8_n; o1e = p8_e; }
		if (t1b.p8_op == O_LOCAL && !t1b.p8_x) { k1t = fr.(t1b.p8_ft); k1n = fr.(t1b.p8_fn); k1e = fr.(t1b.p8_fe); }
		else { p8_eval(t1b); if (p8_flow) { if (p8_flow == 6) { entity tg0 = p8_frame(); tg0.p8_s0t = o0t; tg0.p8_s0n = o0n; tg0.p8_s0e = o0e; tg0.p8_s1t = k0t; tg0.p8_s1n = k0n; tg0.p8_s1e = k0e; tg0.p8_s2t = o1t; tg0.p8_s2n = o1n; tg0.p8_s2e = o1e; tg0.p8_i1 = 3; entity cn = p8_co_push(8, fr, n, NULL, tg0, 1, 2, 1, 0); if (cn) cn.p8_st = T1; } return; } if (p8_ex) p8_box_num(); k1t = p8_t; k1n = p8_n; k1e = p8_e; }
	}
	float v0t, v0n, v1t, v1n; entity v0e, v1e;
	if (R0.p8_op == O_LOCAL && !R0.p8_x) { v0t = fr.(R0.p8_ft); v0n = fr.(R0.p8_fn); v0e = fr.(R0.p8_fe); }
	else { p8_eval(R0); if (p8_flow) { if (p8_flow == 6) { entity tg0 = p8_frame(); tg0.p8_s0t = o0t; tg0.p8_s0n = o0n; tg0.p8_s0e = o0e; tg0.p8_s1t = k0t; tg0.p8_s1n = k0n; tg0.p8_s1e = k0e; tg0.p8_s2t = o1t; tg0.p8_s2n = o1n; tg0.p8_s2e = o1e; tg0.p8_s3t = k1t; tg0.p8_s3n = k1n; tg0.p8_s3e = k1e; tg0.p8_i1 = 4; tmp = p8_frame(); tmp.p8_i1 = 0; p8_co_push(P8_CO_LIST, fr, R0, tmp, NULL, 0, 0, 0, 0); p8_co_push(8, fr, n, tmp, tg0, 0, 3, 0, 0); } return; } if (p8_ex) p8_box_num(); v0t = p8_t; v0n = p8_n; v0e = p8_e; }
	if (R1.p8_op == O_LOCAL && !R1.p8_x) { v1t = fr.(R1.p8_ft); v1n = fr.(R1.p8_fn); v1e = fr.(R1.p8_fe); }
	else { p8_eval(R1); if (p8_flow) { if (p8_flow == 6) { entity tg0 = p8_frame(); tg0.p8_s0t = o0t; tg0.p8_s0n = o0n; tg0.p8_s0e = o0e; tg0.p8_s1t = k0t; tg0.p8_s1n = k0n; tg0.p8_s1e = k0e; tg0.p8_s2t = o1t; tg0.p8_s2n = o1n; tg0.p8_s2e = o1e; tg0.p8_s3t = k1t; tg0.p8_s3n = k1n; tg0.p8_s3e = k1e; tg0.p8_i1 = 4; tmp = p8_frame(); tmp.p8_s0t = v0t; tmp.p8_s0n = v0n; tmp.p8_s0e = v0e; tmp.p8_i1 = 1; p8_co_push(P8_CO_LIST, fr, R1, tmp, NULL, 1, 0, 0, 0); p8_co_push(8, fr, n, tmp, tg0, 0, 3, 0, 0); } return; } if (p8_ex) p8_box_num(); v1t = p8_t; v1n = p8_n; v1e = p8_e; }
	if (T1.p8_op == O_LOCAL && !T1.p8_x) { fr.(T1.p8_ft) = v1t; fr.(T1.p8_fn) = v1n; fr.(T1.p8_fe) = v1e; }
	else if (T1.p8_op == O_INDEX) { entity o1te = ((o1t == P8_TAB) ? p8_tab_ro(o1n, o1e) : NULL); if (o1t == P8_TAB && o1te && !o1te.p8_meta) p8_rawset(o1te, k1t, k1n, k1e, v1t, v1n, v1e); else p8_setindex(o1t, o1n, o1e, k1t, k1n, k1e, v1t, v1n, v1e); }
	else p8_assignto(T1, v1t, v1n, v1e, fr);
	if (p8_flow)
	{
		if (p8_flow == 6)
		{
			entity tg0 = p8_frame(); tg0.p8_s0t = o0t; tg0.p8_s0n = o0n; tg0.p8_s0e = o0e; tg0.p8_s1t = k0t; tg0.p8_s1n = k0n; tg0.p8_s1e = k0e; tg0.p8_s2t = o1t; tg0.p8_s2n = o1n; tg0.p8_s2e = o1e; tg0.p8_s3t = k1t; tg0.p8_s3n = k1n; tg0.p8_s3e = k1e; tg0.p8_i1 = 4;
			tmp = p8_frame(); tmp.p8_s0t = v0t; tmp.p8_s0n = v0n; tmp.p8_s0e = v0e; tmp.p8_s1t = v1t; tmp.p8_s1n = v1n; tmp.p8_s1e = v1e; tmp.p8_i1 = 2;
			p8_co_push(8, fr, n, tmp, tg0, 0, 4, 2, 0);
		}
		return;
	}
	if (T0.p8_op == O_LOCAL && !T0.p8_x) { fr.(T0.p8_ft) = v0t; fr.(T0.p8_fn) = v0n; fr.(T0.p8_fe) = v0e; }
	else if (T0.p8_op == O_INDEX) { entity o0te = ((o0t == P8_TAB) ? p8_tab_ro(o0n, o0e) : NULL); if (o0t == P8_TAB && o0te && !o0te.p8_meta) p8_rawset(o0te, k0t, k0n, k0e, v0t, v0n, v0e); else p8_setindex(o0t, o0n, o0e, k0t, k0n, k0e, v0t, v0n, v0e); }
	else p8_assignto(T0, v0t, v0n, v0e, fr);
}
void p8_exec_opset_idx(entity n, entity fr)
{
	entity T2 = n.p8_a, ia = T2.p8_a, ib = T2.p8_b, ir = n.p8_b;
	float at, an, kt, kn; entity ae, ke;
	if (ia.p8_op == O_LOCAL && !ia.p8_x) { at = fr.(ia.p8_ft); an = fr.(ia.p8_fn); ae = fr.(ia.p8_fe); }
	else if (ia.p8_op == O_GLOBAL)
	{
		if (ia.p8_i0 == p8_g_ver) { entity ga = ia.p8_sl; if (ga.p8_vt) { at = ga.p8_vt; an = ga.p8_vn; ae = ga.p8_ve; } else { at = P8_NIL; an = 0; ae = NULL; } }
		else { p8_getglobal_node(ia); at = p8_t; an = p8_n; ae = p8_e; }
	}
	else { p8_eval(ia); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 10, 0, 0); return; } if (p8_ex) p8_box_num(); at = p8_t; an = p8_n; ae = p8_e; }
	if (ib.p8_op == O_STR) { kt = P8_STR; kn = 0; ke = ib.p8_k; }
	else if (ib.p8_op == O_LOCAL && !ib.p8_x) { kt = fr.(ib.p8_ft); kn = fr.(ib.p8_fn); ke = fr.(ib.p8_fe); }
	else { p8_eval(ib); if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 11, 0, 0); p8_co_save(cn, 0, at, an, ae); } return; } if (p8_ex) p8_box_num(); kt = p8_t; kn = p8_n; ke = p8_e; }
	p8_ex = 0;
	entity ate2 = ((at == P8_TAB) ? ((ae) ? ae : p8_tab_ro(an, NULL)) : NULL);
	float ic_hit = 0;
	if (at == P8_TAB && !ate2) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
	else if (at == P8_TAB && !ate2.p8_meta)
	{
		if (kt == P8_STR && !ke.p8_sbuf)
		{
			float ci2 = T2.p8_i0;
			if (ci2 > 0 && ci2 <= ate2.p8_i0)
			{
				entity ck2 = ate2.(T2.p8_ke_f);
				if (ck2 && ck2.p8_kind == 2 && (ck2 == ke || (!ck2.p8_sbuf && ck2.p8_str == ke.p8_str)))
				{
					float cvt2 = ate2.(T2.p8_ft);
					if (cvt2) { p8_t = cvt2; p8_n = ate2.(T2.p8_fn); p8_e = ate2.(T2.p8_fe); } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
					ic_hit = 1;
				}
			}
			if (!ic_hit)
			{
				p8_rawget(ate2, kt, kn, ke);
				if (p8_last_islot >= 0 && ci2 >= 0 && ci2 != p8_last_islot + 1)
				{
					if (ci2 > 0 && (T2.p8_x += 1) > 4) T2.p8_i0 = -1;
					else
					{
						T2.p8_i0 = p8_last_islot + 1;
						p8_slotf(p8_last_islot); T2.p8_ke_f = p8_gfe;
						p8_slotf(16 + p8_last_islot); T2.p8_ft = p8_gft; T2.p8_fn = p8_gfn; T2.p8_fe = p8_gfe;
						ic_hit = 1;
					}
				}
			}
		}
		else p8_rawget(ate2, kt, kn, ke);
	}
	else
	{
		p8_index(at, an, ae, kt, kn, ke);
		if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 12, 0, 0); p8_co_save(cn, 0, at, an, ae); p8_co_save(cn, 1, kt, kn, ke); } return; }
	}
	if (p8_ex) p8_box_num();
	float ot = p8_t, on = p8_n; entity oe = p8_e;
	if (ir.p8_op == O_NUM) { p8_t = P8_NUM; p8_n = ir.p8_num; p8_e = ir.p8_k; p8_ex = 0; }
	else if (ir.p8_op == O_LOCAL && !ir.p8_x) { p8_t = fr.(ir.p8_ft); p8_n = fr.(ir.p8_fn); p8_e = fr.(ir.p8_fe); p8_ex = 0; }
	else
	{
		p8_eval(ir);
		if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 13, 0, 0); p8_co_save(cn, 0, at, an, ae); p8_co_save(cn, 1, kt, kn, ke); p8_co_save(cn, 2, ot, on, oe); } return; }
		if (p8_ex) p8_box_num();
	}
	if (ot == P8_NUM && !oe && p8_t == P8_NUM && !p8_e && (n.p8_num == 1 || n.p8_num == 2))
	{
		float r3 = on + ((n.p8_num == 1) ? p8_n : -p8_n);
		if (r3 > -256 && r3 < 256)
		{
			if (ic_hit && !ate2.p8_meta && T2.p8_i0 > 0 && T2.p8_i0 <= ate2.p8_i0)
			{
				entity ck3 = ate2.(T2.p8_ke_f);
				if (ck3 && ck3.p8_kind == 2 && (ck3 == ke || (!ck3.p8_sbuf && ck3.p8_str == ke.p8_str)))
				{
					ate2.(T2.p8_ft) = P8_NUM; ate2.(T2.p8_fn) = r3; ate2.(T2.p8_fe) = NULL; return;
				}
			}
			if (at == P8_TAB && ate2 && !ate2.p8_meta) { p8_rawset(ate2, kt, kn, ke, P8_NUM, r3, NULL); return; }
			p8_setindex(at, an, ae, kt, kn, ke, P8_NUM, r3, NULL); return;
		}
	}
	p8_binop(n.p8_num, ot, on, oe, p8_t, p8_n, p8_e);
	if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 14, 0, 0); p8_co_save(cn, 0, at, an, ae); p8_co_save(cn, 1, kt, kn, ke); } return; }
	if (p8_ex) p8_box_num();
	if (at == P8_TAB)
	{
		entity ate3 = ((ae) ? ae : p8_tab_ro(an, NULL));
		if (ate3 && !ate3.p8_meta)
		{
			if (ic_hit && p8_t != P8_NIL && T2.p8_i0 > 0 && T2.p8_i0 <= ate3.p8_i0)
			{
				entity ck4 = ate3.(T2.p8_ke_f);
				if (ck4 && ck4.p8_kind == 2 && (ck4 == ke || (!ck4.p8_sbuf && ck4.p8_str == ke.p8_str)))
				{
					ate3.(T2.p8_ft) = p8_t; ate3.(T2.p8_fn) = p8_n; ate3.(T2.p8_fe) = p8_e; return;
				}
			}
			p8_rawset(ate3, kt, kn, ke, p8_t, p8_n, p8_e); return;
		}
	}
	p8_setindex(at, an, ae, kt, kn, ke, p8_t, p8_n, p8_e);
}
void p8_exec_tailcall(entity cn0, entity fr)
{
	float tft, tfn, targc; entity tfe, targs;
	if (cn0.p8_op == O_CALL)
	{
		entity tna = cn0.p8_a;
		if (tna.p8_op == O_GLOBAL)
		{
			if (tna.p8_i0 == p8_g_ver) { entity tge = tna.p8_sl; if (tge.p8_vt) { tft = tge.p8_vt; tfn = tge.p8_vn; tfe = tge.p8_ve; } else { tft = P8_NIL; tfn = 0; tfe = NULL; } }
			else { p8_getglobal_node(tna); tft = p8_t; tfn = p8_n; tfe = p8_e; }
		}
		else if (tna.p8_op == O_LOCAL && !tna.p8_x) { tft = fr.(tna.p8_ft); tfn = fr.(tna.p8_fn); tfe = fr.(tna.p8_fe); }
		else if (tna.p8_op == O_UPVAL) { entity tuc = p8_upvalue_cell(fr.p8_cl, tna); tft = tuc.p8_vt; tfn = tuc.p8_vn; tfe = tuc.p8_ve; }
		else
		{
			p8_eval(tna);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_CALLSITE, fr, cn0, NULL, NULL, 0, 1, 0, 1); return; }
			tft = p8_t; tfn = p8_n; tfe = p8_e;
		}
		targs = p8_frame(); targc = p8_evlist(cn0.p8_b, targs, 0);
		if (p8_flow)
		{
			if (p8_flow == 6) { entity tco = p8_co_push(P8_CO_CALLSITE, fr, cn0, targs, NULL, 0, 2, 0, 1); p8_co_save(tco, 0, tft, tfn, tfe); return; }
			p8_release(targs); return;
		}
	}
	else
	{
		p8_eval(cn0.p8_a);
		if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_CALLSITE, fr, cn0, NULL, NULL, 0, 3, 0, 1); return; }
		if (p8_ex) p8_box_num();
		float tot = p8_t, ton = p8_n; entity toe = p8_e;
		p8_index(tot, ton, toe, P8_STR, 0, cn0.p8_k);
		if (p8_flow)
		{
			if (p8_flow == 6) { entity tco = p8_co_push(P8_CO_CALLSITE, fr, cn0, NULL, NULL, 0, 4, 0, 1); p8_co_save(tco, 0, tot, ton, toe); }
			return;
		}
		tft = p8_t; tfn = p8_n; tfe = p8_e;
		targs = p8_frame(); targs.p8_s0t = tot; targs.p8_s0n = ton; targs.p8_s0e = toe; targs.p8_i1 = 1;
		targc = p8_evlist(cn0.p8_b, targs, 1);
		if (p8_flow)
		{
			if (p8_flow == 6) { entity tco = p8_co_push(P8_CO_CALLSITE, fr, cn0, targs, NULL, 0, 2, 0, 1); p8_co_save(tco, 0, tft, tfn, tfe); return; }
			p8_release(targs); return;
		}
	}
	p8_tc_ft = tft; p8_tc_fn = tfn; p8_tc_fe = tfe;
	p8_tc_args = targs; p8_tc_argc = targc; p8_tc_node = cn0;
	p8_flow = 5;
}
void p8_exec_genfor_fast(entity n, entity fr)
{
	entity gb = n.p8_b;
	if (gb && !gb.p8_nx && gb.p8_op == O_CALL && gb.p8_a.p8_op == O_GLOBAL && gb.p8_b && !gb.p8_b.p8_nx && !gb.p8_b.p8_multi)
	{
		entity gfn = gb.p8_a;
		float gft, gfnid;
		if (gfn.p8_i0 == p8_g_ver) { entity gge = gfn.p8_sl; gft = gge.p8_vt; gfnid = gge.p8_vn; }
		else { p8_getglobal_node(gfn); gft = p8_t; gfnid = p8_n; }
		if (gft == P8_BUI && (gfnid == 64 || gfnid == 65 || gfnid == 60))
		{
			entity ga = gb.p8_b;
			float atg = -1, ang = 0; entity aeg = NULL;
			if (ga.p8_op == O_LOCAL && !ga.p8_x) { atg = fr.(ga.p8_ft); ang = fr.(ga.p8_fn); aeg = fr.(ga.p8_fe); }
			else if (ga.p8_op == O_GLOBAL)
			{
				if (ga.p8_i0 == p8_g_ver) { entity ga2 = ga.p8_sl; atg = ga2.p8_vt; ang = ga2.p8_vn; aeg = ga2.p8_ve; }
				else { p8_getglobal_node(ga); atg = p8_t; ang = p8_n; aeg = p8_e; }
			}
			else if (ga.p8_op == O_INDEX && ga.p8_a.p8_op == O_LOCAL && !ga.p8_a.p8_x && fr.(ga.p8_a.p8_ft) == P8_TAB && fr.(ga.p8_a.p8_fe))
			{
				entity iat = fr.(ga.p8_a.p8_fe), ik = ga.p8_b;
				if (ga.p8_i0 > 0 && ik.p8_op == O_STR && ga.p8_i0 <= iat.p8_i0 && iat.(ga.p8_ke_f) == ik.p8_k && iat.(ga.p8_ft))
				{
					atg = iat.(ga.p8_ft); ang = iat.(ga.p8_fn); aeg = iat.(ga.p8_fe);
				}
				else if (!iat.p8_meta && ik.p8_op == O_STR && !ik.p8_k.p8_sbuf)
				{
					p8_rawget(iat, P8_STR, 0, ik.p8_k);
					atg = p8_t; ang = p8_n; aeg = p8_e;
					if (p8_last_islot >= 0 && ga.p8_i0 == 0)
					{
						ga.p8_i0 = p8_last_islot + 1;
						p8_slotf(p8_last_islot); ga.p8_ke_f = p8_gfe;
						p8_slotf(16 + p8_last_islot); ga.p8_ft = p8_gft; ga.p8_fn = p8_gfn; ga.p8_fe = p8_gfe;
					}
				}
				else if (!iat.p8_meta && ik.p8_op == O_NUM && !ik.p8_k)
				{
					p8_rawget(iat, P8_NUM, ik.p8_num, NULL);
					atg = p8_t; ang = p8_n; aeg = p8_e;
				}
			}
			if (atg == P8_TAB)
			{
				entity t = p8_tab_ro(ang, aeg);
				if (gfnid == 64 && (!t || !t.p8_meta))
				{
					if (!t || (!t.p8_i1 && !t.p8_arr && !t.p8_i0 && !t.p8_first)) return;
					entity tmp0 = p8_frame();
					tmp0.p8_s0t = P8_BUI; tmp0.p8_s0n = 63; tmp0.p8_s0e = NULL;
					tmp0.p8_s1t = P8_TAB; tmp0.p8_s1n = ang; tmp0.p8_s1e = aeg;
					tmp0.p8_s2t = P8_NIL; tmp0.p8_s2n = 0; tmp0.p8_s2e = NULL;
					p8_genfor_run(n, fr, tmp0, false);
					return;
				}
				if (gfnid == 65 && (!t || !t.p8_meta))
				{
					if (!t) return;
					if (t.p8_i1 <= 1 || !t.p8_s33t) { p8_rawget(t, P8_NUM, 1, NULL); if (!p8_t) return; }
					entity tmp1 = p8_frame();
					tmp1.p8_s0t = P8_BUI; tmp1.p8_s0n = 66; tmp1.p8_s0e = NULL;
					tmp1.p8_s1t = P8_TAB; tmp1.p8_s1n = ang; tmp1.p8_s1e = aeg;
					tmp1.p8_s2t = P8_NUM; tmp1.p8_s2n = 0; tmp1.p8_s2e = NULL;
					p8_genfor_run(n, fr, tmp1, false);
					return;
				}
				if (gfnid == 60)
				{
					if (!t || !t.p8_len) return;
					entity ns = p8_alloc(8); ns.p8_i0 = 0; ns.p8_i1 = t.p8_len; ns.p8_st = t;
					entity tmp2 = p8_frame();
					tmp2.p8_s0t = P8_BUI; tmp2.p8_s0n = 61; tmp2.p8_s0e = ns;
					tmp2.p8_s1t = P8_NIL; tmp2.p8_s1n = 0; tmp2.p8_s1e = NULL;
					tmp2.p8_s2t = P8_NIL; tmp2.p8_s2n = 0; tmp2.p8_s2e = NULL;
					p8_genfor_run(n, fr, tmp2, false);
					return;
				}
			}
			else if (atg == P8_NIL) return;
		}
	}
	entity tmp = p8_frame();
	float cnt = p8_evlist(gb, tmp, 0);
	if (p8_flow)
	{
		if (p8_flow == 6) { p8_co_push(6, fr, n, tmp, NULL, 0, 2, 0, 0); return; }
		p8_release(tmp); return;
	}
	if (cnt < 1) { tmp.p8_s0t = P8_NIL; tmp.p8_s0n = 0; tmp.p8_s0e = NULL; }
	if (cnt < 2) { tmp.p8_s1t = P8_NIL; tmp.p8_s1n = 0; tmp.p8_s1e = NULL; }
	if (cnt < 3) { tmp.p8_s2t = P8_NIL; tmp.p8_s2n = 0; tmp.p8_s2e = NULL; }
	p8_genfor_run(n, fr, tmp, false);
}

void p8_exec(entity n, entity fr)
{
	float op = n.p8_op, at, an, cnt, k;
	entity ae, tmp, s;
	if (op == O_IF) { p8_exec_if_chain(n, fr); return; }
	if (op == O_CALLST) { p8_stmt_call = 1; p8_evmulti(n.p8_a); return; }
	if (op == O_ASSIGN)
	{
		if (n.p8_x == 1 && !n.p8_b.p8_nx && !n.p8_b.p8_multi)
		{
			if (n.p8_a.p8_op == O_INDEX) { p8_exec_setindex1(n, fr); return; }
			p8_eval(n.p8_b);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(8, fr, n, NULL, NULL, 0, 0, 0, 0); return; }
			if (p8_ex) p8_box_num();
			p8_assignto(n.p8_a, p8_t, p8_n, p8_e, fr); return;
		}
		if (n.p8_x == 2 && n.p8_b && n.p8_b.p8_nx && !n.p8_b.p8_nx.p8_nx && !n.p8_b.p8_nx.p8_multi)
		{
			p8_exec_assign2(n, fr); return;
		}
		p8_assign_run(n, fr, p8_frame(), NULL, 0, n.p8_a, 0, 0, false); return;
	}
	if (op == O_LOCALS)
	{
		if (n.p8_num == 1)   // local function: the slot first, so the function sees itself
		{
			entity sl = n.p8_a; p8_declare(fr, sl, P8_NIL, 0, NULL); p8_eval(n.p8_b);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(7, fr, n, NULL, NULL, 0, 2, 0, 0); return; }
			entity lf = ((sl.p8_x & 2) ? p8_fr_of(fr, sl.p8_num) : fr);
			if (sl.p8_x & 1) { entity cc = lf.(sl.p8_fe); cc.p8_vt = p8_t; cc.p8_vn = p8_n; cc.p8_ve = p8_e; }
			else { lf.(sl.p8_ft) = p8_t; lf.(sl.p8_fn) = p8_n; lf.(sl.p8_fe) = p8_e; }
			return;
		}
		if (!n.p8_a.p8_nx && !n.p8_b) { p8_declare(fr, n.p8_a, P8_NIL, 0, NULL); return; }
		if (!n.p8_a.p8_nx && !n.p8_b.p8_nx && !n.p8_b.p8_multi)
		{
			p8_eval(n.p8_b);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(7, fr, n, NULL, NULL, 0, 0, 0, 0); return; }
			if (p8_ex) p8_box_num();
			entity ls1s = n.p8_a;
			if (!ls1s.p8_x) { fr.(ls1s.p8_ft) = p8_t; fr.(ls1s.p8_fn) = p8_n; fr.(ls1s.p8_fe) = p8_e; }
			else p8_declare(fr, ls1s, p8_t, p8_n, p8_e);
			return;
		}
		if (n.p8_i0 == 1) { p8_exec_locals_fast(n, fr); return; }
		tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(7, fr, n, tmp, NULL, 0, 1, 0, 0); return; }
			p8_release(tmp); return;
		}
		k = 0;
		for (s = n.p8_a; s; s = s.p8_nx) { if (k < cnt) { p8_getslot(tmp, k); p8_declare(fr, s, p8_t, p8_n, p8_e); } else p8_declare(fr, s, P8_NIL, 0, NULL); k += 1; }
		p8_release(tmp); return;
	}
	if (op == O_OPSET)
	{
		entity T2 = n.p8_a;
		if ((n.p8_num == 1 || n.p8_num == 2) && T2.p8_op == O_GLOBAL && T2.p8_i0 == p8_g_ver)
		{
			entity g2 = T2.p8_sl;
			if (g2.p8_vt == P8_NUM && !g2.p8_ve)
			{
				entity rh2 = n.p8_b;
				if (rh2.p8_op == O_NUM && !rh2.p8_k)
				{
					float r2 = g2.p8_vn + ((n.p8_num == 1) ? rh2.p8_num : -rh2.p8_num);
					if (r2 > -256 && r2 < 256) { g2.p8_vn = r2; return; }
				}
			}
		}
		if (T2.p8_op == O_INDEX) { p8_exec_opset_idx(n, fr); return; }
		p8_eval(T2); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 7, 0, 0); return; } if (p8_ex) p8_box_num(); at = p8_t; an = p8_n; ae = p8_e;
		p8_eval(n.p8_b); if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 8, 0, 0); p8_co_save(cn, 0, at, an, ae); } return; } if (p8_ex) p8_box_num();
		p8_binop(n.p8_num, at, an, ae, p8_t, p8_n, p8_e); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 9, 0, 0); return; } if (p8_ex) p8_box_num();
		p8_assignto(T2, p8_t, p8_n, p8_e, fr); return;
	}
	if (op == O_RETURN)
	{
		if (!n.p8_a) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
		else if (!n.p8_a.p8_nx && (n.p8_a.p8_op == O_CALL || n.p8_a.p8_op == O_METHOD))
		{
			p8_exec_tailcall(n.p8_a, fr); return;
		}
		else if (!n.p8_a.p8_nx && !n.p8_a.p8_multi)
		{
			p8_eval(n.p8_a);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 2, 0, 0); return; }
			p8_rc = 1;
		}
		else
		{
			tmp = p8_frame(); cnt = p8_evlist(n.p8_a, tmp, 0);
			if (p8_flow)
			{
				if (p8_flow == 6) { p8_co_push(P8_CO_STMT, fr, n, tmp, NULL, 0, 3, 0, 0); return; }
				p8_release(tmp); return;
			}
			p8_result_frame(tmp, cnt);
		}
		p8_flow = 2; return;
	}
	if (op == O_NUMFOR)
	{
		entity nfa = n.p8_a, nfb = n.p8_b;
		vector from, to; float oka, okb;
		if (nfa.p8_op == O_LOCAL && !nfa.p8_x && fr.(nfa.p8_ft) == P8_NUM && !fr.(nfa.p8_fe))
		{
			float fval = fr.(nfa.p8_fn), fhi = ((fval >= 0 && fval < 32768) ? (fval & 32767) : floor(fval));
			from = vec3(fhi, (fval - fhi) * 65536, 0); oka = 1;
		}
		else if (nfa.p8_op == O_NUM && !nfa.p8_k)
		{
			float fval2 = nfa.p8_num, fhi2 = ((fval2 >= 0 && fval2 < 32768) ? (fval2 & 32767) : floor(fval2));
			from = vec3(fhi2, (fval2 - fhi2) * 65536, 0); oka = 1;
		}
		else { p8_eval(nfa); if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, 0, 4, 0, 0); return; } from = p8_numfor_value(); oka = (p8_t == P8_NUM); }
		if (nfb.p8_op == O_LOCAL && !nfb.p8_x && fr.(nfb.p8_ft) == P8_NUM && !fr.(nfb.p8_fe))
		{
			float tval = fr.(nfb.p8_fn), thi = ((tval >= 0 && tval < 32768) ? (tval & 32767) : floor(tval));
			to = vec3(thi, (tval - thi) * 65536, 0); okb = 1;
		}
		else if (nfb.p8_op == O_NUM && !nfb.p8_k)
		{
			float tval2 = nfb.p8_num, thi2 = ((tval2 >= 0 && tval2 < 32768) ? (tval2 & 32767) : floor(tval2));
			to = vec3(thi2, (tval2 - thi2) * 65536, 0); okb = 1;
		}
		else { p8_eval(nfb); if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, oka, 5, 0, 0); if (cn) { cn.p8_s0t = from.x; cn.p8_s0n = from.y; } } return; } to = p8_numfor_value(); okb = (p8_t == P8_NUM); }
		vector step = '1 0 0'; float okc = 1;
		if (n.p8_c) { p8_eval(n.p8_c); if (p8_flow) { if (p8_flow == 6) { entity cn = p8_co_push(P8_CO_STMT, fr, n, NULL, NULL, oka, 6, okb, 0); if (cn) { cn.p8_s0t = from.x; cn.p8_s0n = from.y; cn.p8_s1t = to.x; cn.p8_s1n = to.y; } } return; } step = p8_numfor_value(); okc = (p8_t == P8_NUM); }
		if (!oka || !okb || !okc) { p8_err("'for' values must be numbers"); return; }
		if (!step.x && !step.y) { p8_err("'for' step is zero"); return; }
		entity fsl = n.p8_sl;
		if (!fsl.p8_x && step.x == 1 && !step.y && !from.y && to.x < 32767)
		{
			.float sft = fsl.p8_ft, sfn = fsl.p8_fn;
			.entity sfe = fsl.p8_fe;
			entity body = n.p8_d;
			for (float i = from.x; i <= to.x; i += 1)
			{
				if (p8_steps >= p8_yield_at)
				{
					if (P8_SLICE_DUE)
					{
						p8_numfor_suspend(n, fr, vec3(i, 0, 0), to, step, 0);
						p8_yield_host = true; p8_flow = 6; return;
					}
					if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); return; }
				}
				p8_steps += 1;
				fr.(sft) = P8_NUM; fr.(sfn) = i; fr.(sfe) = NULL;
				p8_execblock_from(body, body, fr);
				if (p8_flow)
				{
					if (p8_flow == 6)
					{
						p8_numfor_suspend(n, fr, vec3(i + 1, 0, 0), to, step, (i >= to.x));
						return;
					}
					if (p8_flow == 1) { p8_flow = 0; break; }
					return;
				}
			}
			return;
		}
		p8_numfor_run(n, fr, from, to, step);
		return;
	}
	if (op == O_WHILE)
	{
		for (;;)
		{
			if (p8_steps >= p8_yield_at)
			{
				if (P8_SLICE_DUE)
				{
					p8_yield_host = true; p8_flow = 6;
					p8_co_push(4, fr, n, NULL, NULL, 0, 0, 0, 0);
					return;
				}
				if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); return; }
			}
			p8_steps += 1;
			p8_eval(n.p8_a);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(4, fr, n, NULL, NULL, 0, 1, 0, 0); return; }
			if (!p8_truthy(p8_t, p8_n)) break;
			p8_execblock_from(n.p8_b, n.p8_b, fr);
			if (p8_flow)
			{
				if (p8_flow == 6) { p8_co_push(4, fr, n, NULL, NULL, 0, 0, 0, 0); return; }
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
		}
		return;
	}
	if (op == O_GENFOR) { p8_exec_genfor_fast(n, fr); return; }
	if (op == O_DO) { p8_execblock_from(n.p8_a, n.p8_a, fr); return; }
	if (op == O_REPEAT)
	{
		for (;;)
		{
			if (p8_steps >= p8_yield_at)
			{
				if (P8_SLICE_DUE)
				{
					p8_yield_host = true; p8_flow = 6;
					p8_co_push(5, fr, n, NULL, NULL, 0, 0, 0, 0);
					return;
				}
				if (p8_steps >= P8_STEP_LIMIT) { p8_steps += 1; p8_err("the frame ran too long"); return; }
			}
			p8_steps += 1;
			p8_execblock_from(n.p8_a, n.p8_a, fr);
			if (p8_flow)
			{
				if (p8_flow == 6) { p8_co_push(5, fr, n, NULL, NULL, 0, 0, 0, 0); return; }
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
			p8_eval(n.p8_b);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(5, fr, n, NULL, NULL, 0, 1, 0, 0); return; }
			if (p8_truthy(p8_t, p8_n)) break;
		}
		return;
	}
	if (op == O_BREAK) { p8_flow = 1; return; }
	if (op == O_GOTO) { p8_flow = 3; p8_golab = n.p8_k; return; }
	if (op == O_LABEL) return;
	p8_err(strcat("statement ", ftos(op)));
}

void p8_co_resume_step(entity cn, entity fr)
{
	float op = cn.p8_op;
	if (op == 2) // CO_BLOCK
	{
		entity next_s = cn.p8_b, first = cn.p8_c;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (p8_flow != 3) return;
			entity at = first; while (at && !(at.p8_op == O_LABEL && at.p8_k == p8_golab)) at = at.p8_nx;
			if (!at) return;
			p8_flow = 0; next_s = at;
		}
		if (next_s) p8_execblock_from(next_s, first, fr);
		return;
	}
	if (op == 3) // CO_NUMFOR
	{
		entity nd = cn.p8_b;
		vector index = vec3(cn.p8_num, cn.p8_s0t, 0);
		vector limit = vec3(cn.p8_i0, cn.p8_s0n, 0);
		vector step = vec3(cn.p8_i1, cn.p8_s1t, 0);
		float done = cn.p8_x;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (p8_flow == 1) p8_flow = 0;
			return;
		}
		if (!done) p8_numfor_run(nd, fr, index, limit, step);
		return;
	}
	if (op == 4) // CO_WHILE
	{
		entity nd = cn.p8_b;
		float stage = cn.p8_i0;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (p8_flow == 1) p8_flow = 0;
			return;
		}
		if (stage == 1)
		{
			if (!p8_truthy(p8_t, p8_n)) return;
			p8_execblock(nd.p8_b, fr);
			if (p8_flow)
			{
				if (p8_flow == 6) { p8_co_push(4, fr, nd, NULL, NULL, 0, 0, 0, 0); return; }
				if (p8_flow == 1) p8_flow = 0;
				return;
			}
		}
		p8_exec(nd, fr);
		return;
	}
	if (op == 5) // CO_REPEAT
	{
		entity nd = cn.p8_b;
		float stage = cn.p8_i0;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (p8_flow == 1) p8_flow = 0;
			return;
		}
		if (stage == 1)
		{
			if (p8_truthy(p8_t, p8_n)) return;
		}
		else if (cn.p8_x)
		{
			p8_eval(nd.p8_b);
			if (p8_flow) { if (p8_flow == 6) p8_co_push(5, fr, nd, NULL, NULL, 0, 1, 0, 0); return; }
			if (p8_truthy(p8_t, p8_n)) return;
		}
		p8_exec(nd, fr);
		return;
	}
	if (op == 6) // CO_GENFOR
	{
		entity nd = cn.p8_b, tmp = cn.p8_c;
		float stage = cn.p8_i0;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			cn.p8_c = NULL; p8_release(tmp);
			if (p8_flow == 1) p8_flow = 0;
			return;
		}
		cn.p8_c = NULL;
		if (stage == 2)
		{
			float cnt = p8_list_cnt;
			if (cnt < 1) { tmp.p8_s0t = P8_NIL; tmp.p8_s0n = 0; tmp.p8_s0e = NULL; }
			if (cnt < 2) { tmp.p8_s1t = P8_NIL; tmp.p8_s1n = 0; tmp.p8_s1e = NULL; }
			if (cnt < 3) { tmp.p8_s2t = P8_NIL; tmp.p8_s2n = 0; tmp.p8_s2e = NULL; }
			p8_genfor_run(nd, fr, tmp, false);
			return;
		}
		p8_genfor_run(nd, fr, tmp, stage == 1);
		return;
	}
	if (op == 7) // CO_LOCALS
	{
		entity nd = cn.p8_b, tmp = cn.p8_c;
		float stage = cn.p8_i0;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (tmp) { cn.p8_c = NULL; p8_release(tmp); }
			return;
		}
		if (stage == 0)
		{
			if (p8_ex) p8_box_num();
			p8_declare(fr, nd.p8_a, p8_t, p8_n, p8_e);
			return;
		}
		if (stage == 2)
		{
			entity sl = nd.p8_a;
			entity lf = ((sl.p8_x & 2) ? p8_fr_of(fr, sl.p8_num) : fr);
			if (sl.p8_x & 1) { entity cc = lf.(sl.p8_fe); cc.p8_vt = p8_t; cc.p8_vn = p8_n; cc.p8_ve = p8_e; }
			else { lf.(sl.p8_ft) = p8_t; lf.(sl.p8_fn) = p8_n; lf.(sl.p8_fe) = p8_e; }
			return;
		}
		cn.p8_c = NULL;
		float cnt = p8_list_cnt, lk = 0;
		for (entity ls = nd.p8_a; ls; ls = ls.p8_nx)
		{
			if (lk < cnt) { p8_getslot(tmp, lk); p8_declare(fr, ls, p8_t, p8_n, p8_e); }
			else p8_declare(fr, ls, P8_NIL, 0, NULL);
			lk += 1;
		}
		p8_release(tmp);
		return;
	}
	if (op == 8) // CO_ASSIGN
	{
		entity nd = cn.p8_b, tmp = cn.p8_c, tg = cn.p8_d;
		float stage = cn.p8_i0, sub_stage = cn.p8_i1;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (tmp) { cn.p8_c = NULL; p8_release(tmp); }
			if (tg) { cn.p8_d = NULL; p8_release(tg); }
			return;
		}
		if (stage == 0)
		{
			if (p8_ex) p8_box_num();
			p8_assignto(nd.p8_a, p8_t, p8_n, p8_e, fr);
			return;
		}
		if (stage == 1)
		{
			entity T = nd.p8_a;
			float at2 = cn.p8_s0t, an2 = cn.p8_s0n; entity ae2 = cn.p8_s0e;
			float kt2 = cn.p8_s1t, kn2 = cn.p8_s1n; entity ke2 = cn.p8_s1e;
			if (sub_stage == 1)
			{
				if (p8_ex) p8_box_num();
				at2 = p8_t; an2 = p8_n; ae2 = p8_e;
				p8_eval(T.p8_b);
				if (p8_flow) { if (p8_flow == 6) { entity c2 = p8_co_push(8, fr, nd, NULL, NULL, 0, 1, 2, 0); p8_co_save(c2, 0, at2, an2, ae2); } return; }
				sub_stage = 2;
			}
			if (sub_stage == 2)
			{
				if (p8_ex) p8_box_num();
				kt2 = p8_t; kn2 = p8_n; ke2 = p8_e;
				p8_eval(nd.p8_b);
				if (p8_flow) { if (p8_flow == 6) { entity c2 = p8_co_push(8, fr, nd, NULL, NULL, 0, 1, 3, 0); p8_co_save(c2, 0, at2, an2, ae2); p8_co_save(c2, 1, kt2, kn2, ke2); } return; }
			}
			if (p8_ex) p8_box_num();
			p8_setindex(at2, an2, ae2, kt2, kn2, ke2, p8_t, p8_n, p8_e);
			return;
		}
		cn.p8_c = NULL; cn.p8_d = NULL;
		if (stage == 2) p8_assign_run(nd, fr, tg, NULL, sub_stage, cn.p8_st, cn.p8_num, 0, true);
		else if (stage == 3) p8_assign_run(nd, fr, tg, tmp, 2, NULL, 0, 0, true);
		else p8_assign_run(nd, fr, tg, tmp, 3, cn.p8_st, cn.p8_num, sub_stage, false);
		return;
	}
	if (op == P8_CO_LIST)
	{
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			return;
		}
		p8_evlist_from(cn.p8_b, cn.p8_c, cn.p8_num, true);
		return;
	}
	if (op == P8_CO_EVAL)
	{
		entity nd = cn.p8_b;
		float stage = cn.p8_i0, nop = nd.p8_op;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			return;
		}
		if (nop == O_BIN)
		{
			if (stage == 1)
			{
				if (p8_ex) p8_box_num();
				float at2 = p8_t, an2 = p8_n; entity ae2 = p8_e;
				p8_eval(nd.p8_b);
				if (p8_flow)
				{
					if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_EVAL, fr, nd, NULL, NULL, 0, 2, 0, 0); p8_co_save(c2, 0, at2, an2, ae2); }
					return;
				}
				if (p8_ex) p8_box_num();
				p8_binop(nd.p8_num, at2, an2, ae2, p8_t, p8_n, p8_e);
				return;
			}
			if (p8_ex) p8_box_num();
			p8_binop(nd.p8_num, cn.p8_s0t, cn.p8_s0n, cn.p8_s0e, p8_t, p8_n, p8_e);
			return;
		}
		if (nop == O_INDEX)
		{
			if (stage == 1)
			{
				if (p8_ex) p8_box_num();
				float at2 = p8_t, an2 = p8_n; entity ae2 = p8_e;
				p8_eval(nd.p8_b);
				if (p8_flow)
				{
					if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_EVAL, fr, nd, NULL, NULL, 0, 2, 0, 0); p8_co_save(c2, 0, at2, an2, ae2); }
					return;
				}
				if (p8_ex) p8_box_num();
				p8_index(at2, an2, ae2, p8_t, p8_n, p8_e);
				return;
			}
			if (p8_ex) p8_box_num();
			p8_index(cn.p8_s0t, cn.p8_s0n, cn.p8_s0e, p8_t, p8_n, p8_e);
			return;
		}
		if (nop == O_AND) { if (p8_truthy(p8_t, p8_n)) p8_eval(nd.p8_b); return; }
		if (nop == O_OR) { if (!p8_truthy(p8_t, p8_n)) p8_eval(nd.p8_b); return; }
		if (nop == O_UN)
		{
			if (nd.p8_num == 2) { p8_retb(!p8_truthy(p8_t, p8_n)); return; }
			p8_unop(nd.p8_num, p8_t, p8_n, p8_e); return;
		}
		return;
	}
	if (op == P8_CO_TABLE)
	{
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			return;
		}
		p8_table_run(cn.p8_s0e, cn.p8_b, cn.p8_num, cn.p8_i0, cn.p8_s1t, cn.p8_s1n, cn.p8_s1e, true);
		return;
	}
	if (op == P8_CO_CALLSITE)
	{
		entity nd = cn.p8_b, args = cn.p8_c;
		float stage = cn.p8_i0, tail = cn.p8_x;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (args) { cn.p8_c = NULL; p8_release(args); }
			return;
		}
		if (stage == 1)
		{
			float ft = p8_t, fn = p8_n; entity fe = p8_e;
			args = p8_frame(); float argc = p8_evlist(nd.p8_b, args, 0);
			if (p8_flow)
			{
				if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_CALLSITE, fr, nd, args, NULL, 0, 2, 0, tail); p8_co_save(c2, 0, ft, fn, fe); return; }
				p8_release(args); return;
			}
			if (tail) { p8_tc_ft = ft; p8_tc_fn = fn; p8_tc_fe = fe; p8_tc_args = args; p8_tc_argc = argc; p8_tc_node = nd; p8_flow = 5; return; }
			p8_finish_call(nd, ft, fn, fe, args, argc);
			return;
		}
		if (stage == 2)
		{
			cn.p8_c = NULL;
			if (tail) { p8_tc_ft = cn.p8_s0t; p8_tc_fn = cn.p8_s0n; p8_tc_fe = cn.p8_s0e; p8_tc_args = args; p8_tc_argc = p8_list_cnt; p8_tc_node = nd; p8_flow = 5; return; }
			p8_finish_call(nd, cn.p8_s0t, cn.p8_s0n, cn.p8_s0e, args, p8_list_cnt);
			return;
		}
		if (stage == 3)
		{
			if (p8_ex) p8_box_num();
			float ot = p8_t, on = p8_n; entity oe = p8_e;
			p8_index(ot, on, oe, P8_STR, 0, nd.p8_k);
			if (p8_flow)
			{
				if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_CALLSITE, fr, nd, NULL, NULL, 0, 4, 0, tail); p8_co_save(c2, 0, ot, on, oe); }
				return;
			}
			float ft = p8_t, fn = p8_n; entity fe = p8_e;
			args = p8_frame(); args.p8_s0t = ot; args.p8_s0n = on; args.p8_s0e = oe; args.p8_i1 = 1;
			float argc = p8_evlist(nd.p8_b, args, 1);
			if (p8_flow)
			{
				if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_CALLSITE, fr, nd, args, NULL, 0, 2, 0, tail); p8_co_save(c2, 0, ft, fn, fe); return; }
				p8_release(args); return;
			}
			if (tail) { p8_tc_ft = ft; p8_tc_fn = fn; p8_tc_fe = fe; p8_tc_args = args; p8_tc_argc = argc; p8_tc_node = nd; p8_flow = 5; return; }
			p8_finish_call(nd, ft, fn, fe, args, argc);
			return;
		}
		// stage 4: method __index finished
		float ot2 = cn.p8_s0t, on2 = cn.p8_s0n; entity oe2 = cn.p8_s0e;
		float ft2 = p8_t, fn2 = p8_n; entity fe2 = p8_e;
		args = p8_frame(); args.p8_s0t = ot2; args.p8_s0n = on2; args.p8_s0e = oe2; args.p8_i1 = 1;
		float argc2 = p8_evlist(nd.p8_b, args, 1);
		if (p8_flow)
		{
			if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_CALLSITE, fr, nd, args, NULL, 0, 2, 0, tail); p8_co_save(c2, 0, ft2, fn2, fe2); return; }
			p8_release(args); return;
		}
		if (tail) { p8_tc_ft = ft2; p8_tc_fn = fn2; p8_tc_fe = fe2; p8_tc_args = args; p8_tc_argc = argc2; p8_tc_node = nd; p8_flow = 5; return; }
		p8_finish_call(nd, ft2, fn2, fe2, args, argc2);
		return;
	}
	if (op == P8_CO_STMT)
	{
		entity nd = cn.p8_b, tmp = cn.p8_c;
		float stage = cn.p8_i0;
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			if (stage == 3 && tmp) { cn.p8_c = NULL; p8_release(tmp); }
			return;
		}
		if (stage == 1)
		{
			if (p8_truthy(p8_t, p8_n)) p8_execblock(nd.p8_b, fr); else if (nd.p8_x) p8_execblock(nd.p8_c, fr);
			return;
		}
		if (stage == 2) { p8_rc = 1; p8_flow = 2; return; }
		if (stage == 3) { cn.p8_c = NULL; p8_result_frame(tmp, p8_list_cnt); p8_flow = 2; return; }
		if (stage >= 4 && stage <= 6)
		{
			vector nf_from; nf_from.x = cn.p8_s0t; nf_from.y = cn.p8_s0n; nf_from.z = 0;
			vector nf_to; nf_to.x = cn.p8_s1t; nf_to.y = cn.p8_s1n; nf_to.z = 0;
			p8_numfor_bounds(nd, fr, stage, nf_from, nf_to, cn.p8_num, cn.p8_i1, true);
			return;
		}
		// O_OPSET stages 7..14
		if (stage <= 9)
		{
			float at2 = cn.p8_s0t, an2 = cn.p8_s0n; entity ae2 = cn.p8_s0e;
			if (stage == 7)
			{
				if (p8_ex) p8_box_num();
				at2 = p8_t; an2 = p8_n; ae2 = p8_e;
				p8_eval(nd.p8_b);
				if (p8_flow) { if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_STMT, fr, nd, NULL, NULL, 0, 8, 0, 0); p8_co_save(c2, 0, at2, an2, ae2); } return; }
				stage = 8;
			}
			if (stage == 8)
			{
				if (p8_ex) p8_box_num();
				p8_binop(nd.p8_num, at2, an2, ae2, p8_t, p8_n, p8_e);
				if (p8_flow) { if (p8_flow == 6) p8_co_push(P8_CO_STMT, fr, nd, NULL, NULL, 0, 9, 0, 0); return; }
			}
			if (p8_ex) p8_box_num();
			p8_assignto(nd.p8_a, p8_t, p8_n, p8_e, fr);
			return;
		}
		// O_OPSET index stages 10..14
		entity T2 = nd.p8_a;
		float at3 = cn.p8_s0t, an3 = cn.p8_s0n; entity ae3 = cn.p8_s0e;
		float kt3 = cn.p8_s1t, kn3 = cn.p8_s1n; entity ke3 = cn.p8_s1e;
		float ot3 = cn.p8_s2t, on3 = cn.p8_s2n; entity oe3 = cn.p8_s2e;
		if (stage == 10)
		{
			if (p8_ex) p8_box_num();
			at3 = p8_t; an3 = p8_n; ae3 = p8_e;
			p8_eval(T2.p8_b);
			if (p8_flow) { if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_STMT, fr, nd, NULL, NULL, 0, 11, 0, 0); p8_co_save(c2, 0, at3, an3, ae3); } return; }
			stage = 11;
		}
		if (stage == 11)
		{
			if (p8_ex) p8_box_num();
			kt3 = p8_t; kn3 = p8_n; ke3 = p8_e;
			p8_index(at3, an3, ae3, kt3, kn3, ke3);
			if (p8_flow) { if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_STMT, fr, nd, NULL, NULL, 0, 12, 0, 0); p8_co_save(c2, 0, at3, an3, ae3); p8_co_save(c2, 1, kt3, kn3, ke3); } return; }
			stage = 12;
		}
		if (stage == 12)
		{
			if (p8_ex) p8_box_num();
			ot3 = p8_t; on3 = p8_n; oe3 = p8_e;
			p8_eval(nd.p8_b);
			if (p8_flow) { if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_STMT, fr, nd, NULL, NULL, 0, 13, 0, 0); p8_co_save(c2, 0, at3, an3, ae3); p8_co_save(c2, 1, kt3, kn3, ke3); p8_co_save(c2, 2, ot3, on3, oe3); } return; }
			stage = 13;
		}
		if (stage == 13)
		{
			if (p8_ex) p8_box_num();
			p8_binop(nd.p8_num, ot3, on3, oe3, p8_t, p8_n, p8_e);
			if (p8_flow) { if (p8_flow == 6) { entity c2 = p8_co_push(P8_CO_STMT, fr, nd, NULL, NULL, 0, 14, 0, 0); p8_co_save(c2, 0, at3, an3, ae3); p8_co_save(c2, 1, kt3, kn3, ke3); } return; }
		}
		if (p8_ex) p8_box_num();
		p8_setindex(at3, an3, ae3, kt3, kn3, ke3, p8_t, p8_n, p8_e);
		return;
	}
	if (op == P8_CO_FOREACH)
	{
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			return;
		}
		p8_foreach_run(cn.p8_s0t, cn.p8_s0n, cn.p8_s0e, cn.p8_s1e, true);
		return;
	}
	if (op == P8_CO_CMP)
	{
		if (p8_flow)
		{
			if (p8_flow == 6) { cn.p8_nx = p8_co_stack; p8_co_stack = cn; return; }
			return;
		}
		float cop = cn.p8_num;
		if (cop == 100) // B_IPAIRSIT resumed from __index
		{
			if (p8_t == P8_NIL) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; p8_rc = 1; return; }
			if (p8_ex) p8_box_num();
			entity rf = p8_frame();
			rf.p8_s0t = P8_NUM; rf.p8_s0n = cn.p8_i0; rf.p8_s0e = NULL;
			rf.p8_s1t = p8_t; rf.p8_s1n = p8_n; rf.p8_s1e = p8_e;
			p8_result_frame(rf, 2);
			return;
		}
		if (cop == 10) p8_retb(!p8_truthy(p8_t, p8_n));
		else p8_retb(p8_truthy(p8_t, p8_n));
		return;
	}
}
void p8_co_resume_chain(entity chain)
{
	entity base = p8_co_active;
	entity cur = chain;
	for (;;)
	{
		while (cur)
		{
			entity sub = cur.p8_nx;
			cur.p8_nx = NULL;
			float op = cur.p8_op;
			if (op == P8_CO_TRAMPOLINE)
			{
				entity targs = cur.p8_c; cur.p8_c = NULL;
				p8_invoke(cur.p8_s0t, cur.p8_s0n, cur.p8_s0e, targs, cur.p8_num);
				cur = NULL;
				break;
			}
			if (op == P8_CO_PRINT)
			{
				p8_print_resume(cur);
				cur = NULL;
				break;
			}
			if (op == P8_CO_CORESUME)
			{
				entity co = cur.p8_c, inner_stk = cur.p8_d;
				float prev_depth = cur.p8_i0, prev_line = cur.p8_src_line;
				cur.p8_c = NULL; cur.p8_d = NULL;
				p8_coresume_resume(co, inner_stk, prev_depth, prev_line);
				cur = NULL;
				break;
			}
			if (op == 1) // CO_CALL
			{
				entity fr = cur.p8_a;
				p8_depth += 1;
				fr.p8_apv = p8_fr; p8_fr = fr;
			}
			else if (op == 5) // CO_REPEAT remembers whether an inner continuation ran before it
				cur.p8_x = (sub != NULL);
			cur.p8_nx = p8_co_active;
			p8_co_active = cur;
			cur = sub;
		}
		if (p8_flow == 6 && p8_trampoline && p8_qc_depth == 0)
		{
			cur = p8_co_stack; p8_co_stack = NULL;
			p8_flow = 0; p8_yield_host = false; p8_trampoline = false;
			continue;
		}
		if (p8_co_active == base) return;
		entity node = p8_co_active;
		p8_co_active = node.p8_nx;
		node.p8_nx = NULL;
		if (node.p8_op == 1) // CO_CALL
		{
			entity fr2 = node.p8_a;
			float caller_line = node.p8_src_line;
			node.p8_a = NULL;
			p8_fr = fr2.p8_apv; fr2.p8_apv = NULL;
			if (p8_flow != 4) p8_cur_line = caller_line;
			if (p8_flow == 6)
			{
				p8_co_push(1, fr2, NULL, NULL, NULL, 0, 0, 0, caller_line);
				if (p8_depth > 0) p8_depth -= 1;
			}
			else if (p8_flow == 5)
			{
				p8_flow = 0;
				if (p8_depth > 0) p8_depth -= 1;
				p8_release(fr2);
				float tft = p8_tc_ft, tfn = p8_tc_fn, targc = p8_tc_argc;
				entity tfe = p8_tc_fe, targs = p8_tc_args, tnode = p8_tc_node;
				p8_tc_fe = NULL; p8_tc_args = NULL; p8_tc_node = NULL;
				p8_finish_call(tnode, tft, tfn, tfe, targs, targc);
			}
			else
			{
				if (p8_flow == 2) p8_flow = 0;
				else if (p8_flow == 1 || p8_flow == 3) { p8_flow = 0; p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
				else if (!p8_flow) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
				if (p8_depth > 0) p8_depth -= 1;
				if (p8_rf != fr2) p8_release(fr2);
			}
		}
		else
		{
			p8_co_resume_step(node, node.p8_a);
		}
		if (p8_flow == 6 && p8_trampoline && p8_qc_depth == 0)
		{
			cur = p8_co_stack; p8_co_stack = NULL;
			p8_flow = 0; p8_yield_host = false; p8_trampoline = false;
		}
	}
}

// ---- the screen, the sprite sheet and the map (pico-8.mjs machine, pixel for pixel)
// a row is an entity whose slot fields hold its 128 pixels (pixel x in slot x / 2, t for even x, n for odd)
// Direct 7-branch binary tree lookup: zero floor(), zero p8_slotf() call, zero indirect field load/store
#define P8_G4(a, b, m) if (x < m) { if (x < (m - 1)) return row.p8_s##a##t; return row.p8_s##a##n; } if (x < (m + 1)) return row.p8_s##b##t; return row.p8_s##b##n;
#define P8_G8(a, b, c2, d, m) if (x < m) { P8_G4(a, b, m - 2) } else { P8_G4(c2, d, m + 2) }
#define P8_G16(s0,s1,s2,s3,s4,s5,s6,s7,m) if (x < m) { P8_G8(s0,s1,s2,s3, m - 4) } else { P8_G8(s4,s5,s6,s7, m + 4) }
float p8_pxg(entity row, float x)
{
	if (x < 64)
	{
		if (x < 32)
		{
			if (x < 16) { P8_G16(0,1,2,3,4,5,6,7, 8) }
			else        { P8_G16(8,9,10,11,12,13,14,15, 24) }
		}
		else
		{
			if (x < 48) { P8_G16(16,17,18,19,20,21,22,23, 40) }
			else        { P8_G16(24,25,26,27,28,29,30,31, 56) }
		}
	}
	else
	{
		if (x < 96)
		{
			if (x < 80) { P8_G16(32,33,34,35,36,37,38,39, 72) }
			else        { P8_G16(40,41,42,43,44,45,46,47, 88) }
		}
		else
		{
			if (x < 112) { P8_G16(48,49,50,51,52,53,54,55, 104) }
			else         { P8_G16(56,57,58,59,60,61,62,63, 120) }
		}
	}
}
#undef P8_G4
#undef P8_G8
#undef P8_G16

#define P8_S4(a, b, m) if (x < m) { if (x < (m - 1)) row.p8_s##a##t = v; else row.p8_s##a##n = v; } else { if (x < (m + 1)) row.p8_s##b##t = v; else row.p8_s##b##n = v; }
#define P8_S8(a, b, c2, d, m) if (x < m) { P8_S4(a, b, m - 2) } else { P8_S4(c2, d, m + 2) }
#define P8_S16(s0,s1,s2,s3,s4,s5,s6,s7,m) if (x < m) { P8_S8(s0,s1,s2,s3, m - 4) } else { P8_S8(s4,s5,s6,s7, m + 4) }
void p8_pxs(entity row, float x, float v)
{
	if (x < 64)
	{
		if (x < 32)
		{
			if (x < 16) { P8_S16(0,1,2,3,4,5,6,7, 8) }
			else        { P8_S16(8,9,10,11,12,13,14,15, 24) }
		}
		else
		{
			if (x < 48) { P8_S16(16,17,18,19,20,21,22,23, 40) }
			else        { P8_S16(24,25,26,27,28,29,30,31, 56) }
		}
	}
	else
	{
		if (x < 96)
		{
			if (x < 80) { P8_S16(32,33,34,35,36,37,38,39, 72) }
			else        { P8_S16(40,41,42,43,44,45,46,47, 88) }
		}
		else
		{
			if (x < 112) { P8_S16(48,49,50,51,52,53,54,55, 104) }
			else         { P8_S16(56,57,58,59,60,61,62,63, 120) }
		}
	}
}
#undef P8_S4
#undef P8_S8
#undef P8_S16

// Fast direct row copy helpers between p8_gfx (64 bytes = 128 nibbles/row) and p8_user_rows (128 bytes/row)
#define P8_G2U_PAIR(u, g0, g1) ur.p8_s##u##t = gr.p8_s##g0##t + 16 * gr.p8_s##g0##n; ur.p8_s##u##n = gr.p8_s##g1##t + 16 * gr.p8_s##g1##n;
void p8_gfx_to_user_half(entity gr, entity ur, float hi_half)
{
	if (!hi_half)
	{
		P8_G2U_PAIR(0,0,1)   P8_G2U_PAIR(1,2,3)   P8_G2U_PAIR(2,4,5)   P8_G2U_PAIR(3,6,7)
		P8_G2U_PAIR(4,8,9)   P8_G2U_PAIR(5,10,11) P8_G2U_PAIR(6,12,13) P8_G2U_PAIR(7,14,15)
		P8_G2U_PAIR(8,16,17) P8_G2U_PAIR(9,18,19) P8_G2U_PAIR(10,20,21) P8_G2U_PAIR(11,22,23)
		P8_G2U_PAIR(12,24,25) P8_G2U_PAIR(13,26,27) P8_G2U_PAIR(14,28,29) P8_G2U_PAIR(15,30,31)
		P8_G2U_PAIR(16,32,33) P8_G2U_PAIR(17,34,35) P8_G2U_PAIR(18,36,37) P8_G2U_PAIR(19,38,39)
		P8_G2U_PAIR(20,40,41) P8_G2U_PAIR(21,42,43) P8_G2U_PAIR(22,44,45) P8_G2U_PAIR(23,46,47)
		P8_G2U_PAIR(24,48,49) P8_G2U_PAIR(25,50,51) P8_G2U_PAIR(26,52,53) P8_G2U_PAIR(27,54,55)
		P8_G2U_PAIR(28,56,57) P8_G2U_PAIR(29,58,59) P8_G2U_PAIR(30,60,61) P8_G2U_PAIR(31,62,63)
	}
	else
	{
		P8_G2U_PAIR(32,0,1)   P8_G2U_PAIR(33,2,3)   P8_G2U_PAIR(34,4,5)   P8_G2U_PAIR(35,6,7)
		P8_G2U_PAIR(36,8,9)   P8_G2U_PAIR(37,10,11) P8_G2U_PAIR(38,12,13) P8_G2U_PAIR(39,14,15)
		P8_G2U_PAIR(40,16,17) P8_G2U_PAIR(41,18,19) P8_G2U_PAIR(42,20,21) P8_G2U_PAIR(43,22,23)
		P8_G2U_PAIR(44,24,25) P8_G2U_PAIR(45,26,27) P8_G2U_PAIR(46,28,29) P8_G2U_PAIR(47,30,31)
		P8_G2U_PAIR(48,32,33) P8_G2U_PAIR(49,34,35) P8_G2U_PAIR(50,36,37) P8_G2U_PAIR(51,38,39)
		P8_G2U_PAIR(52,40,41) P8_G2U_PAIR(53,42,43) P8_G2U_PAIR(54,44,45) P8_G2U_PAIR(55,46,47)
		P8_G2U_PAIR(56,48,49) P8_G2U_PAIR(57,50,51) P8_G2U_PAIR(58,52,53) P8_G2U_PAIR(59,54,55)
		P8_G2U_PAIR(60,56,57) P8_G2U_PAIR(61,58,59) P8_G2U_PAIR(62,60,61) P8_G2U_PAIR(63,62,63)
	}
}
#undef P8_G2U_PAIR
#define P8_U2G_PAIR(u, g0, g1) \
	v0 = ur.p8_s##u##t; gr.p8_s##g0##t = v0 & 15; gr.p8_s##g0##n = floor(v0 / 16); \
	v1 = ur.p8_s##u##n; gr.p8_s##g1##t = v1 & 15; gr.p8_s##g1##n = floor(v1 / 16);
void p8_user_half_to_gfx(entity ur, float hi_half, entity gr)
{
	float v0, v1;
	if (!hi_half)
	{
		P8_U2G_PAIR(0,0,1)   P8_U2G_PAIR(1,2,3)   P8_U2G_PAIR(2,4,5)   P8_U2G_PAIR(3,6,7)
		P8_U2G_PAIR(4,8,9)   P8_U2G_PAIR(5,10,11) P8_U2G_PAIR(6,12,13) P8_U2G_PAIR(7,14,15)
		P8_U2G_PAIR(8,16,17) P8_U2G_PAIR(9,18,19) P8_U2G_PAIR(10,20,21) P8_U2G_PAIR(11,22,23)
		P8_U2G_PAIR(12,24,25) P8_U2G_PAIR(13,26,27) P8_U2G_PAIR(14,28,29) P8_U2G_PAIR(15,30,31)
		P8_U2G_PAIR(16,32,33) P8_U2G_PAIR(17,34,35) P8_U2G_PAIR(18,36,37) P8_U2G_PAIR(19,38,39)
		P8_U2G_PAIR(20,40,41) P8_U2G_PAIR(21,42,43) P8_U2G_PAIR(22,44,45) P8_U2G_PAIR(23,46,47)
		P8_U2G_PAIR(24,48,49) P8_U2G_PAIR(25,50,51) P8_U2G_PAIR(26,52,53) P8_U2G_PAIR(27,54,55)
		P8_U2G_PAIR(28,56,57) P8_U2G_PAIR(29,58,59) P8_U2G_PAIR(30,60,61) P8_U2G_PAIR(31,62,63)
	}
	else
	{
		P8_U2G_PAIR(32,0,1)   P8_U2G_PAIR(33,2,3)   P8_U2G_PAIR(34,4,5)   P8_U2G_PAIR(35,6,7)
		P8_U2G_PAIR(36,8,9)   P8_U2G_PAIR(37,10,11) P8_U2G_PAIR(38,12,13) P8_U2G_PAIR(39,14,15)
		P8_U2G_PAIR(40,16,17) P8_U2G_PAIR(41,18,19) P8_U2G_PAIR(42,20,21) P8_U2G_PAIR(43,22,23)
		P8_U2G_PAIR(44,24,25) P8_U2G_PAIR(45,26,27) P8_U2G_PAIR(46,28,29) P8_U2G_PAIR(47,30,31)
		P8_U2G_PAIR(48,32,33) P8_U2G_PAIR(49,34,35) P8_U2G_PAIR(50,36,37) P8_U2G_PAIR(51,38,39)
		P8_U2G_PAIR(52,40,41) P8_U2G_PAIR(53,42,43) P8_U2G_PAIR(54,44,45) P8_U2G_PAIR(55,46,47)
		P8_U2G_PAIR(56,48,49) P8_U2G_PAIR(57,50,51) P8_U2G_PAIR(58,52,53) P8_U2G_PAIR(59,54,55)
		P8_U2G_PAIR(60,56,57) P8_U2G_PAIR(61,58,59) P8_U2G_PAIR(62,60,61) P8_U2G_PAIR(63,62,63)
	}
}
#undef P8_U2G_PAIR

// Unrolled direct row-field helpers (bypass p8_slotf binary search on hot cls/rectfill/spr/map paths)
#define P8_FILL8(a, b, c2, d) r.p8_s##a##t = c; r.p8_s##a##n = c; r.p8_s##b##t = c; r.p8_s##b##n = c; r.p8_s##c2##t = c; r.p8_s##c2##n = c; r.p8_s##d##t = c; r.p8_s##d##n = c;
void p8_row_fill_all(entity r, float c)
{
	P8_FILL8(0,1,2,3)     P8_FILL8(4,5,6,7)     P8_FILL8(8,9,10,11)   P8_FILL8(12,13,14,15)
	P8_FILL8(16,17,18,19) P8_FILL8(20,21,22,23) P8_FILL8(24,25,26,27) P8_FILL8(28,29,30,31)
	P8_FILL8(32,33,34,35) P8_FILL8(36,37,38,39) P8_FILL8(40,41,42,43) P8_FILL8(44,45,46,47)
	P8_FILL8(48,49,50,51) P8_FILL8(52,53,54,55) P8_FILL8(56,57,58,59) P8_FILL8(60,61,62,63)
}
void p8_row_fill_chunk(entity r, float ch, float c)
{
	switch (ch)
	{
		case 0:  P8_FILL8(0,1,2,3) break;
		case 1:  P8_FILL8(4,5,6,7) break;
		case 2:  P8_FILL8(8,9,10,11) break;
		case 3:  P8_FILL8(12,13,14,15) break;
		case 4:  P8_FILL8(16,17,18,19) break;
		case 5:  P8_FILL8(20,21,22,23) break;
		case 6:  P8_FILL8(24,25,26,27) break;
		case 7:  P8_FILL8(28,29,30,31) break;
		case 8:  P8_FILL8(32,33,34,35) break;
		case 9:  P8_FILL8(36,37,38,39) break;
		case 10: P8_FILL8(40,41,42,43) break;
		case 11: P8_FILL8(44,45,46,47) break;
		case 12: P8_FILL8(48,49,50,51) break;
		case 13: P8_FILL8(52,53,54,55) break;
		case 14: P8_FILL8(56,57,58,59) break;
		case 15: P8_FILL8(60,61,62,63) break;
	}
}
#undef P8_FILL8
void p8_row_fill_span(entity r, float x0, float x1, float c)
{
	if (x0 <= 0 && x1 >= 127) { p8_row_fill_all(r, c); return; }
	float x = x0;
	while (x <= x1 && (x & 7) != 0) { p8_pxs(r, x, c); x += 1; }
	while (x + 7 <= x1) { p8_row_fill_chunk(r, floor(x / 8), c); x += 8; }
	while (x <= x1) { p8_pxs(r, x, c); x += 1; }
}

float p8_b0, p8_b1, p8_b2, p8_b3, p8_b4, p8_b5, p8_b6, p8_b7;
#define P8_READ8(a, b, c2, d) p8_b0 = r.p8_s##a##t; p8_b1 = r.p8_s##a##n; p8_b2 = r.p8_s##b##t; p8_b3 = r.p8_s##b##n; p8_b4 = r.p8_s##c2##t; p8_b5 = r.p8_s##c2##n; p8_b6 = r.p8_s##d##t; p8_b7 = r.p8_s##d##n;
void p8_row_read8(entity r, float ch)
{
	switch (ch)
	{
		case 0:  P8_READ8(0,1,2,3) break;
		case 1:  P8_READ8(4,5,6,7) break;
		case 2:  P8_READ8(8,9,10,11) break;
		case 3:  P8_READ8(12,13,14,15) break;
		case 4:  P8_READ8(16,17,18,19) break;
		case 5:  P8_READ8(20,21,22,23) break;
		case 6:  P8_READ8(24,25,26,27) break;
		case 7:  P8_READ8(28,29,30,31) break;
		case 8:  P8_READ8(32,33,34,35) break;
		case 9:  P8_READ8(36,37,38,39) break;
		case 10: P8_READ8(40,41,42,43) break;
		case 11: P8_READ8(44,45,46,47) break;
		case 12: P8_READ8(48,49,50,51) break;
		case 13: P8_READ8(52,53,54,55) break;
		case 14: P8_READ8(56,57,58,59) break;
		case 15: P8_READ8(60,61,62,63) break;
	}
}
#undef P8_READ8

float p8_c0, p8_c1, p8_c2, p8_c3, p8_c4, p8_c5, p8_c6, p8_c7;
#define P8_BE(a, b, c2, d) \
	if (p8_c0 >= 0) r.p8_s##a##t = p8_c0; if (p8_c1 >= 0) r.p8_s##a##n = p8_c1; \
	if (p8_c2 >= 0) r.p8_s##b##t = p8_c2; if (p8_c3 >= 0) r.p8_s##b##n = p8_c3; \
	if (p8_c4 >= 0) r.p8_s##c2##t = p8_c4; if (p8_c5 >= 0) r.p8_s##c2##n = p8_c5; \
	if (p8_c6 >= 0) r.p8_s##d##t = p8_c6; if (p8_c7 >= 0) r.p8_s##d##n = p8_c7;
void p8_row_blit8_even(entity r, float k)
{
	if (k < 32)
	{
		if (k < 16)
		{
			if (k < 8)
			{
				if (k < 4)
				{
					if (k < 2) { if (k < 1) { P8_BE(0,1,2,3) } else { P8_BE(1,2,3,4) } }
					else       { if (k < 3) { P8_BE(2,3,4,5) } else { P8_BE(3,4,5,6) } }
				}
				else
				{
					if (k < 6) { if (k < 5) { P8_BE(4,5,6,7) } else { P8_BE(5,6,7,8) } }
					else       { if (k < 7) { P8_BE(6,7,8,9) } else { P8_BE(7,8,9,10) } }
				}
			}
			else
			{
				if (k < 12)
				{
					if (k < 10) { if (k < 9)  { P8_BE(8,9,10,11) }   else { P8_BE(9,10,11,12) } }
					else        { if (k < 11) { P8_BE(10,11,12,13) } else { P8_BE(11,12,13,14) } }
				}
				else
				{
					if (k < 14) { if (k < 13) { P8_BE(12,13,14,15) } else { P8_BE(13,14,15,16) } }
					else        { if (k < 15) { P8_BE(14,15,16,17) } else { P8_BE(15,16,17,18) } }
				}
			}
		}
		else
		{
			if (k < 24)
			{
				if (k < 20)
				{
					if (k < 18) { if (k < 17) { P8_BE(16,17,18,19) } else { P8_BE(17,18,19,20) } }
					else        { if (k < 19) { P8_BE(18,19,20,21) } else { P8_BE(19,20,21,22) } }
				}
				else
				{
					if (k < 22) { if (k < 21) { P8_BE(20,21,22,23) } else { P8_BE(21,22,23,24) } }
					else        { if (k < 23) { P8_BE(22,23,24,25) } else { P8_BE(23,24,25,26) } }
				}
			}
			else
			{
				if (k < 28)
				{
					if (k < 26) { if (k < 25) { P8_BE(24,25,26,27) } else { P8_BE(25,26,27,28) } }
					else        { if (k < 27) { P8_BE(26,27,28,29) } else { P8_BE(27,28,29,30) } }
				}
				else
				{
					if (k < 30) { if (k < 29) { P8_BE(28,29,30,31) } else { P8_BE(29,30,31,32) } }
					else        { if (k < 31) { P8_BE(30,31,32,33) } else { P8_BE(31,32,33,34) } }
				}
			}
		}
	}
	else
	{
		if (k < 48)
		{
			if (k < 40)
			{
				if (k < 36)
				{
					if (k < 34) { if (k < 33) { P8_BE(32,33,34,35) } else { P8_BE(33,34,35,36) } }
					else        { if (k < 35) { P8_BE(34,35,36,37) } else { P8_BE(35,36,37,38) } }
				}
				else
				{
					if (k < 38) { if (k < 37) { P8_BE(36,37,38,39) } else { P8_BE(37,38,39,40) } }
					else        { if (k < 39) { P8_BE(38,39,40,41) } else { P8_BE(39,40,41,42) } }
				}
			}
			else
			{
				if (k < 44)
				{
					if (k < 42) { if (k < 41) { P8_BE(40,41,42,43) } else { P8_BE(41,42,43,44) } }
					else        { if (k < 43) { P8_BE(42,43,44,45) } else { P8_BE(43,44,45,46) } }
				}
				else
				{
					if (k < 46) { if (k < 45) { P8_BE(44,45,46,47) } else { P8_BE(45,46,47,48) } }
					else        { if (k < 47) { P8_BE(46,47,48,49) } else { P8_BE(47,48,49,50) } }
				}
			}
		}
		else
		{
			if (k < 56)
			{
				if (k < 52)
				{
					if (k < 50) { if (k < 49) { P8_BE(48,49,50,51) } else { P8_BE(49,50,51,52) } }
					else        { if (k < 51) { P8_BE(50,51,52,53) } else { P8_BE(51,52,53,54) } }
				}
				else
				{
					if (k < 54) { if (k < 53) { P8_BE(52,53,54,55) } else { P8_BE(53,54,55,56) } }
					else        { if (k < 55) { P8_BE(54,55,56,57) } else { P8_BE(55,56,57,58) } }
				}
			}
			else
			{
				if (k < 58) { if (k < 57) { P8_BE(56,57,58,59) } else { P8_BE(57,58,59,60) } }
				else if (k < 60) { if (k < 59) { P8_BE(58,59,60,61) } else { P8_BE(59,60,61,62) } }
				else { P8_BE(60,61,62,63) }
			}
		}
	}
}
#undef P8_BE

#define P8_BO(a, b, c2, d, e) \
	if (p8_c0 >= 0) r.p8_s##a##n = p8_c0; \
	if (p8_c1 >= 0) r.p8_s##b##t = p8_c1; if (p8_c2 >= 0) r.p8_s##b##n = p8_c2; \
	if (p8_c3 >= 0) r.p8_s##c2##t = p8_c3; if (p8_c4 >= 0) r.p8_s##c2##n = p8_c4; \
	if (p8_c5 >= 0) r.p8_s##d##t = p8_c5; if (p8_c6 >= 0) r.p8_s##d##n = p8_c6; \
	if (p8_c7 >= 0) r.p8_s##e##t = p8_c7;
void p8_row_blit8_odd(entity r, float k)
{
	if (k < 32)
	{
		if (k < 16)
		{
			if (k < 8)
			{
				if (k < 4)
				{
					if (k < 2) { if (k < 1) { P8_BO(0,1,2,3,4) } else { P8_BO(1,2,3,4,5) } }
					else       { if (k < 3) { P8_BO(2,3,4,5,6) } else { P8_BO(3,4,5,6,7) } }
				}
				else
				{
					if (k < 6) { if (k < 5) { P8_BO(4,5,6,7,8) } else { P8_BO(5,6,7,8,9) } }
					else       { if (k < 7) { P8_BO(6,7,8,9,10) } else { P8_BO(7,8,9,10,11) } }
				}
			}
			else
			{
				if (k < 12)
				{
					if (k < 10) { if (k < 9)  { P8_BO(8,9,10,11,12) }   else { P8_BO(9,10,11,12,13) } }
					else        { if (k < 11) { P8_BO(10,11,12,13,14) } else { P8_BO(11,12,13,14,15) } }
				}
				else
				{
					if (k < 14) { if (k < 13) { P8_BO(12,13,14,15,16) } else { P8_BO(13,14,15,16,17) } }
					else        { if (k < 15) { P8_BO(14,15,16,17,18) } else { P8_BO(15,16,17,18,19) } }
				}
			}
		}
		else
		{
			if (k < 24)
			{
				if (k < 20)
				{
					if (k < 18) { if (k < 17) { P8_BO(16,17,18,19,20) } else { P8_BO(17,18,19,20,21) } }
					else        { if (k < 19) { P8_BO(18,19,20,21,22) } else { P8_BO(19,20,21,22,23) } }
				}
				else
				{
					if (k < 22) { if (k < 21) { P8_BO(20,21,22,23,24) } else { P8_BO(21,22,23,24,25) } }
					else        { if (k < 23) { P8_BO(22,23,24,25,26) } else { P8_BO(23,24,25,26,27) } }
				}
			}
			else
			{
				if (k < 28)
				{
					if (k < 26) { if (k < 25) { P8_BO(24,25,26,27,28) } else { P8_BO(25,26,27,28,29) } }
					else        { if (k < 27) { P8_BO(26,27,28,29,30) } else { P8_BO(27,28,29,30,31) } }
				}
				else
				{
					if (k < 30) { if (k < 29) { P8_BO(28,29,30,31,32) } else { P8_BO(29,30,31,32,33) } }
					else        { if (k < 31) { P8_BO(30,31,32,33,34) } else { P8_BO(31,32,33,34,35) } }
				}
			}
		}
	}
	else
	{
		if (k < 48)
		{
			if (k < 40)
			{
				if (k < 36)
				{
					if (k < 34) { if (k < 33) { P8_BO(32,33,34,35,36) } else { P8_BO(33,34,35,36,37) } }
					else        { if (k < 35) { P8_BO(34,35,36,37,38) } else { P8_BO(35,36,37,38,39) } }
				}
				else
				{
					if (k < 38) { if (k < 37) { P8_BO(36,37,38,39,40) } else { P8_BO(37,38,39,40,41) } }
					else        { if (k < 39) { P8_BO(38,39,40,41,42) } else { P8_BO(39,40,41,42,43) } }
				}
			}
			else
			{
				if (k < 44)
				{
					if (k < 42) { if (k < 41) { P8_BO(40,41,42,43,44) } else { P8_BO(41,42,43,44,45) } }
					else        { if (k < 43) { P8_BO(42,43,44,45,46) } else { P8_BO(43,44,45,46,47) } }
				}
				else
				{
					if (k < 46) { if (k < 45) { P8_BO(44,45,46,47,48) } else { P8_BO(45,46,47,48,49) } }
					else        { if (k < 47) { P8_BO(46,47,48,49,50) } else { P8_BO(47,48,49,50,51) } }
				}
			}
		}
		else
		{
			if (k < 56)
			{
				if (k < 52)
				{
					if (k < 50) { if (k < 49) { P8_BO(48,49,50,51,52) } else { P8_BO(49,50,51,52,53) } }
					else        { if (k < 51) { P8_BO(50,51,52,53,54) } else { P8_BO(51,52,53,54,55) } }
				}
				else
				{
					if (k < 54) { if (k < 53) { P8_BO(52,53,54,55,56) } else { P8_BO(53,54,55,56,57) } }
					else        { if (k < 55) { P8_BO(54,55,56,57,58) } else { P8_BO(55,56,57,58,59) } }
				}
			}
			else
			{
				if (k < 58) { if (k < 57) { P8_BO(56,57,58,59,60) } else { P8_BO(57,58,59,60,61) } }
				else { if (k < 59) { P8_BO(58,59,60,61,62) } else { P8_BO(59,60,61,62,63) } }
			}
		}
	}
}
#undef P8_BO

void p8_row_blit8_at(entity r, float dsx)
{
	if (p8_pal_dirty) p8_sync_pal();
	float ps = p8_palt_single;
	if (ps == 16)
	{
		if (p8_dpal_id)
		{
			p8_c0 = p8_b0; p8_c1 = p8_b1; p8_c2 = p8_b2; p8_c3 = p8_b3;
			p8_c4 = p8_b4; p8_c5 = p8_b5; p8_c6 = p8_b6; p8_c7 = p8_b7;
		}
		else if (p8_dpal_one_from >= 0)
		{
			float of = p8_dpal_one_from, ot = p8_dpal_one_to;
			p8_c0 = ((p8_b0 == of) ? ot : p8_b0); p8_c1 = ((p8_b1 == of) ? ot : p8_b1);
			p8_c2 = ((p8_b2 == of) ? ot : p8_b2); p8_c3 = ((p8_b3 == of) ? ot : p8_b3);
			p8_c4 = ((p8_b4 == of) ? ot : p8_b4); p8_c5 = ((p8_b5 == of) ? ot : p8_b5);
			p8_c6 = ((p8_b6 == of) ? ot : p8_b6); p8_c7 = ((p8_b7 == of) ? ot : p8_b7);
		}
		else
		{
			p8_c0 = p8_pmap[p8_b0]; p8_c1 = p8_pmap[p8_b1]; p8_c2 = p8_pmap[p8_b2]; p8_c3 = p8_pmap[p8_b3];
			p8_c4 = p8_pmap[p8_b4]; p8_c5 = p8_pmap[p8_b5]; p8_c6 = p8_pmap[p8_b6]; p8_c7 = p8_pmap[p8_b7];
		}
		if (dsx & 1) p8_row_blit8_odd(r, (dsx - 1) * 0.5);
		else p8_row_blit8_even(r, dsx * 0.5);
		return;
	}
	if (ps >= 0)
	{
		if (p8_b0 == ps && p8_b1 == ps && p8_b2 == ps && p8_b3 == ps && p8_b4 == ps && p8_b5 == ps && p8_b6 == ps && p8_b7 == ps) return;
		if (p8_dpal_id)
		{
			p8_c0 = ((p8_b0 == ps) ? -1 : p8_b0); p8_c1 = ((p8_b1 == ps) ? -1 : p8_b1);
			p8_c2 = ((p8_b2 == ps) ? -1 : p8_b2); p8_c3 = ((p8_b3 == ps) ? -1 : p8_b3);
			p8_c4 = ((p8_b4 == ps) ? -1 : p8_b4); p8_c5 = ((p8_b5 == ps) ? -1 : p8_b5);
			p8_c6 = ((p8_b6 == ps) ? -1 : p8_b6); p8_c7 = ((p8_b7 == ps) ? -1 : p8_b7);
		}
		else if (p8_dpal_one_from >= 0)
		{
			float of2 = p8_dpal_one_from, ot2 = p8_dpal_one_to;
			p8_c0 = ((p8_b0 == ps) ? -1 : ((p8_b0 == of2) ? ot2 : p8_b0));
			p8_c1 = ((p8_b1 == ps) ? -1 : ((p8_b1 == of2) ? ot2 : p8_b1));
			p8_c2 = ((p8_b2 == ps) ? -1 : ((p8_b2 == of2) ? ot2 : p8_b2));
			p8_c3 = ((p8_b3 == ps) ? -1 : ((p8_b3 == of2) ? ot2 : p8_b3));
			p8_c4 = ((p8_b4 == ps) ? -1 : ((p8_b4 == of2) ? ot2 : p8_b4));
			p8_c5 = ((p8_b5 == ps) ? -1 : ((p8_b5 == of2) ? ot2 : p8_b5));
			p8_c6 = ((p8_b6 == ps) ? -1 : ((p8_b6 == of2) ? ot2 : p8_b6));
			p8_c7 = ((p8_b7 == ps) ? -1 : ((p8_b7 == of2) ? ot2 : p8_b7));
		}
		else
		{
			p8_c0 = ((p8_b0 == ps) ? -1 : p8_pmap[p8_b0]); p8_c1 = ((p8_b1 == ps) ? -1 : p8_pmap[p8_b1]);
			p8_c2 = ((p8_b2 == ps) ? -1 : p8_pmap[p8_b2]); p8_c3 = ((p8_b3 == ps) ? -1 : p8_pmap[p8_b3]);
			p8_c4 = ((p8_b4 == ps) ? -1 : p8_pmap[p8_b4]); p8_c5 = ((p8_b5 == ps) ? -1 : p8_pmap[p8_b5]);
			p8_c6 = ((p8_b6 == ps) ? -1 : p8_pmap[p8_b6]); p8_c7 = ((p8_b7 == ps) ? -1 : p8_pmap[p8_b7]);
		}
		if (dsx & 1) p8_row_blit8_odd(r, (dsx - 1) * 0.5);
		else p8_row_blit8_even(r, dsx * 0.5);
		return;
	}
	if (ps == -2 && p8_dpal_id)
	{
		float pa = p8_palt_a, pb = p8_palt_b;
		p8_c0 = ((p8_b0 == pa || p8_b0 == pb) ? -1 : p8_b0); p8_c1 = ((p8_b1 == pa || p8_b1 == pb) ? -1 : p8_b1);
		p8_c2 = ((p8_b2 == pa || p8_b2 == pb) ? -1 : p8_b2); p8_c3 = ((p8_b3 == pa || p8_b3 == pb) ? -1 : p8_b3);
		p8_c4 = ((p8_b4 == pa || p8_b4 == pb) ? -1 : p8_b4); p8_c5 = ((p8_b5 == pa || p8_b5 == pb) ? -1 : p8_b5);
		p8_c6 = ((p8_b6 == pa || p8_b6 == pb) ? -1 : p8_b6); p8_c7 = ((p8_b7 == pa || p8_b7 == pb) ? -1 : p8_b7);
		if (p8_c0 < 0 && p8_c1 < 0 && p8_c2 < 0 && p8_c3 < 0 && p8_c4 < 0 && p8_c5 < 0 && p8_c6 < 0 && p8_c7 < 0) return;
		if (dsx & 1) p8_row_blit8_odd(r, (dsx - 1) * 0.5);
		else p8_row_blit8_even(r, dsx * 0.5);
		return;
	}
	p8_c0 = p8_pmap[p8_b0]; p8_c1 = p8_pmap[p8_b1]; p8_c2 = p8_pmap[p8_b2]; p8_c3 = p8_pmap[p8_b3];
	p8_c4 = p8_pmap[p8_b4]; p8_c5 = p8_pmap[p8_b5]; p8_c6 = p8_pmap[p8_b6]; p8_c7 = p8_pmap[p8_b7];
	if (p8_c0 < 0 && p8_c1 < 0 && p8_c2 < 0 && p8_c3 < 0 && p8_c4 < 0 && p8_c5 < 0 && p8_c6 < 0 && p8_c7 < 0) return;
	if (dsx & 1) p8_row_blit8_odd(r, (dsx - 1) * 0.5);
	else p8_row_blit8_even(r, dsx * 0.5);
}

float p8_fillbit(float sx, float sy)
{
	return (p8_fillp_mask & p8_pow2[15 - ((sy & 3) * 4 + (sx & 3))]) != 0;
}
float p8_set_pen(float color, entity exact)
{
	float settings = p8_hw_ram[0x34];
	p8_pen = floor(color) & 255;
	if (!settings) return 0;
	p8_tohilo_e(color, exact);
	p8_pen = p8_hi & 255;
	if (!(p8_hi & 0x1000)) return 0;
	if (settings & 1) { p8_fillp_mask = p8_lo; p8_fillp_flags = floor(p8_hi / 256) & 7; }
	return (settings & 2) && (p8_hi & 0x800);
}
float p8_shape_colors(float color)
{
	float primary = p8_dpal[color & 15];
	if (p8_fillp_flags & 4) return p8_rpal[primary];
	return primary + 16 * p8_dpal[floor(color / 16) & 15];
}
float p8_pattern_color(float pair, float x, float y)
{
	if (!p8_fillbit(x, y)) return pair & 15;
	return ((p8_fillp_flags & 1) ? -1 : floor(pair / 16));
}
float p8_sprite_color(float color, float x, float y)
{
	color = p8_pmap[color];
	if (color < 0 || !(p8_fillp_flags & 2)) return color;
	return p8_pattern_color(p8_rpal[color], x, y);
}
void p8_putpx(float sx, float sy, float col)
{
	if (p8_bitplane != 255)
	{
		float mask = p8_bitplane & 15, old = p8_video_get(p8_scr_page, sx, sy);
		col = (old - (old & mask)) | (col & mask & floor(p8_bitplane / 16));
	}
	p8_video_set(p8_scr_page, sx, sy, col);
}
float p8_in_clip(float x, float y)
{
	return x >= p8_clx0 && y >= p8_cly0 && x < p8_clx1 && y < p8_cly1;
}
void p8_plot_shape(float x, float y, float colors)
{
	if (p8_fillp_mask && p8_fillbit(x, y))
	{
		if (!(p8_fillp_flags & 1)) p8_putpx(x, y, floor(colors / 16));
	}
	else p8_putpx(x, y, colors & 15);
}
void p8_pset(float x, float y, float c)
{
	x = floor(x) - p8_camx; y = floor(y) - p8_camy;
	if (p8_in_clip(x, y)) p8_putpx(x, y, p8_dpal[floor(c) & 15]);
}
void p8_pset_fill(float x, float y, float c)
{
	x = floor(x) - p8_camx; y = floor(y) - p8_camy;
	if (p8_in_clip(x, y)) p8_plot_shape(x, y, p8_shape_colors(c));
}
float p8_pget(float x, float y)
{
	if (x < 0 || y < 0 || x >= 128 || y >= 128) return p8_oob_pixel(0x5b);
	if (!p8_in_clip(x, y)) return 0;
	return p8_video_get(p8_scr_page, x, y);
}
float p8_sget(float x, float y)
{
	if (x < 0 || y < 0 || x >= 128 || y >= 128) return p8_oob_pixel(0x59);
	return p8_video_get(p8_gfx_page, x, y);
}
void p8_sset(float x, float y, float color)
{
	if (x >= 0 && y >= 0 && x < 128 && y < 128)
		p8_video_set(p8_gfx_page, x, y, floor(color) & 15);
}
void p8_shape_span(float x0, float x1, float y, float colors)
{
	if (y < p8_cly0 || y >= p8_cly1) return;
	x0 = max(x0, p8_clx0); x1 = min(x1, p8_clx1 - 1);
	if (x0 > x1) return;
	entity row = p8_screen_row(y);
	if (row && p8_bitplane == 255)
	{
		if (!p8_fillp_mask)
		{
			p8_row_fill_span(row, x0, x1, colors & 15);
			p8_video_dirty(p8_scr_page);
			return;
		}
		float rb = 15 - (y & 3) * 4;
		float c0 = colors & 15, c1 = ((p8_fillp_flags & 1) ? -1 : floor(colors / 16));
		float p0 = (((p8_fillp_mask & p8_pow2[rb]) != 0) ? c1 : c0);
		float p1 = (((p8_fillp_mask & p8_pow2[rb - 1]) != 0) ? c1 : c0);
		float p2 = (((p8_fillp_mask & p8_pow2[rb - 2]) != 0) ? c1 : c0);
		float p3 = (((p8_fillp_mask & p8_pow2[rb - 3]) != 0) ? c1 : c0);
		if (p0 == p1 && p1 == p2 && p2 == p3)
		{
			if (p0 >= 0) { p8_row_fill_span(row, x0, x1, p0); p8_video_dirty(p8_scr_page); }
			return;
		}
		for (float x = x0; x <= x1; ++x)
		{
			float q = x & 3;
			float pc = ((q < 2) ? ((q == 0) ? p0 : p1) : ((q == 2) ? p2 : p3));
			if (pc >= 0) p8_pxs(row, x, pc);
		}
		p8_video_dirty(p8_scr_page);
		return;
	}
	for (float x = x0; x <= x1; ++x) p8_plot_shape(x, y, colors);
}
void p8_rectfill(float x0, float y0, float x1, float y1, float c, float invert)
{
	if (!invert)
	{
		float rminx = ((x0 <= x1) ? x0 : x1), rmaxx = ((x0 <= x1) ? x1 : x0);
		float rminy = ((y0 <= y1) ? y0 : y1), rmaxy = ((y0 <= y1) ? y1 : y0);
		if (rmaxx - p8_camx < p8_clx0 || rminx - p8_camx >= p8_clx1 || rmaxy - p8_camy < p8_cly0 || rminy - p8_camy >= p8_cly1) return;
		float yl = max(floor(rminy) - p8_camy, p8_cly0), yh = min(floor(rmaxy) - p8_camy, p8_cly1 - 1);
		float xl = max(floor(rminx) - p8_camx, p8_clx0), xh = min(floor(rmaxx) - p8_camx, p8_clx1 - 1);
		if (yl > yh || xl > xh) return;
		float colors = p8_shape_colors(c);
		if (!p8_fillp_mask && p8_bitplane == 255 && p8_scr_page == 0x60 && !p8_mapped_display)
		{
			float col = colors & 15;
			entity dr = p8_rows[yl];
			if (xl == xh) { for (float y = yl; y <= yh; ++y) { p8_pxs(dr, xl, col); dr = dr.p8_nx; } }
			else { for (float y = yl; y <= yh; ++y) { p8_row_fill_span(dr, xl, xh, col); dr = dr.p8_nx; } }
			p8_scr_dirty = 1;
			return;
		}
		for (float y = yl; y <= yh; ++y) p8_shape_span(xl, xh, y, colors);
		return;
	}
	float left = floor(min(x0, x1)) - p8_camx, right = floor(max(x0, x1)) - p8_camx;
	float top = floor(min(y0, y1)) - p8_camy, bottom = floor(max(y0, y1)) - p8_camy;
	float colors = p8_shape_colors(c);
	for (float y = p8_cly0; y < p8_cly1; ++y)
	{
		if (y < top || y > bottom) p8_shape_span(p8_clx0, p8_clx1 - 1, y, colors);
		else
		{
			p8_shape_span(p8_clx0, left - 1, y, colors);
			p8_shape_span(right + 1, p8_clx1 - 1, y, colors);
		}
	}
}
float p8_line_slope(float a0, float a1, float b0, float b1)
{
	if (a0 == a1) return 0;
	float run = fabs(a1 - a0), rise = fabs(b1 - b0) * 256;
	float high = floor(rise / run);
	float slope = high * 256 + floor((rise - high * run) * 256 / run);
	return (((a1 < a0) != (b1 < b0)) ? -slope : slope);
}
float p8_line_offset(float distance, float slope)
{
	// Byte products keep the rounded 16.16 offset exact across a clipped line.
	float high = floor(slope / 256);
	float low = slope - high * 256;
	return floor((distance * high + floor(distance * low / 256) + 128) / 256);
}
void p8_line(float x0, float y0, float x1, float y1, float c)
{
	x0 = floor(x0); y0 = floor(y0); x1 = floor(x1); y1 = floor(y1);
	p8_line_x = x1; p8_line_y = y1; p8_line_state -= p8_line_state & 1;
	x0 -= p8_camx; y0 -= p8_camy; x1 -= p8_camx; y1 -= p8_camy;
	if (max(x0, x1) < p8_clx0 || min(x0, x1) >= p8_clx1 || max(y0, y1) < p8_cly0 || min(y0, y1) >= p8_cly1) return;
	float colors = p8_shape_colors(c);
	if (y0 == y1)
	{
		p8_shape_span(min(x0, x1), max(x0, x1), y0, colors);
		return;
	}
	if (x0 == x1)
	{
		float yl = max(min(y0, y1), p8_cly0), yh = min(max(y0, y1), p8_cly1 - 1);
		if (!p8_fillp_mask && p8_bitplane == 255 && p8_scr_page == 0x60 && !p8_mapped_display)
		{
			float col = colors & 15;
			entity dr = p8_rows[yl];
			for (float y = yl; y <= yh; ++y) { p8_pxs(dr, x0, col); dr = dr.p8_nx; }
			p8_scr_dirty = 1;
			return;
		}
		for (float y = yl; y <= yh; ++y) p8_plot_shape(x0, y, colors);
		return;
	}
	bool steep = fabs(y1 - y0) > fabs(x1 - x0);
	float a0 = ((steep) ? y0 : x0), a1 = ((steep) ? y1 : x1);
	float b0 = ((steep) ? x0 : y0), b1 = ((steep) ? x1 : y1);
	float first = max(min(a0, a1), ((steep) ? p8_cly0 : p8_clx0));
	float last = min(max(a0, a1), ((steep) ? p8_cly1 : p8_clx1) - 1);
	// The rasterizer anchors the quantized slope at the upper endpoint.
	float start_a = ((y0 <= y1) ? a0 : a1), start_b = ((y0 <= y1) ? b0 : b1);
	float slope = p8_line_slope(a0, a1, b0, b1);
	for (float a = first; a <= last; ++a)
	{
		float b = start_b + p8_line_offset(a - start_a, slope);
		float x = ((steep) ? b : a), y = ((steep) ? a : b);
		if (p8_in_clip(x, y)) p8_plot_shape(x, y, colors);
	}
}
float p8_round_rect_extent(float r, float depth, bool column)
{
	float factor = 2 * r - depth;
	float offset = ((column) ? r - depth : 0);
	float squared = depth * factor;
	float extent = ((column) ? floor(sqrt(max(0, squared + offset - 1))) : floor(sqrt(squared) + 0.5));
	if (r < 1024) return extent;

	// Compare against the integer square threshold without rounding either product.
	float factor2 = extent - !column;
	float residual = (depth * floor(factor / 256) - extent * floor(factor2 / 256)) * 256
		+ depth * (factor & 255) - extent * (factor2 & 255) + offset - 1;
	if (extent && residual < 0) return extent - 1;
	if (residual >= extent + factor2 + 1) return extent + 1;
	return extent;
}
void p8_round_rect(float x, float y, float w, float h, float radius, float fill, float invert)
{
	// The camera-relative origin is a signed 16-bit pixel coordinate.
	float left = ((floor(x) - p8_camx + 32768) & 65535) - 32768;
	float top = ((floor(y) - p8_camy + 32768) & 65535) - 32768;
	float right = left + w - 1, bottom = top + h - 1;
	float colors = p8_shape_colors(p8_pen);
	float first = max(top, p8_cly0), last = min(bottom, p8_cly1 - 1);
	if (w <= 0 || h <= 0)
	{
		if (invert)
			for (float row = p8_cly0; row < p8_cly1; ++row)
				p8_shape_span(p8_clx0, p8_clx1 - 1, row, colors);
		return;
	}

	radius = max(0, min(radius, floor((min(w, h) - 2) / 2)));
	// Rounded corners use a circle of radius r+1, sampled along both axes.
	float r = radius ? radius + 1 : 0;
	if (invert) { first = p8_cly0; last = p8_cly1 - 1; }
	for (float row = first; row <= last; ++row)
	{
		if (row < top || row > bottom)
		{
			p8_shape_span(p8_clx0, p8_clx1 - 1, row, colors);
			continue;
		}
		float d = min(r, min(row - top, bottom - row));
		float extent = p8_round_rect_extent(r, d, false);
		if (fill)
		{
			// A column contributes to this row when its edge rounds to here or farther out.
			extent = max(extent, p8_round_rect_extent(r, d, true));
			float inset = r - extent;
			if (invert)
			{
				p8_shape_span(p8_clx0, left + inset - 1, row, colors);
				p8_shape_span(right - inset + 1, p8_clx1 - 1, row, colors);
			}
			else p8_shape_span(left + inset, right - inset, row, colors);
		}
		else
		{
			float lx = left + r - extent, rx = right - r + extent;
			if (p8_in_clip(lx, row)) p8_plot_shape(lx, row, colors);
			if (p8_in_clip(rx, row)) p8_plot_shape(rx, row, colors);
		}
	}
	if (fill) return;
	for (float col = max(left, p8_clx0); col <= min(right, p8_clx1 - 1); ++col)
	{
		float d = min(r, min(col - left, right - col));
		float inset = r - p8_round_rect_extent(r, d, false);
		float ty = top + inset, by = bottom - inset;
		if (p8_in_clip(col, ty)) p8_plot_shape(col, ty, colors);
		if (p8_in_clip(col, by)) p8_plot_shape(col, by, colors);
	}
}
void p8_ellipse(float x0, float y0, float x1, float y1, float c, float fill, float invert)
{
	float left = min(x0, x1), right = max(x0, x1), top = min(y0, y1), bottom = max(y0, y1);
	float rx = floor((right - left) / 2), ry = floor((bottom - top) / 2);
	if (!rx || !ry)
	{
		p8_rectfill(left, top, right, bottom, c, fill && invert);
		return;
	}
	left -= p8_camx; right -= p8_camx; top -= p8_camy; bottom -= p8_camy;
	float cx0 = left + rx, cx1 = right - rx, cy0 = top + ry, cy1 = bottom - ry;
	float colors = p8_shape_colors(c);
	float first = ((invert) ? p8_cly0 : max(top, p8_cly0));
	float last = ((invert) ? p8_cly1 - 1 : min(bottom, p8_cly1 - 1));
	for (float y = first; y <= last; ++y)
	{
		if (y < top || y > bottom)
		{
			p8_shape_span(p8_clx0, p8_clx1 - 1, y, colors);
			continue;
		}
		float d = max(0, max(cy0 - y, y - cy1)), dy = d / ry;
		float dx = floor(rx * sqrt(max(0, 1 - dy * dy)) + 0.5);
		if (!fill)
		{
			if (p8_in_clip(cx0 - dx, y)) p8_plot_shape(cx0 - dx, y, colors);
			if (p8_in_clip(cx1 + dx, y)) p8_plot_shape(cx1 + dx, y, colors);
			continue;
		}
		// Include the pixels rounded onto this row by the column pass.
		float edge = max(0, d - 0.5) / ry;
		dx = max(dx, floor(rx * sqrt(max(0, 1 - edge * edge))));
		if (invert)
		{
			p8_shape_span(p8_clx0, cx0 - dx - 1, y, colors);
			p8_shape_span(cx1 + dx + 1, p8_clx1 - 1, y, colors);
		}
		else p8_shape_span(cx0 - dx, cx1 + dx, y, colors);
	}
	if (fill) return;
	for (float x = max(left, p8_clx0); x <= min(right, p8_clx1 - 1); ++x)
	{
		float dx = max(0, max(cx0 - x, x - cx1)) / rx;
		float dy = floor(ry * sqrt(max(0, 1 - dx * dx)) + 0.5);
		if (p8_in_clip(x, cy0 - dy)) p8_plot_shape(x, cy0 - dy, colors);
		if (p8_in_clip(x, cy1 + dy)) p8_plot_shape(x, cy1 + dy, colors);
	}
}
void p8_circle(float cx, float cy, float r, float c, float fill, float invert)
{
	if (r < 0) return;
	cx = floor(cx); cy = floor(cy);
	float extra = ((p8_draw_misc & 2) && r - floor(r) >= 0.5);
	r = floor(r);
	p8_ellipse(cx - r, cy - r, cx + r + extra, cy + r + extra, c, fill, invert);
}
void p8_blit(float sx, float sy, float sw, float sh, float dx, float dy, float dw, float dh, float fx, float fy)
{
	sx = floor(sx); sy = floor(sy); sw = floor(sw); sh = floor(sh); dx = floor(dx); dy = floor(dy); dw = floor(dw); dh = floor(dh);
	if (dw < 0) { dx += dw; dw = -dw; fx = !fx; }
	if (dh < 0) { dy += dh; dh = -dh; fy = !fy; }
	if (sx < 0 || sy < 0 || sx >= 128 || sy >= 128) return;
	if (dw <= 0 || dh <= 0 || sw <= 0 || sh <= 0) return;
	float srcw = min(sw, 128 - sx), srch = min(sh, 128 - sy);
	float j0 = max(0, p8_cly0 + p8_camy - dy), j1 = min(dh, p8_cly1 + p8_camy - dy);
	float i0 = max(0, p8_clx0 + p8_camx - dx), i1 = min(dw, p8_clx1 + p8_camx - dx);
	if (j0 >= j1 || i0 >= i1) return;
	p8_steps += min(1000, floor((j1 - j0) * (i1 - i0) / 64));
	float dsx = dx - p8_camx, dsy = dy - p8_camy;
	// Fast path for 1:1 unscaled spr/sspr (handles multi-tile, fractional, clipped, and flipped sprites via 8-px chunks)
	if (dw == sw && dh == sh && !(p8_fillp_flags & 2) && p8_bitplane == 255 && p8_gfx_page < 128 && p8_scr_page < 128 && p8_gfx_page != p8_scr_page)
	{
		j1 = min(j1, srch); i1 = min(i1, srcw);
		if (j0 >= j1 || i0 >= i1) return;
		if (p8_pal_dirty) p8_sync_pal();
		float std_g = (p8_gfx_page == 0), std_s = (p8_scr_page == 0x60 && !p8_mapped_display);
		float span = i1 - i0;
		entity sr_link = ((std_g) ? p8_gfx[sy + ((fy) ? (srch - 1 - j0) : j0)] : NULL);
		entity dr_link = ((std_s) ? p8_rows[dsy + j0] : NULL);
		for (float j = j0; j < j1; ++j)
		{
			entity sr = ((std_g) ? sr_link : p8_sprite_row(sy + ((fy) ? (srch - 1 - j) : j)));
			entity dr = ((std_s) ? dr_link : p8_screen_row(dsy + j));
			if (!fx)
			{
				if (span >= 8)
				{
					float i = i0;
					while (i < i1 && ((sx + i) & 7) != 0)
					{
						float c = p8_pmap[p8_pxg(sr, sx + i)];
						if (c >= 0) p8_pxs(dr, dsx + i, c);
						i += 1;
					}
					while (i + 8 <= i1)
					{
						p8_row_read8(sr, (sx + i) * 0.125);
						p8_row_blit8_at(dr, dsx + i);
						i += 8;
					}
					while (i < i1)
					{
						float c = p8_pmap[p8_pxg(sr, sx + i)];
						if (c >= 0) p8_pxs(dr, dsx + i, c);
						i += 1;
					}
				}
				else
				{
					for (float i = i0; i < i1; ++i)
					{
						float c = p8_pmap[p8_pxg(sr, sx + i)];
						if (c >= 0) p8_pxs(dr, dsx + i, c);
					}
				}
			}
			else
			{
				float rbase = sx + srcw - 1;
				if (span >= 8)
				{
					float i = i0;
					while (i < i1 && (((rbase - i) & 7) != 7 || i + 8 > i1))
					{
						float c = p8_pmap[p8_pxg(sr, rbase - i)];
						if (c >= 0) p8_pxs(dr, dsx + i, c);
						i += 1;
					}
					while (i + 8 <= i1)
					{
						p8_row_read8(sr, (rbase - i - 7) * 0.125);
						float tb;
						tb = p8_b0; p8_b0 = p8_b7; p8_b7 = tb;
						tb = p8_b1; p8_b1 = p8_b6; p8_b6 = tb;
						tb = p8_b2; p8_b2 = p8_b5; p8_b5 = tb;
						tb = p8_b3; p8_b3 = p8_b4; p8_b4 = tb;
						p8_row_blit8_at(dr, dsx + i);
						i += 8;
					}
					while (i < i1)
					{
						float c = p8_pmap[p8_pxg(sr, rbase - i)];
						if (c >= 0) p8_pxs(dr, dsx + i, c);
						i += 1;
					}
				}
				else
				{
					for (float i = i0; i < i1; ++i)
					{
						float c = p8_pmap[p8_pxg(sr, rbase - i)];
						if (c >= 0) p8_pxs(dr, dsx + i, c);
					}
				}
			}
			if (std_g) sr_link = ((fy) ? sr_link.p8_apv : sr_link.p8_nx);
			if (std_s) dr_link = dr_link.p8_nx;
		}
		if (std_s) p8_scr_dirty = 1; else p8_video_dirty(p8_scr_page);
		return;
	}
	// Fast path for exact integer-upscaled sspr (e.g. scaled outline text in elephant.p8): loop over source pixels & skip transparent blocks
	if (dw >= sw * 2 && dh >= sh * 2 && p8_scr_page == 96 && !p8_mapped_display && p8_gfx_page == 0
		&& !(p8_fillp_flags & 2) && p8_bitplane == 255)
	{
		float scx = floor(dw / sw), scy = floor(dh / sh);
		if (scx * sw == dw && scy * sh == dh)
		{
			for (float v = 0; v < srch; ++v)
			{
				float py = sy + ((fy) ? (srch - 1 - v) : v);
				float ry0 = max(p8_cly0, dsy + v * scy);
				float ry1 = min(p8_cly1 - 1, dsy + (v + 1) * scy - 1);
				if (ry0 > ry1) continue;
				entity srow = p8_gfx[py];
				for (float u = 0; u < srcw; ++u)
				{
					float px = sx + ((fx) ? (srcw - 1 - u) : u);
					float c = p8_pxg(srow, px);
					if (p8_palt[c]) continue;
					float rx0 = max(p8_clx0, dsx + u * scx);
					float rx1 = min(p8_clx1 - 1, dsx + (u + 1) * scx - 1);
					if (rx0 > rx1) continue;
					float cc = p8_dpal[c] & 15;
					for (float ry = ry0; ry <= ry1; ++ry) { p8_row_fill_span(p8_rows[ry], rx0, rx1, cc); p8_dirty[ry] = 1; }
					p8_scr_dirty = 1;
				}
			}
			return;
		}
	}
	// Sample the center of each destination pixel with 16.16 source steps.
	float xstep = floor(sw * 65536 / dw), ystep = floor(sh * 65536 / dh);
	if (sw <= 128 && sh <= 128 && !(p8_fillp_flags & 2) && p8_bitplane == 255 && p8_gfx_page == 0 && p8_scr_page == 0x60 && !p8_mapped_display)
	{
		float hx0 = floor(xstep / 2), hy0 = floor(ystep / 2);
		float uy = j0 * ystep + hy0, ux0 = i0 * xstep + hx0;
		float last_py = -100;
		entity row0 = NULL, drow0 = p8_rows[dsy + j0];
		for (float j = j0; j < j1; ++j)
		{
			float v = (uy / 65536) & 255;
			uy += ystep;
			if (v < srch)
			{
				if (fy) v = srch - 1 - v;
				float py = sy + v;
				if (py != last_py)
				{
					row0 = ((py == last_py + 1) ? row0.p8_nx : ((py == last_py - 1) ? row0.p8_apv : p8_gfx[py]));
					last_py = py;
				}
				float ux = ux0, last_px = -1, last_c = -1, dxp = dsx + i0, ldslot = -1;
				.float dft = p8_s0t, dfn = p8_s0n;
				for (float i = i0; i < i1; ++i)
				{
					float u = (ux / 65536) & 255;
					ux += xstep;
					if (u < srcw)
					{
						if (fx) u = srcw - 1 - u;
						float px = sx + u;
						if (px != last_px)
						{
							last_px = px;
							float sc0 = p8_pxg(row0, px);
							P8_PMAP_GET(sc0, last_c);
						}
						if (last_c >= 0)
						{
							float dslot = (dxp / 2) & 63;
							if (dslot != ldslot) { ldslot = dslot; p8_slotf(dslot); dft = p8_gft; dfn = p8_gfn; }
							if (dxp & 1) drow0.(dfn) = last_c; else drow0.(dft) = last_c;
						}
					}
					dxp += 1;
				}
			}
			drow0 = drow0.p8_nx;
		}
		p8_scr_dirty = 1;
		return;
	}
	for (float j = j0; j < j1; ++j)
	{
		float v = floor((j * ystep + floor(ystep / 2)) / 65536);
		if (v >= srch) continue;
		if (fy) v = srch - 1 - v;
		float py = sy + v;
		float dpy = dsy + j;
		entity row = p8_sprite_row(py);
		entity drow = p8_screen_row(dpy);
		for (float i = i0; i < i1; ++i)
		{
			float u = floor((i * xstep + floor(xstep / 2)) / 65536);
			if (u >= srcw) continue;
			if (fx) u = srcw - 1 - u;
			float px = sx + u;
			float color = ((row) ? p8_pxg(row, px) : p8_video_get(p8_gfx_page, px, py));
			color = p8_sprite_color(color, dsx + i, dpy);
			if (color < 0) continue;
			if (drow && p8_bitplane == 255) p8_pxs(drow, dsx + i, color);
			else p8_putpx(dsx + i, dpy, color);
		}
	}
	p8_video_dirty(p8_scr_page);
}
void p8_spr(float n, float x, float y, float w, float h, float fx, float fy)
{
	n = floor(n); if (n < 0 || n > 255 || w <= 0 || h <= 0) return;
	float dsx = floor(x) - p8_camx, dsy = floor(y) - p8_camy;
	float sw = floor(w * 8), sh = floor(h * 8);
	if (sw <= 0 || sh <= 0) return;
	if (dsx + sw <= p8_clx0 || dsx >= p8_clx1 || dsy + sh <= p8_cly0 || dsy >= p8_cly1) return;
	// Fast path for 1x1 sprites & map tiles (reads 8 pixels in 1 switch instead of 8 p8_slotf calls)
	if (w == 1 && h == 1 && !(p8_fillp_flags & 2) && p8_bitplane == 255
		&& p8_gfx_page < 128 && p8_scr_page < 128 && p8_gfx_page != p8_scr_page
		&& dsx >= p8_clx0 && dsx + 8 <= p8_clx1)
	{
		if (p8_pal_dirty) p8_sync_pal();
		float sx_ch = n - 16 * floor(n / 16);
		float sy0 = floor(n / 16) * 8;
		float j0 = max(0, p8_cly0 - dsy), j1 = min(8, p8_cly1 - dsy);
		float std_g = (p8_gfx_page == 0), std_s = (p8_scr_page == 0x60 && !p8_mapped_display);
		if (std_g && std_s)
		{
			entity sr = p8_gfx[sy0 + ((fy) ? (7 - j0) : j0)];
			entity dr = p8_rows[dsy + j0];
			for (float j = j0; j < j1; ++j)
			{
				p8_row_read8(sr, sx_ch);
				if (fx)
				{
					float tb;
					tb = p8_b0; p8_b0 = p8_b7; p8_b7 = tb;
					tb = p8_b1; p8_b1 = p8_b6; p8_b6 = tb;
					tb = p8_b2; p8_b2 = p8_b5; p8_b5 = tb;
					tb = p8_b3; p8_b3 = p8_b4; p8_b4 = tb;
				}
				p8_row_blit8_at(dr, dsx);
				sr = ((fy) ? sr.p8_apv : sr.p8_nx);
				dr = dr.p8_nx;
			}
			p8_scr_dirty = 1;
			return;
		}
		for (float j = j0; j < j1; ++j)
		{
			float py = sy0 + ((fy) ? (7 - j) : j);
			entity sr = ((std_g) ? p8_gfx[py] : p8_sprite_row(py));
			entity dr = ((std_s) ? p8_rows[dsy + j] : p8_screen_row(dsy + j));
			p8_row_read8(sr, sx_ch);
			if (fx)
			{
				float tb;
				tb = p8_b0; p8_b0 = p8_b7; p8_b7 = tb;
				tb = p8_b1; p8_b1 = p8_b6; p8_b6 = tb;
				tb = p8_b2; p8_b2 = p8_b5; p8_b5 = tb;
				tb = p8_b3; p8_b3 = p8_b4; p8_b4 = tb;
			}
			p8_row_blit8_at(dr, dsx);
		}
		p8_video_dirty(p8_scr_page);
		return;
	}
	p8_blit((n - 16 * floor(n / 16)) * 8, floor(n / 16) * 8, sw, sh, x, y, sw, sh, fx, fy);
}
float p8_peek(float a);
void p8_poke(float a, float v);
float p8_map_cols() { return ((p8_map_width) ? p8_map_width : 256); }
float p8_map_base()
{
	float page = p8_map_page;
	if (page < 0x20) page += 0x20;
	return page * 256;
}
float p8_map_rows()
{
	float base = p8_map_base();
	return floor((((base >= 0x8000) ? 0x10000 : 0x4000) - base) / p8_map_cols());
}
float p8_map_address(float x, float y)
{
	float width = p8_map_cols(), base = p8_map_base();
	float height = floor((((base >= 0x8000) ? 0x10000 : 0x4000) - base) / width);
	if (x < 0 || y < 0 || x >= width || y >= height) return -1;
	return base + y * width + x;
}
float p8_mget(float x, float y)
{
	x = floor(x); y = floor(y);
	if (p8_map_page == 32 && p8_map_width == 128)
	{
		if (x < 0 || y < 0 || x >= 128 || y >= 64) return p8_oob_pixel(0x5a);
		if (y < 32) return p8_pxg(p8_maprow[y], x);
		return p8_video_peek(0, 0x1000 + (y - 32) * 128 + x);
	}
	float addr = p8_map_address(x, y);
	if (addr < 0) return p8_oob_pixel(0x5a);
	// The low map region continues into the physical sprite sheet at 0x1000.
	if (addr >= 0x3000 && addr < 0x4000) return p8_video_peek(0, addr - 0x2000);
	return p8_peek(addr);
}
void p8_mset(float x, float y, float v)
{
	float addr = p8_map_address(floor(x), floor(y));
	if (addr < 0) return;
	if (addr >= 0x3000 && addr < 0x4000) p8_video_poke(0, addr - 0x2000, floor(v) & 255);
	else p8_poke(addr, v);
}
void p8_map(float cx, float cy, float sx, float sy, float cw, float ch, float layers)
{
	cx = floor(cx); cy = floor(cy); sx = floor(sx); sy = floor(sy); cw = floor(cw); ch = floor(ch); layers = floor(layers);
	float std_map = (p8_map_page == 32 && p8_map_width == 128);
	float draw0 = p8_draw_misc & 8;
	float dsy0 = sy - p8_camy, dsx0 = sx - p8_camx;
	float j0 = max(0, floor((p8_cly0 - dsy0) / 8)), j1 = min(ch, ceil((p8_cly1 - dsy0) / 8));
	float i0 = max(0, floor((p8_clx0 - dsx0) / 8)), i1 = min(cw, ceil((p8_clx1 - dsx0) / 8));
	if (j1 <= j0 || i1 <= i0) return;
	p8_steps += min(2000, floor((j1 - j0) * (i1 - i0) / 4));
	for (float j = j0; j < j1; ++j)
	{
		float my = cy + j;
		entity mrow = ((std_map && my >= 0 && my < 32) ? p8_maprow[my] : NULL);
		for (float i = i0; i < i1; ++i)
		{
			float mx = cx + i;
			float t = ((mrow && mx >= 0 && mx < 128) ? p8_pxg(mrow, mx) : p8_mget(mx, my));
			if (!t && !draw0) continue;
			if (layers && !(p8_gff[t] & layers)) continue;
			p8_spr(t, sx + i * 8, sy + j * 8, 1, 1, 0, 0);
		}
	}
}
vector p8_tline_start(float origin, float delta, float skip)
{
	if (!skip)
	{
		float ow = ((origin >= 0 && origin < 16777216) ? (origin & 16777215) : floor(origin));
		float dw = ((delta >= 0 && delta < 16777216) ? (delta & 16777215) : floor(delta));
		return vec3(ow & 2047, ((origin - ow) * 65536) & 65535, ((delta - dw) * 65536) & 65535);
	}
	// Split fraction multiplication into byte products so skipping clipped pixels stays exact in QC floats.
	float whole = floor(delta), fraction = floor((delta - whole) * 65536);
	float low = (fraction & 255) * (skip & 255) + floor((origin - floor(origin)) * 65536);
	float high = floor(fraction / 256), skip_high = floor(skip / 256);
	float middle = floor(low / 256) + high * (skip & 255) + (fraction & 255) * skip_high;
	vector uv;
	uv.x = ((floor(origin) & 2047) + (whole & 2047) * (skip & 2047) + high * skip_high + floor(middle / 256)) & 2047;
	uv.y = (middle & 255) * 256 + (low & 255);
	uv.z = fraction;
	return uv;
}
void p8_tline_h(entity drow, vector span, vector u, vector v, vector dd, float layers)
{
	float maskx = (p8_tline_mx - 1) & 255, masky = (p8_tline_my - 1) & 255;
	float ox = p8_tline_ox, oy = p8_tline_oy, draw0 = p8_draw_misc & 8;
	float std_map = (p8_map_page == 32 && p8_map_width == 128), std_g = (p8_gfx_page == 0);
	float ux = u.x, uy = u.y, uz = u.z, vx = v.x, vy = v.y, vz = v.z;
	float dx = dd.x, dy = dd.y, hx = span.x, cnt = span.y, dir = span.z;
	float ltx = -1, lty = -1, tid = 0, t_ok = 0, ts_x = 0, ts_y = 0;
	float lsy = -100, lsrc = -1, lc = -1, lux = -1, lvx = -1, lmy = -100;
	float uy_lim = 65536 - uz, vy_lim = 65536 - vz, can_rep = (!dx && !dy);
	entity srow = NULL, mrow = NULL, column = p8_rows[hx];
	.entity next_column = ((dir > 0) ? p8_nx : p8_apv);
	if (!maskx && !masky && std_g)
	{
		if (std_map && ox >= 0 && ox < 128 && oy >= 0 && oy < 32) tid = p8_pxg(p8_maprow[oy], ox);
		else tid = p8_mget(ox, oy);
		if (!((tid || draw0) && (!layers || (p8_gff[tid] & layers)))) return;
		ts_x = (tid & 15) * 4;
		entity sr0 = p8_gfx[((tid / 16) & 15) * 8];
		entity sr1 = sr0.p8_nx, sr2 = sr1.p8_nx, sr3 = sr2.p8_nx;
		entity sr4 = sr3.p8_nx, sr5 = sr4.p8_nx, sr6 = sr5.p8_nx, sr7 = sr6.p8_nx;
		p8_slotf(ts_x); .float sf0t = p8_gft, sf0n = p8_gfn;
		p8_slotf(ts_x + 1); .float sf1t = p8_gft, sf1n = p8_gfn;
		p8_slotf(ts_x + 2); .float sf2t = p8_gft, sf2n = p8_gfn;
		p8_slotf(ts_x + 3); .float sf3t = p8_gft, sf3n = p8_gfn;
		// A single repeating tile needs only three integer bits per axis.
		// The sum of two 3.16 values is exact in a QuakeC float.
		ux = (ux & 7) * 65536 + uy; dx = (dx & 7) * 65536 + uz;
		vx = (vx & 7) * 65536 + vy; dy = (dy & 7) * 65536 + vz;
		while (cnt > 0)
		{
			float pos = (ux & 458752) + ((vx & 458752) * 0.125);
			if (pos != lux)
			{
				lux = pos;
				float kv = (vx / 65536) & 7;
				if (kv < 4) { if (kv < 2) srow = ((kv) ? sr1 : sr0); else srow = ((kv == 2) ? sr2 : sr3); }
				else { if (kv < 6) srow = ((kv == 4) ? sr4 : sr5); else srow = ((kv == 6) ? sr6 : sr7); }
				float ku = (ux / 65536) & 7, src0;
				if (ku < 4) { if (ku < 2) src0 = ((ku) ? srow.(sf0n) : srow.(sf0t)); else src0 = ((ku == 2) ? srow.(sf1t) : srow.(sf1n)); }
				else { if (ku < 6) src0 = ((ku == 4) ? srow.(sf2t) : srow.(sf2n)); else src0 = ((ku == 6) ? srow.(sf3t) : srow.(sf3n)); }
				if (src0 != lsrc) { lsrc = src0; P8_PMAP_GET(src0, lc); }
			}
			if (lc >= 0) drow.(column.p8_ft) = lc;
			column = column.(next_column);
			ux = (ux + dx) & 524287;
			vx = (vx + dy) & 524287;
			cnt -= 1;
		}
		p8_video_dirty(p8_scr_page);
				return;
	}
	while (cnt > 0)
	{
		if (ux != lux || vx != lvx)
		{
			lux = ux; lvx = vx;
			float tx = ((ux / 8) & maskx) + ox;
			float ty = ((vx / 8) & masky) + oy;
			if (tx != ltx || ty != lty)
			{
				ltx = tx; lty = ty;
				if (std_map && tx >= 0 && tx < 128 && ty >= 0 && ty < 32)
				{
					if (ty != lmy) { mrow = ((ty == lmy + 1) ? mrow.p8_nx : ((ty == lmy - 1) ? mrow.p8_apv : p8_maprow[ty])); lmy = ty; }
					tid = p8_pxg(mrow, tx);
				}
				else tid = p8_mget(tx, ty);
				t_ok = ((tid || draw0) && (!layers || (p8_gff[tid] & layers)));
				ts_x = (tid & 15) * 8; ts_y = ((tid / 16) & 15) * 8;
				lsy = -100;
			}
			if (t_ok)
			{
				float sy_px = ts_y + (vx & 7);
				if (sy_px != lsy)
				{
					if (std_g) srow = ((sy_px == lsy + 1) ? srow.p8_nx : ((sy_px == lsy - 1) ? srow.p8_apv : ((sy_px == lsy + 2) ? srow.p8_nx.p8_nx : p8_gfx[sy_px])));
					else srow = p8_sprite_row(sy_px);
					lsy = sy_px;
				}
				float src = p8_pxg(srow, ts_x + (ux & 7));
				if (src != lsrc) { lsrc = src; P8_PMAP_GET(src, lc); }
			}
		}
		if (t_ok && lc >= 0)
		{
			drow.(column.p8_ft) = lc;
			if (can_rep)
				while (cnt > 1 && uy < uy_lim && vy < vy_lim) { column = column.(next_column); cnt -= 1; uy += uz; vy += vz; drow.(column.p8_ft) = lc; }
		}
		else if (can_rep)
			while (cnt > 1 && uy < uy_lim && vy < vy_lim) { column = column.(next_column); cnt -= 1; uy += uz; vy += vz; }
		column = column.(next_column); cnt -= 1;
		uy += uz; ux += dx; if (uy >= 65536) { uy -= 65536; ux += 1; } ux = ux & 2047;
		vy += vz; vx += dy; if (vy >= 65536) { vy -= 65536; vx += 1; } vx = vx & 2047;
	}
		p8_video_dirty(p8_scr_page);
}
.float p8_tv_vdf, p8_tv_vmf;
#define P8_SAMPLE_VTILE(ty_off, d0, d1, d2, d3, d4, d5, d6, d7) \
	vty = oy + (ty_off); \
	tid = ((vtx_fast && vty >= 0 && vty < 32) ? p8_maprow[vty].(vmf) : p8_mget(vtx, vty)); \
	if ((tid || draw0) && (!layers || (p8_gff[tid] & layers))) { \
		any_ok = 1; \
		vsx_px = (tid & 15) * 8 + u_sub; \
		p8_slotf((vsx_px / 2) & 63); vsf = ((vsx_px & 1) ? p8_gfn : p8_gft); \
		vr = p8_gfx[((tid / 16) & 15) * 8]; \
		s = vr.(vsf); P8_PMAP_GET(s, d0); vr = vr.p8_nx; \
		s = vr.(vsf); P8_PMAP_GET(s, d1); vr = vr.p8_nx; \
		s = vr.(vsf); P8_PMAP_GET(s, d2); vr = vr.p8_nx; \
		s = vr.(vsf); P8_PMAP_GET(s, d3); vr = vr.p8_nx; \
		s = vr.(vsf); P8_PMAP_GET(s, d4); vr = vr.p8_nx; \
		s = vr.(vsf); P8_PMAP_GET(s, d5); vr = vr.p8_nx; \
		s = vr.(vsf); P8_PMAP_GET(s, d6); vr = vr.p8_nx; \
		s = vr.(vsf); P8_PMAP_GET(s, d7); \
	} else { d0 = d1 = d2 = d3 = d4 = d5 = d6 = d7 = -1; }
void p8_tline_v_col8(entity vrow, vector v, vector dc, vector tu, float layers, float vtx_fast)
{
	.float vdf = p8_tv_vdf, vmf = p8_tv_vmf, vsf = p8_s0t;
	float vx = v.x, vy = v.y, vz = v.z, dy = dc.x, cnt = dc.y, oy = dc.z;
	float vtx = tu.x, u_sub = tu.y, draw0 = tu.z, vty, tid, vsx_px, s, any_ok = 0;
	float c0, c1, c2, c3, c4, c5, c6, c7, k, c;
	entity vr;
	P8_SAMPLE_VTILE(0, c0, c1, c2, c3, c4, c5, c6, c7)
	if (!any_ok) return;
	if (!dy)
	{
		float vy_lim = 65536 - vz;
		while (cnt > 0)
		{
			k = vx & 7;
			if (k < 4) { if (k < 2) c = ((k) ? c1 : c0); else c = ((k == 2) ? c2 : c3); }
			else { if (k < 6) c = ((k == 4) ? c4 : c5); else c = ((k == 6) ? c6 : c7); }
			if (c >= 0) { vrow.(vdf) = c; while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; vrow.(vdf) = c; } }
			else while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; }
			if (cnt <= 1) break;
			cnt -= 1; vy += vz - 65536; vx += 1; vrow = vrow.p8_nx;
		}
	}
	else
	{
		while (cnt > 0)
		{
			k = vx & 7;
			if (k < 4) { if (k < 2) c = ((k) ? c1 : c0); else c = ((k == 2) ? c2 : c3); }
			else { if (k < 6) c = ((k == 4) ? c4 : c5); else c = ((k == 6) ? c6 : c7); }
			if (c >= 0) vrow.(vdf) = c;
			cnt -= 1; if (cnt <= 0) break;
			vy += vz; vx += dy; if (vy >= 65536) { vy -= 65536; vx += 1; }
			vrow = vrow.p8_nx;
		}
	}
	p8_scr_dirty = 1;
}
void p8_tline_v_col16(entity vrow, vector v, vector dc, vector tu, float layers, float vtx_fast)
{
	.float vdf = p8_tv_vdf, vmf = p8_tv_vmf, vsf = p8_s0t;
	float vx = v.x, vy = v.y, vz = v.z, dy = dc.x, cnt = dc.y, oy = dc.z;
	float vtx = tu.x, u_sub = tu.y, draw0 = tu.z, vty, tid, vsx_px, s, any_ok = 0;
	float c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, k, c;
	entity vr;
	P8_SAMPLE_VTILE(0, c0, c1, c2, c3, c4, c5, c6, c7)
	P8_SAMPLE_VTILE(1, c8, c9, c10, c11, c12, c13, c14, c15)
	if (!any_ok) return;
	if (!dy)
	{
		float vy_lim = 65536 - vz;
		while (cnt > 0)
		{
			k = vx & 15;
			if (k < 8)
			{
				if (k < 4) { if (k < 2) c = ((k) ? c1 : c0); else c = ((k == 2) ? c2 : c3); }
				else { if (k < 6) c = ((k == 4) ? c4 : c5); else c = ((k == 6) ? c6 : c7); }
			}
			else
			{
				if (k < 12) { if (k < 10) c = ((k == 8) ? c8 : c9); else c = ((k == 10) ? c10 : c11); }
				else { if (k < 14) c = ((k == 12) ? c12 : c13); else c = ((k == 14) ? c14 : c15); }
			}
			if (c >= 0) { vrow.(vdf) = c; while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; vrow.(vdf) = c; } }
			else while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; }
			if (cnt <= 1) break;
			cnt -= 1; vy += vz - 65536; vx += 1; vrow = vrow.p8_nx;
		}
	}
	else
	{
		while (cnt > 0)
		{
			k = vx & 15;
			if (k < 8)
			{
				if (k < 4) { if (k < 2) c = ((k) ? c1 : c0); else c = ((k == 2) ? c2 : c3); }
				else { if (k < 6) c = ((k == 4) ? c4 : c5); else c = ((k == 6) ? c6 : c7); }
			}
			else
			{
				if (k < 12) { if (k < 10) c = ((k == 8) ? c8 : c9); else c = ((k == 10) ? c10 : c11); }
				else { if (k < 14) c = ((k == 12) ? c12 : c13); else c = ((k == 14) ? c14 : c15); }
			}
			if (c >= 0) vrow.(vdf) = c;
			cnt -= 1; if (cnt <= 0) break;
			vy += vz; vx += dy; if (vy >= 65536) { vy -= 65536; vx += 1; }
			vrow = vrow.p8_nx;
		}
	}
	p8_scr_dirty = 1;
}
void p8_tline_v_col32(entity vrow, vector v, vector dc, vector tu, float layers, float vtx_fast)
{
	.float vdf = p8_tv_vdf, vmf = p8_tv_vmf, vsf = p8_s0t;
	float vx = v.x, vy = v.y, vz = v.z, dy = dc.x, cnt = dc.y, oy = dc.z;
	float vtx = tu.x, u_sub = tu.y, draw0 = tu.z, vty, tid, vsx_px, s, any_ok = 0;
	float c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15;
	float c16, c17, c18, c19, c20, c21, c22, c23, c24, c25, c26, c27, c28, c29, c30, c31, k, c;
	entity vr;
	P8_SAMPLE_VTILE(0, c0, c1, c2, c3, c4, c5, c6, c7)
	P8_SAMPLE_VTILE(1, c8, c9, c10, c11, c12, c13, c14, c15)
	P8_SAMPLE_VTILE(2, c16, c17, c18, c19, c20, c21, c22, c23)
	P8_SAMPLE_VTILE(3, c24, c25, c26, c27, c28, c29, c30, c31)
	if (!any_ok) return;
	#define P8_PICK32() \
		k = vx & 31; \
		if (k < 16) { \
			if (k < 8) { if (k < 4) { if (k < 2) c = ((k) ? c1 : c0); else c = ((k == 2) ? c2 : c3); } else { if (k < 6) c = ((k == 4) ? c4 : c5); else c = ((k == 6) ? c6 : c7); } } \
			else { if (k < 12) { if (k < 10) c = ((k == 8) ? c8 : c9); else c = ((k == 10) ? c10 : c11); } else { if (k < 14) c = ((k == 12) ? c12 : c13); else c = ((k == 14) ? c14 : c15); } } \
		} else { \
			if (k < 24) { if (k < 20) { if (k < 18) c = ((k == 16) ? c16 : c17); else c = ((k == 18) ? c18 : c19); } else { if (k < 22) c = ((k == 20) ? c20 : c21); else c = ((k == 22) ? c22 : c23); } } \
			else { if (k < 28) { if (k < 26) c = ((k == 24) ? c24 : c25); else c = ((k == 26) ? c26 : c27); } else { if (k < 30) c = ((k == 28) ? c28 : c29); else c = ((k == 30) ? c30 : c31); } } \
		}
	if (!dy)
	{
		float vy_lim = 65536 - vz;
		while (cnt > 0)
		{
			P8_PICK32()
			if (c >= 0) { vrow.(vdf) = c; while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; vrow.(vdf) = c; } }
			else while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; }
			if (cnt <= 1) break;
			cnt -= 1; vy += vz - 65536; vx += 1; vrow = vrow.p8_nx;
		}
	}
	else
	{
		while (cnt > 0)
		{
			P8_PICK32()
			if (c >= 0) vrow.(vdf) = c;
			cnt -= 1; if (cnt <= 0) break;
			vy += vz; vx += dy; if (vy >= 65536) { vy -= 65536; vx += 1; }
			vrow = vrow.p8_nx;
		}
	}
	#undef P8_PICK32
	p8_scr_dirty = 1;
}
#undef P8_SAMPLE_VTILE
void p8_tline_v(float x0, vector span, vector u, vector v, vector dd, float layers)
{
	float maskx = (p8_tline_mx - 1) & 255, masky = (p8_tline_my - 1) & 255;
	float ox = p8_tline_ox, oy = p8_tline_oy, draw0 = p8_draw_misc & 8;
	float vstd_map = (p8_map_page == 32 && p8_map_width == 128), vstd_g = (p8_gfx_page == 0);
	float vt_ok = 0, vts_x = 0, vts_y = 0, vlsy = -100, vlsx = -1, vlsrc = -1, vlc = -1;
	float ltx = -1, lty = -1, tid = 0;
	float ux = u.x, uy = u.y, uz = u.z, vx = v.x, vy = v.y, vz = v.z;
	float dx = dd.x, dy = dd.y, cnt = span.y, dir = span.z;
	.float vdf = p8_rows[x0].p8_ft, vsf = p8_s0t;
	entity vsrow = NULL, vrow = p8_rows[span.x];
	if (!dx && !uz)
	{
		float vtx = ((ux / 8) & maskx) + ox;
		float u_sub = ux & 7;
		float vtx_fast = (vstd_map && vtx >= 0 && vtx < 128), vlmy = -100;
		.float vmf = p8_s0t;
		if (vtx_fast) vmf = p8_rows[vtx].p8_ft;
		if (dir > 0 && vstd_g && ((masky == 0 && cnt >= 6) || (masky == 1 && cnt >= 12) || (masky == 3 && cnt >= 28)))
		{
			p8_tv_vdf = vdf; p8_tv_vmf = vmf;
			vector tv_v = vec3(vx, vy, vz);
			vector tv_dc = vec3(dy, cnt, oy);
			vector tv_tu = vec3(vtx, u_sub, draw0);
			if (masky == 0) p8_tline_v_col8(vrow, tv_v, tv_dc, tv_tu, layers, vtx_fast);
			else if (masky == 1) p8_tline_v_col16(vrow, tv_v, tv_dc, tv_tu, layers, vtx_fast);
			else p8_tline_v_col32(vrow, tv_v, tv_dc, tv_tu, layers, vtx_fast);
			return;
		}
		entity vmrow = NULL;
		if (!dy && dir > 0 && vstd_g)
		{
			float vy_lim = 65536 - vz, need_tile = 1;
			while (cnt > 0)
			{
				if (need_tile)
				{
					need_tile = 0;
					float vty = ((vx / 8) & masky) + oy;
					if (vty != lty)
					{
						lty = vty;
						if (vtx_fast && vty >= 0 && vty < 32)
						{
							if (vty != vlmy) { vmrow = ((vty == vlmy + 1) ? vmrow.p8_nx : ((vty == vlmy - 1) ? vmrow.p8_apv : p8_maprow[vty])); vlmy = vty; }
							tid = vmrow.(vmf);
						}
						else tid = p8_mget(vtx, vty);
						vt_ok = ((tid || draw0) && (!layers || (p8_gff[tid] & layers)));
						if (vt_ok)
						{
							vts_x = (tid & 15) * 8; vts_y = ((tid / 16) & 15) * 8;
							float vsx_px = vts_x + u_sub;
							if (vsx_px != vlsx) { vlsx = vsx_px; p8_slotf((vsx_px / 2) & 63); vsf = ((vsx_px & 1) ? p8_gfn : p8_gft); }
						}
					}
					if (vt_ok) vsrow = p8_gfx[vts_y + (vx & 7)];
				}
				else if (vt_ok) vsrow = vsrow.p8_nx;
				if (vt_ok)
				{
					float vsrc = vsrow.(vsf);
					if (vsrc != vlsrc) { vlsrc = vsrc; P8_PMAP_GET(vsrc, vlc); }
					if (vlc >= 0)
					{
						vrow.(vdf) = vlc;
						while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; vrow.(vdf) = vlc; }
					}
					else while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; }
				}
				else while (cnt > 1 && vy < vy_lim) { cnt -= 1; vy += vz; vrow = vrow.p8_nx; }
				if (cnt <= 1) break;
				cnt -= 1; vy += vz - 65536; vx = (vx + 1) & 2047;
				vrow = vrow.p8_nx;
				need_tile = ((vx & 7) == 0);
			}
			p8_scr_dirty = 1;
			return;
		}
		if (dir > 0 && vstd_g)
		{
			float vtile_base = -100;
			while (cnt > 0)
			{
				float tb = vx & 2040;
				if (tb != vtile_base)
				{
					vtile_base = tb;
					float vty = ((vx / 8) & masky) + oy;
					if (vty != lty)
					{
						lty = vty;
						if (vtx_fast && vty >= 0 && vty < 32)
						{
							if (vty != vlmy) { vmrow = ((vty == vlmy + 1) ? vmrow.p8_nx : ((vty == vlmy - 1) ? vmrow.p8_apv : p8_maprow[vty])); vlmy = vty; }
							tid = vmrow.(vmf);
						}
						else tid = p8_mget(vtx, vty);
						vt_ok = ((tid || draw0) && (!layers || (p8_gff[tid] & layers)));
						if (vt_ok)
						{
							vts_x = (tid & 15) * 8; vts_y = ((tid / 16) & 15) * 8;
							float vsx_px = vts_x + u_sub;
							if (vsx_px != vlsx) { vlsx = vsx_px; p8_slotf((vsx_px / 2) & 63); vsf = ((vsx_px & 1) ? p8_gfn : p8_gft); }
						}
						vlsy = -100;
					}
				}
				if (vt_ok)
				{
					float vsy_px = vts_y + (vx & 7);
					float dsy = vsy_px - vlsy;
					if (dsy == 1) vsrow = vsrow.p8_nx;
					else if (dsy == 2) vsrow = vsrow.p8_nx.p8_nx;
					else if (dsy == 3) vsrow = vsrow.p8_nx.p8_nx.p8_nx;
					else if (dsy) vsrow = p8_gfx[vsy_px];
					vlsy = vsy_px;
					float vsrc = vsrow.(vsf);
					if (vsrc != vlsrc) { vlsrc = vsrc; P8_PMAP_GET(vsrc, vlc); }
					if (vlc >= 0) vrow.(vdf) = vlc;
				}
				cnt -= 1;
				if (cnt <= 0) break;
				vy += vz; vx += dy; if (vy >= 65536) { vy -= 65536; vx += 1; } vx = vx & 2047;
				vrow = vrow.p8_nx;
			}
			p8_scr_dirty = 1;
			return;
		}
		float vy_lim2 = 65536 - vz;
		while (cnt > 0)
		{
			float vty = ((vx / 8) & masky) + oy;
			if (vty != lty)
			{
				lty = vty;
				if (vtx_fast && vty >= 0 && vty < 32)
				{
					if (vty != vlmy) { vmrow = ((vty == vlmy + 1) ? vmrow.p8_nx : ((vty == vlmy - 1) ? vmrow.p8_apv : p8_maprow[vty])); vlmy = vty; }
					tid = vmrow.(vmf);
				}
				else tid = p8_mget(vtx, vty);
				vt_ok = ((tid || draw0) && (!layers || (p8_gff[tid] & layers)));
				vts_x = (tid & 15) * 8; vts_y = ((tid / 16) & 15) * 8;
				float vsx_px = vts_x + u_sub;
				if (vsx_px != vlsx) { vlsx = vsx_px; p8_slotf((vsx_px / 2) & 63); vsf = ((vsx_px & 1) ? p8_gfn : p8_gft); }
				vlsy = -100;
			}
			if (vt_ok)
			{
				float vsy_px = vts_y + (vx & 7);
				if (vsy_px != vlsy)
				{
					if (vstd_g) vsrow = ((vsy_px == vlsy + 1) ? vsrow.p8_nx : ((vsy_px == vlsy + 2) ? vsrow.p8_nx.p8_nx : ((vsy_px == vlsy - 1) ? vsrow.p8_apv : p8_gfx[vsy_px])));
					else vsrow = p8_sprite_row(vsy_px);
					vlsy = vsy_px;
				}
				float vsrc = vsrow.(vsf);
				if (vsrc != vlsrc) { vlsrc = vsrc; P8_PMAP_GET(vsrc, vlc); }
				if (vlc >= 0) vrow.(vdf) = vlc;
			}
			if (!dy)
			{
				if (vt_ok && vlc >= 0)
					while (cnt > 1 && vy < vy_lim2) { cnt -= 1; vy += vz; vrow = ((dir > 0) ? vrow.p8_nx : vrow.p8_apv); vrow.(vdf) = vlc; }
				else
					while (cnt > 1 && vy < vy_lim2) { cnt -= 1; vy += vz; vrow = ((dir > 0) ? vrow.p8_nx : vrow.p8_apv); }
			}
			if (cnt <= 1) break;
			cnt -= 1;
			vy += vz; vx += dy; if (vy >= 65536) { vy -= 65536; vx += 1; } vx = vx & 2047;
			vrow = ((dir > 0) ? vrow.p8_nx : vrow.p8_apv);
		}
		p8_scr_dirty = 1;
		return;
	}
	while (cnt > 0)
	{
		float vtx2 = ((ux / 8) & maskx) + ox;
		float vty2 = ((vx / 8) & masky) + oy;
		if (vtx2 != ltx || vty2 != lty)
		{
			ltx = vtx2; lty = vty2;
			tid = ((vstd_map && vtx2 >= 0 && vtx2 < 128 && vty2 >= 0 && vty2 < 32) ? p8_pxg(p8_maprow[vty2], vtx2) : p8_mget(vtx2, vty2));
			vt_ok = ((tid || draw0) && (!layers || (p8_gff[tid] & layers)));
			vts_x = (tid & 15) * 8; vts_y = ((tid / 16) & 15) * 8;
			vlsy = -100;
		}
		if (vt_ok)
		{
			float vsy_px2 = vts_y + (vx & 7);
			if (vsy_px2 != vlsy)
			{
				vsrow = ((vstd_g && vsy_px2 == vlsy + 1) ? vsrow.p8_nx : ((vstd_g) ? p8_gfx[vsy_px2] : p8_sprite_row(vsy_px2)));
				vlsy = vsy_px2;
			}
			float vsrc2 = p8_pxg(vsrow, vts_x + (ux & 7));
			if (vsrc2 != vlsrc) { vlsrc = vsrc2; P8_PMAP_GET(vsrc2, vlc); }
			if (vlc >= 0) vrow.(vdf) = vlc;
		}
		cnt -= 1;
		uy += uz; ux += dx; if (uy >= 65536) { uy -= 65536; ux += 1; } ux = ux & 2047;
		vy += vz; vx += dy; if (vy >= 65536) { vy -= 65536; vx += 1; } vx = vx & 2047;
		if (cnt > 0) vrow = ((dir > 0) ? vrow.p8_nx : vrow.p8_apv);
	}
	p8_scr_dirty = 1;
}
void p8_tline(float x0, float y0, float x1, float y1, float mx, float my, float mdx, float mdy, float layers)
{
	x0 = ((x0 >= 0 && x0 < 32768) ? (x0 & 32767) : floor(x0)) - p8_camx;
	y0 = ((y0 >= 0 && y0 < 32768) ? (y0 & 32767) : floor(y0)) - p8_camy;
	x1 = ((x1 >= 0 && x1 < 32768) ? (x1 & 32767) : floor(x1)) - p8_camx;
	y1 = ((y1 >= 0 && y1 < 32768) ? (y1 & 32767) : floor(y1)) - p8_camy;
	if (layers) layers = floor(layers);
	bool steep;
	float a0, a1, b0, b1, dir, first, last;
	if (y0 == y1 && x1 >= x0)
	{
		if (y0 < p8_cly0 || y0 >= p8_cly1) return;
		steep = false; a0 = x0; a1 = x1; b0 = b1 = y0; dir = 1;
		first = max(0, p8_clx0 - x0); last = min(x1, p8_clx1 - 1) - x0;
	}
	else if (x0 == x1 && y1 > y0)
	{
		if (x0 < p8_clx0 || x0 >= p8_clx1) return;
		steep = true; a0 = y0; a1 = y1; b0 = b1 = x0; dir = 1;
		first = max(0, p8_cly0 - y0); last = min(y1, p8_cly1 - 1) - y0;
	}
	else
	{
		float dxa = x1 - x0, dya = y1 - y0;
		steep = ((dya < 0) ? -dya : dya) > ((dxa < 0) ? -dxa : dxa);
		a0 = ((steep) ? y0 : x0); a1 = ((steep) ? y1 : x1);
		b0 = ((steep) ? x0 : y0); b1 = ((steep) ? x1 : y1);
		float lo = ((steep) ? p8_cly0 : p8_clx0), hi = ((steep) ? p8_cly1 : p8_clx1) - 1;
		dir = ((a1 >= a0) ? 1 : -1); float length = ((a1 >= a0) ? a1 - a0 : a0 - a1);
		first = max(0, ((dir > 0) ? lo - a0 : a0 - hi));
		last = min(length, ((dir > 0) ? hi - a0 : a0 - lo));
		if (y0 == y1 && (y0 < p8_cly0 || y0 >= p8_cly1)) return;
		if (x0 == x1 && steep && (x0 < p8_clx0 || x0 >= p8_clx1)) return;
	}
	if (first > last) return;
	entity drow = ((y0 == y1 && p8_bitplane == 255) ? p8_screen_row(y0) : NULL);
	float dx = mdx * p8_tline_scale, dy = mdy * p8_tline_scale;
	vector u, v;
	if (!dx)
	{
		float omx = mx * p8_tline_scale;
		float oxw = ((omx >= 0 && omx < 16777216) ? (omx & 16777215) : floor(omx));
		u.x = oxw & 2047; u.y = 0; u.z = 0;
	}
	else if (!first)
	{
		float omx2 = mx * p8_tline_scale;
		float oxw2 = ((omx2 >= 0 && omx2 < 16777216) ? (omx2 & 16777215) : floor(omx2));
		float dxw = ((dx >= 0 && dx < 16777216) ? (dx & 16777215) : floor(dx));
		u.x = oxw2 & 2047; u.y = ((omx2 - oxw2) * 65536) & 65535; u.z = ((dx - dxw) * 65536) & 65535;
	}
	else u = p8_tline_start(mx * p8_tline_scale, dx, first);
	if (!first)
	{
		float omy = my * p8_tline_scale;
		float oyw = ((omy >= 0 && omy < 16777216) ? (omy & 16777215) : floor(omy));
		float dyw = ((dy >= 0 && dy < 16777216) ? (dy & 16777215) : floor(dy));
		v.x = oyw & 2047; v.y = ((omy - oyw) * 65536) & 65535; v.z = ((dy - dyw) * 65536) & 65535;
	}
	else v = p8_tline_start(my * p8_tline_scale, dy, first);
	dx = ((dx >= 0 && dx < 16777216) ? (dx & 2047) : (floor(dx) & 2047));
	dy = ((dy >= 0 && dy < 16777216) ? (dy & 2047) : (floor(dy) & 2047));
	if (y0 == y1 && !steep && drow && !(p8_fillp_flags & 2) && (p8_gfx_page == 0 || p8_gfx_page == 0x60))
	{
		vector hspan = vec3(a0 + first * dir, last - first + 1, dir);
		vector hdd = vec3(dx, dy, 0);
		p8_tline_h(drow, hspan, u, v, hdd, layers);
		return;
	}
	if (x0 == x1 && steep && !(p8_fillp_flags & 2) && p8_bitplane == 255 && p8_scr_page == 0x60 && !p8_mapped_display && (p8_gfx_page == 0 || p8_gfx_page == 0x60))
	{
		vector vspan = vec3(a0 + first * dir, last - first + 1, dir);
		vector vdd = vec3(dx, dy, 0);
		p8_tline_v(x0, vspan, u, v, vdd, layers);
		return;
	}
	float maskx = (p8_tline_mx - 1) & 255, masky = (p8_tline_my - 1) & 255;
	float draw0 = p8_draw_misc & 8, ltx = -1, lty = -1, tid = 0;
	float start_a = ((y0 <= y1) ? a0 : a1), start_b = ((y0 <= y1) ? b0 : b1);
	float slope = p8_line_slope(a0, a1, b0, b1);
	for (float s = first; s <= last; ++s)
	{
		float a = a0 + s * dir, b = start_b + p8_line_offset(a - start_a, slope);
		float x = ((steep) ? b : a), y = ((steep) ? a : b);
		if (p8_in_clip(x, y))
		{
			float tx = (floor(u.x / 8) & maskx) + p8_tline_ox;
			float ty = (floor(v.x / 8) & masky) + p8_tline_oy;
			if (tx != ltx || ty != lty) { ltx = tx; lty = ty; tid = p8_mget(tx, ty); }
			if ((tid || draw0) && (!layers || (p8_gff[tid] & layers)))
			{
				float source = p8_sget((tid & 15) * 8 + (u.x & 7), floor(tid / 16) * 8 + (v.x & 7));
				if (!p8_palt[source])
				{
					// Textured lines use the source index directly in the secondary palette.
					float color = ((p8_fillp_flags & 2) ? p8_pattern_color(p8_rpal[source], x, y) : p8_dpal[source]);
					if (color >= 0)
					{
						if (drow) p8_pxs(drow, x, color);
						else p8_putpx(x, y, color);
					}
				}
			}
		}
		u.y += u.z; u.x = (u.x + dx + floor(u.y / 65536)) & 2047; u.y = u.y & 65535;
		v.y += v.z; v.x = (v.x + dy + floor(v.y / 65536)) & 2047; v.y = v.y & 65535;
	}
	if (drow) p8_video_dirty(p8_scr_page);
}
float p8_p8param(float c)
{
	if (c >= 48 && c <= 57) return c - 48;
	if (c >= 97 && c <= 122) return c - 87;
	if (c >= 65 && c <= 90) return c - 55;
	return 0;
}
// Text attributes use the hardware register's bit layout, plus one local flag.
const float P8_TEXT_PAD = 2, P8_TEXT_WIDE = 4, P8_TEXT_TALL = 8, P8_TEXT_SOLID = 16;
const float P8_TEXT_INVERT = 32, P8_TEXT_STRIPE = 64, P8_TEXT_CUSTOM = 128, P8_TEXT_UNDERLINE = 256;
float p8_print_rows[8];
float p8_print_end_y;

float p8_print_height(float flags, float override_height)
{
	if (override_height) return override_height;
	if (flags & P8_TEXT_CUSTOM) return p8_peek(0x5602);
	return 6;
}

void p8_text_box(float x, float y, float w, float h, float color)
{
	// Text respects the draw palette and bitplanes, but ignores fillp().
	x -= p8_camx; y -= p8_camy;
	float right = min(x + w, p8_clx1), bottom = min(y + h, p8_cly1);
	float left = max(x, p8_clx0), top = max(y, p8_cly0);
	color = p8_dpal[color & 15];
	for (float py = top; py < bottom; ++py)
		for (float px = left; px < right; ++px)
			p8_putpx(px, py, color);
}

float p8_glyph_row(float ch, float row, bool custom)
{
	if (ch < 0) return p8_print_rows[row];
	if (custom) return p8_peek(0x5600 + ch * 8 + row);
	return p8_font[ch * 5 + row];
}

void p8_glyph(float ch, vector pos, vector cell, float flags, vector colors, float outline)
{
	if (!flags && !outline && ch >= 0 && p8_bitplane == 255 && p8_scr_page == 0x60 && !p8_mapped_display)
	{
		float fg0 = colors.x;
		if (fg0 < 0) return;
		float gx0 = floor(pos.x) - p8_camx, gy0 = floor(pos.y) - p8_camy;
		float cols0 = min(max(0, cell.x), 8), rows0 = min(min(cell.y, 8), 5);
		if (gx0 + cols0 <= p8_clx0 || gx0 >= p8_clx1 || gy0 + rows0 <= p8_cly0 || gy0 >= p8_cly1) return;
		float cm = p8_dpal[floor(fg0) & 15];
		float r0 = max(0, p8_cly0 - gy0), r1 = min(rows0, p8_cly1 - gy0);
		float fbase = ch * 5;
		entity dr = p8_rows[gy0 + r0];
		if (gx0 >= p8_clx0 && gx0 + cols0 <= p8_clx1 && cols0 >= 3)
		{
			for (float r = r0; r < r1; ++r)
			{
				float bits0 = p8_font[fbase + r];
				if (bits0)
				{
					if (bits0 & 1) p8_pxs(dr, gx0, cm);
					if (bits0 & 2) p8_pxs(dr, gx0 + 1, cm);
					if (bits0 & 4) p8_pxs(dr, gx0 + 2, cm);
					if (cols0 > 3)
					{
						if (bits0 & 8) p8_pxs(dr, gx0 + 3, cm);
						if (cols0 > 4)
						{
							if (bits0 & 16) p8_pxs(dr, gx0 + 4, cm);
							if (cols0 > 5 && (bits0 & 32)) p8_pxs(dr, gx0 + 5, cm);
							if (cols0 > 6 && (bits0 & 64)) p8_pxs(dr, gx0 + 6, cm);
							if (cols0 > 7 && (bits0 & 128)) p8_pxs(dr, gx0 + 7, cm);
						}
					}
				}
				dr = dr.p8_nx;
			}
		}
		else
		{
			for (float r = r0; r < r1; ++r)
			{
				float bits0 = p8_font[fbase + r];
				if (bits0)
				{
					for (float c = 0; c < cols0 && bits0; ++c)
					{
						if (bits0 & 1)
						{
							float px0 = gx0 + c;
							if (px0 >= p8_clx0 && px0 < p8_clx1) p8_pxs(dr, px0, cm);
						}
						bits0 = floor(bits0 / 2);
					}
				}
				dr = dr.p8_nx;
			}
		}
		p8_scr_dirty = 1;
		return;
	}
	float sx = 1 + ((flags & P8_TEXT_WIDE) != 0);
	float sy = 1 + ((flags & P8_TEXT_TALL) != 0);
	float pad = (flags & P8_TEXT_PAD) != 0, custom = (flags & P8_TEXT_CUSTOM) != 0;
	float width = max(0, cell.x), height = cell.y;
	float columns = min(width, 8), rows = min(height, 8);
	if (!custom && ch >= 0) rows = min(rows, 5);
	float pixel_w = sx, pixel_h = sy, stripe_x = 0;
	if (flags & P8_TEXT_STRIPE) { pixel_w = pixel_h = 1; stripe_x = sx - 1; }
	float fg = colors.x;
	if (flags & P8_TEXT_INVERT)
	{
		// The inner pixels are transparent when inversion has no solid background.
		for (float row = -pad; row < height; ++row)
		{
			float bits = ((row >= 0 && row < rows) ? p8_glyph_row(ch, row, custom) : 0);
			for (float col = -pad; col < width; ++col)
			{
				float gx = pos.x + col * sx, gy = pos.y + row * sy;
				if (col < 0 || col >= columns || !(bits & (1 << col)))
					p8_text_box(gx, gy, sx, sy, fg);
				else
				{
					for (float dy = 0; dy < sy; ++dy)
						for (float dx = 0; dx < sx; ++dx)
						{
							bool inner = dx >= stripe_x && dy < pixel_h;
							if (!inner || (flags & P8_TEXT_SOLID))
								p8_pset(gx + dx, gy + dy, ((inner) ? colors.y : fg));
						}
				}
			}
		}
		return;
	}
	if (flags & P8_TEXT_SOLID)
		p8_text_box(pos.x - pad * sx, pos.y - pad * sy, (width + pad) * sx, (height + pad) * sy, colors.y);

	// Draw all outline neighbours before the interior, at one physical pixel.
	for (float pass = ((outline) ? 0 : 1); pass <= 1; ++pass)
	{
		if (pass && fg < 0) break;
		for (float row = 0; row < rows; ++row)
		{
			float bits = p8_glyph_row(ch, row, custom);
			for (float col = 0; col < columns && bits; ++col)
			{
				if (bits & 1)
				{
					float gx = pos.x + col * sx + stripe_x, gy = pos.y + row * sy;
					if (pass)
					{
						for (float dy = 0; dy < pixel_h; ++dy)
							for (float dx = 0; dx < pixel_w; ++dx)
								p8_pset(gx + dx, gy + dy, fg);
					}
					else
					{
						for (float neighbour = 0; neighbour < 8; ++neighbour)
						{
							if (!(outline & (1 << neighbour))) continue;
							float index = neighbour + (neighbour >= 4);
							float dx = (index % 3) - 1, dy = floor(index / 3) - 1;
							p8_text_box(gx + dx, gy + dy, pixel_w, pixel_h, colors.z);
						}
					}
				}
				bits = floor(bits / 2);
			}
		}
	}
	if ((flags & P8_TEXT_UNDERLINE) && fg >= 0)
		p8_text_box(pos.x, pos.y + height * sy, width * sx, 1, fg);
}

void p8_text_scroll(float rows)
{
	if (rows <= 0) return;
	rows = min(rows, 128);
	float offset = rows * 64;
	float page = p8_scr_page;
	for (float i = 0; i < 8192 - offset; ++i)
		p8_video_poke(page, i, p8_video_peek(page, i + offset));
	for (float i = 8192 - offset; i < 8192; ++i)
		p8_video_poke(page, i, 0);
}

void p8_clear_screen(float color, bool clipped)
{
	color = color & 15;
	if (clipped && (p8_clx0 || p8_cly0 || p8_clx1 != 128 || p8_cly1 != 128))
	{
		for (float y = p8_cly0; y < p8_cly1; ++y)
		{
			entity row = p8_screen_row(y);
			if (row) p8_row_fill_span(row, p8_clx0, p8_clx1 - 1, color);
			else
				for (float x = p8_clx0; x < p8_clx1; ++x)
					p8_video_set(p8_scr_page, x, y, color);
		}
	}
	else if (p8_screen_row(0))
	{
		for (float y = 0; y < 128; ++y) p8_row_fill_all(p8_screen_row(y), color);
	}
	else
	{
		for (float i = 0; i < 8192; ++i) p8_video_poke(p8_scr_page, i, 17 * color);
	}
	p8_video_dirty(p8_scr_page);
}

// Read next P8SCII byte from either an O(1) chunked p8_sbuf (sbuf >= 0) or plain string s.
#define P8_PRINT_READ(dst) do { \
	dst = -1; \
	if (k < n) { dst = ((sbuf >= 0) ? p8_sbuf_byte(sbuf, k) : str2chr(s, k)); ++k; } \
} while (0)

// Timing and audio parameters also accept bytes beyond 'z'.
float p8_print_param(float ch)
{
	if (ch >= 'a') return ch - 'a' + 10;
	if (ch >= '0' && ch <= '9') return ch - '0';
	return 0;
}

// The inline score ends at a space, newline, NUL or the end of the string.
// A separating space belongs to the audio command, but a newline still prints.
float p8_print_audio(string s, float sbuf, float k, float n)
{
	float ch, next, p0, p1, sid = -1, speed = 4, loop_start = 0, loop_end = 0;
#define P8_AUDIO_NEXT() do { next = k; P8_PRINT_READ(ch); } while (0)
	P8_AUDIO_NEXT();
	if (ch >= '0' && ch <= '9')
	{
		sid = ch - '0';
		P8_AUDIO_NEXT();
		if (ch >= '0' && ch <= '9')
		{
			sid = 10 * sid + ch - '0';
			P8_AUDIO_NEXT();
		}
		if (sid >= 64) sid = -1;
	}
	while (ch == 's' || ch == 'l')
	{
		if (ch == 's')
		{
			P8_PRINT_READ(p0);
			speed = p8_print_param(p0);
		}
		else
		{
			P8_PRINT_READ(p0);
			P8_PRINT_READ(p1);
			loop_start = p8_print_param(p0);
			loop_end = p8_print_param(p1);
		}
		P8_AUDIO_NEXT();
	}

	bool score = ch > 0 && ch != '\n' && ch != ' ';
	bool beep = !score && sid < 0;
	if (sid < 0) sid = p8_audio_inline_slot();
	if (score || beep)
	{
		float base = 68 * sid, note = 0;
		float octave = 3, wave = 5, volume = 5, effect = 0;
		if (beep)
		{
			p8_audio_poke_sfx(base, 46);
			p8_audio_poke_sfx(base + 1, 10);
			speed = 16; loop_start = loop_end = 0; note = 1;
		}
		while (ch > 0 && ch != '\n' && ch != ' ')
		{
			if (ch == 'i' || ch == 'v' || ch == 'x')
			{
				P8_PRINT_READ(p0);
				p0 = p8_print_param(p0);
				if (ch == 'i') wave = p0;
				else if (ch == 'v') volume = p0;
				else effect = p0;
				P8_AUDIO_NEXT();
				continue;
			}
			if (ch == '<' || ch == '>')
			{
				volume = bound(0, volume + ((ch == '>') ? 1 : -1), 7);
				P8_AUDIO_NEXT();
				continue;
			}
			float key = 0;
			bool rest = ch == '.';
			switch (ch)
			{
				case 'd': key = 2; break;
				case 'e': key = 4; break;
				case 'f': key = 5; break;
				case 'g': key = 7; break;
				case 'a': key = 9; break;
				case 'b': key = 11; break;
			}
			P8_AUDIO_NEXT();
			if (!rest)
			{
				if (ch == '#' || ch == '-')
				{
					key += ((ch == '#') ? 1 : -1);
					P8_AUDIO_NEXT();
				}
				if (ch >= '0' && ch <= '5')
				{
					octave = ch - '0';
					P8_AUDIO_NEXT();
				}
			}
			// A score can store 32 notes. The scanner consumes one more token.
			if (note == 32) break;
			float word = bound(0, 12 * octave + key, 63) + ((wave & 7) * 64) + ((volume & 7) * 512) + ((effect & 7) * 4096);
			if (rest) word = 0;
			p8_audio_poke_sfx(base + 2 * note, word & 255);
			p8_audio_poke_sfx(base + 2 * note + 1, floor(word / 256));
			++note;
		}
		for (float i = 2 * note; i < 64; ++i) p8_audio_poke_sfx(base + i, 0);
		p8_audio_poke_sfx(base + 64, 0);
		p8_audio_poke_sfx(base + 65, speed);
		p8_audio_poke_sfx(base + 66, loop_start);
		p8_audio_poke_sfx(base + 67, loop_end);
	}
	p8_audio_play_inline(sid);
#undef P8_AUDIO_NEXT
	return ((ch == ' ') ? k : next);
}

void p8_print_present(entity state)
{
	state.p8_nx = p8_co_stack;
	p8_co_stack = state;
	p8_print_waiting = true;
	p8_flipped = true; p8_yield_host = true; p8_flow = 6;
}

float p8_print_ex(string s, float is_bin, float x, float y, float c, float scroll, entity source, entity state)
{
	float flags = ((p8_print_attr & 1) ? p8_print_attr : P8_TEXT_PAD);
	// Draw mode bit 4 disables the print size, spacing and offset overrides.
	float dimensions = 0, spacing = 0, offsets = 0;
	if (!(p8_draw_misc & 16))
	{
		dimensions = p8_peek(0x5f59);
		spacing = p8_peek(0x5f5a);
		offsets = p8_peek(0x5f5b);
	}
	float char_w = dimensions & 15, char_h = floor(dimensions / 16), char_w2 = spacing & 15;
	float tab_w = 4 * floor(spacing / 16), tab_override = 0;
	float wrap = ((p8_draw_misc & 128) ? 128 : 32768);
	float xx = x, yy = y, max_x = x, max_y = y;
	float home_x = p8_print_home_x, home_y = y;
	float line_h = -1, last_w = -1;
	vector last = '0 0 0', colors = '0 0 0';
	last.x = xx; last.y = yy; colors.x = c;
	float sbuf = ((source && source.p8_sbuf > 0) ? source.p8_sbuf - 1 : -1);
	float k = 0, n = ((sbuf >= 0) ? source.p8_bin : strlen(s)), repeats = 0, repeat_ch = -1, outline = 0, hollow = 0, delay = 0;
	if (state)
	{
		// The continuation saves the string reader and all per-call print settings.
		k = state.p8_num; delay = state.p8_i1;
		flags = state.p8_s0t; xx = state.p8_s0n;
		yy = state.p8_s1t; max_x = state.p8_s1n;
		max_y = state.p8_s2t; home_x = state.p8_s2n;
		home_y = state.p8_s3t; line_h = state.p8_s3n;
		last_w = state.p8_s4t; last.x = state.p8_s4n;
		last.y = state.p8_s5t; colors.x = state.p8_s5n;
		colors.y = state.p8_s6t; colors.z = state.p8_s6n;
		repeats = state.p8_s7t; repeat_ch = state.p8_s7n;
		outline = state.p8_s8t; hollow = state.p8_s8n;
		char_w = state.p8_s9t; char_h = state.p8_s9n;
		char_w2 = state.p8_s10t; tab_w = state.p8_s10n;
		tab_override = state.p8_s11t; wrap = state.p8_s11n;
		offsets = state.p8_s12t;
	}

	while (k < n || repeats > 0)
	{
		float ch, p0, p1, decorate = 0, inline_no_pad = 0, wait = 0;
		if (repeats > 0) { ch = repeat_ch; --repeats; }
		else { P8_PRINT_READ(ch); }
		if (ch == 0)
		{
			p8_curx = xx; p8_cury = yy;
			p8_print_end_y = max_y;
			return max_x;
		}

		if (ch == 1)
		{
			P8_PRINT_READ(p0);
			P8_PRINT_READ(repeat_ch);
			if (repeat_ch != 1) repeats = p8_p8param(p0);
			if (repeat_ch < 0)
			{
				repeat_ch = 10;
				repeats = max(0, repeats - 1);
			}
			continue;
		}

		bool custom = (flags & P8_TEXT_CUSTOM) != 0;
		float base_h = p8_print_height(flags, char_h);
		float advance_y = ((line_h >= 0) ? line_h : base_h);
		if (ch == 2 || ch == 12)
		{
			P8_PRINT_READ(p0);
			if (ch == 2) { colors.y = p8_p8param(p0); flags |= P8_TEXT_SOLID; }
			else colors.x = p8_pen = p8_p8param(p0);
			continue;
		}
		if (ch >= 3 && ch <= 5)
		{
			P8_PRINT_READ(p0);
			if (ch != 4) xx += p8_p8param(p0) - 16;
			if (ch == 5) { P8_PRINT_READ(p0); }
			if (ch != 3) yy += p8_p8param(p0) - 16;
		}
		else if (ch == 7) k = p8_print_audio(s, sbuf, k, n);
		else if (ch == 8)
		{
			float back = ((custom) ? p8_peek(0x5600) : 4);
			if (char_w) back = char_w;
			if (flags & P8_TEXT_WIDE) back *= 2;
			xx -= ((last_w >= 0) ? last_w : back);
		}
		else if (ch == 9)
		{
			float relative = 0, tab = tab_override;
			if (!tab && custom)
			{
				tab = p8_peek(0x5606);
				if (p8_peek(0x5605) & 2) relative = home_x;
			}
			if (!tab) tab = ((tab_w) ? tab_w : 16);
			xx = relative + (floor((xx - relative) / tab) + 1) * tab;
		}
		else if (ch == 10 || ch == 13)
		{
			xx = home_x;
			if (ch == 10)
			{
				yy += advance_y;
				if (scroll && yy > 128 - advance_y)
				{
					p8_text_scroll(advance_y);
					yy -= advance_y;
				}
				line_h = -1;
			}
		}
		else if (ch == 14) flags |= P8_TEXT_CUSTOM;
		else if (ch == 15) flags &= ~P8_TEXT_CUSTOM;
		else if (ch == 11)
		{
			P8_PRINT_READ(p0);
			P8_PRINT_READ(ch);
			if (ch < 16) continue;
			decorate = 1 + p8_p8param(p0);
		}
		else if (ch == 6)
		{
			float cmd, off = 0, bit = 0;
			P8_PRINT_READ(cmd);
			if (cmd == 45) { off = 1; P8_PRINT_READ(cmd); }
			switch (cmd)
			{
				case '1': case '2': case '3': case '4': case '5':
				case '6': case '7': case '8': case '9':
					wait = pow(2, cmd - '1');
					break;
				case 119: bit = P8_TEXT_WIDE; break; // w
				case 116: bit = P8_TEXT_TALL; break; // t
				case 61: bit = P8_TEXT_STRIPE; break; // =
				case 112: bit = P8_TEXT_WIDE | P8_TEXT_TALL | P8_TEXT_STRIPE; break; // p
				case 105: bit = P8_TEXT_INVERT; break; // i
				case 98: bit = P8_TEXT_PAD; break; // b
				case 35: bit = P8_TEXT_SOLID; break; // #
				case 117: bit = P8_TEXT_UNDERLINE; break; // u
				case 99: // c
					P8_PRINT_READ(p0);
					p8_clear_screen(p8_p8param(p0), true);
					xx = yy = 0;
					break;
				case 103: xx = home_x; yy = home_y; break; // g
				case 104: home_x = xx; home_y = yy; break; // h
				case 106: // j
					P8_PRINT_READ(p0);
					P8_PRINT_READ(p1);
					xx = p8_p8param(p0) * 4; yy = p8_p8param(p1) * 4;
					break;
				case 114: // r
					P8_PRINT_READ(p0);
					wrap = p8_p8param(p0) * 4;
					break;
				case 115: // s
					P8_PRINT_READ(p0);
					tab_override = p8_p8param(p0) * 4;
					break;
				case 120: // x
					P8_PRINT_READ(p0);
					char_w = p8_p8param(p0);
					break;
				case 121: // y
					P8_PRINT_READ(p0);
					char_h = p8_p8param(p0);
					break;
				case 100: P8_PRINT_READ(p0); delay = p8_print_param(p0); break; // d
				case 111: // o
					P8_PRINT_READ(p0);
					hollow = p0 == 33;
					colors.z = ((hollow || p0 == 36) ? colors.x : p8_p8param(p0));
					P8_PRINT_READ(p0);
					P8_PRINT_READ(p1);
					outline = 16 * max(0, p8_digit(p0)) + max(0, p8_digit(p1));
					break;
				case 33: case 64: // ! and @
				{
					float address = 0, count = 0;
					for (float digit = 0; digit < 4; ++digit)
					{
						P8_PRINT_READ(p0);
						address = address * 16 + max(0, p8_digit(p0));
					}
					if (cmd == 64)
					{
						for (float digit = 0; digit < 4; ++digit)
						{
							P8_PRINT_READ(p0);
							count = count * 16 + max(0, p8_digit(p0));
						}
					}
					else
					{
						count = n - k;
						p8_curx = xx; p8_cury = yy;
					}
					for (float i = 0; i < count && k < n; ++i)
					{
						P8_PRINT_READ(p0);
						p8_poke(address + i, p0);
					}
					if (cmd == 33)
					{
						p8_print_end_y = max_y;
						return max_x;
					}
					break;
				}
				case 46: case 44: case 58: case 59: // . , : ;
					if (k >= n) break;
					for (float row = 0; row < 8; ++row)
					{
						P8_PRINT_READ(p0);
						if (cmd == 58 || cmd == 59)
						{
							P8_PRINT_READ(p1);
							p0 = 16 * max(0, p8_digit(p0)) + max(0, p8_digit(p1));
						}
						p8_print_rows[row] = max(0, p0);
					}
					inline_no_pad = (cmd == 46 || cmd == 58);
					ch = 256;
					break;
				default: break;
			}
			if (off) flags &= ~bit;
			else flags |= bit;
		}

		if (ch >= 16)
		{
			float sx = 1 + ((flags & P8_TEXT_WIDE) != 0), sy = 1 + ((flags & P8_TEXT_TALL) != 0);
			float width = ((ch < 128) ? 4 : 8), height = base_h;
			float ox = offsets & 15, oy = floor(offsets / 16);
			float adjust = 0;
			if (ch == 256) { width = height = 8; }
			else
			{
				if (custom)
				{
					width = p8_peek(0x5600 + (ch >= 128));
					ox += p8_peek(0x5603); oy += p8_peek(0x5604);
					if (p8_peek(0x5605) & 1)
					{
						float nibble = p8_peek(0x5608 + floor((ch - 16) / 2));
						if (ch & 1) nibble = floor(nibble / 16);
						adjust = nibble & 7;
						if (adjust >= 4) adjust -= 8;
						if (nibble & 8) oy -= 1;
					}
				}
				if (char_w && (ch < 128 || !custom)) width = char_w + 4 * (ch >= 128);
				if (ch >= 128 && char_w2) width = char_w2;
				width += adjust;
			}
			vector pos = '0 0 0', cell = '0 0 0';
			cell.x = width; cell.y = height;
			if (decorate)
			{
				pos = last;
				pos.x += ((decorate - 1) & 3) - 2;
				pos.y += floor((decorate - 1) / 4) - 8;
			}
			else
			{
				if (xx >= wrap)
				{
					xx = home_x; yy += advance_y; line_h = -1;
				}
				if (scroll && yy > 128 - height * sy)
				{
					float rows = yy - (128 - height * sy);
					p8_text_scroll(rows);
					yy -= rows;
				}
				last.x = pos.x = xx; last.y = pos.y = yy;
				last_w = width * sx;
				line_h = max(line_h, height * sy);
				xx += last_w;
			}
			pos.x += ox; pos.y += oy;
			float glyph_flags = flags;
			if (inline_no_pad) glyph_flags &= ~P8_TEXT_PAD;
			vector ink = colors;
			if (hollow) ink.x = -1;
			if (ch == 256) ch = -1;
			p8_glyph(ch, pos, cell, glyph_flags, ink, outline);
			wait = delay;
		}

		max_x = max(max_x, xx); max_y = max(max_y, yy);
		if (wait > 0)
		{
			if (!p8_can_flip || !source)
			{
				p8_err("print() cannot suspend this call");
				return max_x;
			}
			if (!state)
			{
				state = p8_alloc(13);
				if (state == p8_oom_ent) return max_x;
				state.p8_op = P8_CO_PRINT;
				state.p8_ve = source;
				state.p8_x = scroll;
				state.p8_src_line = p8_cur_line;
			}
			state.p8_num = k; state.p8_i0 = wait - 1; state.p8_i1 = delay;
			state.p8_s0t = flags; state.p8_s0n = xx;
			state.p8_s1t = yy; state.p8_s1n = max_x;
			state.p8_s2t = max_y; state.p8_s2n = home_x;
			state.p8_s3t = home_y; state.p8_s3n = line_h;
			state.p8_s4t = last_w; state.p8_s4n = last.x;
			state.p8_s5t = last.y; state.p8_s5n = colors.x;
			state.p8_s6t = colors.y; state.p8_s6n = colors.z;
			state.p8_s7t = repeats; state.p8_s7n = repeat_ch;
			state.p8_s8t = outline; state.p8_s8n = hollow;
			state.p8_s9t = char_w; state.p8_s9n = char_h;
			state.p8_s10t = char_w2; state.p8_s10n = tab_w;
			state.p8_s11t = tab_override; state.p8_s11n = wrap;
			state.p8_s12t = offsets;
			p8_print_present(state);
			return max_x;
		}
	}

	if (p8_draw_misc & 4)
	{
		p8_curx = xx; p8_cury = yy;
		p8_print_end_y = max(max_y, yy);
		return max_x;
	}
	float height = ((line_h >= 0) ? line_h : p8_print_height(flags, char_h));
	yy += height;
	if (scroll && yy > 128 - height)
	{
		p8_text_scroll(height);
		yy -= height;
	}
	p8_curx = home_x; p8_cury = yy;
	p8_print_end_y = max(max_y, yy);
	return max_x;
}
#undef P8_PRINT_READ

void p8_print_resume(entity state)
{
	p8_cur_line = state.p8_src_line;
	if (state.p8_i0 > 0)
	{
		state.p8_i0 -= 1;
		p8_print_present(state);
		return;
	}
	entity source = state.p8_ve;
	p8_print_ex(source.p8_str, source.p8_sbuf > 0, 0, 0, 0, state.p8_x, source, state);
	// Education 0.2.7 returns no values after a timed print.
	p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0;
}
// Low video windows can alias either base bank or an 8 KiB bank in extended RAM.
entity p8_video_row(float page, float y)
{
	if (page == 0x00) return p8_gfx[y];
	if (page == 0x60)
	{
		if (p8_mapped_display) return p8_extra_display_rows[(p8_mapped_display - 1) * 128 + y];
		return p8_rows[y];
	}
	return NULL;
}
entity p8_screen_row(float y) { return p8_video_row(p8_scr_page, y); }
entity p8_sprite_row(float y) { return p8_video_row(p8_gfx_page, y); }

void p8_video_dirty(float page)
{
	if (page == 0x60 && !p8_mapped_display) p8_scr_dirty = 1;
}

float p8_video_peek(float page, float offset)
{
	if (page >= 0x80)
	{
		float addr = (page - 0x80) * 256 + offset;
		float w = p8_pxg(p8_ext_rows[floor(addr / 256)], floor((addr & 255) / 2));
		return ((addr & 1) ? floor(w / 256) : (w & 255));
	}
	float x = (offset & 63) * 2;
	entity row = p8_video_row(page, floor(offset / 64));
	return p8_pxg(row, x) + 16 * p8_pxg(row, x + 1);
}

void p8_video_poke(float page, float offset, float value)
{
	if (page >= 0x80)
	{
		float addr = (page - 0x80) * 256 + offset;
		entity row = p8_ext_rows[floor(addr / 256)];
		float slot = floor((addr & 255) / 2);
		float w = p8_pxg(row, slot);
		p8_pxs(row, slot, ((addr & 1) ? (w & 255) + value * 256 : value + floor(w / 256) * 256));
	}
	else
	{
		float x = (offset & 63) * 2;
		entity row = p8_video_row(page, floor(offset / 64));
		p8_pxs(row, x, value & 15);
		p8_pxs(row, x + 1, floor(value / 16));
	}
	p8_video_dirty(page);
}

float p8_video_get(float page, float x, float y)
{
	entity row = p8_video_row(page, y);
	if (row) return p8_pxg(row, x);
	float byte = p8_video_peek(page, y * 64 + floor(x / 2));
	return ((x & 1) ? floor(byte / 16) : (byte & 15));
}

void p8_video_set(float page, float x, float y, float color)
{
	entity row = p8_video_row(page, y);
	if (row)
	{
		p8_pxs(row, x, color);
		p8_video_dirty(page);
		return;
	}
	float offset = y * 64 + floor(x / 2);
	float byte = p8_video_peek(page, offset);
	p8_video_poke(page, offset, ((x & 1) ? (byte & 15) + 16 * color : color + 16 * floor(byte / 16)));
}

float p8_video_page(float requested, float fallback)
{
	if (requested == 0x00 || requested == 0x60) return requested;
	if (requested >= 0x80 && (requested & 31) == 0 &&
		(p8_map_page < 0x80 || requested + 32 <= p8_map_page)) return requested;
	return fallback;
}

void p8_remap_video(float gfx, float screen)
{
	p8_gfx_page = p8_video_page(gfx, 0x00);
	float page = p8_video_page(screen, 0x60);
	if (page != p8_scr_page) p8_scr_dirty = 1;
	p8_scr_page = page;
}

// Memory, including audio, drawing and hardware registers, and video RAM.
entity p8_user_rows[54];
float p8_peek(float a)
{
	a = floor(a) & 65535;
	if (a < 8192) return p8_video_peek(p8_gfx_page, a);
	if (a < 12288) return p8_pxg(p8_maprow[floor((a - 8192) / 128)], a & 127);
	if (a < 12544) return p8_gff[a - 12288];
	if (a < 12800) return p8_audio_peek_music(a - 12544);
	if (a < 17152) return p8_audio_peek_sfx(a - 12800);
	if (a < 24064) return p8_pxg(p8_user_rows[floor((a - 17152) / 128)], a & 127);
	if (a < 0x5f00)
	{
		float word = p8_dmem[floor((a - 0x5e00) / 2)];
		return ((a & 1) ? floor(word / 256) : (word & 255));
	}
	if (a >= 0x5f00 && a < 0x5f10)
	{
		float index = a - 0x5f00;
		return (p8_dpal[index] & 15) + p8_palt[index];
	}
	if (a >= 0x5f10 && a < 0x5f20) return p8_spal[a - 0x5f10];
	if (a == 24352) return p8_clx0;
	if (a == 24353) return p8_cly0;
	if (a == 24354) return p8_clx1;
	if (a == 24355) return p8_cly1;
	if (a == 0x5f24) return floor(p8_print_home_x) & 255;
	if (a == 24357) return floor(p8_pen) & 255;
	if (a == 24358) return floor(p8_curx) & 255;
	if (a == 24359) return floor(p8_cury) & 255;
	if (a == 24360) return floor(p8_camx) & 255;
	if (a == 24361) { float u = floor(p8_camx); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a == 24362) return floor(p8_camy) & 255;
	if (a == 24363) { float u = floor(p8_camy); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a == 0x5f2c) return p8_video_mode;
	if (a == 0x5f2d) return p8_devkit_flags;
	if (a == 24369) return p8_fillp_mask & 255;
	if (a == 24370) return floor(p8_fillp_mask / 256) & 255;
	if (a == 0x5f33) return p8_fillp_flags;
	if (a == 0x5f35) return p8_line_state;
	if (a == 24374) return p8_draw_misc;
	if (a == 24376) return p8_tline_mx;
	if (a == 24377) return p8_tline_my;
	if (a == 24378) return p8_tline_ox;
	if (a == 24379) return p8_tline_oy;
	if (a == 24380) return floor(p8_line_x) & 255;
	if (a == 24381) { float u = floor(p8_line_x); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a == 24382) return floor(p8_line_y) & 255;
	if (a == 24383) { float u = floor(p8_line_y); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a >= 0x5f44 && a <= 0x5f4b)
	{
		float rw = ((a < 0x5f48) ? ((a < 0x5f46) ? p8_rng_al : p8_rng_ah) : ((a < 0x5f4a) ? p8_rng_bl : p8_rng_bh));
		return ((a & 1) ? floor(rw / 256) : (rw & 255));
	}
	if (a == 0x5f4d) { p8_p2_used = true; p8_p2_dpad_used = true; return p8_buttons1; }
	if (a == 24404) return p8_gfx_page;
	if (a == 24405) return p8_scr_page;
	if (a == 24406) return p8_map_page;
	if (a == 24407) return p8_map_width;
	if (a == 24408) return p8_print_attr;
	if (a == 24412) return p8_btnp_delay;
	if (a == 24413) return p8_btnp_interval;
	if (a == 0x5f5e) return p8_bitplane;
	if (a == 0x5f5f) return p8_raster_mode;
	if (a >= 0x5f60 && a < 0x5f70) return p8_rpal[a - 0x5f60];
	if (a >= 0x5f70 && a < 0x5f80) return p8_raster_lines[a - 0x5f70];
	if (a >= 0x5f00 && a < 0x6000) return p8_hw_ram[a - 0x5f00];
	if (a >= 0x6000 && a < 0x8000) return p8_video_peek(p8_scr_page, a - 0x6000);
	if (a >= 0x8000) return p8_video_peek(floor(a / 8192) * 32, a & 8191);
	return 0;
}
void p8_poke(float a, float v)
{
	a = floor(a) & 65535; v = floor(v) & 255; float u;
	if (a < 8192) p8_video_poke(p8_gfx_page, a, v);
	else if (a < 12288) p8_pxs(p8_maprow[floor((a - 8192) / 128)], a & 127, v);
	else if (a < 12544) p8_gff[a - 12288] = v;
	else if (a < 12800) p8_audio_poke_music(a - 12544, v);
	else if (a < 17152) p8_audio_poke_sfx(a - 12800, v);
	else if (a < 24064) p8_pxs(p8_user_rows[floor((a - 17152) / 128)], a & 127, v);
	else if (a < 0x5f00)
	{
		float i = floor((a - 0x5e00) / 2);
		float word = p8_dmem[i];
		p8_dmem[i] = ((a & 1) ? (word & 255) + v * 256 : (word & 65280) + v);
		if (p8_cartdata_id != "" && !p8_benching) p8_save_dirty = true;
	}
	else if (a >= 0x5f00 && a < 0x5f10)
	{
		float index = a - 0x5f00;
		float tr = v & 240, c = v & 15;
		p8_palt[index] = tr;
		p8_dpal[index] = c;
		p8_pmap_set(index, ((tr) ? -1 : c));
		p8_pal_dirty = 1;
	}
	else if (a >= 0x5f10 && a < 0x5f20) p8_pal_set(a - 0x5f10, v, 1);
	else if (a == 24352) p8_clx0 = min(128, v);
	else if (a == 24353) p8_cly0 = min(128, v);
	else if (a == 24354) p8_clx1 = min(128, v);
	else if (a == 24355) p8_cly1 = min(128, v);
	else if (a == 0x5f24) p8_print_home_x = v;
	else if (a == 24357) p8_pen = v;
	else if (a == 24358) p8_curx = v;
	else if (a == 24359) p8_cury = v;
	else if (a == 24360) { u = floor(p8_camx); if (u < 0) u += 65536; u = floor(u / 256) * 256 + v; p8_camx = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24361) { u = (floor(p8_camx) & 255) + v * 256; p8_camx = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24362) { u = floor(p8_camy); if (u < 0) u += 65536; u = floor(u / 256) * 256 + v; p8_camy = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24363) { u = (floor(p8_camy) & 255) + v * 256; p8_camy = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 0x5f2c) { p8_video_mode = v; p8_scr_dirty = 1; }
	else if (a == 0x5f2d)
	{
		if ((p8_devkit_flags & P8_DEVKIT_ENABLE) != (v & P8_DEVKIT_ENABLE))
		{
			p8_devkit_clear();
			p8_devkit_epoch += 1;
		}
		else if ((p8_devkit_flags & P8_DEVKIT_LOCK) != (v & P8_DEVKIT_LOCK))
			p8_devkit_delta = p8_devkit_pending_delta = '0 0 0';
		p8_devkit_flags = v;
	}
	else if (a == 0x5f31) p8_fillp_mask = (p8_fillp_mask & 0xff00) + v;
	else if (a == 0x5f32) p8_fillp_mask = (p8_fillp_mask & 255) + v * 256;
	else if (a == 0x5f33) p8_fillp_flags = v;
	else if (a == 0x5f35) p8_line_state = v;
	else if (a == 24374) p8_draw_misc = v;
	else if (a == 24376) p8_tline_mx = v;
	else if (a == 24377) p8_tline_my = v;
	else if (a == 24378) p8_tline_ox = v;
	else if (a == 24379) p8_tline_oy = v;
	else if (a == 24380) { u = (floor(p8_line_x) & 0xff00) + v; p8_line_x = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24381) { u = (floor(p8_line_x) & 255) + v * 256; p8_line_x = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24382) { u = (floor(p8_line_y) & 0xff00) + v; p8_line_y = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24383) { u = (floor(p8_line_y) & 255) + v * 256; p8_line_y = ((u >= 32768) ? u - 65536 : u); }
	else if (a >= 0x5f44 && a <= 0x5f4b)
	{
		p8_hw_ram[a - 0x5f00] = v;
		if (a == 0x5f44) p8_rng_al = (p8_rng_al & 65280) + v;
		else if (a == 0x5f45) p8_rng_al = (p8_rng_al & 255) + v * 256;
		else if (a == 0x5f46) p8_rng_ah = (p8_rng_ah & 65280) + v;
		else if (a == 0x5f47) p8_rng_ah = (p8_rng_ah & 255) + v * 256;
		else if (a == 0x5f48) p8_rng_bl = (p8_rng_bl & 65280) + v;
		else if (a == 0x5f49) p8_rng_bl = (p8_rng_bl & 255) + v * 256;
		else if (a == 0x5f4a) p8_rng_bh = (p8_rng_bh & 65280) + v;
		else p8_rng_bh = (p8_rng_bh & 255) + v * 256;
	}
	else if (a == 0x5f4c) { p8_hw_ram[0x4c] = v; p8_buttons = v; }
	else if (a == 0x5f4d) { p8_hw_ram[0x4d] = v; p8_buttons1 = v; }
	else if (a == 24404) p8_remap_video(v, p8_scr_page);
	else if (a == 24405) p8_remap_video(p8_gfx_page, v);
	else if (a == 24406)
	{
		p8_map_page = ((v >= 0x10 && v <= 0x3f) || v >= 0x80) ? v : 0x20;
		p8_remap_video(p8_gfx_page, p8_scr_page);
	}
	else if (a == 24407) p8_map_width = v;
	else if (a == 24408) p8_print_attr = v;
	else if (a == 24412) p8_btnp_delay = v;
	else if (a == 24413) p8_btnp_interval = v;
	else if (a == 0x5f5e) p8_bitplane = v;
	else if (a == 0x5f5f) { p8_raster_mode = v; p8_scr_dirty = 1; }
	else if (a >= 0x5f60 && a < 0x5f70) p8_pal_set(a - 0x5f60, v, 2);
	else if (a >= 0x5f70 && a < 0x5f80) { p8_raster_lines[a - 0x5f70] = v; p8_scr_dirty = 1; }
	else if (a >= 0x5f00 && a < 0x6000) p8_hw_ram[a - 0x5f00] = v;
	else if (a >= 0x6000 && a < 0x8000) p8_video_poke(p8_scr_page, a - 0x6000, v);
	else if (a >= 0x8000) p8_video_poke(floor(a / 8192) * 32, a & 8191, v);
}

#define P8_PAL16_LOAD(s0,s1,s2,s3,s4,s5,s6,s7) \
	v0 = ur.p8_s##s0##t; p8_palt[0] = v0 & 240; p8_dpal[0] = v0 & 15; p8_pmap[0] = p8_pm0 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s0##n; p8_palt[1] = v0 & 240; p8_dpal[1] = v0 & 15; p8_pmap[1] = p8_pm1 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s1##t; p8_palt[2] = v0 & 240; p8_dpal[2] = v0 & 15; p8_pmap[2] = p8_pm2 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s1##n; p8_palt[3] = v0 & 240; p8_dpal[3] = v0 & 15; p8_pmap[3] = p8_pm3 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s2##t; p8_palt[4] = v0 & 240; p8_dpal[4] = v0 & 15; p8_pmap[4] = p8_pm4 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s2##n; p8_palt[5] = v0 & 240; p8_dpal[5] = v0 & 15; p8_pmap[5] = p8_pm5 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s3##t; p8_palt[6] = v0 & 240; p8_dpal[6] = v0 & 15; p8_pmap[6] = p8_pm6 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s3##n; p8_palt[7] = v0 & 240; p8_dpal[7] = v0 & 15; p8_pmap[7] = p8_pm7 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s4##t; p8_palt[8] = v0 & 240; p8_dpal[8] = v0 & 15; p8_pmap[8] = p8_pm8 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s4##n; p8_palt[9] = v0 & 240; p8_dpal[9] = v0 & 15; p8_pmap[9] = p8_pm9 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s5##t; p8_palt[10] = v0 & 240; p8_dpal[10] = v0 & 15; p8_pmap[10] = p8_pm10 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s5##n; p8_palt[11] = v0 & 240; p8_dpal[11] = v0 & 15; p8_pmap[11] = p8_pm11 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s6##t; p8_palt[12] = v0 & 240; p8_dpal[12] = v0 & 15; p8_pmap[12] = p8_pm12 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s6##n; p8_palt[13] = v0 & 240; p8_dpal[13] = v0 & 15; p8_pmap[13] = p8_pm13 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s7##t; p8_palt[14] = v0 & 240; p8_dpal[14] = v0 & 15; p8_pmap[14] = p8_pm14 = ((v0 & 240) ? -1 : (v0 & 15)); \
	v0 = ur.p8_s##s7##n; p8_palt[15] = v0 & 240; p8_dpal[15] = v0 & 15; p8_pmap[15] = p8_pm15 = ((v0 & 240) ? -1 : (v0 & 15));
void p8_memcpy_pal16(float src)
{
	float off = src - 17152, v0;
	entity ur = p8_user_rows[(off / 128) & 63];
	float ch = ((off & 127) / 16) & 7;
	if (ch < 4)
	{
		if (ch < 2) { if (ch == 0) { P8_PAL16_LOAD(0,1,2,3,4,5,6,7) } else { P8_PAL16_LOAD(8,9,10,11,12,13,14,15) } }
		else        { if (ch == 2) { P8_PAL16_LOAD(16,17,18,19,20,21,22,23) } else { P8_PAL16_LOAD(24,25,26,27,28,29,30,31) } }
	}
	else
	{
		if (ch < 6) { if (ch == 4) { P8_PAL16_LOAD(32,33,34,35,36,37,38,39) } else { P8_PAL16_LOAD(40,41,42,43,44,45,46,47) } }
		else        { if (ch == 6) { P8_PAL16_LOAD(48,49,50,51,52,53,54,55) } else { P8_PAL16_LOAD(56,57,58,59,60,61,62,63) } }
	}
	p8_pal_dirty = 1;
}
#undef P8_PAL16_LOAD
#define P8_POKE4_GRP(s0, s1, s2, s3) \
	gr.p8_s##s0##t = b0 & 15; gr.p8_s##s0##n = (b0 / 16) & 15; \
	gr.p8_s##s1##t = b1 & 15; gr.p8_s##s1##n = (b1 / 16) & 15; \
	gr.p8_s##s2##t = b2 & 15; gr.p8_s##s2##n = (b2 / 16) & 15; \
	gr.p8_s##s3##t = b3 & 15; gr.p8_s##s3##n = (b3 / 16) & 15;
void p8_poke4_gfx(float a, float lo, float hi)
{
	entity gr = p8_gfx[(a / 64) & 127];
	float g = ((a & 63) / 4) & 15;
	float b0 = lo & 255, b1 = (lo / 256) & 255, b2 = hi & 255, b3 = (hi / 256) & 255;
	if (g < 8)
	{
		if (g < 4)
		{
			if (g < 2) { if (g == 0) { P8_POKE4_GRP(0,1,2,3) } else { P8_POKE4_GRP(4,5,6,7) } }
			else       { if (g == 2) { P8_POKE4_GRP(8,9,10,11) } else { P8_POKE4_GRP(12,13,14,15) } }
		}
		else
		{
			if (g < 6) { if (g == 4) { P8_POKE4_GRP(16,17,18,19) } else { P8_POKE4_GRP(20,21,22,23) } }
			else       { if (g == 6) { P8_POKE4_GRP(24,25,26,27) } else { P8_POKE4_GRP(28,29,30,31) } }
		}
	}
	else
	{
		if (g < 12)
		{
			if (g < 10) { if (g == 8) { P8_POKE4_GRP(32,33,34,35) } else { P8_POKE4_GRP(36,37,38,39) } }
			else        { if (g == 10) { P8_POKE4_GRP(40,41,42,43) } else { P8_POKE4_GRP(44,45,46,47) } }
		}
		else
		{
			if (g < 14) { if (g == 12) { P8_POKE4_GRP(48,49,50,51) } else { P8_POKE4_GRP(52,53,54,55) } }
			else        { if (g == 14) { P8_POKE4_GRP(56,57,58,59) } else { P8_POKE4_GRP(60,61,62,63) } }
		}
	}
}
#undef P8_POKE4_GRP
void p8_copy_snapshot(float dest, float src, float length)
{
	// A different virtual window can alias either end of the copy.
	entity head = NULL, tail = NULL;
	for (float i = 0; i < length; i += 128)
	{
		entity fr = p8_frame();
		if (fr == p8_oom_ent) { p8_release(head); return; }
		if (!head) head = fr; else tail.p8_nx = fr;
		tail = fr;
		float lim = min(128, length - i);
		for (float j = 0; j < lim; ++j) p8_pxs(fr, j, p8_peek(src + i + j));
	}
	entity cur = head;
	for (float i = 0; i < length && cur; i += 128)
	{
		float lim = min(128, length - i);
		for (float j = 0; j < lim; ++j) p8_poke(dest + i + j, p8_pxg(cur, j));
		cur = cur.p8_nx;
	}
	p8_release(head);
}

// ---- the API: each builtin an id; its arguments in its frame a (slots past argc nil), its values in p8_rc and p8_t,
// or in a frame given to p8_result_frame
const float B_CLS = 1, B_PSET = 2, B_PGET = 3, B_RECTFILL = 4, B_RECT = 5, B_LINE = 6, B_CIRC = 7, B_CIRCFILL = 8, B_SPR = 9, B_SSPR = 10;
const float B_MAP = 11, B_MGET = 12, B_MSET = 13, B_FGET = 14, B_FSET = 15, B_SGET = 16, B_SSET = 17, B_PRINT = 18, B_COLOR = 19, B_CURSOR = 20;
const float B_CAMERA = 21, B_CLIP = 22, B_PAL = 23, B_PALT = 24, B_FILLP = 25, B_BTN = 26, B_BTNP = 27, B_RND = 28, B_SRAND = 29, B_FLR = 30;
const float B_CEIL = 31, B_ABS = 32, B_SGN = 33, B_SQRT = 34, B_SIN = 35, B_COS = 36, B_ATAN2 = 37, B_MIN = 38, B_MAX = 39, B_MID = 40;
const float B_BAND = 41, B_BOR = 42, B_BXOR = 43, B_BNOT = 44, B_SHL = 45, B_SHR = 46, B_LSHR = 47, B_ROTL = 48, B_ROTR = 49, B_TOSTR = 50;
const float B_TONUM = 51, B_CHR = 52, B_ORD = 53, B_SUB = 54, B_SPLIT = 55, B_ADD = 56, B_DEL = 57, B_DELI = 58, B_COUNT = 59, B_ALL = 60;
const float B_ALLIT = 61, B_FOREACH = 62, B_NEXT = 63, B_PAIRS = 64, B_IPAIRS = 65, B_IPAIRSIT = 66, B_TYPE = 67, B_TIME = 68, B_STAT = 69, B_NOTHING = 70;
const float B_RELOAD = 71, B_PRINTH = 72, B_SETMETA = 73, B_GETMETA = 74, B_RAWGET = 75, B_RAWSET = 76, B_RAWEQUAL = 77, B_RAWLEN = 78, B_SELECT = 79, B_UNPACK = 80;
const float B_PACK = 81, B_ASSERT = 82, B_ERROR = 83, B_PEEK = 84, B_POKE = 85, B_PEEK2 = 86, B_POKE2 = 87, B_MEMCPY = 88, B_MEMSET = 89, B_CARTDATA = 90;
const float B_DGET = 91, B_DSET = 92, B_SFX = 93, B_MUSIC = 94, B_STOP = 95, B_OVAL = 96, B_OVALFILL = 97, B_RRECT = 98, B_RRECTFILL = 99, B_PEEK4 = 100, B_POKE4 = 101;
const float B_TLINE = 102, B_COCREATE = 103, B_CORESUME = 104, B_COSTATUS = 105, B_YIELD = 106;
const float B_RESET = 121, B_FLIP = 122;
const float B_CSTORE = 123;
const float B_LOAD = 130, B_RUN = 131, B_EXTCMD = 132;
const float B_MENUITEM = 150;
const float B_MAP_DISPLAY = 151;
const float B_TOSTRING = 152, B_UPDATE_BUTTONS = 153, B_TRACE = 154, B_SET_FPS = 155, B_SERIAL = 156;

entity p8_menu_labels[P8_MENU_ITEMS + 1];
entity p8_menu_fn_ref[P8_MENU_ITEMS + 1];
float p8_menu_fn_type[P8_MENU_ITEMS + 1];
float p8_menu_fn_num[P8_MENU_ITEMS + 1];
float p8_menu_ignore[P8_MENU_ITEMS + 1];
float p8_menu_active_index;
entity p8_menu_suspended_main;

void p8_menu_clear_item(float index)
{
	p8_menu_labels[index] = NULL;
	p8_menu_fn_type[index] = P8_NIL;
	p8_menu_fn_num[index] = 0;
	p8_menu_fn_ref[index] = NULL;
	p8_menu_ignore[index] = 0;
}

void p8_menu_clear()
{
	for (float index = 1; index <= P8_MENU_ITEMS; ++index)
		p8_menu_clear_item(index);
	p8_menu_active_index = 0;
}

string p8_menu_label(float index)
{
	// _init may be suspended between statements. Let it finish before opening its entries.
	if (p8_benching || p8_loading || !p8_loaded || p8_haserr || p8_stopped || p8_started == 1)
		return "";
	entity label = p8_menu_labels[index];
	return ((label) ? ((label.p8_sbuf > 0) ? p8_sbuf_plain(label, 256) : label.p8_str) : "");
}

void p8_menuitem(entity args)
{
	float index = p8_menu_active_index;
	float ignore = 0;
	if (args.p8_s0t == P8_NUM)
	{
		p8_tohilo_e(args.p8_s0n, args.p8_s0e);
		index = p8_hi & 255;
		ignore = floor(p8_hi / 256);
	}
	else if (args.p8_s0t != P8_NIL)
		return;
	if (index < 1 || index > P8_MENU_ITEMS)
		return;

	float label_type = args.p8_s1t, fn_type = args.p8_s2t;
	if ((label_type != P8_NIL && label_type != P8_STR)
		|| (fn_type != P8_NIL && fn_type != P8_FUN && fn_type != P8_BUI))
		return;
	if (label_type == P8_NIL && fn_type == P8_NIL)
	{
		p8_menu_clear_item(index);
		return;
	}
	if (args.p8_s0t == P8_NUM)
		p8_menu_ignore[index] = ignore;
	if (label_type == P8_STR)
		p8_menu_labels[index] = args.p8_s1e;
	if (fn_type != P8_NIL)
	{
		p8_menu_fn_type[index] = fn_type;
		p8_menu_fn_num[index] = args.p8_s2n;
		p8_menu_fn_ref[index] = args.p8_s2e;
	}
}
const float P8_CART_TRANSFER = 7;
const float P8_CART_LOAD = 1, P8_CART_RUN = 2, P8_CART_BACK = 3;
const float P8_BREADCRUMB_LIMIT = 32;

float p8_cart_request;
bool p8_keep_ram;
string p8_next_cart, p8_next_param, p8_next_label;
float p8_next_param_bytes, p8_next_label_bytes;
float p8_next_lines = -1, p8_next_file = -1;
string p8_param;
float p8_param_bytes;
float p8_back_count;
string p8_back_carts[32];
string p8_back_params[32];
string p8_back_labels[32];
float p8_back_param_bytes[32];
float p8_back_label_bytes[32];

string p8_open_local_cart(string cart);
void p8_none();

bool p8_cart_basename(string name)
{
	float len = strlen(name);
	if (len < 1 || len > 128 || strstrofs(name, "..", 0) >= 0) return false;
	float first0 = str2chr(name, 0);
	if (first0 == 35 || first0 == 64) return false;
	float seg_len = 0, seg_first = 0, seg_last = 0;
	for (float i = 0; i < len; ++i)
	{
		float ch = str2chr(name, i);
		if (ch == 47)
		{
			if (seg_len < 1 || seg_first == 32 || seg_first == 46 || seg_last == 32 || seg_last == 46) return false;
			seg_len = 0;
			continue;
		}
		if (ch < 32 || ch >= 127 || ch == 92 || ch == 58 || ch == 42 || ch == 63) return false;
		if (seg_len == 0) seg_first = ch;
		seg_last = ch;
		seg_len += 1;
	}
	if (seg_len < 1 || seg_first == 32 || seg_first == 46 || seg_last == 32 || seg_last == 46) return false;
	return true;
}

bool p8_request_local_cart(string cart)
{
	string why = p8_open_local_cart(cart);
	if (why != "")
	{
		LOG_INFOF("p8: %s", why);
		return false;
	}
	strcpy(p8_next_cart, cart);
	return true;
}

void p8_cart_builtins(float id, entity a)
{
	if (id == B_LOAD)
	{
		if (a.p8_s0t != P8_STR || a.p8_s0e.p8_sbuf)
		{
			p8_retb(0);
			return;
		}
		string name = a.p8_s0e.p8_str;
		// Multi-cart BBS titles (e.g. Air Pico, Pico Backrooms) pass "#cartid" or ".p8.png"/".png"
		if (strlen(name) > 1 && str2chr(name, 0) == 35) name = substring(name, 1, -1);
		if (!p8_cart_basename(name)) { p8_retb(0); return; }
		float len = strlen(name);
		if (len > 7 && strcasecmp(substring(name, len - 7, 7), ".p8.png") == 0)
			name = substring(name, 0, len - 7);
		else if (len > 4 && strcasecmp(substring(name, len - 4, 4), ".png") == 0)
			name = substring(name, 0, len - 4);
		else if (len > 3 && strcasecmp(substring(name, len - 3, 3), ".p8") == 0)
			name = substring(name, 0, len - 3);
		else if (len > 4 && strcasecmp(substring(name, len - 4, 4), ".txt") == 0)
			name = substring(name, 0, len - 4);
		string cart = p8_cart_basename(name) ? gb_find_cart(name) : "";
		if (cart == "" || !p8_request_local_cart(cart)) { p8_retb(0); return; }
		entity label = a.p8_s1t == P8_STR ? a.p8_s1e : NULL;
		entity param = a.p8_s2t == P8_STR ? a.p8_s2e : NULL;
		strcpy(p8_next_label, label ? p8_str_to_binenc(label) : "");
		p8_next_label_bytes = (label && label.p8_sbuf) ? label.p8_bin : 0;
		strcpy(p8_next_param, param ? p8_str_to_binenc(param) : "");
		p8_next_param_bytes = (param && param.p8_sbuf) ? param.p8_bin : 0;
		p8_cart_request = P8_CART_LOAD;
	}
	else if (id == B_RUN)
	{
		entity param = a.p8_s0t == P8_STR ? a.p8_s0e : NULL;
		strcpy(p8_next_param, param ? p8_str_to_binenc(param) : p8_param);
		p8_next_param_bytes = param ? ((param.p8_sbuf) ? param.p8_bin : 0) : p8_param_bytes;
		p8_cart_request = P8_CART_RUN;
	}
	else
	{
		if (a.p8_s0t != P8_STR || a.p8_s0e.p8_sbuf) { p8_none(); return; }
		string cmd = a.p8_s0e.p8_str;
		if (cmd == "go_back")
		{
			if (!p8_back_count || !p8_request_local_cart(p8_back_carts[p8_back_count - 1])) { p8_none(); return; }
			p8_cart_request = P8_CART_BACK;
		}
		else if (cmd == "reset")
		{
			strcpy(p8_next_param, p8_param);
			p8_next_param_bytes = p8_param_bytes;
			p8_cart_request = P8_CART_RUN;
		}
		else if (cmd == "pause")
		{
			p8_pause_requested = true;
			p8_none();
			return;
		}
		else if (cmd == "shutdown")
		{
			p8_stopped = 1; P8_SYNC_YIELD_AT();
			p8_none();
			return;
		}
		else
		{
			p8_none();
			return;
		}
	}
	p8_none();
	p8_flow = P8_CART_TRANSFER;
}

// The cartridge reset() call restores 0x5f00..0x5f7f in place.
void p8_rng_seed(float hi, float lo);
void p8_reset_registers()
{
	p8_poke(0x5f2d, 0);
	float k;
	p8_spal_mod = 1; p8_rpal_mod = 1; p8_pal_dirty = 1;
	p8_pal_reset(0); p8_pal_reset(1); p8_pal_reset(2);
	for (k = 0; k < 16; ++k) p8_raster_lines[k] = 0;
	for (k = 0; k < 128; ++k) p8_hw_ram[k] = 0;
	if (p8_benching) p8_rng_seed(1, 0);
	else p8_rng_seed(floor(random() * 32768), floor(random() * 65536));
	p8_video_mode = p8_raster_mode = 0;
	p8_bitplane = 255;
	p8_camx = p8_camy = 0; p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128; p8_pen = 6;
	p8_fillp_mask = 0; p8_fillp_flags = 0; p8_draw_misc = 0; p8_line_state = 0; p8_line_x = 0; p8_line_y = 0;
	p8_tline_mx = p8_tline_my = p8_tline_ox = p8_tline_oy = 0;
	p8_tline_scale = 8;
	p8_gfx_page = 0; p8_scr_page = 96; p8_map_page = 32; p8_map_width = 128; p8_print_attr = 0; p8_btnp_delay = 0; p8_btnp_interval = 0;
	p8_scr_dirty = 1;
}
entity p8_typestr[9];
float p8_N(float t, float n, entity e)   // an argument as a number: a number, bool, or a string that reads as one, else 0
{
	if (t == P8_NUM) return n;
	if (t == P8_BOOL) return ((n) ? 1 : 0);
	if (t == P8_STR) { p8_tonum(p8_str_for_tonum(e)); if (p8_t == P8_NUM) return p8_n; }
	return 0;
}
void p8_none() { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
float p8_rawequal(float at, float an, entity ae, float bt, float bn, entity be)
{
	if (at != bt) return false;
	if (at == P8_STR) return p8_streq(ae, be);
	if (at == P8_NUM) return p8_numcmp(an, ae, bn, be) == 0;
	if (at == P8_BOOL) return an == bn;
	if (at == P8_BUI || at == P8_TAB) return an == bn && ae == be;
	return ae == be;
}
// The generator's two little-endian words live in the hardware register bytes.
// Keep each 32-bit word in two 16-bit halves so every operation is exact in QC.
float p8_rng_read16(float offset)
{
	return p8_hw_ram[offset] + p8_hw_ram[offset + 1] * 256;
}
void p8_rng_advance()
{
	float sum = p8_rng_ah + p8_rng_bl;
	p8_rng_ah = (p8_rng_al + p8_rng_bh + ((sum >= 65536) ? 1 : 0)) & 65535;
	p8_rng_al = sum & 65535;
	sum = p8_rng_bl + p8_rng_al;
	p8_rng_bh = (p8_rng_bh + p8_rng_ah + ((sum >= 65536) ? 1 : 0)) & 65535;
	p8_rng_bl = sum & 65535;
	p8_hi = p8_rng_ah; p8_lo = p8_rng_al;
}
void p8_rng_seed(float hi, float lo)
{
	hi &= 32767;
	if (!hi && !lo) { hi = 0xdead; lo = 0xbeef; }
	p8_rng_al = (lo | 0x29ba) - (lo & 0x29ba);
	p8_rng_ah = (hi | 0xbead) - (hi & 0xbead);
	p8_rng_bl = lo & 65535;
	p8_rng_bh = hi & 65535;
	for (float k = 0; k < 32; ++k) p8_rng_advance();
}
void p8_rng_arg(float t, float n, entity e)
{
	if (t == P8_NUM) { p8_tohilo_e(n, e); return; }
	if (t == P8_STR)
	{
		p8_tonum(p8_str_for_tonum(e));
		if (p8_t == P8_NUM)
		{
			if (p8_ex) { p8_hi = p8_xhi; p8_lo = p8_xlo; }
			else p8_tohilo_e(p8_n, p8_e);
			return;
		}
	}
	p8_hi = p8_lo = 0;
}
void p8_rnd(float rangehi, float rangelo)
{
	if (!rangehi && !rangelo) { p8_retn(0); return; }
	p8_rng_advance();
	float hi = p8_hi, lo = p8_lo;
	// Integral bounds only reduce the upper half of the random word.
	if (!rangelo)
	{
		p8_set_hilo(hi - rangehi * floor(hi / rangehi), lo);
		return;
	}
	// Binary long division gives the unsigned remainder for fractional bounds.
	float shifts = 0;
	while (rangehi < 32768 && (rangehi < hi || (rangehi == hi && rangelo < lo)))
	{
		rangehi = rangehi * 2 + floor(rangelo / 32768);
		rangelo = (rangelo * 2) & 65535;
		++shifts;
	}
	for (; shifts >= 0; --shifts)
	{
		if (hi > rangehi || (hi == rangehi && lo >= rangelo))
		{
			hi -= rangehi + (lo < rangelo);
			lo = (lo - rangelo) & 65535;
		}
		rangelo = floor(rangelo / 2) + (rangehi & 1) * 32768;
		rangehi = floor(rangehi / 2);
	}
	p8_set_hilo(hi, lo);
}
float p8_tget_num(entity t, float k) { p8_rawget(t, P8_NUM, k, NULL); return p8_t; }
#define P8_MV(ent, a, b) ent.p8_s##a##t = ent.p8_s##b##t; ent.p8_s##a##n = ent.p8_s##b##n; ent.p8_s##a##e = ent.p8_s##b##e;
void p8_inline_shift_down(entity t)
{
	P8_MV(t, 33, 34) P8_MV(t, 34, 35) P8_MV(t, 35, 36) P8_MV(t, 36, 37) P8_MV(t, 37, 38) P8_MV(t, 38, 39)
	P8_MV(t, 39, 40) P8_MV(t, 40, 41) P8_MV(t, 41, 42) P8_MV(t, 42, 43) P8_MV(t, 43, 44) P8_MV(t, 44, 45)
	P8_MV(t, 45, 46) P8_MV(t, 46, 47) P8_MV(t, 47, 48) P8_MV(t, 48, 49) P8_MV(t, 49, 50) P8_MV(t, 50, 51)
	P8_MV(t, 51, 52) P8_MV(t, 52, 53) P8_MV(t, 53, 54) P8_MV(t, 54, 55) P8_MV(t, 55, 56) P8_MV(t, 56, 57)
	P8_MV(t, 57, 58) P8_MV(t, 58, 59) P8_MV(t, 59, 60) P8_MV(t, 60, 61) P8_MV(t, 61, 62) P8_MV(t, 62, 63)
}
void p8_chunk_shift_down(entity ch)
{
	P8_MV(ch, 0, 1)   P8_MV(ch, 1, 2)   P8_MV(ch, 2, 3)   P8_MV(ch, 3, 4)   P8_MV(ch, 4, 5)   P8_MV(ch, 5, 6)   P8_MV(ch, 6, 7)   P8_MV(ch, 7, 8)
	P8_MV(ch, 8, 9)   P8_MV(ch, 9, 10)  P8_MV(ch, 10, 11) P8_MV(ch, 11, 12) P8_MV(ch, 12, 13) P8_MV(ch, 13, 14) P8_MV(ch, 14, 15) P8_MV(ch, 15, 16)
	P8_MV(ch, 16, 17) P8_MV(ch, 17, 18) P8_MV(ch, 18, 19) P8_MV(ch, 19, 20) P8_MV(ch, 20, 21) P8_MV(ch, 21, 22) P8_MV(ch, 22, 23) P8_MV(ch, 23, 24)
	P8_MV(ch, 24, 25) P8_MV(ch, 25, 26) P8_MV(ch, 26, 27) P8_MV(ch, 27, 28) P8_MV(ch, 28, 29) P8_MV(ch, 29, 30) P8_MV(ch, 30, 31) P8_MV(ch, 31, 32)
	P8_MV(ch, 32, 33) P8_MV(ch, 33, 34) P8_MV(ch, 34, 35) P8_MV(ch, 35, 36) P8_MV(ch, 36, 37) P8_MV(ch, 37, 38) P8_MV(ch, 38, 39) P8_MV(ch, 39, 40)
	P8_MV(ch, 40, 41) P8_MV(ch, 41, 42) P8_MV(ch, 42, 43) P8_MV(ch, 43, 44) P8_MV(ch, 44, 45) P8_MV(ch, 45, 46) P8_MV(ch, 46, 47) P8_MV(ch, 47, 48)
	P8_MV(ch, 48, 49) P8_MV(ch, 49, 50) P8_MV(ch, 50, 51) P8_MV(ch, 51, 52) P8_MV(ch, 52, 53) P8_MV(ch, 53, 54) P8_MV(ch, 54, 55) P8_MV(ch, 55, 56)
	P8_MV(ch, 56, 57) P8_MV(ch, 57, 58) P8_MV(ch, 58, 59) P8_MV(ch, 59, 60) P8_MV(ch, 60, 61) P8_MV(ch, 61, 62) P8_MV(ch, 62, 63)
}
#undef P8_MV
void p8_removeat(entity t, float at)   // t[at] out, the rest down one; its value left in p8_t
{
	float n = t.p8_len;
	if (at == 1 && n >= 32 && n <= 16383 && t.p8_i1 >= 32 && t.p8_maxk <= n)
	{
		float vt0 = t.p8_s33t, vn0 = t.p8_s33n; entity ve0 = t.p8_s33e;
		p8_inline_shift_down(t);
		entity ch = p8_arr_chunk_get(t, 0);
		if (ch) { t.p8_s63t = ch.p8_s0t; t.p8_s63n = ch.p8_s0n; t.p8_s63e = ch.p8_s0e; }
		else { t.p8_s63t = 0; t.p8_s63n = 0; t.p8_s63e = NULL; }
		float last_pg = floor((n - 32) / 64);
		for (float pg = 0; pg <= last_pg; ++pg)
		{
			entity nxt = ((pg < last_pg) ? p8_arr_chunk_get(t, (pg + 1) * 64) : NULL);
			if (ch)
			{
				p8_chunk_shift_down(ch);
				if (nxt) { ch.p8_s63t = nxt.p8_s0t; ch.p8_s63n = nxt.p8_s0n; ch.p8_s63e = nxt.p8_s0e; if (nxt.p8_x) ch.p8_x = 1; }
				else { ch.p8_s63t = 0; ch.p8_s63n = 0; ch.p8_s63e = NULL; }
			}
			else if (nxt && nxt.p8_s0t)
			{
				entity nch = p8_arr_chunk_ensure(t, pg * 64);
				if (nch) { nch.p8_s63t = nxt.p8_s0t; nch.p8_s63n = nxt.p8_s0n; nch.p8_s63e = nxt.p8_s0e; if (nxt.p8_x) nch.p8_x = 1; }
			}
			ch = nxt;
		}
		t.p8_len = n - 1;
		while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1;
		if (t.p8_maxk == n) t.p8_maxk = n - 1;
		p8_steps += floor(n / 64);
		p8_rc = 1;
		if (vt0) { p8_t = vt0; p8_n = vn0; p8_e = ve0; }
		else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
		return;
	}
	p8_rawget(t, P8_NUM, at, NULL); float vt = p8_t, vn = p8_n; entity ve = p8_e;
	for (float k = at; k < n; ++k) { p8_rawget(t, P8_NUM, k + 1, NULL); p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); }
	p8_rawset(t, P8_NUM, n, NULL, P8_NIL, 0, NULL);
	p8_steps += floor((n - at) / 16);
	p8_rc = 1; p8_t = vt; p8_n = vn; p8_e = ve;
}
// all()'s iterator: its state st holds the table (p8_st), the place (p8_i0) and the count it last saw (p8_i1)
void p8_allnext(entity st)
{
	entity t = st.p8_st;
	if (t.p8_len < st.p8_i1) st.p8_i0 -= st.p8_i1 - t.p8_len;
	st.p8_i1 = t.p8_len; st.p8_i0 += 1;
	while (st.p8_i0 <= st.p8_i1 && !p8_hasnum(t, st.p8_i0)) st.p8_i0 += 1;
	if (st.p8_i0 <= st.p8_i1) { p8_rawget(t, P8_NUM, st.p8_i0, NULL); p8_rc = 1; } else p8_none();
}
void p8_cleanargs(entity a, float argc)
{
	if (argc <= 3)
	{
		if (argc < 1) a.p8_s0t = P8_NIL;
		if (argc < 2) a.p8_s1t = P8_NIL;
		if (argc < 3) a.p8_s2t = P8_NIL;
		a.p8_s3t = a.p8_s4t = a.p8_s5t = a.p8_s6t = a.p8_s7t = a.p8_s8t = a.p8_s9t = P8_NIL;
		return;
	}
	if (argc < 5) a.p8_s4t = P8_NIL; if (argc < 6) a.p8_s5t = P8_NIL; if (argc < 7) a.p8_s6t = P8_NIL;
	if (argc < 8) a.p8_s7t = P8_NIL; if (argc < 9) a.p8_s8t = P8_NIL; if (argc < 10) a.p8_s9t = P8_NIL;
}
float p8_D(float t, float n, entity e, float d) { if (t == P8_NIL) return d; return p8_N(t, n, e); }   // with a default when nil
void p8_reload();
void p8_draw_builtins(float id, entity a, float argc)
{
	float x, y, k, c;
	if (id == B_SPR) { p8_spr(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, 1), p8_D(a.p8_s4t, a.p8_s4n, a.p8_s4e, 1), p8_truthy(a.p8_s5t, a.p8_s5n), p8_truthy(a.p8_s6t, a.p8_s6n)); p8_none(); return; }
	if (id == B_PSET)
	{
		if (argc >= 3) p8_set_pen(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), a.p8_s2e);
		p8_pset_fill(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_pen);
		p8_none(); return;
	}
	if (id == B_RECTFILL || id == B_RECT)
	{
		float invert = 0;
		if (argc >= 5) invert = p8_set_pen(p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e), a.p8_s4e);
		float x0 = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), y0 = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), x1 = p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), y1 = p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e);
		if (id == B_RECTFILL) p8_rectfill(x0, y0, x1, y1, p8_pen, invert);
		else { p8_rectfill(x0, y0, x1, y0, p8_pen, 0); p8_rectfill(x0, y1, x1, y1, p8_pen, 0); p8_rectfill(x0, y0, x0, y1, p8_pen, 0); p8_rectfill(x1, y0, x1, y1, p8_pen, 0); }
		p8_none(); return;
	}
	if (id == B_CLS)
	{
		p8_clear_screen(floor(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0)), false);
		p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128;
		p8_curx = p8_cury = p8_print_home_x = 0;
		p8_none(); return;
	}
	if (id == B_PRINT)
	{
		if (!argc) { p8_none(); return; }
		float x = p8_curx, y = p8_cury, c = p8_pen;
		bool explicit = argc >= 3;
		if (explicit)
		{
			x = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
			y = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
			if (argc >= 4) c = floor(p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e)) & 255;
		}
		else if (argc >= 2)
			c = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 255;
		float st0 = a.p8_s0t, sn0 = a.p8_s0n; entity se0 = a.p8_s0e;
		entity ste0 = ((st0 == P8_TAB) ? p8_tab_ro(sn0, se0) : NULL);
		if (st0 == P8_TAB && ste0 && ste0.p8_meta)
		{
			p8_metaget(P8_TAB, sn0, se0, p8_names_tostring);
			if (p8_t)
			{
				bool was_can_flip = p8_can_flip; p8_can_flip = false; P8_SYNC_YIELD_AT();
				entity mt_args = p8_frame(); mt_args.p8_s0t = P8_TAB; mt_args.p8_s0n = sn0; mt_args.p8_s0e = se0;
				p8_call(p8_t, p8_n, p8_e, mt_args, 1);
				p8_can_flip = was_can_flip; P8_SYNC_YIELD_AT();
				if (p8_flow) return;
				st0 = p8_t; sn0 = p8_n; se0 = p8_e;
			}
		}
		if (explicit) p8_print_home_x = x;
		p8_pen = c;
		string s = ((st0 == P8_STR && se0.p8_sbuf > 0) ? "" : p8_tostr(st0, sn0, se0));
		float is_bin = (st0 == P8_STR && se0.p8_sbuf > 0);
		entity source = ((st0 == P8_STR) ? se0 : NULL);
		float end_x = p8_print_ex(s, is_bin, x, y, c, !explicit && !(p8_draw_misc & 64), source, NULL);
		if (p8_flow) return;
		a.p8_s0t = P8_NUM; a.p8_s0n = end_x; a.p8_s0e = NULL;
		a.p8_s1t = P8_NUM; a.p8_s1n = p8_print_end_y; a.p8_s1e = NULL;
		p8_result_frame(a, 2); return;
	}
	if (id == B_LINE)
	{
		if (argc <= 1)
		{
			if (argc == 1) p8_set_pen(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), a.p8_s0e);
			p8_line_x = p8_line_y = 0; p8_line_state |= 1;
			p8_none(); return;
		}
		if (argc <= 3)
		{
			if (argc == 3) p8_set_pen(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), a.p8_s2e);
			float nx = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), ny = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
			if (!(p8_line_state & 1)) p8_line(p8_line_x, p8_line_y, nx, ny, p8_pen);
			else { p8_line_x = floor(nx); p8_line_y = floor(ny); p8_line_state -= 1; }
			p8_none(); return;
		}
		if (argc >= 5) p8_set_pen(p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e), a.p8_s4e);
		p8_line(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e), p8_pen);
		p8_none(); return;
	}
	if (id == B_CIRC || id == B_CIRCFILL)
	{
		float invert = 0, filled = id == B_CIRCFILL;
		if (argc >= 4) invert = p8_set_pen(p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e), a.p8_s3e);
		p8_circle(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 4), p8_pen, filled, filled && invert);
		p8_none(); return;
	}
	if (id == B_OVAL || id == B_OVALFILL)
	{
		float invert = 0, filled = id == B_OVALFILL;
		if (argc >= 5) invert = p8_set_pen(p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e), a.p8_s4e);
		float x0 = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)), y0 = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
		float x1 = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)), y1 = floor(p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e));
		p8_ellipse(x0, y0, x1, y1, p8_pen, filled, filled && invert);
		p8_none(); return;
	}
	if (id == B_RRECT || id == B_RRECTFILL)
	{
		float invert = 0, filled = id == B_RRECTFILL;
		if (argc >= 6) invert = p8_set_pen(p8_N(a.p8_s5t, a.p8_s5n, a.p8_s5e), a.p8_s5e);
		float x = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), y = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
		float w = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)), h = floor(p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e));
		float radius = floor(p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e));
		p8_round_rect(x, y, w, h, radius, filled, filled && invert);
		p8_none(); return;
	}
	if (id == B_MAP)
	{
		float def_w = p8_map_cols(), def_h = p8_map_rows();
		float mw = p8_D(a.p8_s4t, a.p8_s4n, a.p8_s4e, def_w), mh = p8_D(a.p8_s5t, a.p8_s5n, a.p8_s5e, def_h);
		p8_map(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, 0), mw, mh, p8_D(a.p8_s6t, a.p8_s6n, a.p8_s6e, 0));
		p8_none(); return;
	}
	if (id == B_SSPR)
	{
		float sw = p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), sh = p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e);
		float dw = p8_D(a.p8_s6t, a.p8_s6n, a.p8_s6e, sw), dh = p8_D(a.p8_s7t, a.p8_s7n, a.p8_s7e, sh);
		p8_blit(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), sw, sh, p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e), p8_N(a.p8_s5t, a.p8_s5n, a.p8_s5e), dw, dh, p8_truthy(a.p8_s8t, a.p8_s8n), p8_truthy(a.p8_s9t, a.p8_s9n));
		p8_none(); return;
	}
	if (id == B_PGET) { x = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) - p8_camx; y = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) - p8_camy; p8_retn(p8_pget(x, y)); return; }
	if (id == B_MGET) { p8_retn(p8_mget(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e))); return; }
	if (id == B_MSET) { p8_mset(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)); p8_none(); return; }
	if (id == B_FGET)
	{
		if (argc == 0) { p8_none(); p8_rc = 1; return; }
		float fv = p8_gff[floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 255];
		if (argc < 2) p8_retn(fv); else p8_retb((fv & p8_pow2[floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 7]) != 0);
		return;
	}
	if (id == B_FSET)
	{
		float fn = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 255;
		if (argc < 3) p8_gff[fn] = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 255;
		else { float fb = p8_pow2[floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 7], fo = p8_gff[fn]; p8_gff[fn] = ((p8_truthy(a.p8_s2t, a.p8_s2n)) ? (fo | fb) : fo - (fo & fb)); }
		p8_none(); return;
	}
	if (id == B_SGET) { p8_retn(p8_sget(floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)), floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)))); return; }
	if (id == B_SSET)
	{
		x = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); y = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
		p8_sset(x, y, ((argc < 3) ? p8_pen : p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)));
		p8_none(); return;
	}
	if (id == B_COLOR) { float op = p8_pen; p8_set_pen(((argc == 0) ? 6 : p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)), ((argc == 0) ? NULL : a.p8_s0e)); p8_retn(op); return; }
	if (id == B_CURSOR)
	{
		float ox = p8_curx, oy = p8_cury, oc = p8_pen;
		p8_curx = p8_print_home_x = floor(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0));
		p8_cury = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
		if (argc >= 3) p8_pen = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)) & 255;
		a.p8_s0t = P8_NUM; a.p8_s0n = ox; a.p8_s0e = NULL;
		a.p8_s1t = P8_NUM; a.p8_s1n = oy; a.p8_s1e = NULL;
		a.p8_s2t = P8_NUM; a.p8_s2n = oc; a.p8_s2e = NULL;
		p8_result_frame(a, 3); return;
	}
	if (id == B_CAMERA)
	{
		float ox = p8_camx, oy = p8_camy;
		p8_camx = floor(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0)); p8_camy = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
		a.p8_s0t = P8_NUM; a.p8_s0n = ox; a.p8_s0e = NULL; a.p8_s1t = P8_NUM; a.p8_s1n = oy; a.p8_s1e = NULL;
		p8_result_frame(a, 2); return;
	}
	if (id == B_CLIP)
	{
		float ox = p8_clx0, oy = p8_cly0, ow = p8_clx1 - p8_clx0, oh = p8_cly1 - p8_cly0;
		if (a.p8_s0t == P8_NIL) { p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128; }
		else
		{
			x = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); y = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
			float w = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)), h = floor(p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e));
			bool previous = p8_truthy(a.p8_s4t, a.p8_s4n);
			float left = ((previous) ? ox : 0), right = ((previous) ? ox + ow : 128);
			float top = ((previous) ? oy : 0), bottom = ((previous) ? oy + oh : 128);
			p8_clx0 = bound(left, x, right); p8_cly0 = bound(top, y, bottom);
			p8_clx1 = bound(left, x + w, right); p8_cly1 = bound(top, y + h, bottom);
		}
		a.p8_s0t = P8_NUM; a.p8_s0n = ox; a.p8_s0e = NULL;
		a.p8_s1t = P8_NUM; a.p8_s1n = oy; a.p8_s1e = NULL;
		a.p8_s2t = P8_NUM; a.p8_s2n = ow; a.p8_s2e = NULL;
		a.p8_s3t = P8_NUM; a.p8_s3n = oh; a.p8_s3e = NULL;
		p8_result_frame(a, 4); return;
	}
	if (id == B_PAL)
	{
		if (argc == 0 || (argc == 1 && a.p8_s0t == P8_NIL)) { p8_pal_reset(0); p8_pal_reset(1); p8_pal_reset(2); p8_none(); return; }
		if (a.p8_s0t == P8_TAB)
		{
			float palette = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
			entity pt = p8_tab_ro(a.p8_s0n, a.p8_s0e);
			if (!pt) { p8_none(); return; }
			for (k = 0; k < pt.p8_i1; ++k)
			{
				p8_slotf(32 + k); float avt = pt.(p8_gft);
				if (avt)
				{
					float ci = k & 15, cv = floor(p8_N(avt, pt.(p8_gfn), pt.(p8_gfe)));
					p8_pal_set(ci, cv, palette);
				}
			}
			for (k = 0; k < pt.p8_i0; ++k)
			{
				p8_slotf(k); float ikt = pt.(p8_gft), ikn = pt.(p8_gfn);
				p8_slotf(16 + k); float ivt = pt.(p8_gft), ivn = pt.(p8_gfn); entity ive = pt.(p8_gfe);
				if (ikt == P8_NUM && ivt)
				{
					float ci = floor(ikn) & 15, cv = floor(p8_N(ivt, ivn, ive));
					p8_pal_set(ci, cv, palette);
				}
			}
			for (entity en = pt.p8_first; en; en = en.p8_lnx) if (en.p8_kt == P8_NUM && en.p8_vt)
			{
				float ci = floor(en.p8_kn) & 15, cv = floor(p8_N(en.p8_vt, en.p8_vn, en.p8_ve));
				p8_pal_set(ci, cv, palette);
			}
			p8_none(); return;
		}
		if (argc == 1)
		{
			p8_pal_reset(floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)));
			p8_none(); return;
		}
		float c0 = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 15, c1 = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
		float palette = floor(p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0));
		float previous = p8_pal_get(c0, palette);
		p8_pal_set(c0, c1, palette);
		p8_retn(previous); return;
	}
	if (id == B_PALT)
	{
		if (argc < 2)
		{
			float prev_mask = 0;
			for (k = 0; k < 16; ++k) if (p8_palt[k]) prev_mask += p8_pow2[15 - k];
			if (argc == 0) { for (k = 0; k < 16; ++k) p8_palt_set(k, k == 0); }
			else { float m = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); for (k = 0; k < 16; ++k) p8_palt_set(k, m & p8_pow2[15 - k]); }
			p8_set_hilo(prev_mask, 0); return;
		}
		float ci = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 15;
		float prev_t = p8_palt[ci];
		p8_palt_set(ci, p8_truthy(a.p8_s1t, a.p8_s1n));
		p8_retb(prev_t); return;
	}
	if (id == B_FILLP)
	{
		float prev_mask = p8_fillp_mask;
		float prev_flags = ((p8_fillp_flags & 1) ? 32768 : 0) + ((p8_fillp_flags & 2) ? 16384 : 0);
		p8_tohilo_e(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0), a.p8_s0e);
		p8_fillp_mask = p8_hi;
		p8_fillp_flags = ((p8_lo & 32768) ? 1 : 0) + ((p8_lo & 16384) ? 2 : 0) + ((p8_lo & 8192) ? 4 : 0);
		p8_set_hilo(prev_mask, prev_flags); return;
	}
	if (id == B_TLINE)
	{
		if (argc == 1)
		{
			float precision = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e));
			p8_tline_scale = ((precision > 0) ? pow(2, 16 - min(32, precision)) : 8);
			p8_none(); return;
		}
		p8_tline(
			p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e),
			p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e),
			p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e), p8_N(a.p8_s5t, a.p8_s5n, a.p8_s5e),
			p8_D(a.p8_s6t, a.p8_s6n, a.p8_s6e, 0.125), p8_D(a.p8_s7t, a.p8_s7n, a.p8_s7e, 0),
			p8_D(a.p8_s8t, a.p8_s8n, a.p8_s8e, 0)
		);
		p8_none(); return;
	}
	p8_none();
}
float p8_held_p(float pl, float i)
{
	if (pl == 0)
	{
		if (i == 0) return p8_held0; if (i == 1) return p8_held1; if (i == 2) return p8_held2;
		if (i == 3) return p8_held3; if (i == 4) return p8_held4; if (i == 5) return p8_held5;
		return p8_held6;
	}
	if (pl == 1)
	{
		if (i == 0) return p8_p1_held0; if (i == 1) return p8_p1_held1; if (i == 2) return p8_p1_held2;
		if (i == 3) return p8_p1_held3; if (i == 4) return p8_p1_held4; if (i == 5) return p8_p1_held5;
	}
	return 0;
}
float p8_held(float i) { return p8_held_p(0, i); }
float p8_pressed_p(float pl, float i)
{
	float h = p8_held_p(pl, i);
	if (h == 1) return true;
	if (p8_btnp_delay == 255) return false;
	float dl = ((p8_btnp_delay > 0) ? p8_btnp_delay : 15);
	float iv = ((p8_btnp_interval > 0) ? p8_btnp_interval : 4);
	// The repeat registers use 30 Hz ticks even when a cart uses _update60.
	if (p8_target_fps == 60) { dl *= 2; iv *= 2; }
	if (h > dl) { h -= dl + 1; return (h - iv * floor(h / iv)) == 0; }
	return false;
}
float p8_pressed(float i) { return p8_pressed_p(0, i); }
float p8_trig_lo(float lo, bool cosine)
{
	float phase = floor((lo + 2) / 4);
	if (cosine) phase -= 4096;
	phase = phase & 16383;
	float index = phase & 8191;
	if (index > 4096) index = 8192 - index;
	float value = (index == 4096 ? 1 : p8_pxg(p8_sine_rows[floor(index / 128)], index & 127));
	return (phase < 8192 ? -value : value);
}
float p8_trig(float x, entity exact, bool cosine)
{
	p8_tohilo_e(x, exact);
	return p8_trig_lo(p8_lo, cosine);
}
vector p8_math_words(float t, float n, entity e)
{
	if (!p8_arith_hilo(t, n, e)) return '0 0 0';
	return vec3(p8_hi, p8_lo, 0);
}
float p8_math_cmp(vector a, vector b)
{
	if (a.x == b.x) return a.y - b.y;
	return ((a.x + 32768) & 65535) - ((b.x + 32768) & 65535);
}
void p8_math_minmax(vector a, vector b, bool upper)
{
	float cmp = p8_math_cmp(a, b);
	if ((upper) ? cmp > 0 : cmp < 0) b = a;
	p8_set_hilo(b.x, b.y);
}
void p8_math_mid(vector a, vector b, vector c)
{
	if (p8_math_cmp(a, b) > 0) { vector swap = a; a = b; b = swap; }
	if (p8_math_cmp(c, a) < 0) c = a;
	else if (p8_math_cmp(c, b) > 0) c = b;
	p8_set_hilo(c.x, c.y);
}
bool p8_sqrt_exceeds(float root, float hi, float lo)
{
	// Compare root^2 against the input shifted left by 16 bits.
	float rh = floor(root / 65536), rl = root & 65535;
	float cross = rh * rl;
	float middle = p8_mul16_high(rl, rl) + 2 * (cross & 65535);
	float high = rh * rh + 2 * floor(cross / 65536) + floor(middle / 65536);
	if (high != hi) return high > hi;
	middle &= 65535;
	if (middle != lo) return middle > lo;
	return (rl & 255) != 0; // The low word vanishes iff the root is a multiple of 256.
}
void p8_math_unary(float id, float hi, float lo)
{
	if (id == B_FLR) { p8_set_hilo(hi, 0); return; }
	if (id == B_CEIL) { p8_set_hilo(hi + (lo != 0), 0); return; }
	if (id == B_ABS)
	{
		if (hi == 32768 && !lo) p8_set_hilo(32767, 65535);
		else if (hi >= 32768) p8_set_hilo(-hi - (lo != 0), -lo);
		else p8_set_hilo(hi, lo);
		return;
	}
	if (hi >= 32768 || (!hi && !lo)) { p8_retn(0); return; }
	// Correct the float estimate by at most one fixed-point unit.
	float root = floor(sqrt(hi + lo / 65536) * 65536);
	if (p8_sqrt_exceeds(root, hi, lo)) --root;
	else if (!p8_sqrt_exceeds(root + 1, hi, lo)) ++root;
	p8_retn(root / 65536);
}
vector p8_angle_magnitude(vector v)
{
	if (v.x >= 32768)
	{
		v.x = (-v.x - (v.y != 0)) & 65535;
		v.y = (-v.y) & 65535;
	}
	return v;
}
float p8_angle_reciprocal(float hi, float lo)
{
	// Round the float estimate first, then compare its exact product to 2048.
	float index = floor(2048 / (hi + lo / 65536) + 0.5);
	float low = index * (lo & 255);
	float middle = index * floor(lo / 256) + floor(low / 256);
	float high = index * hi + floor(middle / 256);
	if (high > 2048 || (high == 2048 && ((middle & 255) || (low & 255)))) --index;
	return index;
}
void p8_math_atan2(vector a, vector b)
{
	bool y_positive = b.x < 32768 && (b.x || b.y);
	if (!a.x && !a.y) { p8_retn(((y_positive) ? 0.75 : 0.25)); return; }
	vector x = p8_angle_magnitude(a), y = p8_angle_magnitude(b);
	// The vertical component saturates at the positive limit when negated.
	if (y.x == 32768) y = '32767 65535 0';
	bool steep = x.x < y.x || (x.x == y.x && x.y < y.y);
	float index = 2048;
	if (steep)
	{
		// Quantize the y/x slope to signed 16.16 before taking its reciprocal.
		p8_calc_hilo(4, y.x, y.y, x.x, x.y);
		if (p8_ex) index = p8_angle_reciprocal(p8_xhi, p8_xlo);
		else { p8_tohilo(p8_n); index = p8_angle_reciprocal(p8_hi, p8_lo); }
	}
	else if (x.x != y.x || x.y != y.y)
	{
		float first = p8_div_digit(y.x, y.y, 0, x.x, x.y);
		index = first * 8 + floor(p8_div_digit(p8_hi, p8_lo, 0, x.x, x.y) / 32);
	}
	float angle = floor(atan2(index, 2048) * 10430.378350470453 + 0.5); // 65536 / (2 * pi)
	if (steep) angle = 16384 - angle;
	if (a.x >= 32768) angle = 32768 - angle;
	if (y_positive) angle = (-angle) & 65535;
	p8_retn(angle / 65536);
}
float p8_num_builtins(float id, entity a, float argc)   // true when id was one of these
{
	if (id == B_RND)
	{
		if (a.p8_s0t == P8_TAB)
		{
			entity t = p8_tab_ro(a.p8_s0n, a.p8_s0e);
			if (!t || !t.p8_len) { p8_none(); p8_rc = 1; return true; }
			p8_rng_advance();
			// Table selection uses the top 24 bits of the same random word.
			float bits = p8_hi * 256 + floor(p8_lo / 256);
			float index = bits - t.p8_len * floor(bits / t.p8_len) + 1;
			p8_rawget(t, P8_NUM, index, NULL); p8_rc = 1; return true;
		}
		if (!argc) p8_rnd(1, 0);
		else { p8_rng_arg(a.p8_s0t, a.p8_s0n, a.p8_s0e); p8_rnd(p8_hi, p8_lo); }
		return true;
	}
	if (id == B_SRAND)
	{
		p8_rng_arg(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		p8_rng_seed(p8_hi, p8_lo); p8_none(); return true;
	}
	if (id == B_FLR || id == B_CEIL || id == B_ABS || id == B_SQRT)
	{
		vector first = p8_math_words(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		p8_math_unary(id, first.x, first.y);
		return true;
	}
	if (id >= B_ATAN2 && id <= B_MID)
	{
		vector first = p8_math_words(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		vector second = p8_math_words(a.p8_s1t, a.p8_s1n, a.p8_s1e);
		if (id == B_ATAN2) p8_math_atan2(first, second);
		else if (id == B_MID) p8_math_mid(first, second, p8_math_words(a.p8_s2t, a.p8_s2n, a.p8_s2e));
		else p8_math_minmax(first, second, id == B_MAX);
		return true;
	}
	float x = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), y, i, k;
	if (id == B_BTN || id == B_BTNP)
	{
		if (argc == 0)
		{
			if (id == B_BTN) { p8_retn(p8_hw_ram[0x4c] + p8_hw_ram[0x4d] * 256); return true; }
			float m = 0;
			for (k = 0; k < 7; ++k) if (p8_pressed_p(0, k)) m += p8_pow2[k];
			for (k = 0; k < 6; ++k) if (p8_pressed_p(1, k)) m += p8_pow2[k + 8];
			p8_retn(m); return true;
		}
		i = floor(x);
		float pl = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
		if (pl == 1)
		{
			p8_p2_used = true;
			if (i >= 0 && i <= 3) p8_p2_dpad_used = true;
		}
		if (i < 0 || i > 7 || pl < 0 || pl > 7) { p8_retb(0); return true; }
		if (id == B_BTN)
		{
			float mask = ((pl == 0) ? p8_buttons : ((pl == 1) ? p8_buttons1 : p8_hw_ram[0x4c + pl]));
			p8_retb((mask & p8_pow2[i]) != 0);
			return true;
		}
		if ((pl == 0 && i <= 6) || (pl == 1 && i <= 5)) { p8_retb(p8_pressed_p(pl, i)); return true; }
		p8_retb(0); return true;
	}
	if (id == B_SIN || id == B_COS) { p8_retn(p8_trig(x, a.p8_s0e, id == B_COS)); return true; }
	if (id == B_SGN) { p8_retn(((x < 0) ? -1 : 1)); return true; }
	y = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
	if (id >= B_BAND && id <= B_ROTR)
	{
		p8_tohilo_e(x, ((a.p8_s0t == P8_NUM) ? a.p8_s0e : NULL)); float ah = p8_hi, al = p8_lo;
		if (id == B_BNOT) { p8_set_hilo(65535 - ah, 65535 - al); return true; }
		if (id == B_SHL) { p8_shl_hl(ah, al, y); return true; }
		if (id == B_SHR) { p8_shr_hl(ah, al, y); return true; }
		if (id == B_LSHR) { p8_lshr_hl(ah, al, y); return true; }
		if (id == B_ROTL) { p8_rotl_hl(ah, al, y); return true; }
		if (id == B_ROTR) { p8_rotl_hl(ah, al, 32 - (floor(y) & 31)); return true; }
		p8_tohilo_e(y, ((a.p8_s1t == P8_NUM) ? a.p8_s1e : NULL));
		if (id == B_BAND) { p8_set_hilo(ah & p8_hi, al & p8_lo); return true; }
		if (id == B_BOR) { p8_set_hilo(ah | p8_hi, al | p8_lo); return true; }
		p8_set_hilo((ah | p8_hi) - (ah & p8_hi), (al | p8_lo) - (al & p8_lo)); return true;
	}
	if (id == B_TIME)
	{
		float ticks = p8_time_ticks;
		if (p8_started == 2) ticks += ((p8_target_fps == 60) ? 1 : 2);
		float seconds = floor(ticks / 60);
		p8_rc = 1; p8_set_hilo(seconds & 65535, floor((ticks - seconds * 60) * 65536 / 60));
		return true;
	}
	return false;
}
string p8_hex4(float v) { string h = "0123456789abcdef", o = ""; for (float k = 0; k < 4; ++k) { float d = v - 16 * floor(v / 16); o = strcat(substring(h, d, 1), o); v = floor(v / 16); } return o; }
void p8_call_simple(float ft, float fn, entity fe, float a0t, float a0n, entity a0e, float argc)
{
	entity args = p8_frame(); args.p8_s0t = a0t; args.p8_s0n = a0n; args.p8_s0e = a0e;
	p8_call(ft, fn, fe, args, argc);
}
void p8_foreach_run(float ft, float fn, entity fe, entity fst, bool resumed)
{
	entity root = p8_frame();
	root.p8_s0t = ft; root.p8_s0n = fn; root.p8_s0e = fe;
	root.p8_s1t = P8_BUI; root.p8_s1n = B_ALLIT; root.p8_s1e = fst;
	root.p8_i1 = 2; root.p8_apv = p8_root_frames; p8_root_frames = root;
	for (;;)
	{
		p8_allnext(fst); if (p8_rc == 0 || p8_t == P8_NIL) break;
		p8_call_simple(ft, fn, fe, p8_t, p8_n, p8_e, 1);
		if (p8_flow) break;
	}
	p8_root_frames = root.p8_apv; root.p8_apv = NULL;
	p8_release(root);
	if (p8_flow == 6)
	{
		entity cn = p8_co_push(P8_CO_FOREACH, p8_fr, NULL, NULL, NULL, 0, 0, 0, 0);
		p8_co_save(cn, 0, ft, fn, fe);
		p8_co_save(cn, 1, P8_BUI, B_ALLIT, fst);
		return;
	}
	if (!p8_flow) p8_none();
}
void p8_coresume_finish(entity co, entity prev_co, entity prev_st, entity prev_fr, entity prev_roots, float prev_depth, float prev_line, entity new_stk)
{
	float k;
	if (p8_c_sp > 0) p8_c_sp -= 1;
	p8_cur_co = prev_co; p8_co_stack = prev_st; p8_fr = prev_fr; p8_root_frames = prev_roots;
	if (p8_flow == 6 && p8_yield_host)
	{
		p8_co_push(P8_CO_CORESUME, prev_fr, NULL, co, new_stk, 0, prev_depth, 0, prev_line);
		return;
	}
	if (p8_flow == 6)
	{
		co.p8_x = 1; co.p8_st = new_stk;
		p8_flow = 0; p8_cur_line = prev_line;
		entity yres = p8_frame();
		yres.p8_s0t = P8_BOOL; yres.p8_s0n = 1; yres.p8_s0e = NULL;
		float ycnt = p8_rc;
		if (ycnt == 1) { if (p8_ex) p8_box_num(); yres.p8_s1t = p8_t; yres.p8_s1n = p8_n; yres.p8_s1e = p8_e; }
		else if (ycnt > 1) { entity ysrc = p8_rf; for (k = 0; k < ycnt; ++k) { p8_getslot(ysrc, k); p8_setslot(yres, k + 1, p8_t, p8_n, p8_e); } }
		p8_result_frame(yres, 1 + ycnt); return;
	}
	if (p8_flow == 4)
	{
		co.p8_x = 3; p8_co_free_chain(new_stk); co.p8_st = NULL;
		p8_flow = 0; p8_depth = prev_depth; p8_cur_line = prev_line;
		entity eres = p8_frame();
		eres.p8_s0t = P8_BOOL; eres.p8_s0n = 0; eres.p8_s0e = NULL;
		eres.p8_s1t = P8_STR; eres.p8_s1n = 0; eres.p8_s1e = p8_newstr(p8_err_reason);
		p8_result_frame(eres, 2); return;
	}
	co.p8_x = 3; p8_co_free_chain(new_stk); co.p8_st = NULL;
	if (p8_flow == P8_CART_TRANSFER) return;
	p8_flow = 0; p8_cur_line = prev_line;
	entity dres = p8_frame();
	dres.p8_s0t = P8_BOOL; dres.p8_s0n = 1; dres.p8_s0e = NULL;
	float dcnt = p8_rc;
	if (dcnt == 1) { if (p8_ex) p8_box_num(); dres.p8_s1t = p8_t; dres.p8_s1n = p8_n; dres.p8_s1e = p8_e; }
	else if (dcnt > 1) { entity dsrc = p8_rf; for (k = 0; k < dcnt; ++k) { p8_getslot(dsrc, k); p8_setslot(dres, k + 1, p8_t, p8_n, p8_e); } }
	p8_result_frame(dres, 1 + dcnt);
}
void p8_coresume_resume(entity co, entity inner_stk, float prev_depth, float prev_line)
{
	entity prev_co = p8_cur_co, prev_st = p8_co_stack, prev_fr = p8_fr, prev_roots = p8_root_frames;
	if (p8_c_sp < 16) { p8_c_co[p8_c_sp] = prev_co; p8_c_st[p8_c_sp] = prev_st; p8_c_fr[p8_c_sp] = prev_fr; p8_c_rf[p8_c_sp] = prev_roots; p8_c_sp += 1; }
	p8_cur_co = co; p8_co_stack = NULL; p8_fr = NULL; p8_root_frames = NULL;
	co.p8_x = 2;
	p8_co_resume_chain(inner_stk);
	p8_coresume_finish(co, prev_co, prev_st, prev_fr, prev_roots, prev_depth, prev_line, p8_co_stack);
}
void p8_rom_builtin(float id, entity args, float argc);
void p8_data_builtins(float id, entity st, entity a, float argc)
{
	float k, i, j, n, cnt;
	entity t = ((a.p8_s0t == P8_TAB) ? p8_tab_ro(a.p8_s0n, a.p8_s0e) : a.p8_s0e);
	string s;
	if (id == B_SUB)
	{
		if (a.p8_s0t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		float is_sbuf = (a.p8_s0t == P8_STR && a.p8_s0e.p8_sbuf > 0);
		s = ((is_sbuf) ? "" : p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e));
		n = ((is_sbuf) ? a.p8_s0e.p8_bin : strlen(s));
		if (a.p8_s1t == P8_NUM) i = floor(a.p8_s1n);
		else if (a.p8_s1t == P8_STR) { p8_tonum(p8_tostr(P8_STR, 0, a.p8_s1e)); i = ((p8_t == P8_NUM) ? floor(p8_n) : 1); }
		else i = 1;
		j = ((a.p8_s2t == P8_NUM) ? floor(a.p8_s2n) : n);
		if (i < 0) i = n + i + 1; if (j < 0) j = n + j + 1; if (i < 1) i = 1; if (j > n) j = n;
		if (i > j) { p8_retstr(""); p8_rc = 1; return; }
		float slen = j - i + 1;
		if (!is_sbuf) { p8_retstr(substring(s, i - 1, slen)); p8_rc = 1; return; }
		float srcb = a.p8_s0e.p8_sbuf - 1;
		p8_steps += floor(slen / 8);
		if (slen < P8_SBUF_MIN)
		{
			string out_raw = "", seg = ""; float has0 = 0;
			for (k = 0; k < slen; ++k)
			{
				float ch = p8_sbuf_byte(srcb, i - 1 + k);
				if (ch == 0) { has0 = 1; break; }
				seg = strcat(seg, chr2str(ch));
				if ((k & 31) == 31) { out_raw = strcat(out_raw, seg); seg = ""; }
			}
			if (!has0) { p8_retstr(strcat(out_raw, seg)); p8_rc = 1; return; }
		}
		float dstb = buf_create(), ci = 0, cc = 0;
		string chunk = "", seg2 = "";
		for (k = 0; k < slen; ++k)
		{
			float ch2 = p8_sbuf_byte(srcb, i - 1 + k);
			seg2 = strcat(seg2, p8_sbuf_enc[ch2 & 255]); cc += 1;
			if ((cc & 15) == 0) { chunk = strcat(chunk, seg2); seg2 = ""; }
			if (cc >= 256) { bufstr_set(dstb, ci, chunk); chunk = ""; ci += 1; cc = 0; }
		}
		if (seg2 != "") chunk = strcat(chunk, seg2);
		if (chunk != "") bufstr_set(dstb, ci, chunk);
		p8_retsbufstr(dstb, slen); p8_rc = 1; return;
	}
	if (id == B_TONUM)
	{
		float fl = ((a.p8_s1t == P8_NUM) ? floor(a.p8_s1n) : 0);
		if (a.p8_s0t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		if (a.p8_s0t == P8_NUM) { p8_retn(a.p8_s0n); p8_e = a.p8_s0e; return; }
		if (a.p8_s0t == P8_BOOL) { p8_retn(((a.p8_s0n) ? 1 : 0)); return; }
		if (a.p8_s0t == P8_STR)
		{
			string ts = p8_str_for_tonum(a.p8_s0e);
			if (fl & 3) p8_tonum_flags(ts, fl);
			else p8_tonum(ts);
			if (p8_t == P8_NIL && (fl & 4)) p8_retn(0);
			p8_rc = 1; return;
		}
		if (fl & 4) { p8_retn(0); return; }
		p8_none(); p8_rc = 1; return;
	}
	if (id == B_ADD)
	{
		if (a.p8_s0t != P8_TAB) { p8_none(); p8_rc = 1; return; }
		t = p8_tab_rw(a.p8_s0n, a.p8_s0e);
		if (!t || t == p8_oom_ent) { p8_none(); p8_rc = 1; return; }
		if (a.p8_s2t != P8_NIL)
		{
			float at = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
			if (at < 1 || at > t.p8_len + 1) { p8_err("bad argument #0 to 'add' (position out of bounds)"); return; }
			for (k = t.p8_len; k >= at; --k) { p8_rawget(t, P8_NUM, k, NULL); p8_rawset(t, P8_NUM, k + 1, NULL, p8_t, p8_n, p8_e); }
			p8_rawset(t, P8_NUM, at, NULL, a.p8_s1t, a.p8_s1n, a.p8_s1e);
		}
		else p8_rawset(t, P8_NUM, t.p8_len + 1, NULL, a.p8_s1t, a.p8_s1n, a.p8_s1e);
		p8_rc = 1; p8_t = a.p8_s1t; p8_n = a.p8_s1n; p8_e = a.p8_s1e; return;
	}
	if (id == B_DEL)
	{
		if (a.p8_s0t != P8_TAB || !t) { p8_none(); return; }
		for (k = 1; k <= t.p8_len; ++k)
		{
			p8_rawget(t, P8_NUM, k, NULL);
			if (p8_rawequal(p8_t, p8_n, p8_e, a.p8_s1t, a.p8_s1n, a.p8_s1e)) { p8_removeat(t, k); return; }
		}
		p8_none(); return;
	}
	if (id == B_DELI)
	{
		if (a.p8_s0t != P8_TAB || !t || !t.p8_len) { p8_none(); return; }
		float di = ((argc < 2) ? t.p8_len : floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (di < 1 || di > t.p8_len) { p8_none(); return; }
		p8_removeat(t, di); return;
	}
	if (id == B_COUNT)
	{
		if (a.p8_s0t != P8_TAB) { p8_none(); p8_rc = 1; return; }
		if (!t) { p8_retn(0); return; }
		if (argc < 2)
		{
			if (t.p8_meta)
			{
				p8_metaget(P8_TAB, a.p8_s0n, a.p8_s0e, p8_names_len);
				if (p8_t) { p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, a.p8_s0n, a.p8_s0e, 1); return; }
			}
			p8_retn(t.p8_len); return;
		}
		cnt = 0; for (k = 1; k <= t.p8_len; ++k) { p8_rawget(t, P8_NUM, k, NULL); if (p8_rawequal(p8_t, p8_n, p8_e, a.p8_s1t, a.p8_s1n, a.p8_s1e)) cnt += 1; }
		p8_retn(cnt); return;
	}
	if (id == B_ALL)
	{
		entity ns = p8_alloc(8); ns.p8_i0 = ns.p8_i1 = 0;
		if (a.p8_s0t == P8_TAB && t) { ns.p8_st = t; ns.p8_i0 = 0; ns.p8_i1 = t.p8_len; } else ns.p8_st = NULL;
		p8_rc = 1; p8_t = P8_BUI; p8_n = B_ALLIT; p8_e = ns; return;
	}
	if (id == B_ALLIT) { if (!st || !st.p8_st) { p8_none(); return; } p8_allnext(st); return; }
	if (id == B_FOREACH)
	{
		if (a.p8_s0t != P8_TAB || !t) { p8_none(); return; }
		entity fst = p8_alloc(8); fst.p8_st = t; fst.p8_i0 = 0; fst.p8_i1 = t.p8_len;
		p8_foreach_run(a.p8_s1t, a.p8_s1n, a.p8_s1e, fst, false);
		return;
	}
	if (id == B_NEXT)
	{
		if (a.p8_s0t != P8_TAB) { p8_err("bad argument to next"); return; }
		if (!t) { p8_none(); p8_rc = 1; return; }
		float ac = t.p8_i1, ic = t.p8_i0, start_a = -1, start_c = -1, start_i = -1;
		entity en = NULL;
		if (a.p8_s1t == P8_NIL) { start_a = 0; start_c = 0; start_i = 0; }
		else if (a.p8_s1t == P8_NUM && a.p8_s1n >= 0 && a.p8_s1n < 32 && a.p8_s1n == floor(a.p8_s1n))
		{
			if (a.p8_s1n < ac) { start_a = a.p8_s1n + 1; start_c = 0; start_i = 0; }
			else { p8_none(); p8_rc = 1; return; }
		}
		else if (a.p8_s1t == P8_NUM && a.p8_s1n >= 32 && a.p8_s1n < 16384 && a.p8_s1n == floor(a.p8_s1n))
		{
			float off0 = a.p8_s1n - 32;
			if (off0 < t.p8_amax * 64) { start_c = off0 + 1; start_i = 0; }
			else { p8_none(); p8_rc = 1; return; }
		}
		else
		{
			float ii = p8_ifind(t, a.p8_s1t, a.p8_s1n, a.p8_s1e);
			if (ii >= 0) start_i = ii + 1;
			else { en = p8_find(t, a.p8_s1t, a.p8_s1n, a.p8_s1e); if (en) en = en.p8_lnx; else { p8_none(); p8_rc = 1; return; } }
		}
		if (start_a >= 0)
		{
			for (k = start_a; k < ac; ++k)
			{
				p8_slotf(32 + k);
				float avt = t.(p8_gft);
				if (avt)
				{
					a.p8_s0t = P8_NUM; a.p8_s0n = k; a.p8_s0e = NULL;
					a.p8_s1t = avt; a.p8_s1n = t.(p8_gfn); a.p8_s1e = t.(p8_gfe);
					p8_result_frame(a, 2); return;
				}
			}
		}
		if (start_c >= 0 && t.p8_arr && t.p8_amax > 0)
		{
			float pg = floor(start_c / 64), sl = start_c & 63;
			while (pg < t.p8_amax)
			{
				entity ch = p8_arr_chunk_get(t, pg * 64);
				if (ch)
				{
					for (float si = sl; si < 64; ++si)
					{
						p8_slotf(si);
						float cvt = ch.(p8_gft);
						if (cvt)
						{
							a.p8_s0t = P8_NUM; a.p8_s0n = 32 + pg * 64 + si; a.p8_s0e = NULL;
							a.p8_s1t = cvt; a.p8_s1n = ch.(p8_gfn); a.p8_s1e = ch.(p8_gfe);
							p8_result_frame(a, 2); return;
						}
					}
				}
				pg += 1; sl = 0;
			}
		}
		if (start_i >= 0)
		{
			for (k = start_i; k < ic; ++k)
			{
				p8_slotf(16 + k);
				float ivt = t.(p8_gft);
				if (ivt)
				{
					float ivn = t.(p8_gfn); entity ive = t.(p8_gfe);
					p8_slotf(k);
					a.p8_s0t = t.(p8_gft); a.p8_s0n = t.(p8_gfn); a.p8_s0e = t.(p8_gfe);
					a.p8_s1t = ivt; a.p8_s1n = ivn; a.p8_s1e = ive;
					p8_result_frame(a, 2); return;
				}
			}
			en = t.p8_first;
		}
		while (en && !en.p8_vt) en = en.p8_lnx;
		if (!en) { p8_none(); p8_rc = 1; return; }
		a.p8_s0t = en.p8_kt; a.p8_s0n = en.p8_kn; a.p8_s0e = en.p8_ke; a.p8_s1t = en.p8_vt; a.p8_s1n = en.p8_vn; a.p8_s1e = en.p8_ve;
		p8_result_frame(a, 2); return;
	}
	if (id == B_PAIRS)
	{
		if (a.p8_s0t == P8_TAB && t && t.p8_meta)
		{
			p8_metaget(P8_TAB, a.p8_s0n, a.p8_s0e, p8_names_pairs);
			if (p8_t) { p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, a.p8_s0n, a.p8_s0e, 1); return; }
		}
		if (a.p8_s0t == P8_NIL)
		{
			a.p8_s0t = P8_BUI; a.p8_s0n = B_NOTHING; a.p8_s0e = NULL;
			a.p8_s1t = P8_NIL; a.p8_s1n = 0; a.p8_s1e = NULL;
			a.p8_s2t = P8_NIL; a.p8_s2n = 0; a.p8_s2e = NULL;
			p8_result_frame(a, 3); return;
		}
		if (a.p8_s0t != P8_TAB) { p8_err(strcat("bad argument to pairs (table expected, got ", p8_typename(a.p8_s0t), ")")); return; }
		a.p8_s1t = a.p8_s0t; a.p8_s1n = a.p8_s0n; a.p8_s1e = a.p8_s0e;
		a.p8_s0t = P8_BUI; a.p8_s0n = B_NEXT; a.p8_s0e = NULL; a.p8_s2t = P8_NIL;
		p8_result_frame(a, 3); return;
	}
	if (id == B_IPAIRS)
	{
		if (a.p8_s0t == P8_TAB && t && t.p8_meta)
		{
			p8_metaget(P8_TAB, a.p8_s0n, a.p8_s0e, p8_names_ipairs);
			if (p8_t) { p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, a.p8_s0n, a.p8_s0e, 1); return; }
		}
		if (a.p8_s0t == P8_NIL)
		{
			a.p8_s0t = P8_BUI; a.p8_s0n = B_NOTHING; a.p8_s0e = NULL;
			a.p8_s1t = P8_NIL; a.p8_s1n = 0; a.p8_s1e = NULL;
			a.p8_s2t = P8_NIL; a.p8_s2n = 0; a.p8_s2e = NULL;
			p8_result_frame(a, 3); return;
		}
		if (a.p8_s0t != P8_TAB) { p8_err(strcat("bad argument to ipairs (table expected, got ", p8_typename(a.p8_s0t), ")")); return; }
		a.p8_s1t = a.p8_s0t; a.p8_s1n = a.p8_s0n; a.p8_s1e = a.p8_s0e;
		a.p8_s0t = P8_BUI; a.p8_s0n = B_IPAIRSIT; a.p8_s0e = NULL; a.p8_s2t = P8_NUM; a.p8_s2n = 0; a.p8_s2e = NULL;
		p8_result_frame(a, 3); return;
	}
	if (id == B_IPAIRSIT)
	{
		i = a.p8_s1n + 1;
		if (a.p8_s0t != P8_TAB) { p8_err(strcat("bad argument to ipairs (table expected, got ", p8_typename(a.p8_s0t), ")")); return; }
		if (!t) { p8_none(); p8_rc = 1; return; }
		p8_rawget(t, P8_NUM, i, NULL);
		if (p8_t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		a.p8_s1t = p8_t; a.p8_s1n = p8_n; a.p8_s1e = p8_e; a.p8_s0t = P8_NUM; a.p8_s0n = i; a.p8_s0e = NULL;
		p8_result_frame(a, 2); return;
	}
	if (id == B_TOSTRING)
	{
		if (argc == 0) { p8_retstr(""); p8_rc = 1; return; }
		if (a.p8_s0t == P8_TAB && t && t.p8_meta)
		{
			p8_metaget(P8_TAB, a.p8_s0n, a.p8_s0e, p8_names_tostring);
			if (p8_t) { p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, a.p8_s0n, a.p8_s0e, 1); return; }
		}
		if (a.p8_s0t == P8_STR) { p8_rc = 1; p8_t = P8_STR; p8_n = 0; p8_e = a.p8_s0e; p8_ex = 0; return; }
		p8_retstr(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e)); p8_rc = 1; return;
	}
	if (id == B_TOSTR)
	{
		if (argc == 0) { p8_retstr(""); p8_rc = 1; return; }
		if (a.p8_s0t == P8_TAB && t && t.p8_meta)
		{
			p8_metaget(P8_TAB, a.p8_s0n, a.p8_s0e, p8_names_tostring);
			if (p8_t) { p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, a.p8_s0n, a.p8_s0e, 1); return; }
		}
		if (a.p8_s0t == P8_NUM && a.p8_s1t != P8_NIL)
		{
			float fl = ((a.p8_s1t == P8_BOOL) ? ((a.p8_s1n) ? 1 : 0) : floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
			if (fl & 1)
			{
				p8_tohilo_e(a.p8_s0n, a.p8_s0e);
				if (fl & 2) p8_retstr(strcat("0x", p8_hex4(p8_hi), p8_hex4(p8_lo)));
				else p8_retstr(strcat("0x", p8_hex4(p8_hi), ".", p8_hex4(p8_lo)));
				p8_rc = 1; return;
			}
			if (fl & 2)
			{
				p8_tohilo_e(a.p8_s0n, a.p8_s0e);
				p8_retstr(p8_int32_dec(p8_hi, p8_lo));
				p8_rc = 1; return;
			}
		}
		if (a.p8_s0t == P8_STR) { p8_rc = 1; p8_t = P8_STR; p8_n = 0; p8_e = a.p8_s0e; p8_ex = 0; return; }
		p8_retstr(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e)); p8_rc = 1; return;
	}
	if (id == B_CHR)
	{
		p8_steps += floor(argc / 4);
		if (argc < P8_SBUF_MIN)
		{
			string raw = "", seg = ""; float has0 = 0;
			for (k = 0; k < argc; ++k)
			{
				p8_getslot(a, k);
				float cb = floor(p8_N(p8_t, p8_n, p8_e)) & 255;
				if (cb == 0) { has0 = 1; break; }
				seg = strcat(seg, chr2str(cb));
				if ((k & 31) == 31) { raw = strcat(raw, seg); seg = ""; }
			}
			if (!has0) { p8_retstr(strcat(raw, seg)); p8_rc = 1; return; }
		}
		float cbuf = buf_create(), ci = 0, cc = 0;
		string chunk = "", seg2 = "";
		for (k = 0; k < argc; ++k)
		{
			p8_getslot(a, k);
			float cb2 = floor(p8_N(p8_t, p8_n, p8_e)) & 255;
			seg2 = strcat(seg2, p8_sbuf_enc[cb2]); cc += 1;
			if ((cc & 15) == 0) { chunk = strcat(chunk, seg2); seg2 = ""; }
			if (cc >= 256) { bufstr_set(cbuf, ci, chunk); chunk = ""; ci += 1; cc = 0; }
		}
		if (seg2 != "") chunk = strcat(chunk, seg2);
		if (chunk != "") bufstr_set(cbuf, ci, chunk);
		p8_retsbufstr(cbuf, argc);
		p8_rc = 1; return;
	}
	if (id == B_ORD)
	{
		if (a.p8_s0t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		float is_sbuf = (a.p8_s0t == P8_STR && a.p8_s0e.p8_sbuf > 0);
		s = ((is_sbuf) ? "" : p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e));
		n = ((is_sbuf) ? a.p8_s0e.p8_bin : strlen(s));
		i = ((argc < 2) ? 1 : floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		float ocnt = ((argc < 3) ? 1 : min(8192, max(0, floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)))));
		if (ocnt <= 0) { p8_none(); return; }
		float obuf = ((is_sbuf) ? a.p8_s0e.p8_sbuf - 1 : -1);
		if (ocnt == 1)
		{
			if (i >= 1 && i <= n) p8_retn(((obuf >= 0) ? p8_sbuf_byte(obuf, i - 1) : str2chr(s, i - 1)));
			else { p8_none(); p8_rc = 1; }
			return;
		}
		p8_steps += floor(ocnt / 4);
		entity ofr = p8_frame(), ocur = ofr; cnt = 0; float ocs = 0;
		for (k = 0; k < ocnt; ++k)
		{
			float pos = i + k;
			if (pos >= 1 && pos <= n)
			{
				if (ocs == 64) { ocur.p8_nx = p8_frame(); ocur = ocur.p8_nx; ocs = 0; }
				float bv = ((obuf >= 0) ? p8_sbuf_byte(obuf, pos - 1) : str2chr(s, pos - 1));
				p8_slotf(ocs); ocur.(p8_gft) = P8_NUM; ocur.(p8_gfn) = bv; ocur.(p8_gfe) = NULL;
				ocs += 1; cnt += 1;
			}
		}
		if (cnt > 0) p8_result_frame(ofr, cnt);
		else { p8_release(ofr); p8_none(); p8_rc = 1; }
		return;
	}
	if (id == B_SPLIT)
	{
		if (a.p8_s0t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		float is_sbuf = (a.p8_s0t == P8_STR && a.p8_s0e.p8_sbuf > 0);
		float conv = ((argc < 3) ? 1 : p8_truthy(a.p8_s2t, a.p8_s2n));
		entity out = p8_newtable(); float idx = 1; string part, sep = ",";
		float bynum = (a.p8_s1t == P8_NUM);
		float sepc = 44; // ','
		float sep_empty = 0;
		if (a.p8_s1t == P8_STR)
		{
			float sl = p8_strlen(a.p8_s1e);
			if (sl == 0) { sep = ""; sep_empty = 1; }
			else if (a.p8_s1e.p8_sbuf > 0) { sepc = p8_sbuf_byte(a.p8_s1e.p8_sbuf - 1, 0); sep = ((sepc > 0) ? chr2str(sepc) : ""); }
			else { sep = ((sl > 1) ? substring(a.p8_s1e.p8_str, 0, 1) : a.p8_s1e.p8_str); sepc = str2chr(sep, 0); }
		}
		float size = ((bynum) ? max(1, floor(a.p8_s1n)) : 1), from = 0, at;
		if (!is_sbuf)
		{
			s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e); n = strlen(s);
			p8_steps += floor(n / 16);
			for (;;)
			{
				if (bynum || sep_empty) { if (from >= n) break; part = substring(s, from, size); from += size; }
				else
				{
					if (sepc == 0) at = -1;
					else at = strstrofs(s, sep, from);
					if (at < 0) { part = substring(s, from, n - from); from = n + 1; }
					else { part = substring(s, from, at - from); from = at + strlen(sep); }
				}
				float done = 0;
				if (conv)
				{
					p8_tonum(part);
					if (p8_t == P8_NUM)
					{
						if (p8_ex) p8_box_num();
						p8_rawset(out, P8_NUM, idx, NULL, P8_NUM, p8_n, p8_e);
						done = 1;
					}
				}
				if (!done) p8_rawset(out, P8_NUM, idx, NULL, P8_STR, 0, p8_newstr(part));
				idx += 1;
				if (!bynum && !sep_empty && from > n) break;
			}
			p8_rc = 1; p8_t = P8_TAB; p8_n = 0; p8_e = out; return;
		}
		// Chunked p8_sbuf split (handles >16KB strings and NUL bytes safely)
		float sbuf = a.p8_s0e.p8_sbuf - 1; n = a.p8_s0e.p8_bin;
		p8_steps += floor(n / 16);
		if (bynum || sep_empty)
		{
			while (from < n)
			{
				float take = min(size, n - from);
				string p_raw = "", p_seg = ""; float p_has0 = 0;
				if (take < P8_SBUF_MIN)
				{
					for (k = 0; k < take; ++k)
					{
						float bch = p8_sbuf_byte(sbuf, from + k);
						if (bch == 0) { p_has0 = 1; break; }
						p_seg = strcat(p_seg, chr2str(bch));
						if ((k & 31) == 31) { p_raw = strcat(p_raw, p_seg); p_seg = ""; }
					}
				}
				else p_has0 = 1;
				if (!p_has0)
				{
					part = strcat(p_raw, p_seg);
					float done2 = 0;
					if (conv) { p8_tonum(part); if (p8_t == P8_NUM) { if (p8_ex) p8_box_num(); p8_rawset(out, P8_NUM, idx, NULL, P8_NUM, p8_n, p8_e); done2 = 1; } }
					if (!done2) p8_rawset(out, P8_NUM, idx, NULL, P8_STR, 0, p8_newstr(part));
				}
				else
				{
					float pb = buf_create(), pci = 0, pcc = 0; string pchk = "", pseg2 = "";
					for (k = 0; k < take; ++k)
					{
						pseg2 = strcat(pseg2, p8_sbuf_enc[p8_sbuf_byte(sbuf, from + k) & 255]); pcc += 1;
						if ((pcc & 15) == 0) { pchk = strcat(pchk, pseg2); pseg2 = ""; }
						if (pcc >= 256) { bufstr_set(pb, pci, pchk); pchk = ""; pci += 1; pcc = 0; }
					}
					if (pseg2 != "") pchk = strcat(pchk, pseg2);
					if (pchk != "") bufstr_set(pb, pci, pchk);
					p8_rawset(out, P8_NUM, idx, NULL, P8_STR, 0, p8_newsbufstr(pb, take));
				}
				from += take; idx += 1;
			}
			p8_rc = 1; p8_t = P8_TAB; p8_n = 0; p8_e = out; return;
		}
		float pstart = 0;
		for (k = 0; k <= n; ++k)
		{
			float hit = (k == n);
			if (!hit && p8_sbuf_byte(sbuf, k) == sepc) hit = 1;
			if (!hit) continue;
			float plen = k - pstart;
			string q_raw = "", q_seg = ""; float q_has0 = 0;
			if (plen < P8_SBUF_MIN)
			{
				for (float qk = 0; qk < plen; ++qk)
				{
					float qch = p8_sbuf_byte(sbuf, pstart + qk);
					if (qch == 0) { q_has0 = 1; break; }
					q_seg = strcat(q_seg, chr2str(qch));
					if ((qk & 31) == 31) { q_raw = strcat(q_raw, q_seg); q_seg = ""; }
				}
			}
			else q_has0 = 1;
			if (!q_has0)
			{
				part = strcat(q_raw, q_seg);
				float done3 = 0;
				if (conv) { p8_tonum(part); if (p8_t == P8_NUM) { if (p8_ex) p8_box_num(); p8_rawset(out, P8_NUM, idx, NULL, P8_NUM, p8_n, p8_e); done3 = 1; } }
				if (!done3) p8_rawset(out, P8_NUM, idx, NULL, P8_STR, 0, p8_newstr(part));
			}
			else
			{
				float qb = buf_create(), qci = 0, qcc = 0; string qchk = "", qseg2 = "";
				for (float qk2 = 0; qk2 < plen; ++qk2)
				{
					qseg2 = strcat(qseg2, p8_sbuf_enc[p8_sbuf_byte(sbuf, pstart + qk2) & 255]); qcc += 1;
					if ((qcc & 15) == 0) { qchk = strcat(qchk, qseg2); qseg2 = ""; }
					if (qcc >= 256) { bufstr_set(qb, qci, qchk); qchk = ""; qci += 1; qcc = 0; }
				}
				if (qseg2 != "") qchk = strcat(qchk, qseg2);
				if (qchk != "") bufstr_set(qb, qci, qchk);
				p8_rawset(out, P8_NUM, idx, NULL, P8_STR, 0, p8_newsbufstr(qb, plen));
			}
			idx += 1; pstart = k + 1;
		}
		p8_rc = 1; p8_t = P8_TAB; p8_n = 0; p8_e = out; return;
	}
	if (id == B_TYPE) { float ty = a.p8_s0t; if (ty != P8_THR && ty > P8_FUN) ty = P8_FUN; p8_rc = 1; p8_t = P8_STR; p8_n = 0; p8_e = p8_typestr[ty]; return; }
	if (id == B_PRINTH)
	{
		float pt0 = a.p8_s0t, pn0 = a.p8_s0n; entity pe0 = a.p8_s0e;
		if (pt0 == P8_TAB && t && t.p8_meta)
		{
			p8_metaget(P8_TAB, pn0, pe0, p8_names_tostring);
			if (p8_t)
			{
				bool was_can_flip = p8_can_flip; p8_can_flip = false; P8_SYNC_YIELD_AT();
				p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, pn0, pe0, 1);
				p8_can_flip = was_can_flip; P8_SYNC_YIELD_AT();
				if (p8_flow) return;
				pt0 = p8_t; pn0 = p8_n; pe0 = p8_e;
			}
		}
		s = p8_tostr(pt0, pn0, pe0);
		if (a.p8_s1t == P8_STR && a.p8_s1e.p8_str == "@clip")
		{
			strcpy(p8_clipboard, s);
			p8_none(); return;
		}
		LOG_INFOF("p8: %s", s);
		p8_outn += 1; for (k = 0; k < strlen(s); ++k) p8_outh = (p8_outh * 31 + str2chr(s, k)) - 65521 * floor((p8_outh * 31 + str2chr(s, k)) / 65521);
		p8_none(); return;
	}
	if (id == B_SETMETA)
	{
		if (a.p8_s0t == P8_TAB)
		{
			if (t && t.p8_meta)
			{
				p8_rawget(t.p8_meta, P8_STR, 0, p8_names_metatable);
				if (p8_t != P8_NIL) { p8_err("cannot change a protected metatable"); return; }
			}
			if (t || a.p8_s1t == P8_TAB)
			{
				t = p8_tab_rw(a.p8_s0n, a.p8_s0e);
				entity mt = ((a.p8_s1t == P8_TAB) ? p8_tab_rw(a.p8_s1n, a.p8_s1e) : NULL);
				if (t && t != p8_oom_ent) t.p8_meta = ((mt != p8_oom_ent) ? mt : NULL);
			}
		}
		p8_rc = 1; p8_t = a.p8_s0t; p8_n = a.p8_s0n; p8_e = a.p8_s0e; return;
	}
	if (id == B_GETMETA)
	{
		if (a.p8_s0t == P8_TAB && t && t.p8_meta)
		{
			p8_rawget(t.p8_meta, P8_STR, 0, p8_names_metatable);
			if (p8_t != P8_NIL) { p8_rc = 1; return; }
			entity mt = t.p8_meta;
			p8_rc = 1; p8_t = P8_TAB;
			if (mt.p8_ctab_id > 0) { p8_n = mt.p8_ctab_id; p8_e = NULL; }
			else { p8_n = 0; p8_e = mt; }
		}
		else { p8_none(); p8_rc = 1; }
		return;
	}
	if (id == B_RAWGET) { if (!t) { p8_none(); p8_rc = 1; return; } p8_rawget(t, a.p8_s1t, a.p8_s1n, a.p8_s1e); p8_rc = 1; return; }
	if (id == B_RAWSET)
	{
		if (a.p8_s1t == P8_NIL) { p8_err("table index is nil"); return; }
		if (t || a.p8_s2t != P8_NIL)
		{
			t = p8_tab_rw(a.p8_s0n, a.p8_s0e);
			if (t && t != p8_oom_ent) p8_rawset(t, a.p8_s1t, a.p8_s1n, a.p8_s1e, a.p8_s2t, a.p8_s2n, a.p8_s2e);
		}
		p8_rc = 1; p8_t = a.p8_s0t; p8_n = a.p8_s0n; p8_e = a.p8_s0e; return;
	}
	if (id == B_RAWEQUAL) { p8_retb(p8_rawequal(a.p8_s0t, a.p8_s0n, a.p8_s0e, a.p8_s1t, a.p8_s1n, a.p8_s1e)); return; }
	if (id == B_RAWLEN) { p8_retn(((a.p8_s0t == P8_TAB) ? ((t) ? t.p8_len : 0) : ((a.p8_s0t == P8_STR) ? p8_strlen(a.p8_s0e) : strlen(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e))))); return; }
	if (id == B_SELECT)
	{
		if (a.p8_s0t == P8_STR && a.p8_s0e.p8_str == "#") { p8_retn(argc - 1); return; }
		i = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e));
		if (i < 0) i = argc + i;
		if (i < 1) { p8_err("bad argument #1 to 'select' (index out of range)"); return; }
		entity sel = p8_frame(); cnt = 0;
		for (k = i; k < argc; ++k) { p8_getslot(a, k); p8_setslot(sel, cnt, p8_t, p8_n, p8_e); cnt += 1; }
		p8_result_frame(sel, cnt); return;
	}
	if (id == B_UNPACK)
	{
		if (a.p8_s0t != P8_TAB) { p8_err("bad argument to unpack"); return; }
		i = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 1)); j = ((a.p8_s2t == P8_NIL) ? ((t) ? t.p8_len : 0) : floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)));
		if (t && i == 1 && j >= 1 && j <= 8 && j < t.p8_i1)
		{
			if (j >= 1) { if (t.p8_s33t) { a.p8_s0t = t.p8_s33t; a.p8_s0n = t.p8_s33n; a.p8_s0e = t.p8_s33e; } else { a.p8_s0t = P8_NIL; a.p8_s0n = 0; a.p8_s0e = NULL; } }
			if (j >= 2) { if (t.p8_s34t) { a.p8_s1t = t.p8_s34t; a.p8_s1n = t.p8_s34n; a.p8_s1e = t.p8_s34e; } else { a.p8_s1t = P8_NIL; a.p8_s1n = 0; a.p8_s1e = NULL; } }
			if (j >= 3) { if (t.p8_s35t) { a.p8_s2t = t.p8_s35t; a.p8_s2n = t.p8_s35n; a.p8_s2e = t.p8_s35e; } else { a.p8_s2t = P8_NIL; a.p8_s2n = 0; a.p8_s2e = NULL; } }
			if (j >= 4) { if (t.p8_s36t) { a.p8_s3t = t.p8_s36t; a.p8_s3n = t.p8_s36n; a.p8_s3e = t.p8_s36e; } else { a.p8_s3t = P8_NIL; a.p8_s3n = 0; a.p8_s3e = NULL; } }
			if (j >= 5) { if (t.p8_s37t) { a.p8_s4t = t.p8_s37t; a.p8_s4n = t.p8_s37n; a.p8_s4e = t.p8_s37e; } else { a.p8_s4t = P8_NIL; a.p8_s4n = 0; a.p8_s4e = NULL; } }
			if (j >= 6) { if (t.p8_s38t) { a.p8_s5t = t.p8_s38t; a.p8_s5n = t.p8_s38n; a.p8_s5e = t.p8_s38e; } else { a.p8_s5t = P8_NIL; a.p8_s5n = 0; a.p8_s5e = NULL; } }
			if (j >= 7) { if (t.p8_s39t) { a.p8_s6t = t.p8_s39t; a.p8_s6n = t.p8_s39n; a.p8_s6e = t.p8_s39e; } else { a.p8_s6t = P8_NIL; a.p8_s6n = 0; a.p8_s6e = NULL; } }
			if (j >= 8) { if (t.p8_s40t) { a.p8_s7t = t.p8_s40t; a.p8_s7n = t.p8_s40n; a.p8_s7e = t.p8_s40e; } else { a.p8_s7t = P8_NIL; a.p8_s7n = 0; a.p8_s7e = NULL; } }
			p8_result_frame(a, j); return;
		}
		entity up = p8_frame(), upcur = up; cnt = 0; float upcs = 0;
		for (k = i; k <= j; ++k)
		{
			if (upcs == 64) { upcur.p8_nx = p8_frame(); upcur = upcur.p8_nx; upcs = 0; }
			if (t) p8_rawget(t, P8_NUM, k, NULL); else p8_none();
			p8_slotf(upcs); upcur.(p8_gft) = p8_t; upcur.(p8_gfn) = p8_n; upcur.(p8_gfe) = p8_e;
			upcs += 1; cnt += 1;
		}
		p8_steps += floor(cnt / 8);
		p8_result_frame(up, cnt); return;
	}
	if (id == B_PACK)
	{
		entity pk = p8_newtable();
		for (k = 0; k < argc; ++k) { p8_getslot(a, k); p8_rawset(pk, P8_NUM, k + 1, NULL, p8_t, p8_n, p8_e); }
		p8_rawset(pk, P8_STR, 0, p8_names_n, P8_NUM, argc, NULL);
		p8_rc = 1; p8_t = P8_TAB; p8_n = 0; p8_e = pk; return;
	}
	if (id == B_ASSERT)
	{
		if (!p8_truthy(a.p8_s0t, a.p8_s0n)) { p8_err(((a.p8_s1t == P8_NIL) ? "assertion failed!" : p8_tostr(a.p8_s1t, a.p8_s1n, a.p8_s1e))); return; }
		p8_result_frame(a, argc); return;
	}
	if (id == B_ERROR) { p8_err(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e)); return; }
	float x = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e);
	if (id == B_PEEK)
	{
		if (argc < 2) { p8_retn(p8_peek(x)); return; }
		float pc = min(8192, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (pc <= 0) { p8_none(); return; }
		if (pc == 1) { p8_retn(p8_peek(x)); return; }
		p8_steps += floor(pc / 4);
		entity pfr = p8_frame(), pcur = pfr; float pcs = 0;
		for (k = 0; k < pc; ++k)
		{
			if (pcs == 64) { pcur.p8_nx = p8_frame(); pcur = pcur.p8_nx; pcs = 0; }
			p8_slotf(pcs); pcur.(p8_gft) = P8_NUM; pcur.(p8_gfn) = p8_peek(x + k); pcur.(p8_gfe) = NULL;
			pcs += 1;
		}
		p8_result_frame(pfr, pc); return;
	}
	if (id == B_PEEK2)
	{
		if (argc < 2) { p8_unop(6, P8_NUM, x, NULL); p8_rc = 1; return; }
		float pc2 = min(8192, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (pc2 <= 0) { p8_none(); return; }
		if (pc2 == 1) { p8_unop(6, P8_NUM, x, NULL); p8_rc = 1; return; }
		p8_steps += floor(pc2 / 4);
		entity pfr2 = p8_frame(), pcur2 = pfr2; float pcs2 = 0;
		for (k = 0; k < pc2; ++k)
		{
			if (pcs2 == 64) { pcur2.p8_nx = p8_frame(); pcur2 = pcur2.p8_nx; pcs2 = 0; }
			p8_unop(6, P8_NUM, x + k * 2, NULL);
			p8_slotf(pcs2); pcur2.(p8_gft) = P8_NUM; pcur2.(p8_gfn) = p8_n; pcur2.(p8_gfe) = NULL;
			pcs2 += 1;
		}
		p8_result_frame(pfr2, pc2); return;
	}
	if (id == B_POKE)
	{
		if (argc <= 1) p8_poke(x, 0);
		else { p8_steps += floor(argc / 4); for (k = 1; k < argc; ++k) { p8_getslot(a, k); p8_poke(x + k - 1, p8_N(p8_t, p8_n, p8_e)); } }
		p8_none(); return;
	}
	if (id == B_POKE2)
	{
		if (argc <= 1) { p8_poke(x, 0); p8_poke(x + 1, 0); }
		else
		{
			p8_steps += floor(argc / 4);
			for (k = 1; k < argc; ++k)
			{
				p8_getslot(a, k);
				float v2 = floor(p8_N(p8_t, p8_n, p8_e)) & 65535;
				float pa = x + (k - 1) * 2;
				p8_poke(pa, v2 & 255); p8_poke(pa + 1, floor(v2 / 256));
			}
		}
		p8_none(); return;
	}
	if (id == B_MEMCPY || id == B_MEMSET)
	{
		float d = floor(x) & 65535, src = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 65535;
		n = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
		if (n <= 0) { p8_none(); return; }
		if (id == B_MEMSET)
		{
			float mv = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 255;
			float page = -1, offset = d;
			if (d + n <= 0x2000) page = p8_gfx_page;
			else if (d >= 0x6000 && d + n <= 0x8000) { page = p8_scr_page; offset -= 0x6000; }
			if (page >= 0 && page < 0x80 && (offset & 63) == 0 && (n & 63) == 0 &&
				(mv & 15) == floor(mv / 16))
			{
				p8_steps += min(2000, floor(n / 32));
				for (float row = floor(offset / 64); row < floor((offset + n) / 64); ++row)
					p8_row_fill_all(p8_video_row(page, row), mv & 15);
				p8_video_dirty(page);
				p8_none(); return;
			}
			p8_steps += min(4000, floor(n / 16));
			for (k = 0; k < n; ++k) p8_poke(d + k, mv);
			p8_none(); return;
		}
		if (d == 0x5f00 && n == 16 && (src + 16 <= 0x5f00 || src >= 0x5f10))
		{
			if (src >= 17152 && src + 16 <= 24064 && (src & 15) == 0)
			{
				p8_memcpy_pal16(src);
				p8_none(); return;
			}
			if (src >= 17152 && src + 16 <= 24064)
			{
				float off = src - 17152, r0 = floor(off / 128), x0 = off & 127;
				entity ur = p8_user_rows[r0];
				for (k = 0; k < 16; ++k)
				{
					if (x0 >= 128) { r0 += 1; x0 = 0; ur = p8_user_rows[r0]; }
					float v = p8_pxg(ur, x0); x0 += 1;
					float tr = v & 240, c = v & 15;
					p8_palt[k] = tr; p8_dpal[k] = c; p8_pmap_set(k, ((tr) ? -1 : c));
				}
			}
			else
			{
				for (k = 0; k < 16; ++k)
				{
					float v = p8_peek(src + k);
					float tr = v & 240, c = v & 15;
					p8_palt[k] = tr; p8_dpal[k] = c; p8_pmap_set(k, ((tr) ? -1 : c));
				}
			}
			p8_pal_dirty = 1;
			p8_none(); return;
		}
		if (d == 0x5f10 && n == 16 && (src + 16 <= 0x5f10 || src >= 0x5f20))
		{
			if (src >= 17152 && src + 16 <= 24064)
			{
				float off = src - 17152, r0 = floor(off / 128), x0 = off & 127;
				entity ur = p8_user_rows[r0];
				for (k = 0; k < 16; ++k)
				{
					if (x0 >= 128) { r0 += 1; x0 = 0; ur = p8_user_rows[r0]; }
					p8_spal[k] = p8_pxg(ur, x0) & 255; x0 += 1;
				}
			}
			else
			{
				for (k = 0; k < 16; ++k) p8_spal[k] = p8_peek(src + k) & 255;
			}
			p8_spal_mod = 1; p8_scr_dirty = 1;
			p8_none(); return;
		}
		if (p8_gfx_page < 0x80 && (d & 63) == 0 && (src & 63) == 0 && (n & 63) == 0)
		{
			if (src >= 0 && src + n <= 8192 && d >= 17152 && d + n <= 24064)
			{
				p8_steps += min(2000, floor(n / 32));
				for (k = 0; k < n; k += 64)
				{
					float uo = (d + k) - 17152;
					p8_gfx_to_user_half(p8_sprite_row(floor((src + k) / 64)), p8_user_rows[floor(uo / 128)], (uo & 64) != 0);
				}
				p8_none(); return;
			}
			if (d >= 0 && d + n <= 8192 && src >= 17152 && src + n <= 24064)
			{
				p8_steps += min(2000, floor(n / 32));
				for (k = 0; k < n; k += 64)
				{
					float uo = (src + k) - 17152;
					p8_user_half_to_gfx(p8_user_rows[floor(uo / 128)], (uo & 64) != 0, p8_sprite_row(floor((d + k) / 64)));
				}
				p8_video_dirty(p8_gfx_page);
				p8_none(); return;
			}
		}
		p8_steps += min(4000, floor(n / 16));
		if (p8_gfx_page != 0 || p8_scr_page != 0x60 || d + n > 0x10000 || src + n > 0x10000 ||
			(d < 0x5f57 && d + n > 0x5f54))
			p8_copy_snapshot(d, src, n);
		else if (d > src && d < src + n) { for (k = n - 1; k >= 0; --k) p8_poke(d + k, p8_peek(src + k)); }
		else for (k = 0; k < n; ++k) p8_poke(d + k, p8_peek(src + k));
		p8_none(); return;
	}
	if (id == B_PEEK4)
	{
		if (argc < 2) { p8_unop(7, P8_NUM, x, NULL); p8_rc = 1; return; }
		float pc4 = min(8192, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (pc4 <= 0) { p8_none(); return; }
		if (pc4 == 1) { p8_unop(7, P8_NUM, x, NULL); p8_rc = 1; return; }
		p8_steps += floor(pc4 / 4);
		entity pfr4 = p8_frame(), pcur4 = pfr4; float pcs4 = 0;
		for (k = 0; k < pc4; ++k)
		{
			if (pcs4 == 64) { pcur4.p8_nx = p8_frame(); pcur4 = pcur4.p8_nx; pcs4 = 0; }
			p8_unop(7, P8_NUM, x + k * 4, NULL); if (p8_ex) p8_box_num();
			p8_slotf(pcs4); pcur4.(p8_gft) = p8_t; pcur4.(p8_gfn) = p8_n; pcur4.(p8_gfe) = p8_e;
			pcs4 += 1;
		}
		p8_result_frame(pfr4, pc4); return;
	}
	if (id == B_POKE4)
	{
		if (argc <= 1) { p8_poke(x, 0); p8_poke(x + 1, 0); p8_poke(x + 2, 0); p8_poke(x + 3, 0); }
		else
		{
			p8_steps += floor(argc / 4);
			for (k = 1; k < argc; ++k)
			{
				p8_getslot(a, k);
				p8_tohilo_e(p8_N(p8_t, p8_n, p8_e), ((p8_t == P8_NUM) ? p8_e : NULL));
				float pa4 = x + (k - 1) * 4;
				p8_poke(pa4, p8_lo & 255); p8_poke(pa4 + 1, floor(p8_lo / 256));
				p8_poke(pa4 + 2, p8_hi & 255); p8_poke(pa4 + 3, floor(p8_hi / 256));
			}
		}
		p8_none(); return;
	}
	if (id == B_CARTDATA)
	{
		if (p8_cartdata_id != "") { p8_retb(0); return; }
		string raw = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		string safe = ""; float sl = min(64, strlen(raw));
		for (k = 0; k < sl; ++k)
		{
			float ch = str2chr(raw, k);
			if ((ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 45 || ch == 95)
				safe = strcat(safe, chr2str(ch));
			else
				safe = strcat(safe, "_");
		}
		if (safe == "") safe = "default";
		strcpy(p8_cartdata_id, safe);
		bool loaded_data = false;
		if (!p8_benching)
		{
			float fh = fopen(strcat("p8_save_", p8_cartdata_id, ".dat"), FILE_READ);
			// Older builds truncated IDs to 48 characters when naming save files.
			if (fh < 0 && sl > 48) fh = fopen(strcat("p8_save_", substring(safe, 0, 48), ".dat"), FILE_READ);
			if (fh >= 0)
			{
				for (k = 0; k < 64; ++k)
				{
					string ln = fgets(fh);
					if (!ln) break;
					tokenize_console(ln);
					p8_dmem[k * 2 + 1] = stof(argv(0)) & 65535;
					p8_dmem[k * 2] = stof(argv(1)) & 65535;
					loaded_data = true;
				}
				fclose(fh);
			}
		}
		else if (p8_bench_did != "" && p8_bench_did == safe)
		{
			for (k = 0; k < 128; ++k) p8_dmem[k] = p8_bench_dmem[k];
			loaded_data = true;
		}
		p8_retb(loaded_data); return;
	}
	if (id == B_DGET)
	{
		i = floor(x) * 2;
		if (i < 0 || i >= 128) { p8_retn(0); return; }
		p8_rc = 1; p8_set_hilo(p8_dmem[i + 1], p8_dmem[i]); return;
	}
	if (id == B_DSET)
	{
		i = floor(x);
		if (i >= 0 && i < 64)
		{
			p8_tohilo_e(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), ((a.p8_s1t == P8_NUM) ? a.p8_s1e : NULL));
			p8_dmem[i * 2] = p8_lo;
			p8_dmem[i * 2 + 1] = p8_hi;
			if (p8_cartdata_id != "" && !p8_benching) p8_save_dirty = true;
		}
		p8_none(); return;
	}
	if (id == B_SFX) { p8_sfx_play(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, -1), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, -1), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, 0)); p8_none(); return; }
	if (id == B_MUSIC) { p8_music_play(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, -1), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0)); p8_none(); return; }
	if (id == B_STOP)
	{
		if (a.p8_s0t != P8_NIL)
		{
			float sx = p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, p8_curx), sy = p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, p8_cury), sc = p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, p8_pen);
			float st0 = a.p8_s0t, sn0 = a.p8_s0n; entity se0 = a.p8_s0e;
			if (st0 == P8_TAB && t && t.p8_meta)
			{
				p8_metaget(P8_TAB, sn0, se0, p8_names_tostring);
				if (p8_t)
				{
					bool was_can_flip = p8_can_flip; p8_can_flip = false; P8_SYNC_YIELD_AT();
					p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, sn0, se0, 1);
					p8_can_flip = was_can_flip; P8_SYNC_YIELD_AT();
					if (p8_flow) return;
					st0 = p8_t; sn0 = p8_n; se0 = p8_e;
				}
			}
			p8_print_ex(((st0 == P8_STR && se0.p8_sbuf > 0) ? "" : p8_tostr(st0, sn0, se0)), (st0 == P8_STR && se0.p8_sbuf > 0), sx, sy, sc, false, ((st0 == P8_STR) ? se0 : NULL), NULL);
		}
		if (p8_flow) return;
		p8_stopped = 1; P8_SYNC_YIELD_AT(); p8_none(); return;
	}
	if (id == B_RELOAD || id == B_CSTORE) { p8_rom_builtin(id, a, argc); return; }
	if (id == B_STAT)
	{
		float si = floor(x);
		if (si == 0) { p8_retn(p8_fix(floor(p8_gcount * 0.25))); return; }
		if (si == 1 || si == 2) { p8_retn(p8_fix((p8_frame_total + p8_steps) / 200000)); return; }
		if (si == 3) { p8_retn(p8_mapped_display); return; }
		if (si == 4) { p8_retstr(p8_clipboard); p8_rc = 1; return; }
		if (si == 5) { p8_retn(43); return; }
		if (si == 11) { p8_retn(1); return; }
		if (si == 108) { p8_retn(p8_pcm_queued); return; }
		if (si == 109) { p8_retn(256); return; }
		if (si == 121) { p8_retb(0); return; }
		if (si == 30) { p8_retb((p8_devkit_flags & P8_DEVKIT_ENABLE) && p8_devkit_count); return; }
		if (si == 31)
		{
			string key_text = "";
			if ((p8_devkit_flags & P8_DEVKIT_ENABLE) && p8_devkit_count)
			{
				key_text = chr2str(p8_devkit_text[p8_devkit_head]);
				p8_devkit_head = (p8_devkit_head + 1) & 63;
				p8_devkit_count -= 1;
			}
			p8_retstr(key_text); p8_rc = 1; return;
		}
		if (si >= 32 && si <= 39)
		{
			float value = 0;
			if (p8_devkit_flags & P8_DEVKIT_ENABLE)
			{
				if (si == 32) value = p8_devkit_mouse.x;
				else if (si == 33) value = p8_devkit_mouse.y;
				else if (si == 34) value = p8_devkit_mouse_buttons;
				else if (si == 36) value = p8_devkit_wheel;
				else if ((p8_devkit_flags & P8_DEVKIT_LOCK) && si == 38) value = p8_devkit_delta.x;
				else if ((p8_devkit_flags & P8_DEVKIT_LOCK) && si == 39) value = p8_devkit_delta.y;
			}
			p8_retn(bound(-32768, value, 32767)); return;
		}
		if (si == 6)
		{
			if (p8_param_bytes) p8_retbinstr(p8_param, p8_param_bytes);
			else p8_retstr(p8_param);
			p8_rc = 1;
			return;
		}
		if (si == 100)
		{
			if (!p8_back_count) p8_none();
			else if (p8_back_label_bytes[p8_back_count - 1])
				p8_retbinstr(p8_back_labels[p8_back_count - 1], p8_back_label_bytes[p8_back_count - 1]);
			else p8_retstr(p8_back_labels[p8_back_count - 1]);
			p8_rc = 1;
			return;
		}
		if (si == 101) { p8_none(); p8_rc = 1; return; }
		if (si == 102) { p8_retn(0); return; }
		if (si == 7 || si == 8 || si == 9) { p8_retn(max(30, p8_target_fps)); return; }
		if (si >= 16 && si <= 26) { p8_retn(p8_audio_stat(si + 30)); return; }
		if (si == 28)
		{
			float sc = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
			p8_retb(sc >= 0 && sc < 256 && p8_scancode_held[sc] != 0);
			return;
		}
		if (si == 120) { p8_retb(0); return; }
		if (si == 57) { p8_retb(p8_audio_stat(57)); return; }
		if (si >= 46 && si <= 56) { p8_retn(p8_audio_stat(si)); return; }
		if ((si >= 80 && si <= 85) || (si >= 90 && si <= 95))
		{
			float loc = (si >= 90);
			float fi = ((loc) ? si - 90 : si - 80);
			string fmt = ((fi == 0) ? "%Y" : ((fi == 1) ? "%m" : ((fi == 2) ? "%d" : ((fi == 3) ? "%H" : ((fi == 4) ? "%M" : "%S")))));
			p8_retn(p8_fix(stof(strftime(loc, fmt)))); return;
		}
		p8_retn(0); return;
	}
	if (id == B_COCREATE)
	{
		if (a.p8_s0t != P8_FUN && a.p8_s0t != P8_BUI) { p8_err("bad argument to cocreate (function expected)"); return; }
		entity co = p8_alloc(12);
		p8_idc += 1; co.p8_id = p8_idc;
		co.p8_x = 0; co.p8_i0 = a.p8_s0t; co.p8_i1 = a.p8_s0n; co.p8_cl = a.p8_s0e; co.p8_st = NULL;
		p8_rc = 1; p8_t = P8_THR; p8_n = 0; p8_e = co; p8_ex = 0; return;
	}
	if (id == B_COSTATUS)
	{
		if (a.p8_s0t != P8_THR || !a.p8_s0e) { p8_none(); p8_rc = 1; return; }
		float stv = a.p8_s0e.p8_x;
		p8_retstr(((stv == 2) ? "running" : ((stv == 3) ? "dead" : "suspended"))); p8_rc = 1; return;
	}
	if (id == B_YIELD)
	{
		if (!p8_cur_co) { p8_err("attempt to yield outside a coroutine"); return; }
		p8_result_frame(a, argc);
		p8_yield_host = false; p8_flow = 6; return;
	}
	if (id == B_CORESUME)
	{
		if (a.p8_s0t != P8_THR || !a.p8_s0e)
		{
			entity errf = p8_frame();
			errf.p8_s0t = P8_BOOL; errf.p8_s0n = 0; errf.p8_s0e = NULL;
			errf.p8_s1t = P8_STR; errf.p8_s1n = 0; errf.p8_s1e = p8_newstr("bad argument to coresume");
			p8_result_frame(errf, 2); return;
		}
		entity co = a.p8_s0e;
		if (co.p8_x == 2 || co.p8_x == 3)
		{
			entity errf2 = p8_frame();
			errf2.p8_s0t = P8_BOOL; errf2.p8_s0n = 0; errf2.p8_s0e = NULL;
			errf2.p8_s1t = P8_STR; errf2.p8_s1n = 0; errf2.p8_s1e = p8_newstr(((co.p8_x == 2) ? "cannot resume running coroutine" : "cannot resume dead coroutine"));
			p8_result_frame(errf2, 2); return;
		}
		float was_state = co.p8_x;
		entity prev_co = p8_cur_co, prev_st = p8_co_stack, prev_fr = p8_fr, prev_roots = p8_root_frames;
		float prev_depth = p8_depth, prev_line = p8_cur_line;
		if (p8_c_sp < 16) { p8_c_co[p8_c_sp] = prev_co; p8_c_st[p8_c_sp] = prev_st; p8_c_fr[p8_c_sp] = prev_fr; p8_c_rf[p8_c_sp] = prev_roots; p8_c_sp += 1; }
		p8_cur_co = co; p8_co_stack = NULL; p8_fr = NULL; p8_root_frames = NULL;
		co.p8_x = 2;
		entity cargs = p8_frame();
		float narg = max(0, argc - 1);
		for (k = 0; k < narg; ++k) { p8_getslot(a, k + 1); p8_setslot(cargs, k, p8_t, p8_n, p8_e); }
		if (was_state == 0)
			p8_call(co.p8_i0, co.p8_i1, co.p8_cl, cargs, narg);
		else
		{
			p8_result_frame(cargs, narg);
			entity stk = co.p8_st; co.p8_st = NULL;
			p8_co_resume_chain(stk);
		}
		p8_coresume_finish(co, prev_co, prev_st, prev_fr, prev_roots, prev_depth, prev_line, p8_co_stack);
		return;
	}
	p8_none();
}
void p8_sample_buttons(float mask, float mask1);
void p8_builtin(float id, entity st, entity a, float argc)
{
	if (id == B_MAX && argc == 2 && a.p8_s0t == P8_NUM && !a.p8_s0e && a.p8_s1t == P8_NUM && !a.p8_s1e) { p8_retn(max(a.p8_s0n, a.p8_s1n)); return; }
	if (id == B_SGET && argc == 2 && a.p8_s0t == P8_NUM && a.p8_s1t == P8_NUM)
	{
		float sx = floor(a.p8_s0n), sy = floor(a.p8_s1n);
		p8_t = P8_NUM; p8_e = NULL; p8_ex = 0;
		p8_n = p8_sget(sx, sy);
		return;
	}
	if (id == B_SSET && argc == 3 && a.p8_s0t == P8_NUM && a.p8_s1t == P8_NUM && a.p8_s2t == P8_NUM)
	{
		float sx = floor(a.p8_s0n), sy = floor(a.p8_s1n);
		p8_sset(sx, sy, a.p8_s2n);
		p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
	}
	p8_cleanargs(a, argc);
	if (id <= B_FILLP || (id >= B_OVAL && id <= B_RRECTFILL) || id == B_TLINE) { p8_draw_builtins(id, a, argc); return; }
	if (id == B_MENUITEM) { p8_menuitem(a); p8_none(); return; }
	if (id == B_RESET) { p8_reset_registers(); p8_none(); return; }
	if (id == B_MAP_DISPLAY)
	{
		float display = bound(0, floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)), 3);
		if (display && !(p8_draw_misc & 1)) { p8_retb(0); return; }
		if (display)
		{
			float base = (display - 1) * 128;
			if (!p8_extra_display_rows[base])
				for (float row = 0; row < 128; ++row)
					p8_extra_display_rows[base + row] = new_pure(p8_row);
		}
		p8_mapped_display = display;
		p8_retb(1); return;
	}
	if (id == B_LOAD || id == B_RUN || id == B_EXTCMD) { p8_cart_builtins(id, a); return; }
	if (id == B_FLIP)
	{
		if (!p8_can_flip)
		{
			p8_err("flip() cannot suspend this call");
			return;
		}
		p8_none(); p8_flipped = true; p8_yield_host = true; p8_flow = 6;
		return;
	}
	if (id == B_UPDATE_BUTTONS) { p8_sample_buttons(p8_live_buttons, p8_live_buttons1); p8_none(); return; }
	if (id == B_SET_FPS) { float fps = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); if (fps >= 60) p8_target_fps = 60; else if (fps > 0) p8_target_fps = 30; p8_none(); return; }
	if (id == B_TRACE)
	{
		string msg = "";
		if (a.p8_s0t == P8_STR) msg = strcat(p8_tostr(P8_STR, 0, a.p8_s0e), "\n");
		else if (a.p8_s0t == P8_THR && a.p8_s1t == P8_STR) msg = strcat(p8_tostr(P8_STR, 0, a.p8_s1e), "\n");
		p8_retstr(strcat(msg, "stack traceback:\n\tline ", ftos(p8_cur_line), ": in chunk"));
		p8_rc = 1; return;
	}
	if (id == B_SERIAL)
	{
		float chan = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e));
		float slen = max(0, floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)));
		if (chan == 0x808)
		{
			float wrote = min(slen, max(0, 8192 - p8_pcm_queued));
			p8_pcm_queued += wrote;
			p8_retn(wrote);
		}
		else p8_retn(0);
		return;
	}
	if (id == B_NOTHING) { p8_none(); return; }
	if (id < B_TOSTR || id == B_TIME) { if (p8_num_builtins(id, a, argc)) return; }
	p8_data_builtins(id, st, a, argc);
}

// ---- garbage: mark-sweep both between frames and safely mid-frame at statement boundaries
float p8_epoch;
entity p8_grays;
void p8_ctab_mark(float id)
{
	if (id <= 0 || id > p8_ctab_hi) return;
	entity pg = p8_ctab_pages[floor(id / 64)];
	if (!pg) return;
	p8_slotf(id & 63);
	if (pg.(p8_gft) == 1) pg.(p8_gft) = 2;
}
void p8_markv(float t, entity e)
{
	if (!e) return;
	if (t != P8_STR && t != P8_TAB && t != P8_FUN && t != P8_CELL && t != P8_BUI && t != P8_THR && !(t == P8_NUM && e.p8_kind == 9)) return;
	if (t == P8_TAB && e.p8_ctab_id > 0)
		p8_ctab_mark(e.p8_ctab_id);
	if (e.p8_mark == p8_epoch) return;
	e.p8_mark = p8_epoch; e.p8_gray = p8_grays; p8_grays = e;
}
void p8_markval(float t, float n, entity e)
{
	if (t == P8_TAB && !e)
	{
		if (n > 0 && n <= p8_ctab_hi)
		{
			entity pg = p8_ctab_pages[floor(n / 64)];
			if (pg)
			{
				p8_slotf(n & 63);
				if (pg.(p8_gft) == 1) pg.(p8_gft) = 2;
				entity te = pg.(p8_gfe);
				if (te) p8_markv(P8_TAB, te);
			}
		}
		return;
	}
	p8_markv(t, e);
}
#define P8_MK1(ent, i) if (ent.p8_s##i##e) p8_markv(ent.p8_s##i##t, ent.p8_s##i##e); else if (ent.p8_s##i##t == P8_TAB) p8_markval(P8_TAB, ent.p8_s##i##n, NULL);
#define P8_MK4(ent, a, b, c2, d) P8_MK1(ent, a) P8_MK1(ent, b) P8_MK1(ent, c2) P8_MK1(ent, d)
void p8_mark_chunk64(entity ach)
{
	P8_MK4(ach,0,1,2,3)     P8_MK4(ach,4,5,6,7)     P8_MK4(ach,8,9,10,11)   P8_MK4(ach,12,13,14,15)
	P8_MK4(ach,16,17,18,19) P8_MK4(ach,20,21,22,23) P8_MK4(ach,24,25,26,27) P8_MK4(ach,28,29,30,31)
	P8_MK4(ach,32,33,34,35) P8_MK4(ach,36,37,38,39) P8_MK4(ach,40,41,42,43) P8_MK4(ach,44,45,46,47)
	P8_MK4(ach,48,49,50,51) P8_MK4(ach,52,53,54,55) P8_MK4(ach,56,57,58,59) P8_MK4(ach,60,61,62,63)
}
void p8_mark_inline_arr(entity g, float lim)
{
	if (lim <= 0) return; P8_MK1(g, 32)
	if (lim <= 1) return; P8_MK1(g, 33)
	if (lim <= 2) return; P8_MK1(g, 34)
	if (lim <= 3) return; P8_MK1(g, 35)
	if (lim <= 4) return; P8_MK1(g, 36)
	if (lim <= 5) return; P8_MK1(g, 37)
	if (lim <= 6) return; P8_MK1(g, 38)
	if (lim <= 7) return; P8_MK1(g, 39)
	if (lim <= 8) return; P8_MK1(g, 40)
	if (lim <= 9) return; P8_MK1(g, 41)
	if (lim <= 10) return; P8_MK1(g, 42)
	if (lim <= 11) return; P8_MK1(g, 43)
	if (lim <= 12) return; P8_MK1(g, 44)
	if (lim <= 13) return; P8_MK1(g, 45)
	if (lim <= 14) return; P8_MK1(g, 46)
	if (lim <= 15) return; P8_MK1(g, 47)
	if (lim <= 16) return; P8_MK1(g, 48)
	if (lim <= 17) return; P8_MK1(g, 49)
	if (lim <= 18) return; P8_MK1(g, 50)
	if (lim <= 19) return; P8_MK1(g, 51)
	if (lim <= 20) return; P8_MK1(g, 52)
	if (lim <= 21) return; P8_MK1(g, 53)
	if (lim <= 22) return; P8_MK1(g, 54)
	if (lim <= 23) return; P8_MK1(g, 55)
	if (lim <= 24) return; P8_MK1(g, 56)
	if (lim <= 25) return; P8_MK1(g, 57)
	if (lim <= 26) return; P8_MK1(g, 58)
	if (lim <= 27) return; P8_MK1(g, 59)
	if (lim <= 28) return; P8_MK1(g, 60)
	if (lim <= 29) return; P8_MK1(g, 61)
	if (lim <= 30) return; P8_MK1(g, 62)
	if (lim <= 31) return; P8_MK1(g, 63)
}
#undef P8_MK1
#undef P8_MK4
void p8_mark_frame(entity fr, float nslots)
{
	if (!fr) return;
	if (fr.p8_cl) p8_markv(P8_FUN, fr.p8_cl);
	entity cur = fr; float rem = nslots;
	while (cur && rem > 0)
	{
		float lim = min(64, rem);
		for (float k = 0; k < lim; ++k) { p8_slotf(k); p8_markval(cur.(p8_gft), cur.(p8_gfn), cur.(p8_gfe)); }
		rem -= 64;
		cur = cur.p8_nx;
	}
	if (fr.p8_va && fr.p8_vac > 0)
	{
		entity va = fr.p8_va; float vrem = fr.p8_vac;
		while (va && vrem > 0)
		{
			float vlim = min(64, vrem);
			for (float v = 0; v < vlim; ++v) { p8_slotf(v); p8_markval(va.(p8_gft), va.(p8_gfn), va.(p8_gfe)); }
			vrem -= 64;
			va = va.p8_nx;
		}
	}
}
void p8_mark_continuations(entity chain)
{
	for (entity cs = chain; cs; cs = cs.p8_nx)
	{
		if (cs.p8_mark != p8_epoch) { cs.p8_mark = p8_epoch; cs.p8_gray = p8_grays; p8_grays = cs; }
	}
}
void p8_gc()
{
	float k;
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	p8_epoch += 1; p8_grays = NULL;
	p8_markv(P8_TAB, p8_G);
	for (k = 1; k <= P8_MENU_ITEMS; ++k)
	{
		p8_markv(P8_STR, p8_menu_labels[k]);
		p8_markval(p8_menu_fn_type[k], p8_menu_fn_num[k], p8_menu_fn_ref[k]);
	}
	if (p8_cur_co) p8_markv(P8_THR, p8_cur_co);
	p8_mark_continuations(p8_co_stack);
	p8_mark_continuations(p8_co_active);
	p8_mark_continuations(p8_menu_suspended_main);
	for (k = 0; k < p8_c_sp; ++k)
	{
		if (p8_c_co[k]) p8_markv(P8_THR, p8_c_co[k]);
		p8_mark_continuations(p8_c_st[k]);
		for (entity scf = p8_c_fr[k]; scf; scf = scf.p8_apv) p8_mark_frame(scf, scf.p8_i1);
		for (entity srf = p8_c_rf[k]; srf; srf = srf.p8_apv) p8_mark_frame(srf, srf.p8_i1);
	}
	for (entity cf = p8_fr; cf; cf = cf.p8_apv) p8_mark_frame(cf, cf.p8_i1);
	for (entity rf = p8_root_frames; rf; rf = rf.p8_apv) p8_mark_frame(rf, rf.p8_i1);
	if (p8_rf && p8_rc > 0) p8_mark_frame(p8_rf, p8_rc);
	if (p8_tc_fe) p8_markval(p8_tc_ft, p8_tc_fn, p8_tc_fe);
	if (p8_tc_args) p8_mark_frame(p8_tc_args, p8_tc_argc);
	while (p8_grays)
	{
		entity g = p8_grays; p8_grays = g.p8_gray;
		if (g.p8_kind == 3)
		{
			p8_markv(P8_TAB, g.p8_meta);
			if (g.p8_i1 > 0) p8_mark_inline_arr(g, g.p8_i1);
			float ic = g.p8_i0;
			if (ic > 0)
			{
				p8_markval(g.p8_s0t, g.p8_s0n, g.p8_s0e); p8_markval(g.p8_s16t, g.p8_s16n, g.p8_s16e);
				if (ic > 1)
				{
					p8_markval(g.p8_s1t, g.p8_s1n, g.p8_s1e); p8_markval(g.p8_s17t, g.p8_s17n, g.p8_s17e);
					if (ic > 2)
					{
						p8_markval(g.p8_s2t, g.p8_s2n, g.p8_s2e); p8_markval(g.p8_s18t, g.p8_s18n, g.p8_s18e);
						if (ic > 3)
						{
							p8_markval(g.p8_s3t, g.p8_s3n, g.p8_s3e); p8_markval(g.p8_s19t, g.p8_s19n, g.p8_s19e);
							for (k = 4; k < ic; ++k)
							{
								p8_slotf(k); p8_markval(g.(p8_gft), g.(p8_gfn), g.(p8_gfe));
								p8_slotf(16 + k); p8_markval(g.(p8_gft), g.(p8_gfn), g.(p8_gfe));
							}
						}
					}
				}
			}
			if (g.p8_arr)
			{
				entity ad = g.p8_arr; float arem = g.p8_amax;
				while (ad && arem > 0)
				{
					float alim = min(64, arem);
					for (float ap = 0; ap < alim; ++ap)
					{
						p8_slotf(ap);
						entity ach = ad.(p8_gfe);
						if (ach && ach.p8_x) p8_mark_chunk64(ach);
					}
					arem -= 64;
					ad = ad.p8_nx;
				}
			}
			for (entity en = g.p8_first; en; en = en.p8_lnx) { p8_markval(en.p8_kt, en.p8_kn, en.p8_ke); p8_markval(en.p8_vt, en.p8_vn, en.p8_ve); }
		}
		else if (g.p8_kind == 4)
		{
			entity segment = g;
			float slot = 0;
			for (entity u = g.p8_proto.p8_b; u; u = u.p8_nx)
			{
				if (slot == 64) { segment = segment.p8_nx; segment.p8_mark = p8_epoch; slot = 0; }
				p8_markv(P8_CELL, segment.(u.p8_pe));
				++slot;
			}
		}
		else if (g.p8_kind == 5) p8_markval(g.p8_vt, g.p8_vn, g.p8_ve);
		else if (g.p8_kind == 8) p8_markv(P8_TAB, g.p8_st);
		else if (g.p8_kind == 12)
		{
			p8_markval(g.p8_i0, g.p8_i1, g.p8_cl);
			for (entity cn = g.p8_st; cn; cn = cn.p8_nx)
			{
				if (cn.p8_mark != p8_epoch) { cn.p8_mark = p8_epoch; cn.p8_gray = p8_grays; p8_grays = cn; }
			}
		}
		else if (g.p8_kind == 13)
		{
			float gop = g.p8_op;
			for (k = 0; k < g.p8_vac; ++k) { p8_slotf(k); p8_markval(g.(p8_gft), g.(p8_gfn), g.(p8_gfe)); }
			if (gop == 1 && g.p8_a) p8_mark_frame(g.p8_a, g.p8_a.p8_i1);
			else if ((gop == 6 || gop == 7 || gop == 8 || gop == P8_CO_CALLSITE || gop == P8_CO_TRAMPOLINE || (gop == P8_CO_STMT && g.p8_i0 == 3)) && g.p8_c)
				p8_mark_frame(g.p8_c, g.p8_c.p8_i1);
			else if (gop == P8_CO_PRINT) p8_markv(P8_STR, g.p8_ve);
			else if (gop == P8_CO_CORESUME)
			{
				p8_markv(P8_THR, g.p8_c);
				p8_mark_continuations(g.p8_d);
			}
			if (gop == 8 && g.p8_d) p8_mark_frame(g.p8_d, g.p8_d.p8_i1);
		}
	}
	// Keep only live marked tables on p8_tombs so mid-frame sweep never leaves dangling tombstone links
	entity tkeep = NULL;
	for (entity tb = p8_tombs; tb; )
	{
		entity tnx = tb.p8_tnx;
		if (tb.p8_mark == p8_epoch) { tb.p8_tnx = tkeep; tkeep = tb; }
		else { tb.p8_tomb = 0; tb.p8_tnx = NULL; }
		tb = tnx;
	}
	p8_tombs = tkeep;
	entity keep = NULL, last = NULL; float alive = 0;
	for (entity e = p8_gall; e; )
	{
		entity nx = e.p8_gnx;
		if (e.p8_mark == p8_epoch) { e.p8_gnx = NULL; if (last) last.p8_gnx = e; else keep = e; last = e; alive += 1; }
		else
		{
			if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; if (e.p8_arr) p8_arr_free(e); for (entity en2 = e.p8_first; en2; ) { entity n2 = en2.p8_lnx; p8_unlink(en2); en2 = n2; } e.p8_first = NULL; e.p8_last = NULL; }
			else if (e.p8_kind == 2) p8_str_free(e);
			else if (e.p8_kind == 13)
			{
				float eop = e.p8_op;
				if (eop == 1 && e.p8_a) { p8_release(e.p8_a); e.p8_a = NULL; }
				else if ((eop == 6 || eop == 7 || eop == 8 || eop == P8_CO_CALLSITE || eop == P8_CO_TRAMPOLINE || (eop == P8_CO_STMT && e.p8_i0 == 3)) && e.p8_c)
				{
					p8_release(e.p8_c); e.p8_c = NULL;
				}
				if (eop == 8 && e.p8_d) { p8_release(e.p8_d); e.p8_d = NULL; }
				else if (eop == P8_CO_CORESUME) { e.p8_c = NULL; e.p8_d = NULL; }
			}
			p8_give(e);
		}
		e = nx;
	}
	float prev_count = p8_gcount;
	p8_gall = keep; p8_gcount = alive; p8_galloc = 0; p8_gc_pending = 0; p8_midgc_due = 0;
	if (p8_ctab_hi > 0)
	{
		float calive = 0, max_pg = floor(p8_ctab_hi / 64);
		for (float pgi = 0; pgi <= max_pg; ++pgi)
		{
			entity pg = p8_ctab_pages[pgi];
			if (!pg) continue;
			float base_id = pgi * 64;
			for (float sl = 0; sl < 64; ++sl)
			{
				float cid = base_id + sl;
				if (cid == 0 || cid > p8_ctab_hi) continue;
				p8_slotf(sl);
				float cu = pg.(p8_gft);
				if (cu == 2) { pg.(p8_gft) = 1; calive += 1; }
				else if (cu == 1)
				{
					pg.(p8_gft) = 0;
					pg.(p8_gfe) = NULL;
					pg.(p8_gfn) = p8_ctab_free_head;
					p8_ctab_free_head = cid;
				}
			}
		}
		p8_ctab_count = calive;
	}
	p8_midgc_next = ((prev_count - alive < 500) ? 4000 : 1500);
}

// ---- a frame of the cart (pico-8.mjs frameStep)
void p8_guard_end()
{
	if (p8_flow == 4)
	{
		p8_haserr = 1; strcpy(p8_errline, p8_errmsg); LOG_INFOF("p8: error: %s", p8_errmsg);
		if (p8_errtrace != "") LOG_INFOF("p8: trace: %s", p8_errtrace);
		string s = strcat("error: ", p8_errmsg); p8_outn += 1;
		for (float k = 0; k < strlen(s); ++k) p8_outh = (p8_outh * 31 + str2chr(s, k)) - 65521 * floor((p8_outh * 31 + str2chr(s, k)) / 65521);
		p8_depth = 0;
	}
	// Keep the cart's continuation across explicit flips and incremental _init slices.
	if (p8_flow != 6) { p8_co_free_chain(p8_co_stack); p8_co_stack = NULL; }
	if (p8_flow != 6 || p8_flipped) p8_droptombs();
	p8_flow = 0; p8_fr = NULL; p8_root_frames = NULL; p8_safe_gc = 0; p8_ex = 0;
	p8_cur_co = NULL; p8_co_active = NULL; p8_c_sp = 0; p8_yield_host = false; p8_trampoline = false; p8_qc_depth = 0;
	if (p8_rf) { p8_release(p8_rf); p8_rf = NULL; }
}

bool p8_menu_activate(float index, float buttons)
{
	if (p8_menu_label(index) == "" || !p8_menu_fn_type[index]) return true;
	buttons -= buttons & p8_menu_ignore[index];
	if (!buttons) return true;

	// Keep the paused cart stack rooted while the menu callback runs.
	p8_menu_suspended_main = p8_co_stack;
	p8_co_stack = NULL;
	p8_menu_active_index = index;
	p8_steps = 0; p8_flow = 0; p8_safe_gc = 1; P8_SYNC_YIELD_AT();
	p8_call_simple(p8_menu_fn_type[index], p8_menu_fn_num[index], p8_menu_fn_ref[index], P8_NUM, buttons, NULL, 1);
	bool keep = !p8_flow && !p8_stopped && (!(buttons & P8_MENU_CONFIRM) || p8_truthy(p8_t, p8_n));
	p8_guard_end();
	p8_menu_active_index = 0;
	p8_co_stack = p8_menu_suspended_main;
	p8_menu_suspended_main = NULL;
	if (p8_galloc > 4000 || (p8_max_edict >= 24000 && p8_spare_cnt < 512 && p8_galloc > 512)) p8_gc_pending = 1;
	if (p8_apply_cart_request()) return false;
	return keep;
}

void p8_callglobal(entity name)
{
	p8_rawget(p8_G, P8_STR, 0, name);
	if (p8_t != P8_NIL) p8_invoke(p8_t, p8_n, p8_e, p8_frame(), 0);
}
entity p8_name_update60, p8_name_update, p8_name_draw, p8_name_init;
void p8_sample_buttons(float mask, float mask1)
{
	p8_buttons = mask & 255;
	p8_buttons1 = mask1 & 63;
	p8_hw_ram[0x4c] = p8_buttons;
	p8_hw_ram[0x4d] = p8_buttons1;
	p8_held0 = ((mask & 1) ? p8_held0 + 1 : 0); p8_held1 = ((mask & 2) ? p8_held1 + 1 : 0); p8_held2 = ((mask & 4) ? p8_held2 + 1 : 0);
	p8_held3 = ((mask & 8) ? p8_held3 + 1 : 0); p8_held4 = ((mask & 16) ? p8_held4 + 1 : 0); p8_held5 = ((mask & 32) ? p8_held5 + 1 : 0);
	p8_held6 = ((mask & 64) ? p8_held6 + 1 : 0);
	p8_p1_held0 = ((p8_buttons1 & 1) ? p8_p1_held0 + 1 : 0); p8_p1_held1 = ((p8_buttons1 & 2) ? p8_p1_held1 + 1 : 0); p8_p1_held2 = ((p8_buttons1 & 4) ? p8_p1_held2 + 1 : 0);
	p8_p1_held3 = ((p8_buttons1 & 8) ? p8_p1_held3 + 1 : 0); p8_p1_held4 = ((p8_buttons1 & 16) ? p8_p1_held4 + 1 : 0); p8_p1_held5 = ((p8_buttons1 & 32) ? p8_p1_held5 + 1 : 0);
}
void p8_end_frame(bool advance_clock)
{
	p8_frameno += 1;
	if (advance_clock)
	{
		p8_time_ticks += ((p8_target_fps == 60) ? 1 : 2);
		if (p8_pcm_queued > 0)
		{
			p8_pcm_frac += ((p8_target_fps == 60) ? 91.875 : 183.75);
			float pcm_drain = floor(p8_pcm_frac);
			p8_pcm_frac -= pcm_drain;
			p8_pcm_queued = max(0, p8_pcm_queued - pcm_drain);
		}
	}
	if (p8_time_ticks >= 3932160) p8_time_ticks -= 3932160;
	// Reclaim dead objects before p8_spare runs dry so we avoid DarkPlaces' O(num_edicts) PRVM_ED_Alloc scan during gameplay.
	if (p8_galloc > 4000 || (p8_max_edict >= 24000 && p8_spare_cnt < 512 && p8_galloc > 512) || (p8_ctab_hi > 40000 && !p8_ctab_free_head))
		p8_gc_pending = 1;
}
void p8_step(float mask, float mask1)
{
	if (p8_haserr || p8_stopped || (p8_flipped && framecount == p8_flip_drawframe)) return;
	bool was_slicing = p8_slicing;
	p8_slicing = false;
	if (!was_slicing)
	{
		p8_devkit_delta = p8_devkit_pending_delta;
		p8_devkit_pending_delta = '0 0 0';
		p8_devkit_wheel = p8_devkit_pending_wheel;
		p8_devkit_pending_wheel = 0;
		mask &= 127;
		mask1 &= 63;
		if ((p8_devkit_flags & (P8_DEVKIT_ENABLE | P8_DEVKIT_BUTTONS)) == (P8_DEVKIT_ENABLE | P8_DEVKIT_BUTTONS))
		{
			// Left click is X, right click is O, and middle click is button 6.
			if (p8_devkit_mouse_buttons & 1) mask |= 32;
			if (p8_devkit_mouse_buttons & 2) mask |= 16;
			if (p8_devkit_mouse_buttons & 4) mask |= 64;
		}
		p8_live_buttons = mask;
		p8_live_buttons1 = mask1;
		if (p8_print_waiting && p8_started == 2)
		{
			// The update keeps both input snapshots. A draw can refresh btn() while waiting.
			if (!p8_draw_pending) { p8_buttons = mask; p8_buttons1 = mask1; p8_hw_ram[0x4c] = mask; p8_hw_ram[0x4d] = mask1; }
		}
		else if (p8_started != 1 || p8_flipped) p8_sample_buttons(mask, mask1);
		p8_print_waiting = false;
	}
	p8_flipped = false; p8_yield_host = false; p8_trampoline = false; p8_qc_depth = 0;
	p8_steps = 0; p8_flow = 0; p8_safe_gc = 1; p8_can_flip = true; P8_SYNC_YIELD_AT();

	entity suspended = p8_co_stack;
	if (suspended)
	{
		p8_co_stack = NULL;
		p8_none();
		p8_co_resume_chain(suspended);
	}
	else if (p8_started == 0)
	{
		entity cl = p8_alloc(4); cl.p8_proto = p8_main;
		p8_invoke(P8_FUN, 0, cl, p8_frame(), 0);
	}
	else
	{
		if (p8_started == 1) p8_callglobal(p8_name_init);
		else
		{
			p8_rawget(p8_G, P8_STR, 0, p8_name_update60);
			p8_target_fps = ((p8_t != P8_NIL) ? 60 : 30);
			bool skip_draw = (p8_skip_draw && !p8_benching);
			p8_skip_draw = false;
			p8_draw_pending = !skip_draw;
			if (p8_target_fps == 30) p8_rawget(p8_G, P8_STR, 0, p8_name_update);
			if (p8_t != P8_NIL) p8_invoke(p8_t, p8_n, p8_e, p8_frame(), 0);
		}
	}
	while (p8_flow == 6 && p8_trampoline)
	{
		entity bounce = p8_co_stack; p8_co_stack = NULL;
		p8_flow = 0; p8_yield_host = false; p8_trampoline = false; p8_qc_depth = 0;
		p8_co_resume_chain(bounce);
	}
	if (p8_started == 2 && p8_draw_pending && !p8_flow && !p8_stopped && !p8_cart_request)
	{
		p8_draw_pending = false;
		p8_mapped_display = 0;
		p8_callglobal(p8_name_draw);
		while (p8_flow == 6 && p8_trampoline)
		{
			entity bounce2 = p8_co_stack; p8_co_stack = NULL;
			p8_flow = 0; p8_yield_host = false; p8_trampoline = false; p8_qc_depth = 0;
			p8_co_resume_chain(bounce2);
		}
	}
	if (p8_started <= 1)
	{
		p8_init_total += p8_steps;
		if (p8_init_total > P8_INIT_TOTAL_LIMIT) { p8_flipped = false; p8_err("_init ran too long"); }
	}
	else if (p8_flow == 6 && !p8_flipped)
	{
		p8_frame_total += p8_steps;
		if (p8_frame_total > P8_FRAME_TOTAL_LIMIT) { p8_err("the frame ran too long"); }
	}
	p8_can_flip = false; P8_SYNC_YIELD_AT();
	bool paused = (p8_flow == 6);
	p8_guard_end();
	if (p8_flipped && paused)
	{
		p8_frame_total = 0;
		p8_flip_drawframe = framecount;
		// Print waits in a running callback present without advancing its clock.
		p8_end_frame(!p8_print_waiting || p8_started < 2);
		return;
	}
	p8_flipped = false;
	if (paused)
	{
		p8_slicing = true;
		if (p8_galloc > 4000 || (p8_max_edict >= 24000 && p8_spare_cnt < 512 && p8_galloc > 512)) p8_gc_pending = 1;
		return;
	}
	p8_frame_total = 0;
	if (p8_started < 2)
	{
		if (p8_galloc > 4000 || (p8_max_edict >= 24000 && p8_spare_cnt < 512 && p8_galloc > 512)) p8_gc_pending = 1;
		if (p8_started == 0 && !p8_haserr && !p8_stopped && !p8_cart_request)
		{
			if (!suspended || was_slicing) p8_sample_buttons(0, 0);
			p8_rawget(p8_G, P8_STR, 0, p8_name_init);
			p8_started = ((p8_t != P8_NIL) ? 1 : 2);
		}
		else p8_started = 2;
		return;
	}
	p8_mapped_display = 0;
	p8_end_frame(true);
}

// ---- loading data/p8/<cart>.txt: a few hundred lines a frame, then the nodes' references
float p8_file = -1, p8_nnodes, p8_nstrings, p8_resolving, p8_mainidx;
string p8_gfxtext[128];
string p8_maptext[32];
string p8_gfftext;
.float p8_ia, p8_ib, p8_ic, p8_idd, p8_inx, p8_is;
entity p8_node(float i) { if (i < 0) return NULL; return ftoe(stof(bufstr_get(p8_nodes_buf, i))); }
entity p8_const_unescape(string s)
{
	entity e = p8_new(); e.p8_kind = 2; e.p8_hash = -1; e.p8_bin = 0; e.p8_sbuf = 0; e.p8_str = "";
	float n = strlen(s);
	if (strstrofs(s, "\\", 0) < 0 && n < P8_SBUF_MIN) { e.p8_str = strzone(s); return e; }
	float cbuf = buf_create(), ci = 0, cc = 0, blen = 0, has0 = 0;
	string raw = "", rseg = "", chunk = "", cseg = "";
	for (float k = 0; k < n; ++k)
	{
		float c = str2chr(s, k), ch = c;
		if (c == 92 && k + 1 < n)
		{
			float d = str2chr(s, k + 1);
			if (d == 92) { ch = 92; k += 1; }
			else if (d == 110) { ch = 10; k += 1; }
			else { ch = stof(substring(s, k + 1, 3)); k += 3; }
		}
		ch = floor(ch) & 255;
		blen += 1;
		if (ch == 0) has0 = 1;
		else if (!has0 && blen < P8_SBUF_MIN)
		{
			rseg = strcat(rseg, chr2str(ch));
			if ((blen & 31) == 0) { raw = strcat(raw, rseg); rseg = ""; }
		}
		cseg = strcat(cseg, p8_sbuf_enc[ch]); cc += 1;
		if ((cc & 15) == 0) { chunk = strcat(chunk, cseg); cseg = ""; }
		if (cc >= 256) { bufstr_set(cbuf, ci, chunk); chunk = ""; ci += 1; cc = 0; }
	}
	if (cseg != "") chunk = strcat(chunk, cseg);
	if (chunk != "") bufstr_set(cbuf, ci, chunk);
	if (has0 || blen >= P8_SBUF_MIN) { e.p8_str = ""; e.p8_bin = blen; e.p8_sbuf = cbuf + 1; }
	else { buf_del(cbuf); e.p8_str = strzone(strcat(raw, rseg)); e.p8_bin = 0; e.p8_sbuf = 0; }
	return e;
}
float p8_hexd(string s, float i) { return p8_digit(str2chr(s, i)); }
float p8_rom_peek(float a)
{
	a = floor(a); if (a < 0 || a >= 17152) return 0;
	if (a < 8192)
	{
		float r = floor(a / 64), i = (a - r * 64) * 2;
		string gr = p8_gfxtext[r]; float gl = strlen(gr);
		float lo = ((i < gl) ? max(0, p8_hexd(gr, i)) : 0);
		float hi = ((i + 1 < gl) ? max(0, p8_hexd(gr, i + 1)) : 0);
		return lo + hi * 16;
	}
	if (a < 12288)
	{
		float mi = a - 8192, r = floor(mi / 128), x = mi - r * 128;
		string mr = p8_maptext[r]; float ml = strlen(mr);
		return ((x * 2 + 1 < ml) ? max(0, p8_hexd(mr, x * 2)) * 16 + max(0, p8_hexd(mr, x * 2 + 1)) : 0);
	}
	if (a < 12544)
	{
		float fi = a - 12288, fl = strlen(p8_gfftext);
		return ((fi * 2 + 1 < fl) ? max(0, p8_hexd(p8_gfftext, fi * 2)) * 16 + max(0, p8_hexd(p8_gfftext, fi * 2 + 1)) : 0);
	}
	if (a < 12800) return p8_audio_rom_music(a - 12544);
	return p8_audio_rom_sfx(a - 12800);
}
void p8_reload()
{
	float x, r;
	for (r = 0; r < 128; ++r)
	{
		string gr = p8_gfxtext[r]; float gl = strlen(gr);
		entity row = p8_sprite_row(r);
		if (row)
			for (x = 0; x < 128; ++x) p8_pxs(row, x, ((x < gl) ? max(0, p8_hexd(gr, x)) : 0));
		else
			for (x = 0; x < 128; x += 2)
			{
				float left = ((x < gl) ? max(0, p8_hexd(gr, x)) : 0);
				float right = ((x + 1 < gl) ? max(0, p8_hexd(gr, x + 1)) : 0);
				p8_video_poke(p8_gfx_page, r * 64 + x / 2, left + 16 * right);
			}
	}
	p8_video_dirty(p8_gfx_page);
	for (r = 0; r < 32; ++r)
	{
		string mr = p8_maptext[r]; float ml = strlen(mr);
		for (x = 0; x < 128; ++x) p8_pxs(p8_maprow[r], x, ((x * 2 + 1 < ml) ? max(0, p8_hexd(mr, x * 2)) * 16 + max(0, p8_hexd(mr, x * 2 + 1)) : 0));
	}
	float fl = strlen(p8_gfftext);
	for (x = 0; x < 256; ++x) p8_gff[x] = ((x * 2 + 1 < fl) ? max(0, p8_hexd(p8_gfftext, x * 2)) * 16 + max(0, p8_hexd(p8_gfftext, x * 2 + 1)) : 0);
	p8_audio_reload();
}
#include "cl_pico8_rom.qh"

void p8_positions(entity first, float base)   // each node of a list: the fields of its place
{
	float k = base;
	for (entity e = first; e; e = e.p8_nx) { p8_slotf(k & 63); e.p8_pt = p8_gft; e.p8_pn = p8_gfn; e.p8_pe = p8_gfe; k += 1; }
}
void p8_resolve(float from, float to)
{
	for (float i = from; i < to; ++i)
	{
		entity e = p8_node(i);
		e.p8_a = p8_node(e.p8_ia); e.p8_b = p8_node(e.p8_ib); e.p8_c = p8_node(e.p8_ic); e.p8_d = p8_node(e.p8_idd); e.p8_nx = p8_node(e.p8_inx);
		float op = e.p8_op;
		if (op == O_PROTO) e.p8_vararg = (e.p8_is == 1);
		else if (op != O_NUM && e.p8_is >= 0) e.p8_k = ftoe(stof(bufstr_get(p8_strings_buf, e.p8_is)));
		if (op == O_CALL || op == O_METHOD || op == O_VARARG) e.p8_multi = 1;
		if (op == O_LOCAL || op == O_SLOT || op == O_UPVAL || op == O_UPV)
		{
			if ((op == O_LOCAL || op == O_SLOT) && e.p8_num >= 64) e.p8_x |= 2;
			p8_slotf(e.p8_num & 63);
			e.p8_ft = p8_gft; e.p8_fn = p8_gfn; e.p8_fe = p8_gfe;
		}
		if (op == O_NUMFOR) e.p8_sl = p8_node(e.p8_num);
	}
}
void p8_resolve_lists(float from, float to)   // after all nodes point to theirs: the places in argument lists
{
	for (float i = from; i < to; ++i)
	{
		entity e = p8_node(i); float op = e.p8_op;
		if (op == O_CALL) p8_positions(e.p8_b, 0);
		else if (op == O_METHOD) p8_positions(e.p8_b, 1);
		else if (op == O_RETURN) p8_positions(e.p8_a, 0);
		else if (op == O_LOCALS || op == O_ASSIGN || op == O_GENFOR) p8_positions(e.p8_b, 0);
		else if (op == O_PROTO)   // its upvalues: where each comes from (p8_fe, set above) and its place in the closure
		{
			float k = 0;
			for (entity u = e.p8_b; u; u = u.p8_nx) { p8_slotf(k & 63); u.p8_pe = p8_gfe; k += 1; }
		}
	}
}
void p8_opt_nodes(float from, float to)   // pre-resolve leaf/fused O_BIN operand fields and statement fast-op tags
{
	float i;
	// Pass 1: O_BIN leaf and 1-level fused modes, plus O_INDEX quick tags
	for (i = from; i < to; ++i)
	{
		entity e = p8_node(i);
		if (e.p8_op == O_CALL)
		{
			entity arg = e.p8_b;
			if (arg && arg.p8_op == O_NUM && !arg.p8_k && arg.p8_nx && !arg.p8_nx.p8_nx && !arg.p8_nx.p8_multi)
			{
				entity val = arg.p8_nx;
				if (val.p8_op == O_LOCAL && !val.p8_x) e.p8_i1 = 1;
				else if (val.p8_op == O_NUM) e.p8_i1 = 2;
			}
			continue;
		}
		if (e.p8_op == O_INDEX)
		{
			entity ia = e.p8_a, ib = e.p8_b;
			if (ia.p8_op == O_LOCAL && !ia.p8_x)
			{
				if (ib.p8_op == O_STR && !ib.p8_k.p8_sbuf) e.p8_i1 = 1;
				else if (ib.p8_op == O_NUM && !ib.p8_k && ib.p8_num == 1) e.p8_i1 = 2;
				else if (ib.p8_op == O_NUM && !ib.p8_k && ib.p8_num == 2) e.p8_i1 = 3;
				else if (ib.p8_op == O_LOCAL && !ib.p8_x) e.p8_i1 = 4;
			}
			continue;
		}
		if (e.p8_op != O_BIN) continue;
		entity na = e.p8_a, nb = e.p8_b;
		float bin = e.p8_num, aop = na.p8_op, bop = nb.p8_op;
		if (bin == 3 && aop == O_UN && na.p8_num == 1 && na.p8_a.p8_op == O_LOCAL && !na.p8_a.p8_x && bop == O_LOCAL && !nb.p8_x)
		{
			entity ua = na.p8_a;
			e.p8_i0 = 10;
			e.p8_ft = ua.p8_ft; e.p8_fn = ua.p8_fn; e.p8_fe = ua.p8_fe;
			e.p8_ft2 = nb.p8_ft; e.p8_fn2 = nb.p8_fn; e.p8_fe2 = nb.p8_fe;
		}
		else if ((bin == 1 || bin == 2) && aop == O_BIN && na.p8_num == 5 && na.p8_a.p8_op == O_LOCAL && !na.p8_a.p8_x && na.p8_b.p8_op == O_NUM && !na.p8_b.p8_k && na.p8_b.p8_num == 1 && bop == O_NUM && !nb.p8_k && nb.p8_num != -32768)
		{
			entity la = na.p8_a;
			e.p8_i0 = 6;
			e.p8_ft = la.p8_ft; e.p8_fn = la.p8_fn; e.p8_fe = la.p8_fe;
			e.p8_i2 = ((bin == 1) ? nb.p8_num : -nb.p8_num);
		}
		else if (bin == 16 && aop == O_NUM && !na.p8_k && na.p8_num >= 0 && na.p8_num < 32768 && (na.p8_num & 32767) == na.p8_num && bop == O_BIN && nb.p8_num == 18 && nb.p8_a.p8_op == O_LOCAL && !nb.p8_a.p8_x && nb.p8_b.p8_op == O_NUM && !nb.p8_b.p8_k && nb.p8_b.p8_num >= 1 && nb.p8_b.p8_num <= 15 && (nb.p8_b.p8_num & 15) == nb.p8_b.p8_num)
		{
			entity lb = nb.p8_a;
			e.p8_i0 = 7;
			e.p8_ft = lb.p8_ft; e.p8_fn = lb.p8_fn; e.p8_fe = lb.p8_fe;
			e.p8_i2 = na.p8_num; e.p8_i1 = p8_pow2[nb.p8_b.p8_num];
		}
		else if (aop == O_LOCAL && !na.p8_x && bop == O_LOCAL && !nb.p8_x)
		{
			e.p8_i0 = 1;
			e.p8_ft = na.p8_ft; e.p8_fn = na.p8_fn; e.p8_fe = na.p8_fe;
			e.p8_ft2 = nb.p8_ft; e.p8_fn2 = nb.p8_fn; e.p8_fe2 = nb.p8_fe;
		}
		else if (aop == O_LOCAL && !na.p8_x && bop == O_NUM && !nb.p8_k)
		{
			e.p8_i0 = 2;
			e.p8_ft = na.p8_ft; e.p8_fn = na.p8_fn; e.p8_fe = na.p8_fe;
			e.p8_i2 = nb.p8_num;
			if ((bin == 18 || bin == 19) && nb.p8_num >= 1 && nb.p8_num <= 15 && (nb.p8_num & 15) == nb.p8_num)
				e.p8_i1 = ((bin == 18) ? p8_pow2[nb.p8_num] : p8_pow2[16 - nb.p8_num]);
		}
		else if (aop == O_NUM && !na.p8_k && bop == O_LOCAL && !nb.p8_x)
		{
			e.p8_i0 = 3;
			e.p8_ft = nb.p8_ft; e.p8_fn = nb.p8_fn; e.p8_fe = nb.p8_fe;
			e.p8_i2 = na.p8_num;
		}
	}
	// Pass 2: 2-level fused O_BIN modes
	for (i = from; i < to; ++i)
	{
		entity e = p8_node(i);
		if (e.p8_op != O_BIN || e.p8_i0) continue;
		entity na = e.p8_a, nb = e.p8_b;
		float bin = e.p8_num;
		if ((bin == 1 || bin == 2) && nb.p8_op == O_BIN && nb.p8_num == 3 && nb.p8_i0 == 1)
		{
			if (na.p8_op == O_LOCAL && !na.p8_x)
			{
				e.p8_i0 = 4; e.p8_ft = na.p8_ft; e.p8_fn = na.p8_fn; e.p8_fe = na.p8_fe;
			}
			else if (na.p8_op == O_NUM && !na.p8_k)
			{
				e.p8_i0 = 11; e.p8_i2 = na.p8_num;
			}
			else if (na.p8_op == O_BIN && na.p8_num == 3 && na.p8_i0 == 1)
			{
				e.p8_i0 = 8;
			}
		}
		else if (bin == 4 && na.p8_op == O_BIN && na.p8_num == 2 && na.p8_i0 == 1 && nb.p8_op == O_LOCAL && !nb.p8_x)
		{
			e.p8_i0 = 5; e.p8_ft = nb.p8_ft; e.p8_fn = nb.p8_fn; e.p8_fe = nb.p8_fe;
		}
		else if (bin == 3 && na.p8_op == O_LOCAL && !na.p8_x && nb.p8_op == O_BIN && nb.p8_i0 == 6)
		{
			e.p8_i0 = 12; e.p8_ft = na.p8_ft; e.p8_fn = na.p8_fn; e.p8_fe = na.p8_fe;
		}
		else if (bin == 4 && na.p8_op == O_LOCAL && !na.p8_x && nb.p8_op == O_BIN && (nb.p8_num == 1 || nb.p8_num == 2) && nb.p8_i0 == 2)
		{
			e.p8_i0 = 13; e.p8_ft = na.p8_ft; e.p8_fn = na.p8_fn; e.p8_fe = na.p8_fe;
		}
		else if (bin == 5 && na.p8_op == O_BIN && na.p8_num == 3 && na.p8_i0 == 1 && nb.p8_op == O_NUM && !nb.p8_k && nb.p8_num != 0)
		{
			e.p8_i0 = 15; e.p8_i2 = nb.p8_num;
			float inv = 0;
			if (nb.p8_num == 0.5) inv = 2;
			else if (nb.p8_num == 0.25) inv = 4;
			else if (nb.p8_num == 0.125) inv = 8;
			else if (nb.p8_num == 0.0625) inv = 16;
			else if (nb.p8_num == 0.03125) inv = 32;
			else if (nb.p8_num == 0.015625) inv = 64;
			e.p8_i1 = inv;
		}
	}
	// Pass 3: 3-level fused O_BIN / O_OR modes + statement fast-op tags (p8_i1)
	for (i = from; i < to; ++i)
	{
		entity e = p8_node(i);
		float op = e.p8_op;
		if (op == O_BIN)
		{
			if (!e.p8_i0)
			{
				entity na = e.p8_a, nb = e.p8_b;
				if ((e.p8_num == 1 || e.p8_num == 2) && nb.p8_op == O_LOCAL && !nb.p8_x)
				{
					if (na.p8_op == O_BIN && na.p8_i0 == 8) { e.p8_i0 = 9; e.p8_ft = nb.p8_ft; e.p8_fn = nb.p8_fn; e.p8_fe = nb.p8_fe; }
					else if (na.p8_op == O_BIN && na.p8_i0 == 5) { e.p8_i0 = 14; e.p8_ft = nb.p8_ft; e.p8_fn = nb.p8_fn; e.p8_fe = nb.p8_fe; }
				}
				else if (e.p8_num == 4 && na.p8_op == O_BIN && na.p8_i0 == 4 && nb.p8_op == O_BIN && nb.p8_num == 19 && nb.p8_i0 == 2 && nb.p8_i1 > 0)
					e.p8_i0 = 16;
			}
			continue;
		}
		if (op == O_OR)
		{
			entity oa = e.p8_a, ob = e.p8_b;
			if (oa.p8_op == O_AND && oa.p8_a.p8_op == O_BIN && oa.p8_a.p8_num >= 9 && oa.p8_a.p8_num <= 14 && oa.p8_a.p8_i0 == 2
				&& oa.p8_b.p8_op == O_LOCAL && !oa.p8_b.p8_x
				&& ((ob.p8_op == O_BIN && ob.p8_i0 >= 4) || (ob.p8_op == O_LOCAL && !ob.p8_x) || (ob.p8_op == O_NUM && !ob.p8_k)))
			{
				entity oc = oa.p8_a, ol = oa.p8_b;
				e.p8_i0 = 1; e.p8_i1 = oc.p8_num; e.p8_i2 = oc.p8_i2;
				e.p8_ft = oc.p8_ft; e.p8_fn = oc.p8_fn; e.p8_fe = oc.p8_fe;
				e.p8_ft2 = ol.p8_ft; e.p8_fn2 = ol.p8_fn; e.p8_fe2 = ol.p8_fe;
			}
			continue;
		}
	}
	// Pass 4: statement fast-op tags (after all O_BIN / O_OR modes are finalized)
	for (i = from; i < to; ++i)
	{
		entity e = p8_node(i);
		float op = e.p8_op;
		if (op < O_LOCALS) continue;
		if (op == O_ASSIGN)
		{
			if (e.p8_x == 1 && !e.p8_b.p8_nx && !e.p8_b.p8_multi)
			{
				entity T = e.p8_a, rb = e.p8_b;
				if (T.p8_op == O_LOCAL && !T.p8_x)
				{
					e.p8_ft = T.p8_ft; e.p8_fn = T.p8_fn; e.p8_fe = T.p8_fe;
					if (rb.p8_op == O_LOCAL && !rb.p8_x) { e.p8_i1 = 1; e.p8_ft2 = rb.p8_ft; e.p8_fn2 = rb.p8_fn; e.p8_fe2 = rb.p8_fe; }
					else if (rb.p8_op == O_NUM && !rb.p8_k) { e.p8_i1 = 2; e.p8_i2 = rb.p8_num; }
					else if ((rb.p8_op == O_BIN && rb.p8_i0 >= 4) || (rb.p8_op == O_OR && rb.p8_i0 == 1)) e.p8_i1 = 3;
					else if (rb.p8_op == O_INDEX && rb.p8_i1 >= 1 && rb.p8_i1 <= 4) e.p8_i1 = 17;
					else e.p8_i1 = 4;
				}
				else if (T.p8_op == O_INDEX) e.p8_i1 = 14;
				else if (T.p8_op == O_GLOBAL) e.p8_i1 = 15;
			}
		}
		else if (op == O_LOCALS)
		{
			if (e.p8_num != 1)
			{
				if (!e.p8_a.p8_nx && !e.p8_a.p8_x && e.p8_b && !e.p8_b.p8_nx && !e.p8_b.p8_multi)
				{
					entity T = e.p8_a, rb = e.p8_b;
					e.p8_ft = T.p8_ft; e.p8_fn = T.p8_fn; e.p8_fe = T.p8_fe;
					if (rb.p8_op == O_LOCAL && !rb.p8_x) { e.p8_i1 = 1; e.p8_ft2 = rb.p8_ft; e.p8_fn2 = rb.p8_fn; e.p8_fe2 = rb.p8_fe; }
					else if (rb.p8_op == O_NUM && !rb.p8_k) { e.p8_i1 = 2; e.p8_i2 = rb.p8_num; }
					else if ((rb.p8_op == O_BIN && rb.p8_i0 >= 4) || (rb.p8_op == O_OR && rb.p8_i0 == 1)) e.p8_i1 = 3;
					else if (rb.p8_op == O_INDEX && rb.p8_i1 >= 1 && rb.p8_i1 <= 4) e.p8_i1 = 17;
					else e.p8_i1 = 4;
				}
				else if (e.p8_a.p8_nx && e.p8_b)
				{
					float ok_loc = 1, nlhs = 0, nrhs = 0;
					for (entity ls = e.p8_a; ls; ls = ls.p8_nx) { nlhs += 1; if (ls.p8_x) { ok_loc = 0; break; } }
					if (ok_loc)
					{
						for (entity le = e.p8_b; le; le = le.p8_nx)
						{
							nrhs += 1;
							if (!le.p8_nx && le.p8_multi) { ok_loc = 0; break; }
						}
						if (nrhs > nlhs) ok_loc = 0;
					}
					if (ok_loc) { e.p8_i1 = 13; e.p8_i0 = 1; }
				}
			}
		}
		else if (op == O_CALLST) e.p8_i1 = 5;
		else if (op == O_IF)
		{
			entity ic = e.p8_a;
			if (ic.p8_op == O_BIN && ic.p8_num >= 9 && ic.p8_num <= 14 && ic.p8_i0 == 1)
			{
				e.p8_i1 = 6; e.p8_i0 = ic.p8_num;
				e.p8_ft = ic.p8_ft; e.p8_fn = ic.p8_fn; e.p8_fe = ic.p8_fe;
				e.p8_ft2 = ic.p8_ft2; e.p8_fn2 = ic.p8_fn2; e.p8_fe2 = ic.p8_fe2;
			}
			else if (ic.p8_op == O_BIN && ic.p8_num >= 9 && ic.p8_num <= 14 && ic.p8_i0 == 2)
			{
				e.p8_i1 = 7; e.p8_i0 = ic.p8_num;
				e.p8_ft = ic.p8_ft; e.p8_fn = ic.p8_fn; e.p8_fe = ic.p8_fe;
				e.p8_i2 = ic.p8_i2;
			}
			else if (ic.p8_op == O_LOCAL && !ic.p8_x)
			{
				e.p8_i1 = 8; e.p8_i0 = 0; e.p8_ft = ic.p8_ft; e.p8_fn = ic.p8_fn;
			}
			else if (ic.p8_op == O_UN && ic.p8_num == 2 && ic.p8_a.p8_op == O_LOCAL && !ic.p8_a.p8_x)
			{
				e.p8_i1 = 8; e.p8_i0 = 1; e.p8_ft = ic.p8_a.p8_ft; e.p8_fn = ic.p8_a.p8_fn;
			}
			else e.p8_i1 = 9;
		}
		else if (op == O_OPSET)
		{
			if (e.p8_a.p8_op == O_LOCAL && !e.p8_a.p8_x)
			{
				float oop = e.p8_num; entity orb = e.p8_b;
				if ((oop == 1 || oop == 2 || oop == 15 || oop == 16) && orb.p8_op == O_LOCAL && !orb.p8_x)
				{
					e.p8_i1 = 10;
					e.p8_ft = e.p8_a.p8_ft; e.p8_fn = e.p8_a.p8_fn; e.p8_fe = e.p8_a.p8_fe;
					e.p8_ft2 = orb.p8_ft; e.p8_fn2 = orb.p8_fn; e.p8_fe2 = orb.p8_fe;
				}
				else if ((oop == 1 || oop == 2 || oop == 15 || oop == 16 || oop == 18 || oop == 19) && orb.p8_op == O_NUM && !orb.p8_k)
				{
					e.p8_i1 = 11;
					e.p8_ft = e.p8_a.p8_ft; e.p8_fn = e.p8_a.p8_fn; e.p8_fe = e.p8_a.p8_fe;
					e.p8_i2 = orb.p8_num;
					if ((oop == 18 || oop == 19) && orb.p8_num >= 1 && orb.p8_num <= 15 && (orb.p8_num & 15) == orb.p8_num)
						e.p8_i0 = ((oop == 18) ? p8_pow2[orb.p8_num] : p8_pow2[16 - orb.p8_num]);
				}
				else if (oop == 1 || oop == 2)
				{
					e.p8_i1 = 12;
					e.p8_ft = e.p8_a.p8_ft; e.p8_fn = e.p8_a.p8_fn; e.p8_fe = e.p8_a.p8_fe;
				}
			}
		}
		else if (op == O_RETURN)
		{
			if (!e.p8_a || (!e.p8_a.p8_nx && !e.p8_a.p8_multi && e.p8_a.p8_op != O_CALL && e.p8_a.p8_op != O_METHOD))
				e.p8_i1 = 16;
		}
	}
}
void p8_def(string name, float id) { entity k = p8_alloc(2); k.p8_str = strzone(name); k.p8_hash = -1; k.p8_bin = 0; k.p8_sbuf = 0; p8_rawset(p8_G, P8_STR, 0, k, P8_BUI, id, NULL); }
entity p8_const(string s) { entity k = p8_new(); k.p8_kind = 2; k.p8_str = strzone(s); k.p8_hash = -1; k.p8_bin = 0; k.p8_sbuf = 0; return k; }
entity p8_gstr(string s) { entity k = p8_alloc(2); k.p8_str = strzone(s); k.p8_hash = -1; k.p8_bin = 0; k.p8_sbuf = 0; return k; }
void p8_newmachine()   // the cart's world: globals, the API, the screen cleared, the drawing state reset
{
	float k, x;
	p8_menu_clear();
	p8_sbuf_cache_drop(-1);
	p8_cur_co = NULL; p8_co_free_chain(p8_co_stack); p8_co_stack = NULL;
	p8_droptombs();
	for (entity e = p8_gall; e; ) { entity nx = e.p8_gnx; if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; if (e.p8_arr) p8_arr_free(e); for (entity en = e.p8_first; en; ) { entity n2 = en.p8_lnx; p8_unlink(en); en = n2; } e.p8_first = NULL; e.p8_last = NULL; } else if (e.p8_kind == 2) p8_str_free(e); else if (e.p8_kind == 13) { if (e.p8_op == 1 && e.p8_a) { p8_release(e.p8_a); e.p8_a = NULL; } else if ((e.p8_op == 6 || e.p8_op == 7 || e.p8_op == 8 || e.p8_op == P8_CO_CALLSITE || e.p8_op == P8_CO_TRAMPOLINE) && e.p8_c) { p8_release(e.p8_c); e.p8_c = NULL; } if (e.p8_op == 8 && e.p8_d) { p8_release(e.p8_d); e.p8_d = NULL; } } p8_give(e); e = nx; }
	p8_tc_fe = NULL; p8_tc_args = NULL; p8_tc_node = NULL;
	p8_gall = NULL; p8_gcount = 0; p8_galloc = 0; p8_gc_pending = 0; p8_midgc_due = 0; p8_midgc_next = 1500;
	p8_sbuf_live = 0; p8_sbuf_gc_next = 256;
	p8_pcm_queued = 0; p8_pcm_frac = 0;
	p8_ctab_reset();
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	for (k = 0; k < 1024; ++k) p8_hb[k] = NULL;
	if (p8_oom_ent) { p8_oom_ent.p8_i0 = 0; p8_oom_ent.p8_i1 = 0; p8_oom_ent.p8_arr = NULL; p8_oom_ent.p8_amax = 0; p8_oom_ent.p8_first = p8_oom_ent.p8_last = NULL; }
	p8_G = p8_newtable();
	p8_g_ver += 1;
	p8_rawset(p8_G, P8_STR, 0, p8_gstr("_ENV"), P8_TAB, 0, p8_G);
	p8_rawset(p8_G, P8_STR, 0, p8_gstr("_G"), P8_TAB, 0, p8_G);
	p8_def("cls", B_CLS); p8_def("pset", B_PSET); p8_def("pget", B_PGET); p8_def("rectfill", B_RECTFILL); p8_def("rect", B_RECT);
	p8_def("line", B_LINE); p8_def("circ", B_CIRC); p8_def("circfill", B_CIRCFILL); p8_def("spr", B_SPR); p8_def("sspr", B_SSPR);
	p8_def("oval", B_OVAL); p8_def("ovalfill", B_OVALFILL); p8_def("rrect", B_RRECT); p8_def("rrectfill", B_RRECTFILL);
	p8_def("map", B_MAP); p8_def("mapdraw", B_MAP); p8_def("mget", B_MGET); p8_def("mset", B_MSET); p8_def("fget", B_FGET); p8_def("fset", B_FSET);
	p8_def("sget", B_SGET); p8_def("sset", B_SSET); p8_def("print", B_PRINT); p8_def("color", B_COLOR); p8_def("cursor", B_CURSOR);
	p8_def("camera", B_CAMERA); p8_def("clip", B_CLIP); p8_def("pal", B_PAL); p8_def("palt", B_PALT); p8_def("fillp", B_FILLP);
	p8_def("btn", B_BTN); p8_def("btnp", B_BTNP); p8_def("rnd", B_RND); p8_def("srand", B_SRAND); p8_def("flr", B_FLR);
	p8_def("ceil", B_CEIL); p8_def("abs", B_ABS); p8_def("sgn", B_SGN); p8_def("sqrt", B_SQRT); p8_def("sin", B_SIN); p8_def("cos", B_COS);
	p8_def("atan2", B_ATAN2); p8_def("min", B_MIN); p8_def("max", B_MAX); p8_def("mid", B_MID); p8_def("band", B_BAND); p8_def("bor", B_BOR);
	p8_def("bxor", B_BXOR); p8_def("bnot", B_BNOT); p8_def("shl", B_SHL); p8_def("shr", B_SHR); p8_def("lshr", B_LSHR); p8_def("rotl", B_ROTL);
	p8_def("rotr", B_ROTR); p8_def("tostr", B_TOSTR); p8_def("tostring", B_TOSTRING); p8_def("tonum", B_TONUM); p8_def("chr", B_CHR); p8_def("ord", B_ORD); p8_def("sub", B_SUB);
	p8_def("split", B_SPLIT); p8_def("add", B_ADD); p8_def("del", B_DEL); p8_def("deli", B_DELI); p8_def("count", B_COUNT); p8_def("all", B_ALL);
	p8_def("foreach", B_FOREACH); p8_def("next", B_NEXT); p8_def("inext", B_IPAIRSIT); p8_def("pairs", B_PAIRS); p8_def("ipairs", B_IPAIRS); p8_def("type", B_TYPE);
	p8_def("time", B_TIME); p8_def("t", B_TIME); p8_def("stat", B_STAT); p8_def("sfx", B_SFX); p8_def("music", B_MUSIC); p8_def("flip", B_FLIP);
	p8_def("menuitem", B_MENUITEM); p8_def("extcmd", B_EXTCMD); p8_def("cstore", B_CSTORE); p8_def("serial", B_SERIAL);
	p8_def("load", B_LOAD); p8_def("run", B_RUN); p8_def("reload", B_RELOAD); p8_def("printh", B_PRINTH);
	p8_def("setmetatable", B_SETMETA); p8_def("getmetatable", B_GETMETA); p8_def("rawget", B_RAWGET); p8_def("rawset", B_RAWSET);
	p8_def("rawequal", B_RAWEQUAL); p8_def("rawlen", B_RAWLEN); p8_def("select", B_SELECT); p8_def("unpack", B_UNPACK); p8_def("pack", B_PACK);
	p8_def("assert", B_ASSERT); p8_def("error", B_ERROR); p8_def("peek", B_PEEK); p8_def("poke", B_POKE); p8_def("peek2", B_PEEK2);
	p8_def("poke2", B_POKE2); p8_def("peek4", B_PEEK4); p8_def("poke4", B_POKE4); p8_def("memcpy", B_MEMCPY); p8_def("memset", B_MEMSET);
	p8_def("cartdata", B_CARTDATA); p8_def("dget", B_DGET); p8_def("dset", B_DSET); p8_def("stop", B_STOP);
	p8_def("reset", B_RESET); p8_def("trace", B_TRACE); p8_def("_update_buttons", B_UPDATE_BUTTONS);
	p8_def("holdframe", B_NOTHING); p8_def("_set_fps", B_SET_FPS); p8_def("set_draw_slice", B_NOTHING); p8_def("_mark_cpu", B_NOTHING);
	p8_def("_map_display", B_MAP_DISPLAY);
	p8_def("tline", B_TLINE); p8_def("cocreate", B_COCREATE); p8_def("coresume", B_CORESUME); p8_def("costatus", B_COSTATUS); p8_def("yield", B_YIELD);
	// Predefined P8SCII button and fill-pattern glyph constants (verified against Education 0.2.7 _ENV)
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(139)), P8_NUM, 0, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(145)), P8_NUM, 1, NULL);
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(148)), P8_NUM, 2, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(131)), P8_NUM, 3, NULL);
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(142)), P8_NUM, 4, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(151)), P8_NUM, 5, NULL);
	#define P8_DEF_FILLP_GLYPH(ch, hi) p8_set_hilo(hi, 0x8000); if (p8_ex) p8_box_num(); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(ch)), P8_NUM, p8_n, p8_e)
	P8_DEF_FILLP_GLYPH(128, 0x0000); P8_DEF_FILLP_GLYPH(129, 0x5a5a); P8_DEF_FILLP_GLYPH(130, 0x511f); P8_DEF_FILLP_GLYPH(132, 0x7d7d);
	P8_DEF_FILLP_GLYPH(133, 0xb81d); P8_DEF_FILLP_GLYPH(134, 0xf99f); P8_DEF_FILLP_GLYPH(135, 0x51bf); P8_DEF_FILLP_GLYPH(136, 0xb5bf);
	P8_DEF_FILLP_GLYPH(137, 0x999f); P8_DEF_FILLP_GLYPH(138, 0xb11f); P8_DEF_FILLP_GLYPH(140, 0xa0e0); P8_DEF_FILLP_GLYPH(141, 0x9b3f);
	P8_DEF_FILLP_GLYPH(143, 0xb1bf); P8_DEF_FILLP_GLYPH(144, 0xf5ff); P8_DEF_FILLP_GLYPH(146, 0xb15f); P8_DEF_FILLP_GLYPH(147, 0x1b1f);
	P8_DEF_FILLP_GLYPH(149, 0xf5bf); P8_DEF_FILLP_GLYPH(150, 0x7adf); P8_DEF_FILLP_GLYPH(152, 0x0f0f); P8_DEF_FILLP_GLYPH(153, 0x5555);
	#undef P8_DEF_FILLP_GLYPH
	p8_reset_registers();
	p8_curx = p8_cury = p8_print_home_x = 0;
	bool keep_ram = p8_keep_ram;
	p8_keep_ram = false;
	if (!keep_ram)
	{
		for (k = 128; k < 256; ++k) p8_hw_ram[k] = 0;
	}
	p8_frameno = 0;
	p8_cur_co = NULL; p8_co_stack = NULL;
	p8_stopped = 0; p8_target_fps = 30; p8_time_ticks = 2; p8_ex = 0; p8_root_frames = NULL; p8_safe_gc = 0;
	p8_flipped = false; p8_draw_pending = false; p8_print_waiting = false; p8_slicing = false; p8_skip_draw = false; p8_pause_requested = false;
	p8_devkit_clear();
	p8_buttons = p8_live_buttons = p8_held0 = p8_held1 = p8_held2 = p8_held3 = p8_held4 = p8_held5 = p8_held6 = 0;
	p8_buttons1 = p8_live_buttons1 = p8_p1_held0 = p8_p1_held1 = p8_p1_held2 = p8_p1_held3 = p8_p1_held4 = p8_p1_held5 = 0;
	p8_p2_used = false; p8_p2_dpad_used = false;
	p8_qc_depth = 0; p8_trampoline = false;
	for (k = 0; k < 256; ++k) p8_scancode_held[k] = 0;
	p8_outn = p8_outh = 0; p8_started = 0; p8_init_total = 0; p8_frame_total = 0; p8_haserr = 0; p8_depth = 0; p8_flow = 0; P8_SYNC_YIELD_AT();
	if (p8_benching && p8_cartdata_id != "")
	{
		for (k = 0; k < 128; ++k) p8_bench_dmem[k] = p8_dmem[k];
		strcpy(p8_bench_did, p8_cartdata_id);
	}
	p8_flush_cartdata();
	for (k = 0; k < 128; ++k) p8_dmem[k] = 0;
	p8_save_dirty = false;
	strcpy(p8_cartdata_id, "");
	if (!keep_ram)
	{
		for (k = 0; k < 54; ++k) p8_row_fill_all(p8_user_rows[k], 0);
		for (k = 0; k < 128; ++k) p8_row_fill_all(p8_ext_rows[k], 0);
		for (k = 0; k < 128; ++k) { p8_row_fill_all(p8_rows[k], 0); p8_dirty[k] = 1; }
		for (k = 0; k < 384; k += 128)
			if (p8_extra_display_rows[k])
				for (float row = 0; row < 128; ++row) p8_row_fill_all(p8_extra_display_rows[k + row], 0);
	}
	else
	{
		for (k = 0; k < 128; ++k) p8_dirty[k] = 1;
	}
	p8_mapped_display = 0;
	p8_scr_dirty = 1;
	p8_audio_stop_all();
	p8_rom_reset_ram();
}
string p8_open_local_cart(string cart)
{
	if (!p8_cart_basename(cart)) return "invalid local cartridge name";
	p8_next_lines = p8p_open(cart);
	if (p8_next_lines >= 0) return "";
	float file = fopen(strcat("data/p8/", cart, ".txt"), FILE_READ);
	if (file < 0) file = fopen(strcat("p8/", cart, ".txt"), FILE_READ);
	if (file < 0) return strcat("no cart: data/p8/", cart, ".p8 or .txt");
	string head = fgets(file);
	if (head != "p8prog 1" && head != "p8prog 2")
	{
		fclose(file);
		return "not a PICO-8 program made by tools/pico-8/pico-8.js";
	}
	p8_next_file = file;
	return "";
}

void p8_begin_load(string cart)
{
	float k;
	if (p8_file >= 0) { fclose(p8_file); p8_file = -1; }
	p8p_cleanup();
	strcpy(p8_cart, cart); strcpy(p8_why, "");
	p8_menu_clear();
	p8_sbuf_cache_drop(-1);
	p8_cur_co = NULL; p8_co_free_chain(p8_co_stack); p8_co_stack = NULL;
	p8_droptombs();
	// the last cart's program and objects go
	for (entity e = p8_gall; e; ) { entity nx = e.p8_gnx; if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; if (e.p8_arr) p8_arr_free(e); for (entity en = e.p8_first; en; ) { entity n2 = en.p8_lnx; p8_unlink(en); en = n2; } e.p8_first = NULL; e.p8_last = NULL; } else if (e.p8_kind == 2) p8_str_free(e); else if (e.p8_kind == 13) { if (e.p8_op == 1 && e.p8_a) { p8_release(e.p8_a); e.p8_a = NULL; } else if ((e.p8_op == 6 || e.p8_op == 7 || e.p8_op == 8 || e.p8_op == P8_CO_CALLSITE || e.p8_op == P8_CO_TRAMPOLINE) && e.p8_c) { p8_release(e.p8_c); e.p8_c = NULL; } if (e.p8_op == 8 && e.p8_d) { p8_release(e.p8_d); e.p8_d = NULL; } } p8_give(e); e = nx; }
	p8_tc_fe = NULL; p8_tc_args = NULL; p8_tc_node = NULL;
	p8_gall = NULL; p8_gcount = 0; p8_galloc = 0; p8_gc_pending = 0; p8_midgc_due = 0; p8_midgc_next = 1500;
	p8_sbuf_live = 0; p8_sbuf_gc_next = 256;
	p8_pcm_queued = 0; p8_pcm_frac = 0;
	p8_ctab_reset();
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	if (p8_oom_ent) { p8_oom_ent.p8_i0 = 0; p8_oom_ent.p8_i1 = 0; p8_oom_ent.p8_arr = NULL; p8_oom_ent.p8_amax = 0; p8_oom_ent.p8_first = p8_oom_ent.p8_last = NULL; }
	for (k = 0; k < 1024; ++k) p8_hb[k] = NULL;
	for (k = 0; k < 128; ++k) strcpy(p8_gfxtext[k], "");
	for (k = 0; k < 32; ++k) strcpy(p8_maptext[k], "");
	strcpy(p8_gfftext, "");
	p8_audio_reset();
	if (p8_nodes_buf >= 0)
	{
		for (k = 0; k < p8_nnodes; ++k)
		{
			entity node = p8_node(k);
			if (node.p8_op == O_NUM) p8_give(node.p8_k);
			p8_give(node);
		}
		buf_del(p8_nodes_buf);
	}
	if (p8_strings_buf >= 0) { for (k = 0; k < p8_nstrings; ++k) { entity se = ftoe(stof(bufstr_get(p8_strings_buf, k))); p8_str_free(se); p8_give(se); } buf_del(p8_strings_buf); }
	p8_nodes_buf = buf_create(); p8_strings_buf = buf_create(); p8_nnodes = 0; p8_nstrings = 0; p8_mainidx = -1;
	p8_loaded = 0; p8_running = 0; p8_lines = 0; p8_resolving = 0;
	if (p8_next_lines >= 0)
	{
		p8p_start(p8_next_lines);
		p8_next_lines = -1;
	}
	else
	{
		p8_file = p8_next_file;
		p8_next_file = -1;
		p8_loading = 1;
	}
}

void p8_free_breadcrumb(float i)
{
	strfree(p8_back_carts[i]);
	strfree(p8_back_params[i]);
	strfree(p8_back_labels[i]);
}

void p8_clear_breadcrumbs()
{
	while (p8_back_count > 0) p8_free_breadcrumb(--p8_back_count);
}

void p8_push_breadcrumb()
{
	if (p8_back_count == P8_BREADCRUMB_LIMIT)
	{
		p8_free_breadcrumb(0);
		for (float i = 1; i < p8_back_count; ++i)
		{
			p8_back_carts[i - 1] = p8_back_carts[i];
			p8_back_params[i - 1] = p8_back_params[i];
			p8_back_labels[i - 1] = p8_back_labels[i];
			p8_back_param_bytes[i - 1] = p8_back_param_bytes[i];
			p8_back_label_bytes[i - 1] = p8_back_label_bytes[i];
		}
		// The final slot's strings now belong to the slot before it.
		p8_back_count -= 1;
		p8_back_carts[p8_back_count] = p8_back_params[p8_back_count] = p8_back_labels[p8_back_count] = string_null;
	}
	float i = p8_back_count++;
	strcpy(p8_back_carts[i], p8_cart);
	strcpy(p8_back_params[i], p8_param);
	strcpy(p8_back_labels[i], p8_next_label);
	p8_back_param_bytes[i] = p8_param_bytes;
	p8_back_label_bytes[i] = p8_next_label_bytes;
}

void p8_startload(string cart)
{
	string why = p8_open_local_cart(cart);
	if (why != "")
	{
		if (!p8_loaded && !p8_loading) strcpy(p8_why, why);
		LOG_INFOF("p8: %s", why);
		return;
	}
	p8_benching = 0;
	p8_keep_ram = false;
	p8_clear_breadcrumbs();
	strcpy(p8_param, "");
	p8_param_bytes = 0;
	p8_begin_load(cart);
}

// Called by the host after p8_step has returned and released its VM frames.
bool p8_apply_cart_request()
{
	float request = p8_cart_request;
	if (!request) return false;
	p8_cart_request = 0;
	if (request == P8_CART_BACK)
	{
		float i = --p8_back_count;
		strcpy(p8_param, p8_back_params[i]);
		p8_param_bytes = p8_back_param_bytes[i];
		p8_free_breadcrumb(i);
	}
	else
	{
		if (request == P8_CART_LOAD)
		{
			if (p8_next_label != "") p8_push_breadcrumb();
			else p8_clear_breadcrumbs();
		}
		strcpy(p8_param, p8_next_param);
		p8_param_bytes = p8_next_param_bytes;
	}
	// Education 0.2.7 preserves user RAM (0x4300..0x5dff), GPIO (0x5f80..0x5fff),
	// screen (0x6000..0x7fff), and extended RAM (0x8000..0xffff) across load()/run().
	p8_keep_ram = true;
	if (request == P8_CART_RUN) p8_newmachine();
	else p8_begin_load(p8_next_cart);
	strfree(p8_next_cart);
	strfree(p8_next_param);
	strfree(p8_next_label);
	return true;
}

void p8_load_some(float budget)
{
	if (p8_loading >= 10) { p8p_load_some(budget); return; }
	float t0 = gettime(GETTIME_HIRES), k;
	while (p8_loading == 1 && gettime(GETTIME_HIRES) - t0 < budget)
	{
		string s = fgets(p8_file);
		if (!s) { p8_loading = 0; strcpy(p8_why, "the program ends early"); fclose(p8_file); p8_file = -1; return; }
		p8_lines += 1;
		float sp = strstrofs(s, " ", 0);
		string w = ((sp < 0) ? s : substring(s, 0, sp)), rest = ((sp < 0) ? "" : substring(s, sp + 1, -1));
		if (w == "n")
		{
			tokenize_console(rest);
			entity e = p8_new(); e.p8_kind = 1; e.p8_multi = 0; e.p8_k = NULL; e.p8_vararg = 0; e.p8_i0 = 0; e.p8_i1 = 0; e.p8_i2 = 0;
			e.p8_op = stof(argv(0)); e.p8_is = stof(argv(2)); e.p8_x = stof(argv(3));
			if (e.p8_op == O_NUM) p8_number_node(e, argv(1), 0, 1);
			else e.p8_num = stof(argv(1));
			e.p8_ia = stof(argv(4)); e.p8_ib = stof(argv(5)); e.p8_ic = stof(argv(6)); e.p8_idd = stof(argv(7)); e.p8_inx = stof(argv(8));
			bufstr_set(p8_nodes_buf, p8_nnodes, ftos(etof(e))); p8_nnodes += 1;
		}
		else if (w == "s") { entity c = p8_const_unescape(rest); bufstr_set(p8_strings_buf, p8_nstrings, ftos(etof(c))); p8_nstrings += 1; }
		else if (w == "gfx") { sp = strstrofs(rest, " ", 0); k = stof(substring(rest, 0, sp)); if (k >= 0 && k < 128) strcpy(p8_gfxtext[k], substring(rest, sp + 1, -1)); }
		else if (w == "map") { sp = strstrofs(rest, " ", 0); k = stof(substring(rest, 0, sp)); if (k >= 0 && k < 32) strcpy(p8_maptext[k], substring(rest, sp + 1, -1)); }
		else if (w == "gff") strcpy(p8_gfftext, rest);
		else if (w == "sfx") { sp = strstrofs(rest, " ", 0); k = stof(substring(rest, 0, sp)); p8_audio_set_sfx(k, substring(rest, sp + 1, -1)); }
		else if (w == "music") { tokenize_console(rest); p8_audio_set_music(stof(argv(0)), stof(argv(1)), stof(argv(2)), stof(argv(3)), stof(argv(4)), stof(argv(5))); }
		else if (w == "main") p8_mainidx = stof(rest);
		else if (w == "end") { fclose(p8_file); p8_file = -1; p8_loading = 2; p8_resolving = 0; }
	}
	while (p8_loading == 2 && gettime(GETTIME_HIRES) - t0 < budget)
	{
		float to = min(p8_nnodes, p8_resolving + 200); p8_resolve(p8_resolving, to); p8_resolving = to;
		if (p8_resolving >= p8_nnodes) { p8_loading = 3; p8_resolving = 0; }
	}
	while (p8_loading == 3 && gettime(GETTIME_HIRES) - t0 < budget)
	{
		float to2 = min(p8_nnodes, p8_resolving + 200); p8_resolve_lists(p8_resolving, to2); p8_resolving = to2;
		if (p8_resolving >= p8_nnodes) { p8_opt_nodes(0, p8_nnodes); p8_loading = 0; p8_main = p8_node(p8_mainidx); p8_loaded = 1; p8_newmachine(); p8_running = 1; }
	}
}

// ---- zero-string 2D-merged rectangle builder & direct 3D drawer for the Game Boy LCD
// Packs up to 64 disjoint rects per chunk entity (p8_sKt = x0 + x1*256 + col*65536, p8_sKn = y0 + y1*256).
// Skips the dominant background color (drawn once as a solid backing quad) and greedily merges vertically
// matching runs across consecutive rows in O(1) per run with zero strings or per-pixel p8_slotf calls.
float p8_scan_pal[16];
float p8_merge_epoch = 0;
entity p8_m_even, p8_m_odd, p8_mid_even, p8_mid_odd;
entity p8_wchunk;
float p8_wslot;
float p8_bg_cnt[32];

void p8_emit_run(float x0, float x1, float y, float col)
{
	float key = x1 + col * 256;
	float g = p8_merge_epoch + y;
	float odd = (x0 & 1);
	entity me = ((odd) ? p8_m_odd : p8_m_even);
	entity mi = ((odd) ? p8_mid_odd : p8_mid_even);
	p8_slotf(floor(x0 / 2));
	.float m_gen = p8_gft, m_key = p8_gfn;
	.entity m_ch = p8_gfe;
	if (me.(m_gen) == g && me.(m_key) == key)
	{
		entity rc = me.(m_ch);
		p8_slotf(mi.(m_gen));
		rc.(p8_gfn) = (rc.(p8_gfn) & 255) + (y + 1) * 256;
		me.(m_gen) = g + 1;
		return;
	}
	if (p8_wslot >= 64)
	{
		float ch = floor(p8_rcount / 64);
		p8_wchunk = p8_rchunks[ch];
		if (!p8_wchunk) { p8_wchunk = new_pure(p8_rchunk); p8_rchunks[ch] = p8_wchunk; }
		p8_wslot = 0;
	}
	float sl = p8_wslot;
	p8_wslot += 1;
	p8_rcount += 1;
	p8_slotf(sl);
	p8_wchunk.(p8_gft) = x0 + x1 * 256 + col * 65536;
	p8_wchunk.(p8_gfn) = y + (y + 1) * 256;
	me.(m_gen) = g + 1;
	me.(m_key) = key;
	me.(m_ch) = p8_wchunk;
	mi.(m_gen) = sl;
}

#define P8_SCAN_PAIR_ID(k, x) \
	v = r.p8_s##k##t; if (v != v0) { if (v0 != bg) p8_emit_run(x0, x, y, v0); x0 = x; v0 = v; } \
	v = r.p8_s##k##n; if (v != v0) { if (v0 != bg) p8_emit_run(x0, (x) + 1, y, v0); x0 = (x) + 1; v0 = v; }

#define P8_SCAN_PAIR_PAL(k, x) \
	v = r.p8_s##k##t; if (v != v0) { if (v0 != bg_raw) { mc = p8_scan_pal[v0]; if (mc != bg) p8_emit_run(x0, x, y, mc); } x0 = x; v0 = v; } \
	v = r.p8_s##k##n; if (v != v0) { if (v0 != bg_raw) { mc = p8_scan_pal[v0]; if (mc != bg) p8_emit_run(x0, (x) + 1, y, mc); } x0 = (x) + 1; v0 = v; }

void p8_scan_row_id(float y, entity r, float bg)
{
	float x0 = 0, v0 = r.p8_s0t, v;
	v = r.p8_s0n; if (v != v0) { if (v0 != bg) p8_emit_run(x0, 1, y, v0); x0 = 1; v0 = v; }
	P8_SCAN_PAIR_ID(1, 2)   P8_SCAN_PAIR_ID(2, 4)   P8_SCAN_PAIR_ID(3, 6)   P8_SCAN_PAIR_ID(4, 8)
	P8_SCAN_PAIR_ID(5, 10)  P8_SCAN_PAIR_ID(6, 12)  P8_SCAN_PAIR_ID(7, 14)  P8_SCAN_PAIR_ID(8, 16)
	P8_SCAN_PAIR_ID(9, 18)  P8_SCAN_PAIR_ID(10, 20) P8_SCAN_PAIR_ID(11, 22) P8_SCAN_PAIR_ID(12, 24)
	P8_SCAN_PAIR_ID(13, 26) P8_SCAN_PAIR_ID(14, 28) P8_SCAN_PAIR_ID(15, 30) P8_SCAN_PAIR_ID(16, 32)
	P8_SCAN_PAIR_ID(17, 34) P8_SCAN_PAIR_ID(18, 36) P8_SCAN_PAIR_ID(19, 38) P8_SCAN_PAIR_ID(20, 40)
	P8_SCAN_PAIR_ID(21, 42) P8_SCAN_PAIR_ID(22, 44) P8_SCAN_PAIR_ID(23, 46) P8_SCAN_PAIR_ID(24, 48)
	P8_SCAN_PAIR_ID(25, 50) P8_SCAN_PAIR_ID(26, 52) P8_SCAN_PAIR_ID(27, 54) P8_SCAN_PAIR_ID(28, 56)
	P8_SCAN_PAIR_ID(29, 58) P8_SCAN_PAIR_ID(30, 60) P8_SCAN_PAIR_ID(31, 62) P8_SCAN_PAIR_ID(32, 64)
	P8_SCAN_PAIR_ID(33, 66) P8_SCAN_PAIR_ID(34, 68) P8_SCAN_PAIR_ID(35, 70) P8_SCAN_PAIR_ID(36, 72)
	P8_SCAN_PAIR_ID(37, 74) P8_SCAN_PAIR_ID(38, 76) P8_SCAN_PAIR_ID(39, 78) P8_SCAN_PAIR_ID(40, 80)
	P8_SCAN_PAIR_ID(41, 82) P8_SCAN_PAIR_ID(42, 84) P8_SCAN_PAIR_ID(43, 86) P8_SCAN_PAIR_ID(44, 88)
	P8_SCAN_PAIR_ID(45, 90) P8_SCAN_PAIR_ID(46, 92) P8_SCAN_PAIR_ID(47, 94) P8_SCAN_PAIR_ID(48, 96)
	P8_SCAN_PAIR_ID(49, 98) P8_SCAN_PAIR_ID(50, 100) P8_SCAN_PAIR_ID(51, 102) P8_SCAN_PAIR_ID(52, 104)
	P8_SCAN_PAIR_ID(53, 106) P8_SCAN_PAIR_ID(54, 108) P8_SCAN_PAIR_ID(55, 110) P8_SCAN_PAIR_ID(56, 112)
	P8_SCAN_PAIR_ID(57, 114) P8_SCAN_PAIR_ID(58, 116) P8_SCAN_PAIR_ID(59, 118) P8_SCAN_PAIR_ID(60, 120)
	P8_SCAN_PAIR_ID(61, 122) P8_SCAN_PAIR_ID(62, 124) P8_SCAN_PAIR_ID(63, 126)
	if (v0 != bg) p8_emit_run(x0, 128, y, v0);
}

void p8_scan_row_pal(float y, entity r, float bg, float bg_raw)
{
	float x0 = 0, v0 = r.p8_s0t, v, mc;
	v = r.p8_s0n; if (v != v0) { if (v0 != bg_raw) { mc = p8_scan_pal[v0]; if (mc != bg) p8_emit_run(x0, 1, y, mc); } x0 = 1; v0 = v; }
	P8_SCAN_PAIR_PAL(1, 2)   P8_SCAN_PAIR_PAL(2, 4)   P8_SCAN_PAIR_PAL(3, 6)   P8_SCAN_PAIR_PAL(4, 8)
	P8_SCAN_PAIR_PAL(5, 10)  P8_SCAN_PAIR_PAL(6, 12)  P8_SCAN_PAIR_PAL(7, 14)  P8_SCAN_PAIR_PAL(8, 16)
	P8_SCAN_PAIR_PAL(9, 18)  P8_SCAN_PAIR_PAL(10, 20) P8_SCAN_PAIR_PAL(11, 22) P8_SCAN_PAIR_PAL(12, 24)
	P8_SCAN_PAIR_PAL(13, 26) P8_SCAN_PAIR_PAL(14, 28) P8_SCAN_PAIR_PAL(15, 30) P8_SCAN_PAIR_PAL(16, 32)
	P8_SCAN_PAIR_PAL(17, 34) P8_SCAN_PAIR_PAL(18, 36) P8_SCAN_PAIR_PAL(19, 38) P8_SCAN_PAIR_PAL(20, 40)
	P8_SCAN_PAIR_PAL(21, 42) P8_SCAN_PAIR_PAL(22, 44) P8_SCAN_PAIR_PAL(23, 46) P8_SCAN_PAIR_PAL(24, 48)
	P8_SCAN_PAIR_PAL(25, 50) P8_SCAN_PAIR_PAL(26, 52) P8_SCAN_PAIR_PAL(27, 54) P8_SCAN_PAIR_PAL(28, 56)
	P8_SCAN_PAIR_PAL(29, 58) P8_SCAN_PAIR_PAL(30, 60) P8_SCAN_PAIR_PAL(31, 62) P8_SCAN_PAIR_PAL(32, 64)
	P8_SCAN_PAIR_PAL(33, 66) P8_SCAN_PAIR_PAL(34, 68) P8_SCAN_PAIR_PAL(35, 70) P8_SCAN_PAIR_PAL(36, 72)
	P8_SCAN_PAIR_PAL(37, 74) P8_SCAN_PAIR_PAL(38, 76) P8_SCAN_PAIR_PAL(39, 78) P8_SCAN_PAIR_PAL(40, 80)
	P8_SCAN_PAIR_PAL(41, 82) P8_SCAN_PAIR_PAL(42, 84) P8_SCAN_PAIR_PAL(43, 86) P8_SCAN_PAIR_PAL(44, 88)
	P8_SCAN_PAIR_PAL(45, 90) P8_SCAN_PAIR_PAL(46, 92) P8_SCAN_PAIR_PAL(47, 94) P8_SCAN_PAIR_PAL(48, 96)
	P8_SCAN_PAIR_PAL(49, 98) P8_SCAN_PAIR_PAL(50, 100) P8_SCAN_PAIR_PAL(51, 102) P8_SCAN_PAIR_PAL(52, 104)
	P8_SCAN_PAIR_PAL(53, 106) P8_SCAN_PAIR_PAL(54, 108) P8_SCAN_PAIR_PAL(55, 110) P8_SCAN_PAIR_PAL(56, 112)
	P8_SCAN_PAIR_PAL(57, 114) P8_SCAN_PAIR_PAL(58, 116) P8_SCAN_PAIR_PAL(59, 118) P8_SCAN_PAIR_PAL(60, 120)
	P8_SCAN_PAIR_PAL(61, 122) P8_SCAN_PAIR_PAL(62, 124) P8_SCAN_PAIR_PAL(63, 126)
	if (v0 != bg_raw) { mc = p8_scan_pal[v0]; if (mc != bg) p8_emit_run(x0, 128, y, mc); }
}

#undef P8_SCAN_PAIR_ID
#undef P8_SCAN_PAIR_PAL

float p8_display_color(float raw)
{
	return (raw & 15) + ((raw & 128) ? 16 : 0);
}

float p8_scanout_color(float x, float y)
{
	// Undo the display transform to find the source pixel and its raster line.
	float mode = p8_video_mode & 0x87;
	if (mode < 8)
	{
		if (mode & 1) x = ((mode & 4) ? min(x, 127 - x) : floor(x / 2));
		if (mode & 2) y = ((mode & 4) ? min(y, 127 - y) : floor(y / 2));
	}
	else
	{
		float sx = x;
		if (mode == 133) { x = y; y = 127 - sx; }
		else if (mode == 135) { x = 127 - y; y = sx; }
		else
		{
			if (mode == 129 || mode == 131 || mode == 134) x = 127 - x;
			if (mode == 130 || mode == 131 || mode == 134) y = 127 - y;
		}
	}
	float ink = p8_pxg(p8_rows[y], x);
	if (p8_raster_mode == 0x20 && mode == 1 && p8_pxg(p8_rows[y], x + 64))
		return p8_display_color(p8_rpal[ink]);
	if (p8_raster_mode == 0x10 || (p8_raster_mode & 0xf0) == 0x30)
	{
		float band = floor(y / 8);
		float alternate = (p8_raster_lines[band] & pow(2, y & 7)) != 0;
		if (p8_raster_mode == 0x10 && alternate) return p8_display_color(p8_rpal[ink]);
		if (p8_raster_mode == 0x30 + ink) return p8_display_color(p8_rpal[(band + alternate) & 15]);
	}
	return p8_scan_pal[ink];
}

void p8_scan_row_transformed(float y, float bg)
{
	float x0 = 0, ink = p8_scanout_color(0, y);
	for (float x = 1; x < 128; ++x)
	{
		float col = p8_scanout_color(x, y);
		if (col == ink) continue;
		if (ink != bg) p8_emit_run(x0, x, y, ink);
		x0 = x;
		ink = col;
	}
	if (ink != bg) p8_emit_run(x0, 128, y, ink);
}

// The LCD presents physical display zero. Register 0x5f55 can direct drawing
// to a different page while the previous picture remains on the device.
void p8_prepare_rects()
{
	// Never present an incomplete framebuffer mid-slice (e.g. after cls() in _update()
	// before _draw() completes); keep the previous finished frame's quads until done or flip().
	if (p8_slicing) return;
	float y, k, spal_id = 1;
	for (k = 0; k < 16; ++k)
	{
		float sv = p8_display_color(p8_spal[k]);
		if (sv != k) spal_id = 0;
		if (p8_scan_pal[k] != sv) p8_scr_dirty = 1;
		p8_scan_pal[k] = sv;
	}
	if (!p8_scr_dirty) return;
	p8_scr_dirty = 0;
	for (y = 0; y < 128; ++y) p8_dirty[y] = 0;
	float transformed = p8_video_mode || p8_raster_mode;

	// Fast 128-point sample across 16 rows to pick dominant background color
	for (k = 0; k < 32; ++k) p8_bg_cnt[k] = 0;
	for (y = 0; y < 128; y += 8)
	{
		if (transformed)
		{
			for (float x = 0; x < 128; x += 16) p8_bg_cnt[p8_scanout_color(x, y)] += 1;
			continue;
		}
		entity rs = p8_rows[y];
		if (spal_id)
		{
			p8_bg_cnt[rs.p8_s0t] += 1;  p8_bg_cnt[rs.p8_s8t] += 1;  p8_bg_cnt[rs.p8_s16t] += 1; p8_bg_cnt[rs.p8_s24t] += 1;
			p8_bg_cnt[rs.p8_s32t] += 1; p8_bg_cnt[rs.p8_s40t] += 1; p8_bg_cnt[rs.p8_s48t] += 1; p8_bg_cnt[rs.p8_s56t] += 1;
		}
		else
		{
			p8_bg_cnt[p8_scan_pal[rs.p8_s0t]] += 1;  p8_bg_cnt[p8_scan_pal[rs.p8_s8t]] += 1;
			p8_bg_cnt[p8_scan_pal[rs.p8_s16t]] += 1; p8_bg_cnt[p8_scan_pal[rs.p8_s24t]] += 1;
			p8_bg_cnt[p8_scan_pal[rs.p8_s32t]] += 1; p8_bg_cnt[p8_scan_pal[rs.p8_s40t]] += 1;
			p8_bg_cnt[p8_scan_pal[rs.p8_s48t]] += 1; p8_bg_cnt[p8_scan_pal[rs.p8_s56t]] += 1;
		}
	}
	float best_c = 0, best_n = -1;
	for (k = 0; k < 32; ++k) if (p8_bg_cnt[k] > best_n) { best_n = p8_bg_cnt[k]; best_c = k; }
	p8_rbg = best_c;

	p8_rcount = 0;
	p8_wslot = 64;
	p8_wchunk = NULL;
	p8_merge_epoch += 130;
	if (p8_merge_epoch > 8000000)
	{
		p8_merge_epoch = 130;
		p8_row_fill_all(p8_m_even, 0);
		p8_row_fill_all(p8_m_odd, 0);
	}
	if (transformed)
		for (y = 0; y < 128; ++y) p8_scan_row_transformed(y, best_c);
	else if (spal_id)
		for (y = 0; y < 128; ++y) p8_scan_row_id(y, p8_rows[y], best_c);
	else
	{
		float bg_raw = -1;
		for (k = 0; k < 16; ++k) if (p8_scan_pal[k] == best_c) { bg_raw = k; break; }
		for (y = 0; y < 128; ++y) p8_scan_row_pal(y, p8_rows[y], best_c, bg_raw);
	}
}

#define P8_DRAW_SLOT(k) \
	if ((k) >= cnt) return; \
	px = ch.p8_s##k##t; py = ch.p8_s##k##n; \
	x0 = px & 255; x1 = floor(px / 256) & 255; ci = floor(px / 65536); \
	y0 = py & 255; y1 = floor(py / 256); \
	col = P8_RGB[ci]; \
	ry0 = base + dy * y0; ry1 = base + dy * y1; \
	dx0 = dx * x0; dx1 = dx * x1; \
	R_BeginPolygon("", DRAWFLAG_NORMAL, false); \
	R_PolygonVertex(ry0 + dx0, '0 0 0', col, 1); \
	R_PolygonVertex(ry0 + dx1, '0 0 0', col, 1); \
	R_PolygonVertex(ry1 + dx1, '0 0 0', col, 1); \
	R_PolygonVertex(ry1 + dx0, '0 0 0', col, 1); \
	R_EndPolygon();

void p8_draw_rchunk(entity ch, float cnt, vector base, vector dx, vector dy)
{
	float px, py, x0, x1, y0, y1, ci;
	vector col, ry0, ry1, dx0, dx1;
	P8_DRAW_SLOT(0)  P8_DRAW_SLOT(1)  P8_DRAW_SLOT(2)  P8_DRAW_SLOT(3)
	P8_DRAW_SLOT(4)  P8_DRAW_SLOT(5)  P8_DRAW_SLOT(6)  P8_DRAW_SLOT(7)
	P8_DRAW_SLOT(8)  P8_DRAW_SLOT(9)  P8_DRAW_SLOT(10) P8_DRAW_SLOT(11)
	P8_DRAW_SLOT(12) P8_DRAW_SLOT(13) P8_DRAW_SLOT(14) P8_DRAW_SLOT(15)
	P8_DRAW_SLOT(16) P8_DRAW_SLOT(17) P8_DRAW_SLOT(18) P8_DRAW_SLOT(19)
	P8_DRAW_SLOT(20) P8_DRAW_SLOT(21) P8_DRAW_SLOT(22) P8_DRAW_SLOT(23)
	P8_DRAW_SLOT(24) P8_DRAW_SLOT(25) P8_DRAW_SLOT(26) P8_DRAW_SLOT(27)
	P8_DRAW_SLOT(28) P8_DRAW_SLOT(29) P8_DRAW_SLOT(30) P8_DRAW_SLOT(31)
	P8_DRAW_SLOT(32) P8_DRAW_SLOT(33) P8_DRAW_SLOT(34) P8_DRAW_SLOT(35)
	P8_DRAW_SLOT(36) P8_DRAW_SLOT(37) P8_DRAW_SLOT(38) P8_DRAW_SLOT(39)
	P8_DRAW_SLOT(40) P8_DRAW_SLOT(41) P8_DRAW_SLOT(42) P8_DRAW_SLOT(43)
	P8_DRAW_SLOT(44) P8_DRAW_SLOT(45) P8_DRAW_SLOT(46) P8_DRAW_SLOT(47)
	P8_DRAW_SLOT(48) P8_DRAW_SLOT(49) P8_DRAW_SLOT(50) P8_DRAW_SLOT(51)
	P8_DRAW_SLOT(52) P8_DRAW_SLOT(53) P8_DRAW_SLOT(54) P8_DRAW_SLOT(55)
	P8_DRAW_SLOT(56) P8_DRAW_SLOT(57) P8_DRAW_SLOT(58) P8_DRAW_SLOT(59)
	P8_DRAW_SLOT(60) P8_DRAW_SLOT(61) P8_DRAW_SLOT(62) P8_DRAW_SLOT(63)
}
#undef P8_DRAW_SLOT

void p8_draw_rects_3d(vector tl, vector dx, vector dy, vector out)
{
	// Solid backing quad in dominant background color seals all seams
	vector bgcol = P8_RGB[p8_rbg];
	vector dx128 = dx * 128, dy128 = dy * 128;
	R_BeginPolygon("", DRAWFLAG_NORMAL, false);
	R_PolygonVertex(tl,                 '0 0 0', bgcol, 1);
	R_PolygonVertex(tl + dx128,         '0 0 0', bgcol, 1);
	R_PolygonVertex(tl + dx128 + dy128, '0 0 0', bgcol, 1);
	R_PolygonVertex(tl + dy128,         '0 0 0', bgcol, 1);
	R_EndPolygon();

	vector base = tl + out;
	float rem = p8_rcount;
	for (float c = 0; rem > 0; ++c)
	{
		float take = min(64, rem);
		p8_draw_rchunk(p8_rchunks[c], take, base, dx, dy);
		rem -= take;
	}
}
float p8_get_target_fps()
{
	if (!p8_G || p8_started == 0) return 30;
	if (p8_co_stack) return p8_target_fps;
	p8_rawget(p8_G, P8_STR, 0, p8_name_update60);
	return ((p8_t != P8_NIL) ? 60 : 30);
}
void p8_init_tables()
{
	float k;
	float magnitude = 0;
	for (k = 0; k < 4096; ++k)
	{
		float block = floor(k / 128);
		if (!(k & 127)) p8_sine_rows[block] = new_pure(p8_sine_row);
		p8_pxs(p8_sine_rows[block], k & 127, magnitude / 65536);
		magnitude += str2chr(P8_SINE_DELTAS, k) - 65;
	}
	for (k = 0; k < 256; ++k) p8_sbuf_enc[k] = strzone(strcat(chr2str(48 + floor(k / 16)), chr2str(48 + (k & 15))));
	for (k = 0; k < 1280; ++k) p8_font[k] = p8_digit(str2chr(P8_FONT, k * 2)) * 16 + p8_digit(str2chr(P8_FONT, k * 2 + 1));
	for (k = 0; k < 128; ++k) { p8_rows[k] = new_pure(p8_row); p8_gfx[k] = new_pure(p8_row); p8_ext_rows[k] = new_pure(p8_row); }
	// Row descriptors also form a linked list of the 128 pixel fields.
	for (k = 0; k < 128; ++k)
	{
		p8_slotf((k / 2) & 63);
		p8_rows[k].p8_ft = ((k & 1) ? p8_gfn : p8_gft);
	}
	for (k = 0; k < 127; ++k) { p8_rows[k].p8_nx = p8_rows[k + 1]; p8_rows[k + 1].p8_apv = p8_rows[k]; p8_gfx[k].p8_nx = p8_gfx[k + 1]; p8_gfx[k + 1].p8_apv = p8_gfx[k]; }
	for (k = 0; k < 32; ++k) p8_maprow[k] = new_pure(p8_row);
	for (k = 0; k < 31; ++k) { p8_maprow[k].p8_nx = p8_maprow[k + 1]; p8_maprow[k + 1].p8_apv = p8_maprow[k]; }
	for (k = 0; k < 54; ++k) p8_user_rows[k] = new_pure(p8_row);
	p8_m_even = new_pure(p8_row); p8_m_odd = new_pure(p8_row);
	p8_mid_even = new_pure(p8_row); p8_mid_odd = new_pure(p8_row);
	p8_oom_ent = new_pure(p8_obj);
	// Standard 16 PICO-8 colors + 16 extended secret palette colors (128..143 mapped to 16..31)
	string pal = "000000 1d2b53 7e2553 008751 ab5236 5f574f c2c3c7 fff1e8 ff004d ffa300 ffec27 00e436 29adff 83769c ff77a8 ffccaa "
	             "291814 111d35 422136 125359 742f29 49333b a28879 f3ef7d be1250 ff6c24 a8e72e 00b543 065ab5 754665 ff6e59 ff9d81";
	for (k = 0; k < 32; ++k)
	{
		float c = k * 7;
		P8_RGB[k] = vec3(p8_digit(str2chr(pal, c)) * 16 + p8_digit(str2chr(pal, c + 1)), p8_digit(str2chr(pal, c + 2)) * 16 + p8_digit(str2chr(pal, c + 3)), p8_digit(str2chr(pal, c + 4)) * 16 + p8_digit(str2chr(pal, c + 5))) / 255;
	}
	p8_names_n = p8_const("n"); p8_names_index = p8_const("__index"); p8_names_newindex = p8_const("__newindex"); p8_names_call = p8_const("__call");
	p8_names_len = p8_const("__len"); p8_names_unm = p8_const("__unm"); p8_names_concat = p8_const("__concat"); p8_names_eq = p8_const("__eq");
	p8_names_lt = p8_const("__lt"); p8_names_le = p8_const("__le"); p8_names_tostring = p8_const("__tostring");
	p8_names_pairs = p8_const("__pairs"); p8_names_ipairs = p8_const("__ipairs"); p8_names_metatable = p8_const("__metatable");
	string bn = "__add __sub __mul __div __idiv __mod __pow __concat __eq __eq __lt __le __lt __le";
	tokenize_console(bn); for (k = 0; k < 14; ++k) p8_binnames[k + 1] = p8_const(argv(k));
	p8_binnames[18] = p8_const("__shl"); p8_binnames[19] = p8_const("__shr"); p8_binnames[20] = p8_const("__lshr");
	p8_binnames[21] = p8_const("__rotl"); p8_binnames[22] = p8_const("__rotr");
	p8_name_update60 = p8_const("_update60"); p8_name_update = p8_const("_update"); p8_name_draw = p8_const("_draw"); p8_name_init = p8_const("_init");
	p8_typestr[P8_NIL] = p8_const("nil"); p8_typestr[P8_BOOL] = p8_const("boolean"); p8_typestr[P8_NUM] = p8_const("number");
	p8_typestr[P8_STR] = p8_const("string"); p8_typestr[P8_TAB] = p8_const("table"); p8_typestr[P8_FUN] = p8_const("function");
	p8_typestr[P8_THR] = p8_const("thread");
	p8_audio_init();
}
void p8_ensure_ready()
{
	if (!p8_ready)
	{
		p8_ready = 1;
		p8_init_tables();
	}
}

// ---- the bench: n frames as fast as can be, with the buttons given; the same line as pico-8.mjs bench
float p8_bench_n, p8_bench_secs, p8_bench_frames, p8_bench_transfers;
// Every 30 bench frames, report the Lua time of just that window so steady
// gameplay cost can be told apart from loading and decompression spikes.
float p8_bench_win_secs, p8_bench_win_max, p8_bench_frame_secs;
string p8_bench_keys;
float p8_bench_key(float f)
{
	float n = tokenize_console(p8_bench_keys); if (n < 1) return 0;
	string h = argv(min(f, n - 1)); float v = 0;
	for (float k = 0; k < strlen(h); ++k) { float d = p8_digit(str2chr(h, k)); if (d < 0) break; v = v * 16 + d; }
	return v;
}
void p8_bench_end()
{
	float sum = 0, x, y;
	for (y = 0; y < 128; ++y)
	{
		entity row = p8_screen_row(y);
		for (x = 0; x < 128; ++x)
		{
			float ink = (row ? p8_pxg(row, x) : p8_video_get(p8_scr_page, x, y));
			sum = sum * 31 + ink;
			sum -= 65521 * floor(sum / 65521);
		}
	}
	string tail = ((p8_haserr) ? strcat(" error ", p8_errline) : "");
	LOG_INFOF("p8 bench %d: frame %d screen %d out %d %d%s", p8_bench_n, p8_bench_frames, sum, p8_outn, p8_outh, tail);
	LOG_INFOF("p8: %.2f s of Lua, %.2f ms a frame (edicts %d, live %d)", p8_bench_secs, p8_bench_secs * 1000 / max(1, p8_bench_frames), p8_edicts_spawned, p8_gcount);
	p8_benching = 0;
	// Scripted test runs can chain their next step (screen dump, quit) off the end of a bench.
	string done_cmd = cvar_string("_p8_bench_done");
	if (done_cmd != "") localcmd(strcat("\n", done_cmd, "\n"));
}
void p8_bench_start(float n, string keys)
{
	p8_ensure_ready();
	p8_bench_n = max(1, n);
	strcpy(p8_bench_keys, ((keys == "") ? "0" : keys));
	if (!p8_loaded && !p8_loading) { LOG_INFO("p8: no cart loaded yet"); return; }
	p8_rom_clear_bench();
	strcpy(p8_clipboard, "");
	p8_keep_ram = false;
	p8_benching = 1;
	if (p8_loaded) p8_newmachine();
	strcpy(p8_bench_did, "");
	p8_bench_secs = 0;
	p8_bench_frames = 0;
	p8_bench_transfers = 0;
	p8_bench_win_secs = 0;
	p8_bench_win_max = 0;
	p8_bench_frame_secs = 0;
}
void p8_bench_step()
{
	if (!p8_benching || !p8_loaded) return;
	if (p8_gc_pending) { p8_gc(); return; }
	float t0 = gettime(GETTIME_HIRES);
	if (p8_bench_frames < p8_bench_n && !p8_haserr && !p8_stopped)
	{
		float oldframe = p8_frameno;
		float bk = p8_bench_key(p8_bench_frames);
		p8_step(bk & 255, floor(bk / 256) & 63);
		float advanced = p8_cart_request ? 0 : p8_frameno - oldframe;
		p8_bench_frames += advanced;
		if (advanced) p8_bench_transfers = 0;
		if (advanced)
			p8_audio_tick(1 / p8_target_fps, false);
		float dt_b = gettime(GETTIME_HIRES) - t0;
		p8_bench_secs += dt_b;
		p8_bench_frame_secs += dt_b;
		if (advanced)
		{
			p8_bench_win_secs += p8_bench_frame_secs;
			p8_bench_win_max = max(p8_bench_win_max, p8_bench_frame_secs);
			p8_bench_frame_secs = 0;
			if (p8_bench_frames % 30 == 0)
			{
				LOG_INFOF("p8 bench window %d: %.2f ms a frame, worst %.2f ms (%s)", p8_bench_frames, p8_bench_win_secs * 1000 / 30, p8_bench_win_max * 1000, p8_cart);
				p8_bench_win_secs = 0;
				p8_bench_win_max = 0;
			}
		}
		if (p8_apply_cart_request())
		{
			if (++p8_bench_transfers > 32)
			{
				LOG_INFO("p8: benchmark stopped after repeated cartridge transfers without a frame");
				p8_benching = 0;
			}
			return;
		}
	}
	if (p8_bench_frames >= p8_bench_n || p8_haserr || p8_stopped)
		p8_bench_end();
}
// Decode the very same rectangles used by the 3D LCD, including its backing
// colour. This diagnostic also exercises palette mapping and vertical merges.
void p8_print_screen(bool lcd, bool front)
{
	if (!p8_loaded) { LOG_INFO("p8: no cart loaded yet"); return; }
	entity display[128];
	if (lcd)
	{
		p8_prepare_rects();
		for (float y = 0; y < 128; ++y)
		{
			display[y] = new_pure(p8_lcd_probe);
			p8_row_fill_all(display[y], p8_rbg);
		}
		for (float i = 0; i < p8_rcount; ++i)
		{
			entity chunk = p8_rchunks[floor(i / 64)];
			p8_slotf(i & 63);
			float px = chunk.(p8_gft), py = chunk.(p8_gfn);
			float x0 = px & 255, x1 = floor(px / 256) & 255;
			for (float y = py & 255; y < floor(py / 256); ++y)
				p8_row_fill_span(display[y], x0, x1 - 1, floor(px / 65536));
		}
		LOG_INFOF("p8 lcd: %d rectangles plus background", p8_rcount);
	}
	for (float y = 0; y < 128; ++y)
	{
		string t = "";
		for (float x = 0; x < 128; ++x)
		{
			float ink = lcd ? p8_pxg(display[y], x) : (front ? p8_pxg(p8_rows[y], x) : p8_video_get(p8_scr_page, x, y));
			t = strcat(t, substring("0123456789abcdefghijklmnopqrstuv", ink, 1));
		}
		LOG_INFOF("%s %s", (lcd ? "p8lcd|" : (front ? "p8front|" : "p8|")), t);
		if (lcd) remove(display[y]);
	}
}
#endif
