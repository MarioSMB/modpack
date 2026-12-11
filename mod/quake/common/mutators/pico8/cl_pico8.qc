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
//   - Numbers are PICO-8's 16.16 fixed point as far as a float holds them (p8_fix): wrapped to [-32768, 32768) and
//     cut to a multiple of 1/65536.
//   - Garbage: tables, strings, closures and cells made while a cart runs are on one list; between frames (when no
//     Lua code is running, so the globals are all there is) what the globals do not reach is removed.
//   - A Lua error stops the cart and shows its message; p8_flow carries break, return, goto and errors out of the
//     tree. A frame that runs more than 4 million nodes stops with an error, as a frame that never ends would.
#include "pico8.qh"
#ifdef CSQC

const float P8_NIL = 0, P8_BOOL = 1, P8_NUM = 2, P8_STR = 3, P8_TAB = 4, P8_FUN = 5, P8_BUI = 6, P8_CELL = 7;
const float P8_STEP_LIMIT = 4000000;
const string P8_FONT = "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000007070707070007070700000705070000050205000005000500000505050004060706040103070301070101010000040404070507020702000002000000000001020000000303050500000002050200000000000000020202000205050000000507050705070306070205040201050303060507020100000002010101020204040402050207020500020702000000000201000007000000000000020402020201070505050703020202070704070107070406040705050704040701070407010107050707040404040705070507070507040400020002000002000201040201020400070007000102040201070406000202050501060006050705000303050700060101060003050503000703010600070301010006010507000505070500070202070007020203000503050500010101060007070505000305050500060505030006050701000205030600030503050006010403000702020200050505060005050702000505070700050202050005070403000704010703010101030102020204060404040602050000000000000007020400000007050705050705030507060101010603050505070701030107070103010106010105070505070505070202020707020202030505030505010101010707070505050305050505060505050307050701010205050306070503050506010704030702020202050505050605050507020505050707050502050505050704070704020107060203020602020202020302060203000407010000020502007f7f7f7f7f552a552a55417f5d5d3e3e6363773e1144114411043c1c1e101c2e3e3e1c363e3e1c081c3677361c1c1c3e1c141c3e7f2a3a3e6763673e7f5d7f417f3808080e0e3e636b633e081c3e1c0800005500003e7363733e081c7f3e223e1c081c3e3e7763633e000552200000112a44003e6b776b3e7f007f007f55555555550e041e2d2611212125020c1e20201c081e08241a4e043e4526225f12120a1e083c1106100c020c10227a2222121e2000023c083c10020c020202221c083e080c08123f12021c3c107e043802073202320f020e101c3e404020183e10080810083804023c32071278187a42020a72093e4b6d661a272273323c4a494946123a123a1a236222221c0c00082a4d000c1221407d79113d5d3e3c081e2e06247e2610244e04463c0a3c5a46301e041e4438143e2408083a56523008041c041e0608023e201c22222620183e1824723004362c26643e182442301a272223120e641c28780402062b1900000e1008000a1f120400040f150d00040c060e3e2014040230080e0808083e2220183e0808083e107e181412043e242232083e083e083c24221008047c1210083e2020203e247e242010062026100c3e20101826043e240438222420100c3e222d300c1c083e08042a2a20100c1c003e080404041c2404083e080804001c00003e3e2028102c083e305e08202020100e1024244442021e02021c3e2020100c0c12214000083e082a2a3e201408103c003e001e080424427e40281068061e041e043c043e2404041c1010103e1e101e101e3e003e201824242420101414145432020222120e3e2222223e3e2220100c3e203c2018062020100e001510080600041e140400000c081e001c18101c08046310080810630408";

// the node ops (pico-8.js OP)
const float O_NIL = 1, O_TRUE = 2, O_FALSE = 3, O_NUM = 4, O_STR = 5, O_VARARG = 6, O_LOCAL = 7, O_UPVAL = 8, O_GLOBAL = 9;
const float O_INDEX = 10, O_CALL = 11, O_METHOD = 12, O_FUNC = 13, O_TABLE = 14, O_ITEM = 15, O_KEYITEM = 16, O_PAREN = 17;
const float O_AND = 18, O_OR = 19, O_BIN = 20, O_UN = 21;
const float O_LOCALS = 30, O_ASSIGN = 31, O_CALLST = 32, O_DO = 33, O_WHILE = 34, O_REPEAT = 35, O_IF = 36, O_NUMFOR = 37;
const float O_GENFOR = 38, O_RETURN = 39, O_BREAK = 40, O_OPSET = 41, O_GOTO = 42, O_LABEL = 43;
const float O_SLOT = 50, O_PROTO = 51, O_UPV = 52;

// ---- entities' fields
.float p8_kind;                       // what an entity of the machine is: 1 node, 2 string, 3 table, 4 closure, 5 cell, 6 entry, 7 frame, 8 state
.float p8_op, p8_num, p8_x;           // a node
.entity p8_a, p8_b, p8_c, p8_d, p8_nx, p8_k, p8_sl;   // its nodes; p8_k a string constant it names; p8_sl a for's slot
.float p8_multi;                      // a node whose values all count when it ends a list (a call, ...)
..float p8_ft, p8_fn;                 // a local's, or an upvalue's, slot fields
..entity p8_fe;
..float p8_pt, p8_pn;                 // the fields of a node's place in its list
..entity p8_pe;
.string p8_str;                       // a string
.float p8_hash;                       // its hash, -1 before it is needed
.float p8_id, p8_len;                 // a table's or closure's number (for hashing), a table's length
.entity p8_first, p8_last, p8_meta;   // a table's entries in order, its metatable
.float p8_tomb;                       // a table with entries set to nil, on the list p8_tombs
.entity p8_tnx;
.entity p8_tab;                       // an entry: its table, key, value (p8_vt, p8_vn, p8_ve, which a cell has too)
.float p8_kt, p8_kn, p8_vt, p8_vn;
.entity p8_ke, p8_ve;
.entity p8_hnx, p8_lnx, p8_lpv;       // its next in the hash chain, the table's next and previous
.entity p8_proto;                     // a closure's function
.entity p8_cl, p8_va;                 // a frame's closure and its extra arguments (a frame of them)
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
float p8_rc;                          // a call's number of values; past one they are in p8_rf, from slot 0
entity p8_rf;
float p8_flow;                        // 0 on, 1 break, 2 return, 3 goto (p8_golab), 4 error
entity p8_golab;
string p8_errmsg;
float p8_steps, p8_depth;
entity p8_G;                          // the globals' table
entity p8_freeframes;
entity p8_gall;                       // everything made while running, for the garbage collector
float p8_galloc, p8_gcount, p8_idc, p8_gc_pending;
entity p8_tombs;
entity p8_hb[1024];
entity p8_rows[128];                  // the screen: a row an entity, a pixel a float
entity p8_gfx[128];                   // the sprite sheet
entity p8_maprow[32];                 // the map's upper half (the lower half is the sprite sheet's lower half)
float p8_gff[256];
float p8_dirty[128];
// drawing state
float p8_dpal[16];
float p8_spal[16];
float p8_palt[16];
float p8_dmem[64];
string p8_cartdata_id;
float p8_camx, p8_camy, p8_clx0, p8_cly0, p8_clx1, p8_cly1, p8_pen, p8_curx, p8_cury, p8_seed;
float p8_fillp_mask, p8_fillp_trans, p8_line_valid, p8_line_x, p8_line_y;
float p8_gfx_page, p8_scr_page;
float p8_target_fps;
float p8_buttons, p8_held0, p8_held1, p8_held2, p8_held3, p8_held4, p8_held5;
float p8_outn, p8_outh;               // printh and error lines: how many, a sum of their characters
float p8_started;
entity p8_main;                       // the top level's function
float p8_strings_buf = -1, p8_nodes_buf = -1;   // while loading: string constants' entities, nodes' entities, by index

// The machine's entities are never handed back to the engine: one freed is kept here (p8_spare, through p8_free)
// and taken again. The client has 32768 entities in all, and the engine reuses one only a second after it was freed,
// so a cart that makes a few thousand tables a second would use them all up
entity p8_spare;
entity p8_oom_ent;
float p8_edicts_spawned;
float p8_max_edict;
entity p8_scache[1024];
void p8_err(string msg) { if (p8_flow == 4) return; p8_flow = 4; strcpy(p8_errmsg, msg); }
entity p8_new()
{
	entity e = p8_spare;
	if (e) { p8_spare = e.p8_free; e.p8_free = NULL; return e; }
	if (p8_max_edict >= 32200) { p8_err("out of memory (edict limit)"); return p8_oom_ent; }
	p8_edicts_spawned += 1;
	e = new_pure(p8_obj);
	float id = etof(e);
	if (id > p8_max_edict) p8_max_edict = id;
	return e;
}
void p8_give(entity e) { if (!e || e == p8_oom_ent) return; e.p8_kind = 0; e.p8_free = p8_spare; p8_spare = e; }
entity p8_alloc(float kind)
{
	entity e = p8_new();
	if (e == p8_oom_ent) { e.p8_kind = kind; return e; }
	e.p8_kind = kind; e.p8_gnx = p8_gall; p8_gall = e; p8_galloc += 1; p8_gcount += 1; return e;
}

// ---- numbers (exact 16.16 hi/lo split so 32-bit float never loses fractional bits at |x| >= 256)
float p8_fix(float x)
{
	if (!(x >= -32768 && x < 32768)) { if (x != x) return 0; x = x - 65536 * floor((x + 32768) / 65536); }
	return floor(x * 65536) / 65536;
}
float p8_hi, p8_lo;
void p8_tohilo(float x)
{
	x = p8_fix(x);
	float h = floor(x);
	p8_lo = floor((x - h) * 65536) & 65535;
	if (h < 0) h += 65536;
	p8_hi = floor(h) & 65535;
}
float p8_fromhilo(float h, float l)
{
	h = floor(h) & 65535; l = floor(l) & 65535;
	if (h >= 32768) h -= 65536;
	return p8_fix(h + l / 65536);
}
float p8_shl(float a, float n);
float p8_shr(float a, float n)
{
	n = floor(n); if (n < 0) return p8_shl(a, -n); if (n >= 32) n = 31;
	p8_tohilo(a); float h = p8_hi, l = p8_lo;
	float sign = (h >= 32768);
	if (n == 0) return p8_fromhilo(h, l);
	if (n >= 16)
	{
		float s = n - 16, d = pow(2, s);
		float sh = ((sign) ? h - 65536 : h);
		float nl = floor(sh / d) & 65535;
		float nh = ((sign) ? 65535 : 0);
		return p8_fromhilo(nh, nl);
	}
	float d = pow(2, n), inv = pow(2, 16 - n);
	float sh = ((sign) ? h - 65536 : h);
	float nh = floor(sh / d) & 65535;
	float nl = (floor(l / d) | ((h * inv) & 65535)) & 65535;
	return p8_fromhilo(nh, nl);
}
float p8_shl(float a, float n)
{
	n = floor(n); if (n < 0) return p8_shr(a, -n); if (n >= 32) return 0;
	p8_tohilo(a); float h = p8_hi, l = p8_lo;
	if (n == 0) return p8_fromhilo(h, l);
	if (n >= 16)
	{
		float nh = (l * pow(2, n - 16)) & 65535;
		return p8_fromhilo(nh, 0);
	}
	float m = pow(2, n), d = pow(2, 16 - n);
	float nh = (((h * m) & 65535) | floor(l / d)) & 65535;
	float nl = (l * m) & 65535;
	return p8_fromhilo(nh, nl);
}
float p8_lshr(float a, float n)
{
	n = floor(n); if (n < 0) return p8_shl(a, -n); if (n >= 32) return 0;
	p8_tohilo(a); float h = p8_hi, l = p8_lo;
	if (n == 0) return p8_fromhilo(h, l);
	if (n >= 16) return p8_fromhilo(0, floor(h / pow(2, n - 16)) & 65535);
	float d = pow(2, n), inv = pow(2, 16 - n);
	float nh = floor(h / d) & 65535;
	float nl = (floor(l / d) | ((h * inv) & 65535)) & 65535;
	return p8_fromhilo(nh, nl);
}
float p8_rotl(float a, float n)
{
	n = floor(n) & 31;
	if (n == 0) return p8_fix(a);
	float left = p8_shl(a, n), right = p8_lshr(a, 32 - n);
	p8_tohilo(left); float lh = p8_hi, ll = p8_lo;
	p8_tohilo(right);
	return p8_fromhilo(lh | p8_hi, ll | p8_lo);
}
float p8_band(float a, float b) { p8_tohilo(a); float ah = p8_hi, al = p8_lo; p8_tohilo(b); return p8_fromhilo(ah & p8_hi, al & p8_lo); }
float p8_bor(float a, float b) { p8_tohilo(a); float ah = p8_hi, al = p8_lo; p8_tohilo(b); return p8_fromhilo(ah | p8_hi, al | p8_lo); }
float p8_bxor(float a, float b) { p8_tohilo(a); float ah = p8_hi, al = p8_lo; p8_tohilo(b); return p8_fromhilo((ah | p8_hi) - (ah & p8_hi), (al | p8_lo) - (al & p8_lo)); }
float p8_bnot(float a) { p8_tohilo(a); return p8_fromhilo(65535 - p8_hi, 65535 - p8_lo); }
float p8_div(float a, float b) { if (b == 0) return ((a < 0) ? -32767 : 32767); return p8_fix(a / b); }
float p8_idiv(float a, float b) { if (b == 0) return ((a < 0) ? -32767 : 32767); return p8_fix(floor(a / b)); }
float p8_mod(float a, float b) { if (b == 0) return 0; float q = floor(a / b); return p8_fix(a - q * b); }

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
		if (ce && ce.p8_kind == 2 && ce.p8_str == s) return ce;
		entity e = p8_alloc(2); e.p8_str = strzone(s); e.p8_hash = -1;
		if (e != p8_oom_ent) p8_scache[b] = e;
		return e;
	}
	entity e = p8_alloc(2); e.p8_str = strzone(s); e.p8_hash = -1; return e;
}
float p8_strhash(entity e)
{
	if (e.p8_hash >= 0) return e.p8_hash;
	float h = 0, n = strlen(e.p8_str);
	for (float k = 0; k < n; ++k) h = (h * 31 + str2chr(e.p8_str, k)) - 65521 * floor((h * 31 + str2chr(e.p8_str, k)) / 65521);
	e.p8_hash = h; return h;
}
string p8_tostr(float t, float n, entity e)
{
	if (t == P8_NIL) return "[nil]";
	if (t == P8_BOOL) return ((n) ? "true" : "false");
	if (t == P8_NUM) return p8_numtext(n);
	if (t == P8_STR) return e.p8_str;
	if (t == P8_TAB) return "[table]";
	return "[function]";
}
void p8_retstr(string s) { p8_t = P8_STR; p8_n = 0; p8_e = p8_newstr(s); }
float p8_digit(float c) { if (c >= 48 && c <= 57) return c - 48; if (c >= 97 && c <= 102) return c - 87; if (c >= 65 && c <= 70) return c - 55; return -1; }
// a string as a number, or nil (p8_t): decimal, 0x hex and 0b binary with fractions (pico-8.mjs tonum)
void p8_tonum(string s)
{
	float n = strlen(s);
	// Fast path for 2-digit hex strings ("0x??") used heavily by compressed PICO-8 level loaders
	if (n == 4 && str2chr(s, 0) == 48 && str2chr(s, 1) == 120)
	{
		float d0 = p8_digit(str2chr(s, 2)), d1 = p8_digit(str2chr(s, 3));
		if (d0 >= 0 && d1 >= 0) { p8_t = P8_NUM; p8_n = d0 * 16 + d1; p8_e = NULL; return; }
	}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
	float i = 0, neg = 0, base = 10, v = 0, any = 0, c, d, sc;
	while (i < n && str2chr(s, i) <= 32) ++i;
	while (n > i && str2chr(s, n - 1) <= 32) --n;
	if (i < n && str2chr(s, i) == 45) { neg = 1; ++i; }
	if (i + 1 < n && str2chr(s, i) == 48 && (str2chr(s, i + 1) == 120 || str2chr(s, i + 1) == 88)) { base = 16; i += 2; }
	else if (i + 1 < n && str2chr(s, i) == 48 && (str2chr(s, i + 1) == 98 || str2chr(s, i + 1) == 66)) { base = 2; i += 2; }
	for (; i < n; ++i) { c = str2chr(s, i); d = p8_digit(c); if (c == 46 || d < 0 || d >= base) break; v = v * base + d; any = 1; }
	if (i < n && str2chr(s, i) == 46)
	{
		++i; sc = 1;
		if (base == 10) { string fs = substring(s, i, n - i); for (; i < n; ++i) { d = p8_digit(str2chr(s, i)); if (d < 0 || d > 9) break; any = 1; } if (i < n) return; if (fs != "") v = stof(strcat(ftos(v), ".", fs)); }
		else for (; i < n; ++i) { d = p8_digit(str2chr(s, i)); if (d < 0 || d >= base) return; sc = sc / base; v = v + d * sc; any = 1; }
	}
	if (i < n || !any) return;
	if (neg) v = -v;
	p8_t = P8_NUM; p8_n = p8_fix(v);
}

// ---- tables (O(1) 32-slot direct integer array 0..31 in s32..s63 + 16 inline pairs in s0..s15/s16..s31 (0..3 unrolled) + overflow hash chain)
entity p8_newtable() { entity t = p8_alloc(3); p8_idc += 1; t.p8_id = p8_idc; t.p8_first = t.p8_last = t.p8_meta = t.p8_tnx = NULL; t.p8_len = 0; t.p8_tomb = 0; t.p8_i0 = 0; t.p8_i1 = 0; return t; }
float p8_khash(float kt, float kn, entity ke)
{
	if (kt == P8_NUM) { float fl = floor(kn); return fl * 31 + floor((kn - fl) * 256); }
	if (kt == P8_STR) return p8_strhash(ke);
	if (kt == P8_BOOL) return kn + 1;
	if (kt == P8_BUI) return kn * 7 + ((ke) ? ke.p8_id : 0);
	return ke.p8_id;
}
float p8_bucket(entity t, float kt, float kn, entity ke) { float v = t.p8_id * 7 + p8_khash(kt, kn, ke); return floor(v) & 1023; }
float p8_keyeq_raw(float akt, float akn, entity ake, float kt, float kn, entity ke)
{
	if (akt != kt) return false;
	if (kt == P8_STR) return ake.p8_str == ke.p8_str;
	if (kt == P8_NUM || kt == P8_BOOL) return akn == kn;
	if (kt == P8_BUI) return akn == kn && ake == ke;
	return ake == ke;
}
float p8_keyeq(entity en, float kt, float kn, entity ke)
{
	return p8_keyeq_raw(en.p8_kt, en.p8_kn, en.p8_ke, kt, kn, ke);
}
float p8_ifind(entity t, float kt, float kn, entity ke)
{
	float ic = t.p8_i0;
	if (ic <= 0) return -1;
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
	if (kt == P8_STR)
	{
		float h = ke.p8_hash; if (h < 0) h = p8_strhash(ke);
		string ks = ke.p8_str;
		for (entity en = p8_hb[floor(t.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx) if (en.p8_tab == t && en.p8_kt == P8_STR && en.p8_ke.p8_str == ks) return en;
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
	string ks = ke.p8_str;
	for (entity en = p8_hb[floor(p8_G.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx)
		if (en.p8_tab == p8_G && en.p8_kt == P8_STR && en.p8_ke.p8_str == ks)
		{
			if (en.p8_vt) { p8_t = en.p8_vt; p8_n = en.p8_vn; p8_e = en.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
			return;
		}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
}
void p8_getglobal_node(entity n)
{
	entity ke = n.p8_k;
	string ks = ke.p8_str;
	entity ge = n.p8_sl;
	if (ge && ge.p8_kind == 6 && ge.p8_tab == p8_G && ge.p8_kt == P8_STR && ge.p8_ke.p8_str == ks)
	{
		if (ge.p8_vt) { p8_t = ge.p8_vt; p8_n = ge.p8_vn; p8_e = ge.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
		return;
	}
	float h = ke.p8_hash;
	if (h < 0) h = p8_strhash(ke);
	for (entity en = p8_hb[floor(p8_G.p8_id * 7 + h) & 1023]; en; en = en.p8_hnx)
		if (en.p8_tab == p8_G && en.p8_kt == P8_STR && en.p8_ke.p8_str == ks)
		{
			n.p8_sl = en;
			if (en.p8_vt) { p8_t = en.p8_vt; p8_n = en.p8_vn; p8_e = en.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
			return;
		}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
}
// t[k] into p8_t, p8_n, p8_e, without metatables
void p8_rawget(entity t, float kt, float kn, entity ke)
{
	if (kt == P8_NUM)
	{
		if (kn == 0) kn = 0;
		if (kn >= 0 && kn < 32 && kn == floor(kn))
		{
			if (kn >= t.p8_i1) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
			p8_slotf(32 + kn);
			float avt = t.(p8_gft);
			if (avt) { p8_t = avt; p8_n = t.(p8_gfn); p8_e = t.(p8_gfe); } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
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
		if (kt == P8_STR)
		{
			string ks = ke.p8_str;
			if (t.p8_s0t == P8_STR && t.p8_s0e.p8_str == ks) { if (t.p8_s16t) { p8_t = t.p8_s16t; p8_n = t.p8_s16n; p8_e = t.p8_s16e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (ic > 1)
			{
				if (t.p8_s1t == P8_STR && t.p8_s1e.p8_str == ks) { if (t.p8_s17t) { p8_t = t.p8_s17t; p8_n = t.p8_s17n; p8_e = t.p8_s17e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
				if (ic > 2)
				{
					if (t.p8_s2t == P8_STR && t.p8_s2e.p8_str == ks) { if (t.p8_s18t) { p8_t = t.p8_s18t; p8_n = t.p8_s18n; p8_e = t.p8_s18e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
					if (ic > 3)
					{
						if (t.p8_s3t == P8_STR && t.p8_s3e.p8_str == ks) { if (t.p8_s19t) { p8_t = t.p8_s19t; p8_n = t.p8_s19n; p8_e = t.p8_s19e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
						if (ic > 4)
						{
							if (t.p8_s4t == P8_STR && t.p8_s4e.p8_str == ks) { if (t.p8_s20t) { p8_t = t.p8_s20t; p8_n = t.p8_s20n; p8_e = t.p8_s20e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
							if (ic > 5)
							{
								if (t.p8_s5t == P8_STR && t.p8_s5e.p8_str == ks) { if (t.p8_s21t) { p8_t = t.p8_s21t; p8_n = t.p8_s21n; p8_e = t.p8_s21e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
								if (ic > 6)
								{
									if (t.p8_s6t == P8_STR && t.p8_s6e.p8_str == ks) { if (t.p8_s22t) { p8_t = t.p8_s22t; p8_n = t.p8_s22n; p8_e = t.p8_s22e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
									if (ic > 7)
									{
										if (t.p8_s7t == P8_STR && t.p8_s7e.p8_str == ks) { if (t.p8_s23t) { p8_t = t.p8_s23t; p8_n = t.p8_s23n; p8_e = t.p8_s23e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
										for (float i = 8; i < ic; ++i)
										{
											p8_slotf(i);
											if (t.(p8_gft) == P8_STR && t.(p8_gfe).p8_str == ks)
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
	if (k >= 0 && k < 32 && k == floor(k))
	{
		if (k >= t.p8_i1) return false;
		p8_slotf(32 + k);
		return t.(p8_gft) != 0;
	}
	float ii = p8_ifind(t, P8_NUM, k, NULL);
	if (ii >= 0) { p8_slotf(16 + ii); return t.(p8_gft) != 0; }
	entity en = p8_find(t, P8_NUM, k, NULL);
	return en && en.p8_vt;
}
void p8_rawset(entity t, float kt, float kn, entity ke, float vt, float vn, entity ve)
{
	if (kt == P8_NIL) { p8_err("table index is nil"); return; }
	if (kt == P8_NUM)
	{
		if (kn == 0) kn = 0;
		if (kn >= 0 && kn < 32 && kn == floor(kn))
		{
			if (vt == P8_NIL)
			{
				if (kn >= t.p8_i1) return;
				p8_slotf(32 + kn);
				if (!t.(p8_gft)) return;
				t.(p8_gft) = P8_NIL; t.(p8_gfn) = 0; t.(p8_gfe) = NULL;
				if (!t.p8_tomb) { t.p8_tomb = 1; t.p8_tnx = p8_tombs; p8_tombs = t; }
				if (kn == t.p8_len) { t.p8_len -= 1; while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1; }
				return;
			}
			if (kn >= t.p8_i1)
			{
				for (float j = t.p8_i1; j < kn; ++j) { p8_slotf(32 + j); t.(p8_gft) = P8_NIL; t.(p8_gfn) = 0; t.(p8_gfe) = NULL; }
				t.p8_i1 = kn + 1;
			}
			p8_slotf(32 + kn); t.(p8_gft) = vt; t.(p8_gfn) = vn; t.(p8_gfe) = ve;
			if (kn == t.p8_len + 1)
			{
				t.p8_len += 1;
				if (t.p8_len + 1 < t.p8_i1 || t.p8_len + 1 >= 32)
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
		if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
		return;
	}
	float ii = p8_ifind(t, kt, kn, ke);
	if (ii >= 0)
	{
		p8_slotf(16 + ii);
		if (vt == P8_NIL)
		{
			if (!t.(p8_gft)) return;
			t.(p8_gft) = P8_NIL; t.(p8_gfn) = 0; t.(p8_gfe) = NULL;
			if (!t.p8_tomb) { t.p8_tomb = 1; t.p8_tnx = p8_tombs; p8_tombs = t; }
			if (kt == P8_NUM && kn == t.p8_len) { t.p8_len -= 1; while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1; }
			return;
		}
		t.(p8_gft) = vt; t.(p8_gfn) = vn; t.(p8_gfe) = ve;
		if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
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
			float s = t.p8_i0; t.p8_i0 = s + 1;
			if (s == 0) { t.p8_s0t = kt; t.p8_s0n = kn; t.p8_s0e = ke; t.p8_s16t = vt; t.p8_s16n = vn; t.p8_s16e = ve; }
			else if (s == 1) { t.p8_s1t = kt; t.p8_s1n = kn; t.p8_s1e = ke; t.p8_s17t = vt; t.p8_s17n = vn; t.p8_s17e = ve; }
			else if (s == 2) { t.p8_s2t = kt; t.p8_s2n = kn; t.p8_s2e = ke; t.p8_s18t = vt; t.p8_s18n = vn; t.p8_s18e = ve; }
			else if (s == 3) { t.p8_s3t = kt; t.p8_s3n = kn; t.p8_s3e = ke; t.p8_s19t = vt; t.p8_s19n = vn; t.p8_s19e = ve; }
			else { p8_slotf(s); t.(p8_gft) = kt; t.(p8_gfn) = kn; t.(p8_gfe) = ke; p8_slotf(16 + s); t.(p8_gft) = vt; t.(p8_gfn) = vn; t.(p8_gfe) = ve; }
			if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
			return;
		}
		en = p8_new();
		if (en == p8_oom_ent) return;
		en.p8_kind = 6; en.p8_lnx = NULL; p8_galloc += 1; en.p8_tab = t; en.p8_kt = kt; en.p8_kn = kn; en.p8_ke = ke;
		float b = p8_bucket(t, kt, kn, ke); en.p8_hnx = p8_hb[b]; p8_hb[b] = en;
		en.p8_lpv = t.p8_last; if (t.p8_last) t.p8_last.p8_lnx = en; else t.p8_first = en; t.p8_last = en;
	}
	en.p8_vt = vt; en.p8_vn = vn; en.p8_ve = ve;
	if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
}
void p8_unlink(entity en)   // an entry out of its hash chain and its table's list, and gone
{
	entity t = en.p8_tab;
	float b = p8_bucket(t, en.p8_kt, en.p8_kn, en.p8_ke);
	if (p8_hb[b] == en) p8_hb[b] = en.p8_hnx;
	else for (entity h = p8_hb[b]; h; h = h.p8_hnx) if (h.p8_hnx == en) { h.p8_hnx = en.p8_hnx; break; }
	if (en.p8_lpv) en.p8_lpv.p8_lnx = en.p8_lnx; else t.p8_first = en.p8_lnx;
	if (en.p8_lnx) en.p8_lnx.p8_lpv = en.p8_lpv; else t.p8_last = en.p8_lpv;
	en.p8_tab = NULL;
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
entity p8_names_n, p8_names_index, p8_names_newindex, p8_names_call, p8_names_eq, p8_names_lt, p8_names_le, p8_names_concat, p8_names_unm, p8_names_len;
entity p8_binnames[15];
void p8_metaget(float t, entity e, entity name)
{
	if (t != P8_TAB || !e.p8_meta) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
	p8_rawget(e.p8_meta, P8_STR, 0, name);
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
	fr.p8_free = NULL; fr.p8_cl = NULL; fr.p8_va = NULL; fr.p8_vac = 0;
	return fr;
}
void p8_release(entity fr) { if (!fr || fr == p8_oom_ent) return; if (fr.p8_va) { p8_release(fr.p8_va); fr.p8_va = NULL; } fr.p8_free = p8_freeframes; p8_freeframes = fr; }
void p8_getslot(entity fr, float k) { p8_slotf(k); p8_t = fr.(p8_gft); p8_n = fr.(p8_gfn); p8_e = fr.(p8_gfe); }
void p8_setslot(entity fr, float k, float t, float n, entity e) { p8_slotf(k); fr.(p8_gft) = t; fr.(p8_gfn) = n; fr.(p8_gfe) = e; }

void p8_eval(entity n);
void p8_execblock(entity s, entity fr);
void p8_call(float ft, float fn, entity fe, entity args, float argc);
entity p8_fr;   // the frame of the code running now

float p8_truthy(float t, float n) { return !(t == P8_NIL || (t == P8_BOOL && n == 0)); }
string p8_typename(float t) { if (t == P8_NIL) return "nil"; if (t == P8_BOOL) return "boolean"; if (t == P8_NUM) return "number"; if (t == P8_STR) return "string"; if (t == P8_TAB) return "table"; return "function"; }

// a list's values into dest from place base on: each node at its own place (its p8_pt fields), the last one's values
// all counted when it gives many; returns how many
float p8_evlist(entity first, entity dest, float base)
{
	float cnt = base, k;
	entity fr = p8_fr;
	for (entity e = first; e; e = e.p8_nx)
	{
		float eop = e.p8_op;
		if (eop == O_LOCAL && !e.p8_x)
		{
			dest.(e.p8_pt) = fr.(e.p8_ft); dest.(e.p8_pn) = fr.(e.p8_fn); dest.(e.p8_pe) = fr.(e.p8_fe); cnt += 1;
			continue;
		}
		if (eop == O_NUM)
		{
			dest.(e.p8_pt) = P8_NUM; dest.(e.p8_pn) = e.p8_num; dest.(e.p8_pe) = NULL; cnt += 1;
			continue;
		}
		if (!e.p8_nx && e.p8_multi)
		{
			p8_eval(e); if (p8_flow) return cnt;   // a call: p8_rc values; a VARARG leaves them so as well
			if (p8_rc == 1) { p8_setslot(dest, cnt, p8_t, p8_n, p8_e); cnt += 1; }
			else if (p8_rc > 1)
			{
				entity src = p8_rf;
				for (k = 0; k < p8_rc; ++k) { p8_getslot(src, k); p8_setslot(dest, cnt + k, p8_t, p8_n, p8_e); }
				cnt += p8_rc;
			}
			return cnt;
		}
		p8_eval(e); if (p8_flow) return cnt;
		dest.(e.p8_pt) = p8_t; dest.(e.p8_pn) = p8_n; dest.(e.p8_pe) = p8_e; cnt += 1;
	}
	return cnt;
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
					string ss = oe.p8_str;
					float L = strlen(ss), idx = floor(kn);
					if (idx < 0) idx = L + idx + 1;
					if (idx >= 1 && idx <= L) { p8_retstr(substring(ss, idx - 1, 1)); return; }
				}
				p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return;
			}
			p8_err(strcat("attempt to index a ", p8_typename(ot), " value")); return;
		}
		p8_rawget(oe, kt, kn, ke); if (p8_t) return;
		p8_metaget(ot, oe, p8_names_index); if (!p8_t) return;
		if (p8_t == P8_TAB) { oe = p8_e; continue; }
		entity args = p8_frame();
		args.p8_s0t = ot; args.p8_s0n = on; args.p8_s0e = oe; args.p8_s1t = kt; args.p8_s1n = kn; args.p8_s1e = ke;
		p8_call(p8_t, p8_n, p8_e, args, 2); return;
	}
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
}
void p8_setindex(float ot, float on, entity oe, float kt, float kn, entity ke, float vt, float vn, entity ve)
{
	if (ot != P8_TAB) { p8_err(strcat("attempt to index a ", p8_typename(ot), " value")); return; }
	if (oe.p8_meta)
	{
		p8_rawget(oe, kt, kn, ke);
		if (!p8_t)
		{
			p8_metaget(ot, oe, p8_names_newindex);
			if (p8_t == P8_TAB) { p8_setindex(P8_TAB, 0, p8_e, kt, kn, ke, vt, vn, ve); return; }
			if (p8_t)
			{
				entity args = p8_frame();
				args.p8_s0t = ot; args.p8_s0n = on; args.p8_s0e = oe; args.p8_s1t = kt; args.p8_s1n = kn; args.p8_s1e = ke; args.p8_s2t = vt; args.p8_s2n = vn; args.p8_s2e = ve;
				p8_call(p8_t, p8_n, p8_e, args, 3); return;
			}
		}
	}
	p8_rawset(oe, kt, kn, ke, vt, vn, ve);
}

// ---- operators (pico-8.mjs binop, unop)
float p8_arith_ok;
float p8_arith(float t, float n, entity e)   // a number, or a string that reads as one; p8_arith_ok says which
{
	p8_arith_ok = 1;
	if (t == P8_NUM) return n;
	if (t == P8_STR) { float st = p8_t, sn = p8_n; entity se = p8_e; p8_tonum(e.p8_str); float ok = (p8_t == P8_NUM), v = p8_n; p8_t = st; p8_n = sn; p8_e = se; if (ok) return v; }
	p8_arith_ok = 0; return 0;
}
float p8_metabin(float op, float at, float an, entity ae, float bt, float bn, entity be)   // true when a metamethod ran
{
	entity name = p8_binnames[op];
	if (!name) return false;
	p8_metaget(at, ae, name); if (!p8_t) p8_metaget(bt, be, name);
	if (!p8_t) return false;
	entity args = p8_frame();
	args.p8_s0t = at; args.p8_s0n = an; args.p8_s0e = ae; args.p8_s1t = bt; args.p8_s1n = bn; args.p8_s1e = be;
	p8_call(p8_t, p8_n, p8_e, args, 2);
	return true;
}
void p8_retb(float v) { p8_t = P8_BOOL; p8_n = ((v) ? 1 : 0); p8_e = NULL; }
void p8_retn(float v) { p8_t = P8_NUM; p8_n = v; p8_e = NULL; }
void p8_binop(float op, float at, float an, entity ae, float bt, float bn, entity be)
{
	if (at == P8_NUM && bt == P8_NUM)
	{
		if (op == 1) { float r = an + bn; p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r)); p8_e = NULL; return; }
		if (op == 2) { float r = an - bn; p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r)); p8_e = NULL; return; }
		if (op == 3) { p8_t = P8_NUM; p8_n = p8_fix(an * bn); p8_e = NULL; return; }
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
		eq = (at == bt && an == bn && ae == be);
		if (!eq && at == P8_STR && bt == P8_STR) eq = (ae.p8_str == be.p8_str);
		if (at == P8_NUM && bt == P8_NUM) eq = (an == bn);
		if (!eq && at == P8_TAB && bt == P8_TAB)
		{
			p8_metaget(at, ae, p8_names_eq); if (!p8_t) p8_metaget(bt, be, p8_names_eq);
			if (p8_t) { entity args = p8_frame(); args.p8_s0t = at; args.p8_s0n = an; args.p8_s0e = ae; args.p8_s1t = bt; args.p8_s1n = bn; args.p8_s1e = be; p8_call(p8_t, p8_n, p8_e, args, 2); if (p8_flow) return; eq = p8_truthy(p8_t, p8_n); }
		}
		p8_retb(((op == 9) ? eq : !eq)); return;
	}
	if (op >= 11 && op <= 14)
	{
		if (op == 13 || op == 14) { tt = at; at = bt; bt = tt; tt = an; an = bn; bn = tt; entity te = ae; ae = be; be = te; }
		float lt = (op == 11 || op == 13);
		if (at == P8_NUM && bt == P8_NUM) { p8_retb(((lt) ? an < bn : an <= bn)); return; }
		if (at == P8_STR && bt == P8_STR) { float c = strcmp(ae.p8_str, be.p8_str); p8_retb(((lt) ? c < 0 : c <= 0)); return; }
		if (p8_metabin(op, at, an, ae, bt, bn, be)) { if (!p8_flow) p8_retb(p8_truthy(p8_t, p8_n)); return; }
		p8_err(strcat("attempt to compare ", p8_typename(at), " with ", p8_typename(bt))); return;
	}
	if (op == 8)
	{
		if ((at == P8_STR || at == P8_NUM) && (bt == P8_STR || bt == P8_NUM)) { p8_retstr(strcat(p8_tostr(at, an, ae), p8_tostr(bt, bn, be))); return; }
		if (p8_metabin(op, at, an, ae, bt, bn, be)) return;
		p8_err(strcat("attempt to concatenate a ", p8_typename(((at == P8_STR || at == P8_NUM) ? bt : at)), " value")); return;
	}
	x = p8_arith(at, an, ae); float okx = p8_arith_ok; y = p8_arith(bt, bn, be);
	if (!okx || !p8_arith_ok)
	{
		if (p8_metabin(op, at, an, ae, bt, bn, be)) return;
		p8_err(strcat("attempt to perform arithmetic on a ", p8_typename(((!okx) ? at : bt)), " value")); return;
	}
	p8_t = P8_NUM; p8_e = NULL;
	if (op == 1) p8_n = p8_fix(x + y);
	else if (op == 2) p8_n = p8_fix(x - y);
	else if (op == 3) p8_n = p8_fix(x * y);
	else if (op == 4) p8_n = p8_div(x, y);
	else if (op == 5) p8_n = p8_idiv(x, y);
	else if (op == 6) p8_n = p8_mod(x, y);
	else if (op == 7) p8_n = p8_fix(pow(x, y));
	else if (op == 15) p8_n = p8_band(x, y);
	else if (op == 16) p8_n = p8_bor(x, y);
	else if (op == 17) p8_n = p8_bxor(x, y);
	else if (op == 18) p8_n = p8_shl(x, y);
	else if (op == 19) p8_n = p8_shr(x, y);
	else if (op == 20) p8_n = p8_lshr(x, y);
	else if (op == 21) p8_n = p8_rotl(x, y);
	else if (op == 22) p8_n = p8_rotl(x, 32 - (floor(y) & 31));
}
float p8_peek(float a);
void p8_unop(float op, float at, float an, entity ae)
{
	float x;
	if (op == 2) { p8_retb(!p8_truthy(at, an)); return; }
	if (op == 1)
	{
		x = p8_arith(at, an, ae);
		if (!p8_arith_ok)
		{
			p8_metaget(at, ae, p8_names_unm);
			if (p8_t) { entity args = p8_frame(); args.p8_s0t = at; args.p8_s0n = an; args.p8_s0e = ae; args.p8_s1t = at; args.p8_s1n = an; args.p8_s1e = ae; p8_call(p8_t, p8_n, p8_e, args, 2); return; }
			p8_err(strcat("attempt to perform arithmetic on a ", p8_typename(at), " value")); return;
		}
		p8_retn(p8_fix(-x)); return;
	}
	if (op == 3)
	{
		if (at == P8_STR) { p8_retn(strlen(ae.p8_str)); return; }
		if (at == P8_TAB)
		{
			p8_metaget(at, ae, p8_names_len);
			if (p8_t) { entity a1 = p8_frame(); a1.p8_s0t = at; a1.p8_s0n = an; a1.p8_s0e = ae; p8_call(p8_t, p8_n, p8_e, a1, 1); return; }
			p8_retn(ae.p8_len); return;
		}
		p8_err(strcat("attempt to get length of a ", p8_typename(at), " value")); return;
	}
	x = p8_arith(at, an, ae);
	if (op == 4) { p8_retn(p8_bnot(x)); return; }
	if (op == 5) { p8_retn(p8_peek(x)); return; }
	if (op == 6) { p8_retn(p8_peek(x) + p8_peek(x + 1) * 256); return; }
	if (op == 7) { p8_retn(p8_fromhilo(p8_peek(x + 2) + p8_peek(x + 3) * 256, p8_peek(x) + p8_peek(x + 1) * 256)); return; }
}

// ---- running the tree
void p8_evmulti(entity n);
void p8_declare(entity fr, entity sl, float t, float n, entity e)
{
	if (sl.p8_x) { entity c = p8_alloc(5); c.p8_vt = t; c.p8_vn = n; c.p8_ve = e; fr.(sl.p8_ft) = P8_CELL; fr.(sl.p8_fn) = 0; fr.(sl.p8_fe) = c; }
	else { fr.(sl.p8_ft) = t; fr.(sl.p8_fn) = n; fr.(sl.p8_fe) = e; }
}
void p8_assignto(entity tg, float t, float n, entity e, entity fr)
{
	if (tg.p8_op == O_LOCAL)
	{
		if (tg.p8_x) { entity c = fr.(tg.p8_fe); c.p8_vt = t; c.p8_vn = n; c.p8_ve = e; }
		else { fr.(tg.p8_ft) = t; fr.(tg.p8_fn) = n; fr.(tg.p8_fe) = e; }
	}
	else if (tg.p8_op == O_UPVAL) { entity u = fr.p8_cl.(tg.p8_fe); u.p8_vt = t; u.p8_vn = n; u.p8_ve = e; }
	else if (tg.p8_op == O_GLOBAL) p8_rawset(p8_G, P8_STR, 0, tg.p8_k, t, n, e);
	else p8_err("cannot assign");
}
void p8_eval(entity n)
{
	entity fr = p8_fr, c;
	float op = n.p8_op, at, an, kt, kn;
	entity ae, ke;
	if (op == O_LOCAL)
	{
		if (n.p8_x) { c = fr.(n.p8_fe); p8_t = c.p8_vt; p8_n = c.p8_vn; p8_e = c.p8_ve; }
		else { p8_t = fr.(n.p8_ft); p8_n = fr.(n.p8_fn); p8_e = fr.(n.p8_fe); }
		return;
	}
	if (op == O_INDEX)
	{
		entity na = n.p8_a, nb = n.p8_b;
		float aop = na.p8_op;
		if (aop == O_LOCAL && !na.p8_x) { at = fr.(na.p8_ft); an = fr.(na.p8_fn); ae = fr.(na.p8_fe); }
		else if (aop == O_UPVAL) { c = fr.p8_cl.(na.p8_fe); at = c.p8_vt; an = c.p8_vn; ae = c.p8_ve; }
		else { p8_eval(na); if (p8_flow) return; at = p8_t; an = p8_n; ae = p8_e; }
		float bop = nb.p8_op;
		if (bop == O_LOCAL && !nb.p8_x) { kt = fr.(nb.p8_ft); kn = fr.(nb.p8_fn); ke = fr.(nb.p8_fe); }
		else if (bop == O_STR) { kt = P8_STR; kn = 0; ke = nb.p8_k; }
		else if (bop == O_NUM) { kt = P8_NUM; kn = nb.p8_num; ke = NULL; }
		else { p8_eval(nb); if (p8_flow) return; kt = p8_t; kn = p8_n; ke = p8_e; }
		if (at == P8_TAB) { p8_rawget(ae, kt, kn, ke); if (p8_t || !ae.p8_meta) return; }
		p8_index(at, an, ae, kt, kn, ke); return;
	}
	if (op == O_NUM) { p8_t = P8_NUM; p8_n = n.p8_num; p8_e = NULL; return; }
	if (op == O_BIN)
	{
		entity na = n.p8_a, nb = n.p8_b;
		float aop = na.p8_op;
		if (aop == O_LOCAL && !na.p8_x) { at = fr.(na.p8_ft); an = fr.(na.p8_fn); ae = fr.(na.p8_fe); }
		else if (aop == O_NUM) { at = P8_NUM; an = na.p8_num; ae = NULL; }
		else if (aop == O_STR) { at = P8_STR; an = 0; ae = na.p8_k; }
		else { p8_eval(na); if (p8_flow) return; at = p8_t; an = p8_n; ae = p8_e; }
		float bop = nb.p8_op;
		if (bop == O_LOCAL && !nb.p8_x) { kt = fr.(nb.p8_ft); kn = fr.(nb.p8_fn); ke = fr.(nb.p8_fe); }
		else if (bop == O_NUM) { kt = P8_NUM; kn = nb.p8_num; ke = NULL; }
		else if (bop == O_STR) { kt = P8_STR; kn = 0; ke = nb.p8_k; }
		else { p8_eval(nb); if (p8_flow) return; kt = p8_t; kn = p8_n; ke = p8_e; }
		p8_binop(n.p8_num, at, an, ae, kt, kn, ke); return;
	}
	if (op == O_GLOBAL)
	{
		entity ge = n.p8_sl;
		if (ge && ge.p8_kind == 6 && ge.p8_tab == p8_G && ge.p8_kt == P8_STR && ge.p8_ke.p8_str == n.p8_k.p8_str)
		{
			if (ge.p8_vt) { p8_t = ge.p8_vt; p8_n = ge.p8_vn; p8_e = ge.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
			return;
		}
		p8_getglobal_node(n); return;
	}
	if (op == O_UPVAL) { c = fr.p8_cl.(n.p8_fe); p8_t = c.p8_vt; p8_n = c.p8_vn; p8_e = c.p8_ve; return; }
	if (op == O_STR) { p8_t = P8_STR; p8_n = 0; p8_e = n.p8_k; return; }
	if (op == O_UN)
	{
		p8_eval(n.p8_a); if (p8_flow) return;
		if (n.p8_num == 2) { float tr = (p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0)); p8_t = P8_BOOL; p8_n = tr; p8_e = NULL; return; }
		p8_unop(n.p8_num, p8_t, p8_n, p8_e); return;
	}
	if (op == O_CALL || op == O_METHOD) { p8_evmulti(n); return; }
	if (op == O_TABLE)
	{
		entity t = p8_newtable();
		if (!n.p8_a) { p8_t = P8_TAB; p8_n = 0; p8_e = t; return; }
		float k = 1, j;
		for (entity it = n.p8_a; it; it = it.p8_nx)
		{
			if (it.p8_op == O_KEYITEM)
			{
				p8_eval(it.p8_a); if (p8_flow) return; kt = p8_t; kn = p8_n; ke = p8_e;
				p8_eval(it.p8_b); if (p8_flow) return;
				p8_rawset(t, kt, kn, ke, p8_t, p8_n, p8_e); if (p8_flow) return;
			}
			else if (!it.p8_nx && it.p8_a.p8_multi)
			{
				p8_evmulti(it.p8_a); if (p8_flow) return;
				if (p8_rc == 1) { p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); k += 1; }
				else for (j = 0; j < p8_rc; ++j) { p8_getslot(p8_rf, j); p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); k += 1; }
			}
			else { p8_eval(it.p8_a); if (p8_flow) return; p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); k += 1; }
		}
		p8_t = P8_TAB; p8_n = 0; p8_e = t; return;
	}
	if (op == O_AND) { p8_eval(n.p8_a); if (p8_flow) return; if (p8_truthy(p8_t, p8_n)) p8_eval(n.p8_b); return; }
	if (op == O_OR) { p8_eval(n.p8_a); if (p8_flow) return; if (!p8_truthy(p8_t, p8_n)) p8_eval(n.p8_b); return; }
	if (op == O_NIL) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
	if (op == O_TRUE) { p8_retb(1); return; }
	if (op == O_FALSE) { p8_retb(0); return; }
	if (op == O_PAREN) { p8_eval(n.p8_a); return; }
	if (op == O_VARARG) { if (fr.p8_vac > 0) p8_getslot(fr.p8_va, 0); else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
	if (op == O_FUNC)
	{
		entity P = n.p8_a, cl = p8_alloc(4); p8_idc += 1; cl.p8_id = p8_idc; cl.p8_proto = P;
		for (entity u = P.p8_b; u; u = u.p8_nx) cl.(u.p8_pe) = ((u.p8_x) ? fr.p8_cl.(u.p8_fe) : fr.(u.p8_fe));
		p8_t = P8_FUN; p8_n = 0; p8_e = cl; return;
	}
	p8_err(strcat("node ", ftos(op)));
}
void p8_builtin(float id, entity st, entity a, float argc);
// a call, a method call or ...: all its values (p8_rc; p8_t the first; p8_rf all when more than one)
void p8_evmulti(entity n)
{
	float ft, fn, argc;
	entity fe, args, fr = p8_fr;
	if (n.p8_op == O_CALL)
	{
		entity na = n.p8_a;
		if (na.p8_op == O_GLOBAL)
		{
			entity ge = na.p8_sl;
			if (ge && ge.p8_kind == 6 && ge.p8_tab == p8_G && ge.p8_kt == P8_STR && ge.p8_ke.p8_str == na.p8_k.p8_str)
			{
				if (ge.p8_vt) { ft = ge.p8_vt; fn = ge.p8_vn; fe = ge.p8_ve; } else { ft = P8_NIL; fn = 0; fe = NULL; }
			}
			else { p8_getglobal_node(na); ft = p8_t; fn = p8_n; fe = p8_e; }
		}
		else if (na.p8_op == O_LOCAL && !na.p8_x) { ft = fr.(na.p8_ft); fn = fr.(na.p8_fn); fe = fr.(na.p8_fe); }
		else { p8_eval(na); if (p8_flow) return; ft = p8_t; fn = p8_n; fe = p8_e; }
		args = p8_frame(); argc = p8_evlist(n.p8_b, args, 0); if (p8_flow) { p8_release(args); return; }
		if (ft == P8_BUI)
		{
			p8_rc = 1; p8_builtin(fn, fe, args, argc);
			if (p8_rf != args) p8_release(args);
			return;
		}
		if (ft == P8_NIL)
		{
			p8_release(args);
			p8_err(strcat("attempt to call a nil value", ((na.p8_op == O_GLOBAL) ? strcat(" (global '", na.p8_k.p8_str, "')") : ""))); return;
		}
		p8_call(ft, fn, fe, args, argc); return;
	}
	if (n.p8_op == O_VARARG)
	{
		entity tmp = p8_frame();
		for (float k = 0; k < fr.p8_vac; ++k) { p8_getslot(fr.p8_va, k); p8_setslot(tmp, k, p8_t, p8_n, p8_e); }
		p8_result_frame(tmp, fr.p8_vac); return;
	}
	// a method: o:name(...)
	p8_eval(n.p8_a); if (p8_flow) return;
	float ot = p8_t, on = p8_n; entity oe = p8_e;
	p8_index(ot, on, oe, P8_STR, 0, n.p8_k); if (p8_flow) return;
	ft = p8_t; fn = p8_n; fe = p8_e;
	args = p8_frame(); args.p8_s0t = ot; args.p8_s0n = on; args.p8_s0e = oe;
	argc = p8_evlist(n.p8_b, args, 1); if (p8_flow) { p8_release(args); return; }
	if (ft == P8_NIL) { p8_release(args); p8_err(strcat("attempt to call a nil value (method '", n.p8_k.p8_str, "')")); return; }
	p8_call(ft, fn, fe, args, argc);
}
void p8_builtin(float id, entity st, entity a, float argc);
// call a function with its arguments in a frame (which the call uses as its own and then frees)
void p8_call(float ft, float fn, entity fe, entity args, float argc)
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
		p8_depth += 1;
		if (p8_depth > 200) { p8_depth = 0; p8_release(args); p8_err("stack overflow"); return; }
		entity P = fe.p8_proto;
		for (k = argc; k < P.p8_num; ++k) p8_setslot(args, k, P8_NIL, 0, NULL);
		if (P.p8_vararg && argc > P.p8_num)
		{
			entity va = p8_frame();
			for (k = P.p8_num; k < argc; ++k) { p8_getslot(args, k); p8_setslot(va, k - P.p8_num, p8_t, p8_n, p8_e); }
			args.p8_va = va; args.p8_vac = argc - P.p8_num;
		}
		for (entity cp = P.p8_c; cp; cp = cp.p8_nx)   // parameters a function inside captures: into cells
		{
			entity cell = p8_alloc(5); cell.p8_vt = args.(cp.p8_ft); cell.p8_vn = args.(cp.p8_fn); cell.p8_ve = args.(cp.p8_fe);
			args.(cp.p8_ft) = P8_CELL; args.(cp.p8_fn) = 0; args.(cp.p8_fe) = cell;
		}
		args.p8_cl = fe;
		entity was = p8_fr; p8_fr = args;
		p8_execblock(P.p8_a, args);
		p8_fr = was;
		if (p8_flow == 2) p8_flow = 0;
		else if (p8_flow == 1 || p8_flow == 3) { p8_flow = 0; p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
		else if (!p8_flow) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
		if (p8_depth > 0) p8_depth -= 1;
		if (p8_rf != args) p8_release(args);
		return;
	}
	// __call: the value itself first
	p8_metaget(ft, fe, p8_names_call);
	if (p8_t)
	{
		float ht = p8_t, hn = p8_n; entity he = p8_e, a2 = p8_frame();
		a2.p8_s0t = ft; a2.p8_s0n = fn; a2.p8_s0e = fe;
		for (k = 0; k < argc; ++k) { p8_getslot(args, k); p8_setslot(a2, k + 1, p8_t, p8_n, p8_e); }
		p8_release(args); p8_call(ht, hn, he, a2, argc + 1); return;
	}
	p8_release(args);
	p8_err(strcat("attempt to call a ", p8_typename(ft), " value"));
}

void p8_exec(entity n, entity fr);
void p8_execblock(entity first, entity fr)
{
	for (entity s = first; s; )
	{
		float sop = s.p8_op;
		if (sop == O_CALLST) p8_evmulti(s.p8_a);
		else if (sop == O_IF)
		{
			p8_eval(s.p8_a);
			if (!p8_flow) { if (!(p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0))) p8_execblock(s.p8_b, fr); else if (s.p8_x) p8_execblock(s.p8_c, fr); }
		}
		else p8_exec(s, fr);
		if (p8_flow)
		{
			if (p8_flow != 3) return;
			entity at = first; while (at && !(at.p8_op == O_LABEL && at.p8_k == p8_golab)) at = at.p8_nx;
			if (!at) return;
			p8_flow = 0; s = at; continue;
		}
		s = s.p8_nx;
	}
}
void p8_exec(entity n, entity fr)
{
	float op = n.p8_op, at, an, kt, kn, cnt, k;
	entity ae, ke, tmp, s;
	if (op == O_IF)
	{
		p8_eval(n.p8_a); if (p8_flow) return;
		if (!(p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0))) p8_execblock(n.p8_b, fr); else if (n.p8_x) p8_execblock(n.p8_c, fr);
		return;
	}
	if (op == O_CALLST) { p8_evmulti(n.p8_a); return; }
	if (op == O_ASSIGN)
	{
		if (n.p8_x == 1 && !n.p8_b.p8_nx && !n.p8_b.p8_multi)
		{
			entity T = n.p8_a;
			if (T.p8_op == O_INDEX)
			{
				entity ta = T.p8_a, tb = T.p8_b, nb = n.p8_b;
				if (ta.p8_op == O_LOCAL && !ta.p8_x) { at = fr.(ta.p8_ft); an = fr.(ta.p8_fn); ae = fr.(ta.p8_fe); }
				else if (ta.p8_op == O_UPVAL) { entity cc = fr.p8_cl.(ta.p8_fe); at = cc.p8_vt; an = cc.p8_vn; ae = cc.p8_ve; }
				else { p8_eval(ta); if (p8_flow) return; at = p8_t; an = p8_n; ae = p8_e; }
				if (tb.p8_op == O_LOCAL && !tb.p8_x) { kt = fr.(tb.p8_ft); kn = fr.(tb.p8_fn); ke = fr.(tb.p8_fe); }
				else if (tb.p8_op == O_STR) { kt = P8_STR; kn = 0; ke = tb.p8_k; }
				else { p8_eval(tb); if (p8_flow) return; kt = p8_t; kn = p8_n; ke = p8_e; }
				if (nb.p8_op == O_LOCAL && !nb.p8_x) { p8_t = fr.(nb.p8_ft); p8_n = fr.(nb.p8_fn); p8_e = fr.(nb.p8_fe); }
				else { p8_eval(nb); if (p8_flow) return; }
				if (at == P8_TAB && !ae.p8_meta) { p8_rawset(ae, kt, kn, ke, p8_t, p8_n, p8_e); return; }
				p8_setindex(at, an, ae, kt, kn, ke, p8_t, p8_n, p8_e); return;
			}
			p8_eval(n.p8_b); if (p8_flow) return;
			p8_assignto(T, p8_t, p8_n, p8_e, fr); return;
		}
		entity tg = p8_frame(); float j = 0;   // each target's table and key at 2j and 2j + 1
		for (s = n.p8_a; s; s = s.p8_nx)
		{
			if (s.p8_op == O_INDEX)
			{
				p8_eval(s.p8_a); if (p8_flow) { p8_release(tg); return; } p8_setslot(tg, 2 * j, p8_t, p8_n, p8_e);
				p8_eval(s.p8_b); if (p8_flow) { p8_release(tg); return; } p8_setslot(tg, 2 * j + 1, p8_t, p8_n, p8_e);
			}
			j += 1;
		}
		tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0); if (p8_flow) { p8_release(tg); p8_release(tmp); return; }
		j = 0;
		for (s = n.p8_a; s; s = s.p8_nx)
		{
			float vt = P8_NIL, vn = 0; entity ve = NULL;
			if (j < cnt) { p8_getslot(tmp, j); vt = p8_t; vn = p8_n; ve = p8_e; }
			if (s.p8_op == O_INDEX)
			{
				p8_getslot(tg, 2 * j); at = p8_t; an = p8_n; ae = p8_e;
				p8_getslot(tg, 2 * j + 1);
				p8_setindex(at, an, ae, p8_t, p8_n, p8_e, vt, vn, ve);
			}
			else p8_assignto(s, vt, vn, ve, fr);
			if (p8_flow) break;
			j += 1;
		}
		p8_release(tg); p8_release(tmp); return;
	}
	if (op == O_LOCALS)
	{
		if (n.p8_num == 1)   // local function: the slot first, so the function sees itself
		{
			entity sl = n.p8_a; p8_declare(fr, sl, P8_NIL, 0, NULL); p8_eval(n.p8_b); if (p8_flow) return;
			if (sl.p8_x) { entity cc = fr.(sl.p8_fe); cc.p8_vt = p8_t; cc.p8_vn = p8_n; cc.p8_ve = p8_e; } else { fr.(sl.p8_ft) = p8_t; fr.(sl.p8_fn) = p8_n; fr.(sl.p8_fe) = p8_e; }
			return;
		}
		if (!n.p8_a.p8_nx && !n.p8_b) { p8_declare(fr, n.p8_a, P8_NIL, 0, NULL); return; }
		if (!n.p8_a.p8_nx && !n.p8_b.p8_nx && !n.p8_b.p8_multi) { p8_eval(n.p8_b); if (p8_flow) return; p8_declare(fr, n.p8_a, p8_t, p8_n, p8_e); return; }
		tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0); if (p8_flow) { p8_release(tmp); return; }
		k = 0;
		for (s = n.p8_a; s; s = s.p8_nx) { if (k < cnt) { p8_getslot(tmp, k); p8_declare(fr, s, p8_t, p8_n, p8_e); } else p8_declare(fr, s, P8_NIL, 0, NULL); k += 1; }
		p8_release(tmp); return;
	}
	if (op == O_OPSET)
	{
		entity T2 = n.p8_a;
		if (T2.p8_op == O_INDEX)
		{
			p8_eval(T2.p8_a); if (p8_flow) return; at = p8_t; an = p8_n; ae = p8_e;
			p8_eval(T2.p8_b); if (p8_flow) return; kt = p8_t; kn = p8_n; ke = p8_e;
			p8_index(at, an, ae, kt, kn, ke); if (p8_flow) return;
			float ot = p8_t, on = p8_n; entity oe = p8_e;
			p8_eval(n.p8_b); if (p8_flow) return;
			p8_binop(n.p8_num, ot, on, oe, p8_t, p8_n, p8_e); if (p8_flow) return;
			p8_setindex(at, an, ae, kt, kn, ke, p8_t, p8_n, p8_e); return;
		}
		p8_eval(T2); if (p8_flow) return; at = p8_t; an = p8_n; ae = p8_e;
		p8_eval(n.p8_b); if (p8_flow) return;
		p8_binop(n.p8_num, at, an, ae, p8_t, p8_n, p8_e); if (p8_flow) return;
		p8_assignto(T2, p8_t, p8_n, p8_e, fr); return;
	}
	if (op == O_RETURN)
	{
		if (!n.p8_a) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
		else if (!n.p8_a.p8_nx && !n.p8_a.p8_multi) { p8_eval(n.p8_a); if (p8_flow) return; p8_rc = 1; }
		else { tmp = p8_frame(); cnt = p8_evlist(n.p8_a, tmp, 0); if (p8_flow) { p8_release(tmp); return; } p8_result_frame(tmp, cnt); }
		p8_flow = 2; return;
	}
	if (op == O_NUMFOR)
	{
		p8_eval(n.p8_a); if (p8_flow) return; float a = p8_arith(p8_t, p8_n, p8_e), oka = p8_arith_ok;
		p8_eval(n.p8_b); if (p8_flow) return; float b = p8_arith(p8_t, p8_n, p8_e), okb = p8_arith_ok;
		float c = 1, okc = 1;
		if (n.p8_c) { p8_eval(n.p8_c); if (p8_flow) return; c = p8_arith(p8_t, p8_n, p8_e); okc = p8_arith_ok; }
		if (!oka || !okb || !okc) { p8_err("'for' values must be numbers"); return; }
		if (c == 0) { p8_err("'for' step is zero"); return; }
		for (float i = a; ((c > 0) ? i <= b : i >= b); i = p8_fix(i + c))
		{
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_declare(fr, n.p8_sl, P8_NUM, i, NULL);
			p8_execblock(n.p8_d, fr);
			if (p8_flow) { if (p8_flow == 1) { p8_flow = 0; break; } return; }
			if (i + c > 32767.99 && c > 0) break;
			if (i + c < -32768 && c < 0) break;
		}
		return;
	}
	if (op == O_WHILE)
	{
		for (;;)
		{
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_eval(n.p8_a); if (p8_flow) return;
			if (!p8_truthy(p8_t, p8_n)) break;
			p8_execblock(n.p8_b, fr);
			if (p8_flow) { if (p8_flow == 1) { p8_flow = 0; break; } return; }
		}
		return;
	}
	if (op == O_GENFOR)
	{
		tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0); if (p8_flow) { p8_release(tmp); return; }
		float gft = P8_NIL, gfn = 0, sst = P8_NIL, ssn = 0, ct = P8_NIL, cn = 0;
		entity gfe = NULL, sse = NULL, ce = NULL;
		if (cnt > 0) { p8_getslot(tmp, 0); gft = p8_t; gfn = p8_n; gfe = p8_e; }
		if (cnt > 1) { p8_getslot(tmp, 1); sst = p8_t; ssn = p8_n; sse = p8_e; }
		if (cnt > 2) { p8_getslot(tmp, 2); ct = p8_t; cn = p8_n; ce = p8_e; }
		p8_release(tmp);
		for (;;)
		{
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			entity args = p8_frame();
			args.p8_s0t = sst; args.p8_s0n = ssn; args.p8_s0e = sse; args.p8_s1t = ct; args.p8_s1n = cn; args.p8_s1e = ce;
			p8_call(gft, gfn, gfe, args, 2); if (p8_flow) return;
			if (p8_rc == 0 || p8_t == P8_NIL) break;
			ct = p8_t; cn = p8_n; ce = p8_e;
			float rc = p8_rc; k = 0;
			for (s = n.p8_a; s; s = s.p8_nx)
			{
				if (k == 0) p8_declare(fr, s, ct, cn, ce);
				else if (k < rc) { p8_getslot(p8_rf, k); p8_declare(fr, s, p8_t, p8_n, p8_e); }
				else p8_declare(fr, s, P8_NIL, 0, NULL);
				k += 1;
			}
			p8_execblock(n.p8_d, fr);
			if (p8_flow) { if (p8_flow == 1) { p8_flow = 0; break; } return; }
		}
		return;
	}
	if (op == O_DO) { p8_execblock(n.p8_a, fr); return; }
	if (op == O_REPEAT)
	{
		for (;;)
		{
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_execblock(n.p8_a, fr);
			if (p8_flow) { if (p8_flow == 1) { p8_flow = 0; break; } return; }
			p8_eval(n.p8_b); if (p8_flow) return;
			if (p8_truthy(p8_t, p8_n)) break;
		}
		return;
	}
	if (op == O_BREAK) { p8_flow = 1; return; }
	if (op == O_GOTO) { p8_flow = 3; p8_golab = n.p8_k; return; }
	if (op == O_LABEL) return;
	p8_err(strcat("statement ", ftos(op)));
}

// ---- the screen, the sprite sheet and the map (pico-8.mjs machine, pixel for pixel)
// a row is an entity whose slot fields hold its 128 pixels (pixel x in slot x / 2, t for even x, n for odd)
float p8_pxg(entity row, float x) { p8_slotf(floor(x / 2)); if (x & 1) return row.(p8_gfn); return row.(p8_gft); }
void p8_pxs(entity row, float x, float v) { p8_slotf(floor(x / 2)); if (x & 1) row.(p8_gfn) = v; else row.(p8_gft) = v; }
float p8_fillbit(float sx, float sy)
{
	float bx = sx & 3, by = sy & 3;
	return (p8_fillp_mask & pow(2, 15 - (by * 4 + bx))) != 0;
}
void p8_putpx(float sx, float sy, float col)
{
	if (p8_scr_page == 0) { p8_pxs(p8_gfx[sy], sx, col); return; }
	p8_pxs(p8_rows[sy], sx, col); p8_dirty[sy] = 1;
}
void p8_pset(float x, float y, float c)
{
	x = floor(x) - p8_camx; y = floor(y) - p8_camy;
	if (x < p8_clx0 || y < p8_cly0 || x >= p8_clx1 || y >= p8_cly1) return;
	p8_putpx(x, y, p8_dpal[floor(c) & 15] & 15);
}
void p8_pset_fill(float x, float y, float c)
{
	x = floor(x) - p8_camx; y = floor(y) - p8_camy;
	if (x < p8_clx0 || y < p8_cly0 || x >= p8_clx1 || y >= p8_cly1) return;
	float ci = floor(c);
	if (p8_fillp_mask != 0 && p8_fillbit(x, y))
	{
		if (p8_fillp_trans) return;
		p8_putpx(x, y, p8_dpal[floor(ci / 16) & 15] & 15);
	}
	else p8_putpx(x, y, p8_dpal[ci & 15] & 15);
}
float p8_pget(float x, float y) { if (x < 0 || y < 0 || x > 127 || y > 127) return 0; return p8_pxg(((p8_scr_page == 0) ? p8_gfx[y] : p8_rows[y]), x); }
float p8_sget(float x, float y) { if (x < 0 || y < 0 || x > 127 || y > 127) return 0; return p8_pxg(((p8_gfx_page == 96) ? p8_rows[y] : p8_gfx[y]), x); }
void p8_hspan(float x0, float x1, float y, float c)
{
	if (x0 > x1) { float t = x0; x0 = x1; x1 = t; }
	for (float x = x0; x <= x1; ++x) p8_pset_fill(x, y, c);
}
void p8_rectfill(float x0, float y0, float x1, float y1, float c)
{
	float t;
	x0 = floor(x0); y0 = floor(y0); x1 = floor(x1); y1 = floor(y1);
	if (x0 > x1) { t = x0; x0 = x1; x1 = t; }
	if (y0 > y1) { t = y0; y0 = y1; y1 = t; }
	float a = max(x0 - p8_camx, p8_clx0), b = min(x1 - p8_camx, p8_clx1 - 1), top = max(y0 - p8_camy, p8_cly0), u = min(y1 - p8_camy, p8_cly1 - 1);
	if (p8_fillp_mask == 0)
	{
		float cc = p8_dpal[floor(c) & 15] & 15;
		for (float y = top; y <= u; ++y)
		{
			entity r = ((p8_scr_page == 0) ? p8_gfx[y] : p8_rows[y]);
			for (float x = a; x <= b; ++x) p8_pxs(r, x, cc);
			if (p8_scr_page != 0) p8_dirty[y] = 1;
		}
	}
	else
	{
		float ci = floor(c), c0 = p8_dpal[ci & 15] & 15, c1 = p8_dpal[floor(ci / 16) & 15] & 15;
		for (float y = top; y <= u; ++y)
		{
			entity r = ((p8_scr_page == 0) ? p8_gfx[y] : p8_rows[y]);
			for (float x = a; x <= b; ++x)
			{
				if (p8_fillbit(x, y)) { if (!p8_fillp_trans) p8_pxs(r, x, c1); }
				else p8_pxs(r, x, c0);
			}
			if (p8_scr_page != 0) p8_dirty[y] = 1;
		}
	}
}
void p8_line(float x0, float y0, float x1, float y1, float c)
{
	x0 = floor(x0); y0 = floor(y0); x1 = floor(x1); y1 = floor(y1);
	float dx = fabs(x1 - x0), dy = -fabs(y1 - y0), sx = ((x0 < x1) ? 1 : -1), sy = ((y0 < y1) ? 1 : -1), err = dx + dy;
	for (float k = 0; k < 512; ++k)
	{
		p8_pset_fill(x0, y0, c); if (x0 == x1 && y0 == y1) break;
		float e2 = 2 * err; if (e2 >= dy) { err += dy; x0 += sx; } if (e2 <= dx) { err += dx; y0 += sy; }
	}
	p8_line_x = x1; p8_line_y = y1; p8_line_valid = 1;
}
void p8_circle(float cx, float cy, float r, float c, float fill)
{
	cx = floor(cx); cy = floor(cy); r = floor(r); if (r < 0) return;
	float x = r, y = 0, err = 1 - r;
	while (x >= y)
	{
		if (fill) { p8_hspan(cx - x, cx + x, cy + y, c); p8_hspan(cx - x, cx + x, cy - y, c); p8_hspan(cx - y, cx + y, cy + x, c); p8_hspan(cx - y, cx + y, cy - x, c); }
		else { p8_pset_fill(cx + x, cy + y, c); p8_pset_fill(cx - x, cy + y, c); p8_pset_fill(cx + x, cy - y, c); p8_pset_fill(cx - x, cy - y, c); p8_pset_fill(cx + y, cy + x, c); p8_pset_fill(cx - y, cy + x, c); p8_pset_fill(cx + y, cy - x, c); p8_pset_fill(cx - y, cy - x, c); }
		y += 1;
		if (err < 0) err += 2 * y + 1; else { x -= 1; err += 2 * (y - x) + 1; }
	}
}
void p8_oval(float x0, float y0, float x1, float y1, float c, float fill)
{
	float t;
	x0 = floor(x0); y0 = floor(y0); x1 = floor(x1); y1 = floor(y1);
	if (x0 > x1) { t = x0; x0 = x1; x1 = t; }
	if (y0 > y1) { t = y0; y0 = y1; y1 = t; }
	float cx = (x0 + x1) * 0.5, cy = (y0 + y1) * 0.5, rx = (x1 - x0) * 0.5, ry = (y1 - y0) * 0.5;
	if (rx <= 0 && ry <= 0) { p8_pset_fill(x0, y0, c); return; }
	if (ry <= 0) { p8_hspan(x0, x1, y0, c); return; }
	for (float y = y0; y <= y1; ++y)
	{
		float dy = (y - cy) / (ry + 0.25);
		float tt = 1 - dy * dy;
		if (tt < 0) continue;
		float dx = floor(rx * sqrt(tt) + 0.5);
		float lx = max(x0, floor(cx - dx + 0.5)), hx = min(x1, floor(cx + dx + 0.5));
		if (fill) p8_hspan(lx, hx, y, c);
		else { p8_pset_fill(lx, y, c); p8_pset_fill(hx, y, c); }
	}
}
void p8_blit(float sx, float sy, float sw, float sh, float dx, float dy, float dw, float dh, float fx, float fy)
{
	sx = floor(sx); sy = floor(sy); sw = floor(sw); sh = floor(sh); dx = floor(dx); dy = floor(dy); dw = floor(dw); dh = floor(dh);
	if (dw <= 0 || dh <= 0 || sw <= 0 || sh <= 0) return;
	float j0 = max(0, p8_cly0 + p8_camy - dy), j1 = min(dh, p8_cly1 + p8_camy - dy);
	float i0 = max(0, p8_clx0 + p8_camx - dx), i1 = min(dw, p8_clx1 + p8_camx - dx);
	for (float j = j0; j < j1; ++j)
	{
		float v = floor((j * sh) / dh); if (fy) v = sh - 1 - v;
		float py = sy + v; if (py < 0 || py >= 128) continue;
		entity row = ((p8_gfx_page == 96) ? p8_rows[py] : p8_gfx[py]);
		for (float i = i0; i < i1; ++i)
		{
			float u = floor((i * sw) / dw); if (fx) u = sw - 1 - u;
			float px = sx + u; if (px < 0 || px >= 128) continue;
			float c = p8_pxg(row, px); if (p8_palt[c]) continue;
			p8_pset(dx + i, dy + j, c);
		}
	}
}
void p8_spr(float n, float x, float y, float w, float h, float fx, float fy)
{
	n = floor(n); if (n < 0 || n > 255) return;
	p8_blit((n - 16 * floor(n / 16)) * 8, floor(n / 16) * 8, w * 8, h * 8, x, y, w * 8, h * 8, fx, fy);
}
float p8_mget(float x, float y)
{
	x = floor(x); y = floor(y); if (x < 0 || y < 0 || x >= 128 || y >= 64) return 0;
	if (y < 32) return p8_pxg(p8_maprow[y], x);
	float i = (y - 32) * 128 + x, px = (i - 64 * floor(i / 64)) * 2, py = 64 + floor(i / 64);
	return p8_pxg(p8_gfx[py], px) + 16 * p8_pxg(p8_gfx[py], px + 1);
}
void p8_mset(float x, float y, float v)
{
	x = floor(x); y = floor(y); v = floor(v) & 255; if (x < 0 || y < 0 || x >= 128 || y >= 64) return;
	if (y < 32) { p8_pxs(p8_maprow[y], x, v); return; }
	float i = (y - 32) * 128 + x, px = (i - 64 * floor(i / 64)) * 2, py = 64 + floor(i / 64);
	p8_pxs(p8_gfx[py], px, v & 15); p8_pxs(p8_gfx[py], px + 1, floor(v / 16));
}
void p8_map(float cx, float cy, float sx, float sy, float cw, float ch, float layers)
{
	cx = floor(cx); cy = floor(cy); cw = floor(cw); ch = floor(ch); layers = floor(layers);
	for (float j = 0; j < ch; ++j)
	{
		float ty = floor(sy) + j * 8 - p8_camy; if (ty + 8 <= p8_cly0 || ty >= p8_cly1) continue;   // a row of tiles off the screen
		for (float i = 0; i < cw; ++i)
		{
			float tx = floor(sx) + i * 8 - p8_camx; if (tx + 8 <= p8_clx0 || tx >= p8_clx1) continue;
			float t = p8_mget(cx + i, cy + j); if (!t) continue;
			if (layers && (p8_gff[t] & layers) != layers) continue;
			p8_spr(t, sx + i * 8, sy + j * 8, 1, 1, 0, 0);
		}
	}
}
float p8_glyph(float ch, float x, float y, float c, float sx, float sy, float bg)
{
	float w = ((ch < 128) ? 4 : 8) * sx;
	if (bg >= 0) p8_rectfill(x, y, x + w - 1, y + 6 * sy - 1, bg);
	for (float r = 0; r < 5; ++r)
	{
		float bits = p8_font[ch * 5 + r];
		for (float k = 0; k < 8 && bits; ++k)
		{
			if (bits & 1)
			{
				for (float dy = 0; dy < sy; ++dy)
					for (float dx = 0; dx < sx; ++dx)
						p8_pset(x + k * sx + dx, y + r * sy + dy, c);
			}
			bits = floor(bits / 2);
		}
	}
	return w;
}
float p8_print(string s, float x, float y, float c)
{
	float xx = floor(x), yy = floor(y), n = strlen(s), fg = c, bg = -1, sx = 1, sy = 1;
	for (float k = 0; k < n; ++k)
	{
		float ch = str2chr(s, k);
		if (ch == 10) { xx = floor(x); yy += 6 * sy; continue; }
		if (ch == 8) { xx -= 4 * sx; continue; }
		if (ch == 12 && k + 1 < n) { k += 1; float h = p8_digit(str2chr(s, k)); if (h >= 0) { fg = h; p8_pen = h; } continue; }
		if (ch == 2 && k + 1 < n) { k += 1; float h = p8_digit(str2chr(s, k)); if (h >= 0) bg = h; continue; }
		if (ch == 6 && k + 1 < n)
		{
			k += 1; float cmd = str2chr(s, k), off = 0;
			if (cmd == 45 && k + 1 < n) { off = 1; k += 1; cmd = str2chr(s, k); }
			if (cmd == 119) sx = ((off) ? 1 : 2);
			else if (cmd == 116) sy = ((off) ? 1 : 2);
			else if (cmd == 112) { sx = ((off) ? 1 : 2); sy = ((off) ? 1 : 2); }
			else if (cmd == 105) { float tmp = fg; fg = ((bg >= 0) ? bg : 0); bg = tmp; }
			continue;
		}
		if (ch < 16) continue;
		xx += p8_glyph(ch & 255, xx, yy, fg, sx, sy, bg);
	}
	return xx;
}
// memory, including draw-state & screen-target RAM (0x5f00..0x5f55)
entity p8_user_rows[54];
float p8_peek(float a)
{
	a = floor(a) & 65535; float i;
	if (a < 8192) { i = a - 64 * floor(a / 64); float y = floor(a / 64); return p8_pxg(p8_gfx[y], i * 2) + 16 * p8_pxg(p8_gfx[y], i * 2 + 1); }
	if (a < 12288) { i = a - 8192; if (i < 4096) return p8_pxg(p8_maprow[floor(i / 128)], i - 128 * floor(i / 128)); return p8_mget(i - 128 * floor(i / 128), floor(i / 128)); }
	if (a < 12544) return p8_gff[a - 12288];
	if (a >= 17152 && a < 24064) { i = a - 17152; return p8_pxg(p8_user_rows[floor(i / 128)], i & 127); }
	if (a >= 24320 && a < 24336) return (p8_dpal[a - 24320] & 15) + ((p8_palt[a - 24320]) ? 16 : 0);
	if (a >= 24336 && a < 24352) { float sv = p8_spal[a - 24336]; return ((sv >= 16) ? 128 + (sv - 16) : sv); }
	if (a == 24352) return p8_clx0;
	if (a == 24353) return p8_cly0;
	if (a == 24354) return p8_clx1;
	if (a == 24355) return p8_cly1;
	if (a == 24357) return floor(p8_pen) & 255;
	if (a == 24358) return floor(p8_curx) & 255;
	if (a == 24359) return floor(p8_cury) & 255;
	if (a == 24360) return floor(p8_camx) & 255;
	if (a == 24361) { float u = floor(p8_camx); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a == 24362) return floor(p8_camy) & 255;
	if (a == 24363) { float u = floor(p8_camy); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a == 24404) return p8_gfx_page;
	if (a == 24405) return p8_scr_page;
	if (a >= 24576 && a < 32768) { i = a - 24576; float x = (i - 64 * floor(i / 64)) * 2, y = floor(i / 64); return p8_pxg(p8_rows[y], x) + 16 * p8_pxg(p8_rows[y], x + 1); }
	return 0;
}
void p8_poke(float a, float v)
{
	a = floor(a) & 65535; v = floor(v) & 255; float i, x, y, u;
	if (a < 8192) { i = a - 64 * floor(a / 64); y = floor(a / 64); p8_pxs(p8_gfx[y], i * 2, v & 15); p8_pxs(p8_gfx[y], i * 2 + 1, floor(v / 16)); }
	else if (a < 12288) { i = a - 8192; if (i < 4096) p8_pxs(p8_maprow[floor(i / 128)], i - 128 * floor(i / 128), v); else p8_poke(i - 4096 + 4096, v); }
	else if (a < 12544) p8_gff[a - 12288] = v;
	else if (a >= 17152 && a < 24064) { i = a - 17152; p8_pxs(p8_user_rows[floor(i / 128)], i & 127, v); }
	else if (a >= 24320 && a < 24336) { p8_dpal[a - 24320] = v & 15; p8_palt[a - 24320] = ((v & 16) != 0); }
	else if (a >= 24336 && a < 24352) p8_spal[a - 24336] = ((v & 128) ? 16 + (v & 15) : (v & 15));
	else if (a == 24352) p8_clx0 = min(128, v);
	else if (a == 24353) p8_cly0 = min(128, v);
	else if (a == 24354) p8_clx1 = min(128, v);
	else if (a == 24355) p8_cly1 = min(128, v);
	else if (a == 24357) p8_pen = v;
	else if (a == 24358) p8_curx = v;
	else if (a == 24359) p8_cury = v;
	else if (a == 24360) { u = floor(p8_camx); if (u < 0) u += 65536; u = floor(u / 256) * 256 + v; p8_camx = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24361) { u = (floor(p8_camx) & 255) + v * 256; p8_camx = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24362) { u = floor(p8_camy); if (u < 0) u += 65536; u = floor(u / 256) * 256 + v; p8_camy = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24363) { u = (floor(p8_camy) & 255) + v * 256; p8_camy = ((u >= 32768) ? u - 65536 : u); }
	else if (a == 24404) p8_gfx_page = v;
	else if (a == 24405) p8_scr_page = v;
	else if (a >= 24576 && a < 32768) { i = a - 24576; x = (i - 64 * floor(i / 64)) * 2; y = floor(i / 64); p8_pxs(p8_rows[y], x, v & 15); p8_pxs(p8_rows[y], x + 1, floor(v / 16)); p8_dirty[y] = 1; }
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
entity p8_typestr[6];
float p8_N(float t, float n, entity e)   // an argument as a number: a number, bool, or a string that reads as one, else 0
{
	if (t == P8_NUM) return n;
	if (t == P8_BOOL) return ((n) ? 1 : 0);
	if (t == P8_STR) { p8_tonum(e.p8_str); if (p8_t == P8_NUM) return p8_n; }
	return 0;
}
void p8_none() { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
float p8_rawequal(float at, float an, entity ae, float bt, float bn, entity be)
{
	if (at != bt) return false;
	if (at == P8_STR) return ae.p8_str == be.p8_str;
	if (at == P8_NUM || at == P8_BOOL) return an == bn;
	if (at == P8_BUI) return an == bn && ae == be;
	return ae == be;
}
float p8_rnd() { float v = p8_seed * 75 + 74; v = v - 65537 * floor(v / 65537); if (v < 0) v += 65537; if (v >= 65537) v -= 65537; p8_seed = v; return v / 65537; }
float p8_tget_num(entity t, float k) { p8_rawget(t, P8_NUM, k, NULL); return p8_t; }
void p8_removeat(entity t, float at)   // t[at] out, the rest down one; its value left in p8_t
{
	p8_rawget(t, P8_NUM, at, NULL); float vt = p8_t, vn = p8_n; entity ve = p8_e;
	float n = t.p8_len;
	for (float k = at; k < n; ++k) { p8_rawget(t, P8_NUM, k + 1, NULL); p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); }
	p8_rawset(t, P8_NUM, n, NULL, P8_NIL, 0, NULL);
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
	if (id == B_PSET) { if (a.p8_s2t != P8_NIL) p8_pen = p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e); p8_pset(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_pen); p8_none(); return; }
	if (id == B_RECTFILL || id == B_RECT)
	{
		if (a.p8_s4t != P8_NIL) p8_pen = p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e);
		float x0 = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), y0 = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), x1 = p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), y1 = p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e);
		if (id == B_RECTFILL) p8_rectfill(x0, y0, x1, y1, p8_pen);
		else { p8_rectfill(x0, y0, x1, y0, p8_pen); p8_rectfill(x0, y1, x1, y1, p8_pen); p8_rectfill(x0, y0, x0, y1, p8_pen); p8_rectfill(x1, y0, x1, y1, p8_pen); }
		p8_none(); return;
	}
	if (id == B_CLS)
	{
		c = floor(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0)) & 15;
		for (y = 0; y < 128; ++y)
		{
			entity r = ((p8_scr_page == 0) ? p8_gfx[y] : p8_rows[y]);
			for (x = 0; x < 128; ++x) p8_pxs(r, x, c);
			if (p8_scr_page != 0) p8_dirty[y] = 1;
		}
		p8_curx = p8_cury = 0; p8_none(); return;
	}
	if (id == B_PRINT)
	{
		string s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		if (a.p8_s1t != P8_NIL && a.p8_s2t != P8_NIL)
		{
			p8_curx = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)); p8_cury = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
			if (a.p8_s3t != P8_NIL) p8_pen = p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e);
			p8_retn(p8_print(s, p8_curx, p8_cury, p8_pen)); return;
		}
		if (a.p8_s1t != P8_NIL) p8_pen = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
		float e = p8_print(s, p8_curx, p8_cury, p8_pen), lines = 1;
		for (k = 0; k < strlen(s); ++k) if (str2chr(s, k) == 10) lines += 1;
		p8_cury += 6 * lines; p8_retn(e); return;
	}
	if (id == B_LINE)
	{
		if (argc == 0) { p8_line_valid = 0; p8_none(); return; }
		if (argc <= 3)
		{
			if (a.p8_s2t != P8_NIL) p8_pen = p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e);
			float nx = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), ny = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
			if (p8_line_valid) p8_line(p8_line_x, p8_line_y, nx, ny, p8_pen);
			else { p8_line_x = floor(nx); p8_line_y = floor(ny); p8_line_valid = 1; }
			p8_none(); return;
		}
		if (a.p8_s4t != P8_NIL) p8_pen = p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e);
		p8_line(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e), p8_pen);
		p8_none(); return;
	}
	if (id == B_CIRC || id == B_CIRCFILL) { if (a.p8_s3t != P8_NIL) p8_pen = p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e); p8_circle(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 4), p8_pen, id == B_CIRCFILL); p8_none(); return; }
	if (id == B_OVAL || id == B_OVALFILL) { if (a.p8_s4t != P8_NIL) p8_pen = p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e); p8_oval(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e), p8_pen, id == B_OVALFILL); p8_none(); return; }
	if (id == B_RRECT || id == B_RRECTFILL)
	{
		if (a.p8_s5t != P8_NIL) p8_pen = p8_N(a.p8_s5t, a.p8_s5n, a.p8_s5e);
		float rx0 = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), ry0 = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
		float rx1 = rx0 + p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e) - 1, ry1 = ry0 + p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e) - 1;
		if (id == B_RRECTFILL) p8_rectfill(rx0, ry0, rx1, ry1, p8_pen);
		else { p8_rectfill(rx0, ry0, rx1, ry0, p8_pen); p8_rectfill(rx0, ry1, rx1, ry1, p8_pen); p8_rectfill(rx0, ry0, rx0, ry1, p8_pen); p8_rectfill(rx1, ry0, rx1, ry1, p8_pen); }
		p8_none(); return;
	}
	if (id == B_MAP) { p8_map(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, 0), p8_D(a.p8_s4t, a.p8_s4n, a.p8_s4e, 128), p8_D(a.p8_s5t, a.p8_s5n, a.p8_s5e, 32), p8_D(a.p8_s6t, a.p8_s6n, a.p8_s6e, 0)); p8_none(); return; }
	if (id == B_SSPR)
	{
		float sw = p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e), sh = p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e);
		p8_blit(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), sw, sh, p8_N(a.p8_s4t, a.p8_s4n, a.p8_s4e), p8_N(a.p8_s5t, a.p8_s5n, a.p8_s5e), p8_D(a.p8_s6t, a.p8_s6n, a.p8_s6e, sw), p8_D(a.p8_s7t, a.p8_s7n, a.p8_s7e, sh), p8_truthy(a.p8_s8t, a.p8_s8n), p8_truthy(a.p8_s9t, a.p8_s9n));
		p8_none(); return;
	}
	if (id == B_PGET) { x = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) - p8_camx; y = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) - p8_camy; p8_retn(p8_pget(x, y)); return; }
	if (id == B_MGET) { p8_retn(p8_mget(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e))); return; }
	if (id == B_MSET) { p8_mset(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e), p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)); p8_none(); return; }
	if (id == B_FGET)
	{
		float fv = p8_gff[floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 255];
		if (a.p8_s1t == P8_NIL) p8_retn(fv); else p8_retb((fv & pow(2, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 7)) != 0);
		return;
	}
	if (id == B_FSET)
	{
		float fn = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 255;
		if (a.p8_s2t == P8_NIL) p8_gff[fn] = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 255;
		else { float fb = pow(2, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 7), fo = p8_gff[fn]; p8_gff[fn] = ((p8_truthy(a.p8_s2t, a.p8_s2n)) ? (fo | fb) : fo - (fo & fb)); }
		p8_none(); return;
	}
	if (id == B_SGET) { p8_retn(p8_sget(floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)), floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)))); return; }
	if (id == B_SSET)
	{
		x = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); y = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
		if (x >= 0 && y >= 0 && x < 128 && y < 128) p8_pxs(p8_gfx[y], x, floor(p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, p8_pen)) & 15);
		p8_none(); return;
	}
	if (id == B_COLOR) { float op = p8_pen; p8_pen = p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 6); p8_retn(op); return; }
	if (id == B_CURSOR)
	{
		float ox = p8_curx, oy = p8_cury;
		p8_curx = floor(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0)); p8_cury = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
		if (a.p8_s2t != P8_NIL) p8_pen = p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e);
		a.p8_s0t = P8_NUM; a.p8_s0n = ox; a.p8_s0e = NULL; a.p8_s1t = P8_NUM; a.p8_s1n = oy; a.p8_s1e = NULL;
		p8_result_frame(a, 2); return;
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
		if (a.p8_s0t == P8_NIL) { p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128; }
		else
		{
			x = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); y = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
			float w = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)), h = floor(p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e));
			p8_clx0 = max(0, x); p8_cly0 = max(0, y); p8_clx1 = min(128, x + w); p8_cly1 = min(128, y + h);
		}
		p8_none(); return;
	}
	if (id == B_PAL)
	{
		if (a.p8_s0t == P8_NIL) { for (k = 0; k < 16; ++k) { p8_dpal[k] = k; p8_spal[k] = k; p8_palt[k] = (k == 0); } p8_none(); return; }
		if (a.p8_s0t == P8_TAB)
		{
			float scr = (p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0) == 1);
			entity pt = a.p8_s0e;
			for (k = 0; k < pt.p8_i1; ++k)
			{
				p8_slotf(32 + k); float avt = pt.(p8_gft);
				if (avt)
				{
					float ci = k & 15, cv = floor(p8_N(avt, pt.(p8_gfn), pt.(p8_gfe)));
					if (scr) p8_spal[ci] = ((cv & 128) ? 16 + (cv & 15) : (cv & 15));
					else p8_dpal[ci] = cv & 15;
				}
			}
			for (k = 0; k < pt.p8_i0; ++k)
			{
				p8_slotf(k); float ikt = pt.(p8_gft), ikn = pt.(p8_gfn);
				p8_slotf(16 + k); float ivt = pt.(p8_gft), ivn = pt.(p8_gfn); entity ive = pt.(p8_gfe);
				if (ikt == P8_NUM && ivt)
				{
					float ci = floor(ikn) & 15, cv = floor(p8_N(ivt, ivn, ive));
					if (scr) p8_spal[ci] = ((cv & 128) ? 16 + (cv & 15) : (cv & 15));
					else p8_dpal[ci] = cv & 15;
				}
			}
			for (entity en = pt.p8_first; en; en = en.p8_lnx) if (en.p8_kt == P8_NUM && en.p8_vt)
			{
				float ci = floor(en.p8_kn) & 15, cv = floor(p8_N(en.p8_vt, en.p8_vn, en.p8_ve));
				if (scr) p8_spal[ci] = ((cv & 128) ? 16 + (cv & 15) : (cv & 15));
				else p8_dpal[ci] = cv & 15;
			}
			p8_none(); return;
		}
		if (a.p8_s1t == P8_NIL)
		{
			if (p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e) == 1) { for (k = 0; k < 16; ++k) p8_spal[k] = k; }
			else { for (k = 0; k < 16; ++k) { p8_dpal[k] = k; p8_palt[k] = (k == 0); } }
			p8_none(); return;
		}
		float c0 = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 15, c1 = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
		if (p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0) == 1) p8_spal[c0] = ((c1 & 128) ? 16 + (c1 & 15) : (c1 & 15));
		else p8_dpal[c0] = c1 & 15;
		p8_none(); return;
	}
	if (id == B_PALT)
	{
		if (a.p8_s0t == P8_NIL) { for (k = 0; k < 16; ++k) p8_palt[k] = (k == 0); p8_none(); return; }
		if (a.p8_s1t == P8_NIL) { float m = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); for (k = 0; k < 16; ++k) p8_palt[k] = ((m & pow(2, 15 - k)) != 0); p8_none(); return; }
		p8_palt[floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 15] = p8_truthy(a.p8_s1t, a.p8_s1n); p8_none(); return;
	}
	if (id == B_FILLP)
	{
		float p = p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0);
		p8_tohilo(p);
		p8_fillp_mask = p8_hi & 65535;
		p8_fillp_trans = ((p8_lo & 32768) != 0);
		p8_none(); return;
	}
	p8_none();
}
float p8_held(float i) { if (i == 0) return p8_held0; if (i == 1) return p8_held1; if (i == 2) return p8_held2; if (i == 3) return p8_held3; if (i == 4) return p8_held4; return p8_held5; }
float p8_pressed(float i) { float h = p8_held(i); if (h == 1) return true; if (h > 15) { h = h - 15; return (h - 4 * floor(h / 4)) == 1; } return false; }
float p8_num_builtins(float id, entity a, float argc)   // true when id was one of these
{
	float x = p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e), y, z, i, k;
	if (id == B_BTN || id == B_BTNP)
	{
		if (a.p8_s0t == P8_NIL)
		{
			if (id == B_BTN) { p8_retn(p8_buttons); return true; }
			float m = 0; for (k = 0; k < 6; ++k) if (p8_pressed(k)) m += pow(2, k);
			p8_retn(m); return true;
		}
		i = floor(x);
		if (i < 0 || i >= 6 || p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0) != 0) { p8_retb(0); return true; }
		p8_retb(((id == B_BTN) ? ((p8_buttons & pow(2, i)) != 0) : p8_pressed(i))); return true;
	}
	if (id == B_RND)
	{
		if (a.p8_s0t == P8_TAB)
		{
			entity t = a.p8_s0e; if (!t.p8_len) { p8_none(); p8_rc = 1; return true; }
			p8_rawget(t, P8_NUM, 1 + floor(p8_rnd() * t.p8_len), NULL); p8_rc = 1; return true;
		}
		p8_retn(p8_fix(p8_rnd() * p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 1))); return true;
	}
	if (id == B_FLR) { p8_retn(p8_fix(floor(x))); return true; }
	if (id == B_MIN || id == B_MAX)
	{
		x = p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0); y = p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0);
		p8_retn(((id == B_MIN) ? ((x < y) ? x : y) : ((x > y) ? x : y))); return true;
	}
	if (id == B_MID)
	{
		x = p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0); y = p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0); z = p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0);
		if (x > y) p8_retn(((y > z) ? y : ((x < z) ? x : z))); else p8_retn(((x > z) ? x : ((y < z) ? y : z)));
		return true;
	}
	if (id == B_SIN) { p8_retn(p8_fix(-sin(x * 6.2831853))); return true; }
	if (id == B_COS) { p8_retn(p8_fix(cos(x * 6.2831853))); return true; }
	if (id == B_ABS) { p8_retn(p8_fix(fabs(x))); return true; }
	if (id == B_SGN) { p8_retn(((x < 0) ? -1 : 1)); return true; }
	if (id == B_SQRT) { p8_retn(((x <= 0) ? 0 : p8_fix(sqrt(x)))); return true; }
	if (id == B_CEIL) { p8_retn(p8_fix(ceil(x))); return true; }
	if (id == B_ATAN2)
	{
		y = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
		if (x == 0 && y == 0) { p8_retn(0.25); return true; }
		float v = atan2(-y, x) / 6.2831853; if (v < 0) v = v + 1;
		p8_retn(p8_fix(v)); return true;
	}
	y = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
	if (id == B_BAND) { p8_retn(p8_band(x, y)); return true; }
	if (id == B_BOR) { p8_retn(p8_bor(x, y)); return true; }
	if (id == B_BXOR) { p8_retn(p8_bxor(x, y)); return true; }
	if (id == B_BNOT) { p8_retn(p8_bnot(x)); return true; }
	if (id == B_SHL) { p8_retn(p8_shl(x, y)); return true; }
	if (id == B_SHR) { p8_retn(p8_shr(x, y)); return true; }
	if (id == B_LSHR) { p8_retn(p8_lshr(x, y)); return true; }
	if (id == B_ROTL) { p8_retn(p8_rotl(x, y)); return true; }
	if (id == B_ROTR) { p8_retn(p8_rotl(x, 32 - (floor(y) & 31))); return true; }
	if (id == B_SRAND)
	{
		i = floor(x); float m1 = i - 65537 * floor(i / 65537); if (m1 < 0) m1 += 65537; if (m1 >= 65537) m1 -= 65537;
		float sv = m1 * 31 + floor((x - i) * 65536); sv = sv - 65537 * floor(sv / 65537); if (sv < 0) sv += 65537; if (sv >= 65537) sv -= 65537;
		p8_seed = sv; p8_none(); return true;
	}
	if (id == B_TIME) { p8_retn(p8_fix(p8_frameno / max(30, p8_target_fps))); return true; }
	return false;
}
string p8_hex4(float v) { string h = "0123456789abcdef", o = ""; for (float k = 0; k < 4; ++k) { float d = v - 16 * floor(v / 16); o = strcat(substring(h, d, 1), o); v = floor(v / 16); } return o; }
void p8_call_simple(float ft, float fn, entity fe, float a0t, float a0n, entity a0e, float argc)
{
	entity args = p8_frame(); args.p8_s0t = a0t; args.p8_s0n = a0n; args.p8_s0e = a0e;
	p8_call(ft, fn, fe, args, argc);
}
void p8_data_builtins(float id, entity st, entity a, float argc)
{
	float k, i, j, n, cnt;
	entity t = a.p8_s0e;
	string s;
	if (id == B_SUB)
	{
		s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e); n = strlen(s);
		i = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 1)); j = ((a.p8_s2t == P8_NIL) ? n : floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)));
		if (i < 0) i = n + i + 1; if (j < 0) j = n + j + 1; if (i < 1) i = 1; if (j > n) j = n;
		p8_retstr(((i > j) ? "" : substring(s, i - 1, j - i + 1))); p8_rc = 1; return;
	}
	if (id == B_TONUM)
	{
		float fl = ((a.p8_s1t == P8_NUM) ? floor(a.p8_s1n) : 0);
		if (a.p8_s0t == P8_NUM) { p8_retn(a.p8_s0n); return; }
		if (a.p8_s0t == P8_BOOL) { p8_retn(((a.p8_s0n) ? 1 : 0)); return; }
		if (a.p8_s0t == P8_STR)
		{
			if (fl & 1)
				p8_tonum(strcat("0x", a.p8_s0e.p8_str));
			else
				p8_tonum(a.p8_s0e.p8_str);
			if (p8_t == P8_NIL && (fl & 4)) p8_retn(0);
			p8_rc = 1; return;
		}
		if (fl & 4) { p8_retn(0); return; }
		p8_none(); p8_rc = 1; return;
	}
	if (id == B_ADD)
	{
		if (a.p8_s0t != P8_TAB) { p8_none(); p8_rc = 1; return; }
		if (a.p8_s2t != P8_NIL)
		{
			float at = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
			for (k = t.p8_len; k >= at; --k) { p8_rawget(t, P8_NUM, k, NULL); p8_rawset(t, P8_NUM, k + 1, NULL, p8_t, p8_n, p8_e); }
			p8_rawset(t, P8_NUM, at, NULL, a.p8_s1t, a.p8_s1n, a.p8_s1e);
		}
		else p8_rawset(t, P8_NUM, t.p8_len + 1, NULL, a.p8_s1t, a.p8_s1n, a.p8_s1e);
		p8_rc = 1; p8_t = a.p8_s1t; p8_n = a.p8_s1n; p8_e = a.p8_s1e; return;
	}
	if (id == B_DEL)
	{
		if (a.p8_s0t != P8_TAB) { p8_none(); return; }
		for (k = 1; k <= t.p8_len; ++k)
		{
			p8_rawget(t, P8_NUM, k, NULL);
			if (p8_rawequal(p8_t, p8_n, p8_e, a.p8_s1t, a.p8_s1n, a.p8_s1e)) { p8_removeat(t, k); return; }
		}
		p8_none(); return;
	}
	if (id == B_DELI)
	{
		if (a.p8_s0t != P8_TAB || !t.p8_len) { p8_none(); return; }
		float di = ((a.p8_s1t == P8_NIL) ? t.p8_len : floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (di < 1 || di > t.p8_len) { p8_none(); return; }
		p8_removeat(t, di); return;
	}
	if (id == B_COUNT)
	{
		if (a.p8_s0t != P8_TAB) { p8_retn(0); return; }
		if (a.p8_s1t == P8_NIL) { p8_retn(t.p8_len); return; }
		cnt = 0; for (k = 1; k <= t.p8_len; ++k) { p8_rawget(t, P8_NUM, k, NULL); if (p8_rawequal(p8_t, p8_n, p8_e, a.p8_s1t, a.p8_s1n, a.p8_s1e)) cnt += 1; }
		p8_retn(cnt); return;
	}
	if (id == B_ALL)
	{
		entity ns = p8_alloc(8); ns.p8_i0 = ns.p8_i1 = 0;
		if (a.p8_s0t == P8_TAB) { ns.p8_st = t; ns.p8_i0 = 0; ns.p8_i1 = t.p8_len; } else ns.p8_st = NULL;
		p8_rc = 1; p8_t = P8_BUI; p8_n = B_ALLIT; p8_e = ns; return;
	}
	if (id == B_ALLIT) { if (!st || !st.p8_st) { p8_none(); return; } p8_allnext(st); return; }
	if (id == B_FOREACH)
	{
		float ft = a.p8_s1t, fn = a.p8_s1n; entity fe = a.p8_s1e;
		if (a.p8_s0t != P8_TAB) { p8_none(); return; }
		entity fst = p8_alloc(8); fst.p8_st = t; fst.p8_i0 = 0; fst.p8_i1 = t.p8_len;
		for (;;)
		{
			p8_allnext(fst); if (p8_rc == 0 || p8_t == P8_NIL) break;
			p8_call_simple(ft, fn, fe, p8_t, p8_n, p8_e, 1); if (p8_flow) return;
		}
		p8_none(); return;
	}
	if (id == B_NEXT)
	{
		if (a.p8_s0t != P8_TAB) { p8_err("bad argument to next"); return; }
		float ac = t.p8_i1, ic = t.p8_i0, start_a = -1, start_i = -1;
		entity en = NULL;
		if (a.p8_s1t == P8_NIL) { start_a = 0; start_i = 0; }
		else if (a.p8_s1t == P8_NUM && a.p8_s1n >= 0 && a.p8_s1n < 32 && a.p8_s1n == floor(a.p8_s1n))
		{
			if (a.p8_s1n < ac) { start_a = a.p8_s1n + 1; start_i = 0; }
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
		if (a.p8_s0t != P8_TAB) { p8_err(strcat("bad argument to pairs (table expected, got ", p8_typename(a.p8_s0t), ")")); return; }
		a.p8_s1t = a.p8_s0t; a.p8_s1n = a.p8_s0n; a.p8_s1e = a.p8_s0e;
		a.p8_s0t = P8_BUI; a.p8_s0n = B_NEXT; a.p8_s0e = NULL; a.p8_s2t = P8_NIL;
		p8_result_frame(a, 3); return;
	}
	if (id == B_IPAIRS)
	{
		a.p8_s1t = a.p8_s0t; a.p8_s1n = a.p8_s0n; a.p8_s1e = a.p8_s0e;
		a.p8_s0t = P8_BUI; a.p8_s0n = B_IPAIRSIT; a.p8_s0e = NULL; a.p8_s2t = P8_NUM; a.p8_s2n = 0; a.p8_s2e = NULL;
		p8_result_frame(a, 3); return;
	}
	if (id == B_IPAIRSIT)
	{
		i = a.p8_s1n + 1;
		p8_index(a.p8_s0t, a.p8_s0n, a.p8_s0e, P8_NUM, i, NULL); if (p8_flow) return;
		if (p8_t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		a.p8_s1t = p8_t; a.p8_s1n = p8_n; a.p8_s1e = p8_e; a.p8_s0t = P8_NUM; a.p8_s0n = i; a.p8_s0e = NULL;
		p8_result_frame(a, 2); return;
	}
	if (id == B_TOSTR)
	{
		if (a.p8_s0t == P8_NUM && a.p8_s1t != P8_NIL)
		{
			float fl = ((a.p8_s1t == P8_BOOL) ? ((a.p8_s1n) ? 1 : 0) : floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
			if (fl & 1)
			{
				p8_tohilo(a.p8_s0n);
				if (fl & 2) p8_retstr(strcat("0x", p8_hex4(p8_hi), p8_hex4(p8_lo)));
				else p8_retstr(strcat("0x", p8_hex4(p8_hi), ".", p8_hex4(p8_lo)));
				p8_rc = 1; return;
			}
		}
		if (a.p8_s0t == P8_STR) { p8_rc = 1; p8_t = P8_STR; p8_n = 0; p8_e = a.p8_s0e; return; }
		p8_retstr(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e)); p8_rc = 1; return;
	}
	if (id == B_CHR)
	{
		s = ""; for (k = 0; k < argc; ++k) { p8_getslot(a, k); s = strcat(s, chr2str(floor(p8_N(p8_t, p8_n, p8_e)) & 255)); }
		p8_retstr(s); p8_rc = 1; return;
	}
	if (id == B_ORD)
	{
		s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e); n = strlen(s);
		i = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 1));
		float ocnt = ((a.p8_s2t == P8_NIL) ? 1 : max(0, floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e))));
		if (ocnt <= 1)
		{
			if (ocnt == 1 && i >= 1 && i <= n) p8_retn(str2chr(s, i - 1));
			else { p8_none(); p8_rc = 1; }
			return;
		}
		entity ofr = p8_frame(); cnt = 0;
		for (k = 0; k < ocnt && cnt < 64; ++k)
		{
			float pos = i + k;
			if (pos >= 1 && pos <= n) { p8_setslot(ofr, cnt, P8_NUM, str2chr(s, pos - 1), NULL); cnt += 1; }
		}
		if (cnt > 0) p8_result_frame(ofr, cnt);
		else { p8_release(ofr); p8_none(); p8_rc = 1; }
		return;
	}
	if (id == B_SPLIT)
	{
		s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e); n = strlen(s);
		float conv = ((a.p8_s2t == P8_NIL) ? 1 : p8_truthy(a.p8_s2t, a.p8_s2n));
		entity out = p8_newtable(); float idx = 1; string part, sep = ",";
		float bynum = (a.p8_s1t == P8_NUM);
		if (a.p8_s1t != P8_NIL && !bynum) sep = p8_tostr(a.p8_s1t, a.p8_s1n, a.p8_s1e);
		float size = ((bynum) ? max(1, floor(a.p8_s1n)) : 1), from = 0, at;
		for (;;)
		{
			if (bynum || sep == "") { if (from >= n) break; part = substring(s, from, size); from += size; }
			else
			{
				at = strstrofs(s, sep, from);
				if (at < 0) { part = substring(s, from, n - from); from = n + 1; }
				else { part = substring(s, from, at - from); from = at + strlen(sep); }
			}
			float done = 0;
			if (conv) { p8_tonum(part); if (p8_t == P8_NUM) { p8_rawset(out, P8_NUM, idx, NULL, P8_NUM, p8_n, NULL); done = 1; } }
			if (!done) p8_rawset(out, P8_NUM, idx, NULL, P8_STR, 0, p8_newstr(part));
			idx += 1;
			if (!bynum && sep != "" && from > n) break;
		}
		p8_rc = 1; p8_t = P8_TAB; p8_n = 0; p8_e = out; return;
	}
	if (id == B_TYPE) { float ty = a.p8_s0t; if (ty > P8_FUN) ty = P8_FUN; p8_rc = 1; p8_t = P8_STR; p8_n = 0; p8_e = p8_typestr[ty]; return; }
	if (id == B_PRINTH)
	{
		s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e); LOG_INFOF("p8: %s", s);
		p8_outn += 1; for (k = 0; k < strlen(s); ++k) p8_outh = (p8_outh * 31 + str2chr(s, k)) - 65521 * floor((p8_outh * 31 + str2chr(s, k)) / 65521);
		p8_none(); return;
	}
	if (id == B_SETMETA) { if (a.p8_s0t == P8_TAB) t.p8_meta = ((a.p8_s1t == P8_TAB) ? a.p8_s1e : NULL); p8_rc = 1; p8_t = a.p8_s0t; p8_n = a.p8_s0n; p8_e = a.p8_s0e; return; }
	if (id == B_GETMETA) { if (a.p8_s0t == P8_TAB && t.p8_meta) { p8_rc = 1; p8_t = P8_TAB; p8_n = 0; p8_e = t.p8_meta; } else { p8_none(); p8_rc = 1; } return; }
	if (id == B_RAWGET) { p8_rawget(t, a.p8_s1t, a.p8_s1n, a.p8_s1e); p8_rc = 1; return; }
	if (id == B_RAWSET) { p8_rawset(t, a.p8_s1t, a.p8_s1n, a.p8_s1e, a.p8_s2t, a.p8_s2n, a.p8_s2e); p8_rc = 1; p8_t = a.p8_s0t; p8_n = a.p8_s0n; p8_e = a.p8_s0e; return; }
	if (id == B_RAWEQUAL) { p8_retb(p8_rawequal(a.p8_s0t, a.p8_s0n, a.p8_s0e, a.p8_s1t, a.p8_s1n, a.p8_s1e)); return; }
	if (id == B_RAWLEN) { p8_retn(((a.p8_s0t == P8_TAB) ? t.p8_len : strlen(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e)))); return; }
	if (id == B_SELECT)
	{
		if (a.p8_s0t == P8_STR && a.p8_s0e.p8_str == "#") { p8_retn(argc - 1); return; }
		i = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); if (i < 0) i = argc + i; if (i < 0) i = 0;
		entity sel = p8_frame(); cnt = 0;
		for (k = i; k < argc; ++k) { p8_getslot(a, k); p8_setslot(sel, cnt, p8_t, p8_n, p8_e); cnt += 1; }
		p8_result_frame(sel, cnt); return;
	}
	if (id == B_UNPACK)
	{
		if (a.p8_s0t != P8_TAB) { p8_err("bad argument to unpack"); return; }
		i = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 1)); j = ((a.p8_s2t == P8_NIL) ? t.p8_len : floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)));
		entity up = p8_frame(); cnt = 0;
		for (k = i; k <= j; ++k) { p8_rawget(t, P8_NUM, k, NULL); p8_setslot(up, cnt, p8_t, p8_n, p8_e); cnt += 1; }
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
	if (id == B_PEEK) { p8_retn(p8_peek(x)); return; }
	if (id == B_PEEK2) { p8_unop(6, P8_NUM, x, NULL); p8_rc = 1; return; }
	if (id == B_POKE) { for (k = 1; k < argc; ++k) { p8_getslot(a, k); p8_poke(x + k - 1, p8_N(p8_t, p8_n, p8_e)); } p8_none(); return; }
	if (id == B_POKE2) { float v2 = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 65535; p8_poke(x, v2 & 255); p8_poke(x + 1, floor(v2 / 256)); p8_none(); return; }
	if (id == B_MEMCPY || id == B_MEMSET)
	{
		float d = floor(x), src = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)); n = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
		if (id == B_MEMSET) { for (k = 0; k < n; ++k) p8_poke(d + k, p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)); p8_none(); return; }
		if (n > 0 && d > src) { for (k = n - 1; k >= 0; --k) p8_poke(d + k, p8_peek(src + k)); }   // the same as a copy through a buffer
		else for (k = 0; k < n; ++k) p8_poke(d + k, p8_peek(src + k));
		p8_none(); return;
	}
	if (id == B_PEEK4) { p8_unop(7, P8_NUM, x, NULL); p8_rc = 1; return; }
	if (id == B_POKE4) { p8_tohilo(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)); p8_poke(x, p8_lo & 255); p8_poke(x + 1, floor(p8_lo / 256)); p8_poke(x + 2, p8_hi & 255); p8_poke(x + 3, floor(p8_hi / 256)); p8_none(); return; }
	if (id == B_CARTDATA)
	{
		if (p8_cartdata_id != "") { p8_retb(0); return; }
		string raw = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		string safe = ""; float sl = min(48, strlen(raw));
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
		if (!p8_benching)
		{
			float fh = fopen(strcat("p8_save_", p8_cartdata_id, ".dat"), FILE_READ);
			if (fh >= 0)
			{
				for (k = 0; k < 64; ++k)
				{
					string ln = fgets(fh);
					if (!ln) break;
					tokenize_console(ln);
					p8_dmem[k] = p8_fromhilo(stof(argv(0)), stof(argv(1)));
				}
				fclose(fh);
			}
		}
		p8_retb(1); return;
	}
	if (id == B_DGET) { i = floor(x); p8_retn(((i >= 0 && i < 64) ? p8_dmem[i] : 0)); return; }
	if (id == B_DSET)
	{
		i = floor(x);
		if (i >= 0 && i < 64)
		{
			p8_dmem[i] = p8_fix(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
			if (p8_cartdata_id != "" && !p8_benching)
			{
				float fh = fopen(strcat("p8_save_", p8_cartdata_id, ".dat"), FILE_WRITE);
				if (fh >= 0)
				{
					for (k = 0; k < 64; ++k)
					{
						p8_tohilo(p8_dmem[k]);
						fputs(fh, sprintf("%.0f %.0f\n", p8_hi, p8_lo));
					}
					fclose(fh);
				}
			}
		}
		p8_none(); return;
	}
	if (id == B_SFX) { p8_sfx_play(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, -1), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, -1), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, 0)); p8_none(); return; }
	if (id == B_MUSIC) { p8_music_play(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, -1), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0)); p8_none(); return; }
	if (id == B_STOP)
	{
		if (a.p8_s0t != P8_NIL) p8_print(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, p8_curx), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, p8_cury), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, p8_pen));
		p8_stopped = 1; p8_none(); return;
	}
	if (id == B_RELOAD) { p8_reload(); p8_none(); return; }
	if (id == B_STAT)
	{
		float si = floor(x);
		if (si == 4 || si == 6) { p8_retstr(""); p8_rc = 1; return; }
		if (si == 7 || si == 8) { p8_retn(max(30, p8_target_fps)); return; }
		if (si == 57) { p8_retb(p8_audio_stat(57)); return; }
		if (si >= 46 && si <= 56) { p8_retn(p8_audio_stat(si)); return; }
		p8_retn(0); return;
	}
	p8_none();
}
void p8_builtin(float id, entity st, entity a, float argc)
{
	if (id == B_MAX && argc == 2 && a.p8_s0t == P8_NUM && a.p8_s1t == P8_NUM) { p8_t = P8_NUM; p8_n = ((a.p8_s0n > a.p8_s1n) ? a.p8_s0n : a.p8_s1n); p8_e = NULL; return; }
	p8_cleanargs(a, argc);
	if (id <= B_FILLP || (id >= B_OVAL && id <= B_RRECTFILL)) { p8_draw_builtins(id, a, argc); return; }
	if (id == B_NOTHING) { p8_none(); return; }
	if (id < B_TOSTR || id == B_TIME) { if (p8_num_builtins(id, a, argc)) return; }
	p8_data_builtins(id, st, a, argc);
}

// ---- garbage: what the globals do not reach, removed between frames
float p8_epoch;
entity p8_grays;
void p8_markv(float t, entity e)
{
	if (!e || (t != P8_STR && t != P8_TAB && t != P8_FUN && t != P8_CELL && t != P8_BUI)) return;
	if (e.p8_mark == p8_epoch) return;
	e.p8_mark = p8_epoch; e.p8_gray = p8_grays; p8_grays = e;
}
void p8_gc()
{
	float k;
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	p8_epoch += 1; p8_grays = NULL;
	p8_markv(P8_TAB, p8_G);
	while (p8_grays)
	{
		entity g = p8_grays; p8_grays = g.p8_gray;
		if (g.p8_kind == 3)
		{
			p8_markv(P8_TAB, g.p8_meta);
			for (k = 0; k < g.p8_i1; ++k) { p8_slotf(32 + k); p8_markv(g.(p8_gft), g.(p8_gfe)); }
			float ic = g.p8_i0;
			if (ic > 0)
			{
				p8_markv(g.p8_s0t, g.p8_s0e); p8_markv(g.p8_s16t, g.p8_s16e);
				if (ic > 1)
				{
					p8_markv(g.p8_s1t, g.p8_s1e); p8_markv(g.p8_s17t, g.p8_s17e);
					if (ic > 2)
					{
						p8_markv(g.p8_s2t, g.p8_s2e); p8_markv(g.p8_s18t, g.p8_s18e);
						if (ic > 3)
						{
							p8_markv(g.p8_s3t, g.p8_s3e); p8_markv(g.p8_s19t, g.p8_s19e);
							for (k = 4; k < ic; ++k)
							{
								p8_slotf(k); p8_markv(g.(p8_gft), g.(p8_gfe));
								p8_slotf(16 + k); p8_markv(g.(p8_gft), g.(p8_gfe));
							}
						}
					}
				}
			}
			for (entity en = g.p8_first; en; en = en.p8_lnx) { p8_markv(en.p8_kt, en.p8_ke); p8_markv(en.p8_vt, en.p8_ve); }
		}
		else if (g.p8_kind == 4) { for (entity u = g.p8_proto.p8_b; u; u = u.p8_nx) p8_markv(P8_CELL, g.(u.p8_pe)); }
		else if (g.p8_kind == 5) p8_markv(g.p8_vt, g.p8_ve);
		else if (g.p8_kind == 8) p8_markv(P8_TAB, g.p8_st);
	}
	entity keep = NULL, last = NULL; float alive = 0;
	for (entity e = p8_gall; e; )
	{
		entity nx = e.p8_gnx;
		if (e.p8_mark == p8_epoch) { e.p8_gnx = NULL; if (last) last.p8_gnx = e; else keep = e; last = e; alive += 1; }
		else
		{
			if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; for (entity en2 = e.p8_first; en2; ) { entity n2 = en2.p8_lnx; p8_unlink(en2); en2 = n2; } }
			else if (e.p8_kind == 2) strunzone(e.p8_str);
			p8_give(e);
		}
		e = nx;
	}
	p8_gall = keep; p8_gcount = alive; p8_galloc = 0; p8_gc_pending = 0;
}

// ---- a frame of the cart (pico-8.mjs frameStep)
void p8_guard_end()
{
	if (p8_flow == 4)
	{
		p8_haserr = 1; strcpy(p8_errline, p8_errmsg); LOG_INFOF("p8: error: %s", p8_errmsg);
		string s = strcat("error: ", p8_errmsg); p8_outn += 1;
		for (float k = 0; k < strlen(s); ++k) p8_outh = (p8_outh * 31 + str2chr(s, k)) - 65521 * floor((p8_outh * 31 + str2chr(s, k)) / 65521);
		p8_depth = 0;
	}
	p8_flow = 0; p8_fr = NULL;
	if (p8_rf) { p8_release(p8_rf); p8_rf = NULL; }
	p8_droptombs();
}
void p8_callglobal(entity name)
{
	p8_rawget(p8_G, P8_STR, 0, name);
	if (p8_t != P8_NIL) p8_call(p8_t, p8_n, p8_e, p8_frame(), 0);
}
entity p8_name_update60, p8_name_update, p8_name_draw, p8_name_init;
void p8_step(float mask)
{
	if (p8_haserr || p8_stopped) return;
	p8_buttons = mask & 63;
	p8_held0 = ((mask & 1) ? p8_held0 + 1 : 0); p8_held1 = ((mask & 2) ? p8_held1 + 1 : 0); p8_held2 = ((mask & 4) ? p8_held2 + 1 : 0);
	p8_held3 = ((mask & 8) ? p8_held3 + 1 : 0); p8_held4 = ((mask & 16) ? p8_held4 + 1 : 0); p8_held5 = ((mask & 32) ? p8_held5 + 1 : 0);
	if (!p8_started)
	{
		p8_started = 1; p8_steps = 0; p8_flow = 0;
		entity cl = p8_alloc(4); cl.p8_proto = p8_main;
		p8_call(P8_FUN, 0, cl, p8_frame(), 0);
		if (!p8_flow && !p8_stopped) p8_callglobal(p8_name_init);
		p8_guard_end();
	}
	if (p8_haserr || p8_stopped) return;
	p8_rawget(p8_G, P8_STR, 0, p8_name_update60);
	if (p8_t != P8_NIL) p8_target_fps = 60;
	else { p8_target_fps = 30; p8_rawget(p8_G, P8_STR, 0, p8_name_update); }
	float ut = p8_t, un = p8_n; entity ue = p8_e;
	p8_rawget(p8_G, P8_STR, 0, p8_name_draw);
	float dt = p8_t, dn = p8_n; entity de = p8_e;
	p8_steps = 0; p8_flow = 0;
	if (ut != P8_NIL) p8_call(ut, un, ue, p8_frame(), 0);
	if (!p8_flow && !p8_stopped && dt != P8_NIL) p8_call(dt, dn, de, p8_frame(), 0);
	p8_guard_end();
	p8_frameno += 1;
	if (p8_galloc > 2000)
	{
		if (p8_steps > 20000) p8_gc_pending = 1;
		else p8_gc();
	}
}

// ---- loading data/p8/<cart>.txt: a few hundred lines a frame, then the nodes' references
float p8_file = -1, p8_nnodes, p8_nstrings, p8_resolving, p8_mainidx;
string p8_gfxtext[128];
string p8_maptext[32];
string p8_gfftext;
.float p8_ia, p8_ib, p8_ic, p8_idd, p8_inx, p8_is;
entity p8_node(float i) { if (i < 0) return NULL; return ftoe(stof(bufstr_get(p8_nodes_buf, i))); }
string p8_unescape(string s)
{
	if (strstrofs(s, "\\", 0) < 0) return s;
	string o = ""; float n = strlen(s);
	for (float k = 0; k < n; ++k)
	{
		float c = str2chr(s, k);
		if (c != 92 || k + 1 >= n) { o = strcat(o, chr2str(c)); continue; }
		float d = str2chr(s, k + 1);
		if (d == 92) { o = strcat(o, "\\"); k += 1; }
		else if (d == 110) { o = strcat(o, "\n"); k += 1; }
		else { o = strcat(o, chr2str(stof(substring(s, k + 1, 3)))); k += 3; }
	}
	return o;
}
float p8_hexd(string s, float i) { return p8_digit(str2chr(s, i)); }
void p8_reload()
{
	float x, r;
	for (r = 0; r < 128; ++r)
	{
		string gr = p8_gfxtext[r]; float gl = strlen(gr);
		for (x = 0; x < 128; ++x) p8_pxs(p8_gfx[r], x, ((x < gl) ? max(0, p8_hexd(gr, x)) : 0));
	}
	for (r = 0; r < 32; ++r)
	{
		string mr = p8_maptext[r]; float ml = strlen(mr);
		for (x = 0; x < 128; ++x) p8_pxs(p8_maprow[r], x, ((x * 2 + 1 < ml) ? max(0, p8_hexd(mr, x * 2)) * 16 + max(0, p8_hexd(mr, x * 2 + 1)) : 0));
	}
	float fl = strlen(p8_gfftext);
	for (x = 0; x < 256; ++x) p8_gff[x] = ((x * 2 + 1 < fl) ? max(0, p8_hexd(p8_gfftext, x * 2)) * 16 + max(0, p8_hexd(p8_gfftext, x * 2 + 1)) : 0);
}
void p8_positions(entity first, float base)   // each node of a list: the fields of its place
{
	float k = base;
	for (entity e = first; e; e = e.p8_nx) { p8_slotf(k); e.p8_pt = p8_gft; e.p8_pn = p8_gfn; e.p8_pe = p8_gfe; k += 1; }
}
void p8_resolve(float from, float to)
{
	for (float i = from; i < to; ++i)
	{
		entity e = p8_node(i);
		e.p8_a = p8_node(e.p8_ia); e.p8_b = p8_node(e.p8_ib); e.p8_c = p8_node(e.p8_ic); e.p8_d = p8_node(e.p8_idd); e.p8_nx = p8_node(e.p8_inx);
		float op = e.p8_op;
		if (op == O_PROTO) e.p8_vararg = (e.p8_is == 1);
		else if (e.p8_is >= 0) e.p8_k = ftoe(stof(bufstr_get(p8_strings_buf, e.p8_is)));
		if (op == O_CALL || op == O_METHOD || op == O_VARARG) e.p8_multi = 1;
		if (op == O_LOCAL || op == O_SLOT || op == O_UPVAL || op == O_UPV) { p8_slotf(e.p8_num); e.p8_ft = p8_gft; e.p8_fn = p8_gfn; e.p8_fe = p8_gfe; }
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
			for (entity u = e.p8_b; u; u = u.p8_nx) { p8_slotf(k); u.p8_pe = p8_gfe; k += 1; }
		}
	}
}
void p8_def(string name, float id) { entity k = p8_alloc(2); k.p8_str = strzone(name); k.p8_hash = -1; p8_rawset(p8_G, P8_STR, 0, k, P8_BUI, id, NULL); }
entity p8_const(string s) { entity k = p8_new(); k.p8_kind = 2; k.p8_str = strzone(s); k.p8_hash = -1; return k; }
entity p8_gstr(string s) { entity k = p8_alloc(2); k.p8_str = strzone(s); k.p8_hash = -1; return k; }
void p8_newmachine()   // the cart's world: globals, the API, the screen cleared, the drawing state reset
{
	float k, x;
	p8_droptombs();
	for (entity e = p8_gall; e; ) { entity nx = e.p8_gnx; if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; for (entity en = e.p8_first; en; ) { entity n2 = en.p8_lnx; p8_unlink(en); en = n2; } } else if (e.p8_kind == 2) strunzone(e.p8_str); p8_give(e); e = nx; }
	p8_gall = NULL; p8_gcount = 0; p8_galloc = 0; p8_gc_pending = 0;
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	for (k = 0; k < 1024; ++k) p8_hb[k] = NULL;
	if (p8_oom_ent) { p8_oom_ent.p8_i0 = 0; p8_oom_ent.p8_i1 = 0; p8_oom_ent.p8_first = p8_oom_ent.p8_last = NULL; }
	p8_G = p8_newtable();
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
	p8_def("rotr", B_ROTR); p8_def("tostr", B_TOSTR); p8_def("tonum", B_TONUM); p8_def("chr", B_CHR); p8_def("ord", B_ORD); p8_def("sub", B_SUB);
	p8_def("split", B_SPLIT); p8_def("add", B_ADD); p8_def("del", B_DEL); p8_def("deli", B_DELI); p8_def("count", B_COUNT); p8_def("all", B_ALL);
	p8_def("foreach", B_FOREACH); p8_def("next", B_NEXT); p8_def("pairs", B_PAIRS); p8_def("ipairs", B_IPAIRS); p8_def("type", B_TYPE);
	p8_def("time", B_TIME); p8_def("t", B_TIME); p8_def("stat", B_STAT); p8_def("sfx", B_SFX); p8_def("music", B_MUSIC); p8_def("flip", B_NOTHING);
	p8_def("menuitem", B_NOTHING); p8_def("extcmd", B_NOTHING); p8_def("cstore", B_NOTHING); p8_def("reload", B_RELOAD); p8_def("printh", B_PRINTH);
	p8_def("setmetatable", B_SETMETA); p8_def("getmetatable", B_GETMETA); p8_def("rawget", B_RAWGET); p8_def("rawset", B_RAWSET);
	p8_def("rawequal", B_RAWEQUAL); p8_def("rawlen", B_RAWLEN); p8_def("select", B_SELECT); p8_def("unpack", B_UNPACK); p8_def("pack", B_PACK);
	p8_def("assert", B_ASSERT); p8_def("error", B_ERROR); p8_def("peek", B_PEEK); p8_def("poke", B_POKE); p8_def("peek2", B_PEEK2);
	p8_def("poke2", B_POKE2); p8_def("peek4", B_PEEK4); p8_def("poke4", B_POKE4); p8_def("memcpy", B_MEMCPY); p8_def("memset", B_MEMSET);
	p8_def("cartdata", B_CARTDATA); p8_def("dget", B_DGET); p8_def("dset", B_DSET); p8_def("stop", B_STOP);
	// the button glyphs are names whose values are the buttons (pico-8.js GLYPH_GLOBALS)
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(139)), P8_NUM, 0, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(145)), P8_NUM, 1, NULL);
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(148)), P8_NUM, 2, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(131)), P8_NUM, 3, NULL);
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(142)), P8_NUM, 4, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(151)), P8_NUM, 5, NULL);
	for (k = 0; k < 16; ++k) { p8_dpal[k] = k; p8_spal[k] = k; p8_palt[k] = (k == 0); }
	p8_camx = p8_camy = 0; p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128; p8_pen = 6; p8_curx = p8_cury = 0; p8_seed = 1; p8_frameno = 0;
	p8_fillp_mask = 0; p8_fillp_trans = 0; p8_line_valid = 0; p8_line_x = 0; p8_line_y = 0;
	p8_gfx_page = 0; p8_scr_page = 96; p8_stopped = 0; p8_target_fps = 30;
	p8_buttons = p8_held0 = p8_held1 = p8_held2 = p8_held3 = p8_held4 = p8_held5 = 0;
	p8_outn = p8_outh = 0; p8_started = 0; p8_haserr = 0; p8_depth = 0; p8_flow = 0;
	for (k = 0; k < 64; ++k) p8_dmem[k] = 0;
	strcpy(p8_cartdata_id, "");
	for (k = 0; k < 54; ++k) for (x = 0; x < 128; ++x) p8_pxs(p8_user_rows[k], x, 0);
	for (k = 0; k < 128; ++k) { for (x = 0; x < 128; ++x) p8_pxs(p8_rows[k], x, 0); p8_dirty[k] = 1; }
	p8_audio_stop_all();
	p8_reload();
}
void p8_startload(string cart)
{
	float k;
	if (p8_file >= 0) { fclose(p8_file); p8_file = -1; }
	strcpy(p8_cart, cart); strcpy(p8_why, "");
	p8_droptombs();
	// the last cart's program and objects go
	for (entity e = p8_gall; e; ) { entity nx = e.p8_gnx; if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; for (entity en = e.p8_first; en; ) { entity n2 = en.p8_lnx; p8_unlink(en); en = n2; } } else if (e.p8_kind == 2) strunzone(e.p8_str); p8_give(e); e = nx; }
	p8_gall = NULL; p8_gcount = 0; p8_galloc = 0; p8_gc_pending = 0;
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	if (p8_oom_ent) { p8_oom_ent.p8_i0 = 0; p8_oom_ent.p8_i1 = 0; p8_oom_ent.p8_first = p8_oom_ent.p8_last = NULL; }
	for (k = 0; k < 1024; ++k) p8_hb[k] = NULL;
	for (k = 0; k < 128; ++k) strcpy(p8_gfxtext[k], "");
	for (k = 0; k < 32; ++k) strcpy(p8_maptext[k], "");
	strcpy(p8_gfftext, "");
	p8_audio_reset();
	if (p8_nodes_buf >= 0) { for (k = 0; k < p8_nnodes; ++k) p8_give(p8_node(k)); buf_del(p8_nodes_buf); }
	if (p8_strings_buf >= 0) { for (k = 0; k < p8_nstrings; ++k) { entity se = ftoe(stof(bufstr_get(p8_strings_buf, k))); strunzone(se.p8_str); p8_give(se); } buf_del(p8_strings_buf); }
	p8_nodes_buf = buf_create(); p8_strings_buf = buf_create(); p8_nnodes = 0; p8_nstrings = 0; p8_mainidx = -1;
	p8_loaded = 0; p8_running = 0; p8_lines = 0; p8_resolving = 0; p8_benching = 0;
	p8_file = fopen(strcat("p8/", cart, ".txt"), FILE_READ);
	if (p8_file < 0) { p8_loading = 0; strcpy(p8_why, strcat("no cart: data/p8/", cart, ".txt")); return; }
	string head = fgets(p8_file);
	if (head != "p8prog 1" && head != "p8prog 2") { fclose(p8_file); p8_file = -1; p8_loading = 0; strcpy(p8_why, "not a PICO-8 program made by tools/pico-8/pico-8.js"); return; }
	p8_loading = 1;
}
void p8_load_some(float budget)
{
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
			entity e = p8_new(); e.p8_kind = 1; e.p8_multi = 0; e.p8_k = NULL; e.p8_vararg = 0;
			e.p8_op = stof(argv(0)); e.p8_num = stof(argv(1)); e.p8_is = stof(argv(2)); e.p8_x = stof(argv(3));
			e.p8_ia = stof(argv(4)); e.p8_ib = stof(argv(5)); e.p8_ic = stof(argv(6)); e.p8_idd = stof(argv(7)); e.p8_inx = stof(argv(8));
			bufstr_set(p8_nodes_buf, p8_nnodes, ftos(etof(e))); p8_nnodes += 1;
		}
		else if (w == "s") { entity c = p8_const(p8_unescape(rest)); bufstr_set(p8_strings_buf, p8_nstrings, ftos(etof(c))); p8_nstrings += 1; }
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
		if (p8_resolving >= p8_nnodes) { p8_loading = 0; p8_main = p8_node(p8_mainidx); p8_loaded = 1; p8_newmachine(); p8_running = 1; }
	}
}

// ---- row run-length encoding in pure printable ASCII (5 chars per run: 2 hex x0, 2 hex w-1, 1 char '0'+c for 32-color palette)
const string P8_HEX = "0123456789abcdef";
string p8_rowrun(float y)
{
	entity r = p8_rows[y]; string t = ""; float x0 = 0, v0 = p8_spal[p8_pxg(r, 0)] & 31, v;
	for (float x = 1; x <= 128; ++x)
	{
		v = ((x < 128) ? (p8_spal[p8_pxg(r, x)] & 31) : -1);
		if (v != v0)
		{
			float wm1 = x - x0 - 1;
			t = strcat(t,
				substring(P8_HEX, floor(x0 / 16), 1), substring(P8_HEX, x0 & 15, 1),
				substring(P8_HEX, floor(wm1 / 16), 1), substring(P8_HEX, wm1 & 15, 1),
				chr2str(48 + v0));
			x0 = x; v0 = v;
		}
	}
	return t;
}
float p8_lastspal = -1;
void p8_prepare_rowruns()
{
	float y, k, sp = 0;
	for (k = 0; k < 16; ++k) { sp = sp * 37 + p8_spal[k] + 1; sp = sp - 65521 * floor(sp / 65521); }
	if (sp != p8_lastspal) { p8_lastspal = sp; for (y = 0; y < 128; ++y) p8_dirty[y] = 1; }
	for (y = 0; y < 128; ++y) if (p8_dirty[y] || !p8_rowruns[y]) { strcpy(p8_rowruns[y], p8_rowrun(y)); p8_dirty[y] = 0; }
}
float p8_get_target_fps()
{
	if (!p8_G) return 30;
	p8_rawget(p8_G, P8_STR, 0, p8_name_update60);
	return ((p8_t != P8_NIL) ? 60 : 30);
}
void p8_init_tables()
{
	float k;
	for (k = 0; k < 1280; ++k) p8_font[k] = p8_digit(str2chr(P8_FONT, k * 2)) * 16 + p8_digit(str2chr(P8_FONT, k * 2 + 1));
	for (k = 0; k < 128; ++k) { p8_rows[k] = new_pure(p8_row); p8_gfx[k] = new_pure(p8_row); }
	for (k = 0; k < 32; ++k) p8_maprow[k] = new_pure(p8_row);
	for (k = 0; k < 54; ++k) p8_user_rows[k] = new_pure(p8_row);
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
	p8_names_lt = p8_const("__lt"); p8_names_le = p8_const("__le");
	string bn = "__add __sub __mul __div __idiv __mod __pow __concat __eq __eq __lt __le __lt __le";
	tokenize_console(bn); for (k = 0; k < 14; ++k) p8_binnames[k + 1] = p8_const(argv(k));
	p8_name_update60 = p8_const("_update60"); p8_name_update = p8_const("_update"); p8_name_draw = p8_const("_draw"); p8_name_init = p8_const("_init");
	p8_typestr[P8_NIL] = p8_const("nil"); p8_typestr[P8_BOOL] = p8_const("boolean"); p8_typestr[P8_NUM] = p8_const("number");
	p8_typestr[P8_STR] = p8_const("string"); p8_typestr[P8_TAB] = p8_const("table"); p8_typestr[P8_FUN] = p8_const("function");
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
float p8_bench_n, p8_bench_secs;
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
	for (y = 0; y < 128; ++y) { entity r = p8_rows[y]; for (x = 0; x < 128; ++x) { sum = sum * 31 + p8_pxg(r, x); sum = sum - 65521 * floor(sum / 65521); } }
	string tail = ((p8_haserr) ? strcat(" error ", p8_errline) : "");
	LOG_INFOF("p8 bench %d: frame %d screen %d out %d %d%s", p8_bench_n, p8_frameno, sum, p8_outn, p8_outh, tail);
	LOG_INFOF("p8: %.2f s of Lua, %.2f ms a frame (edicts %d, live %d)", p8_bench_secs, p8_bench_secs * 1000 / max(1, p8_frameno), p8_edicts_spawned, p8_gcount);
	p8_benching = 0;
}
void p8_bench_start(float n, string keys)
{
	p8_ensure_ready();
	p8_bench_n = max(1, n);
	strcpy(p8_bench_keys, ((keys == "") ? "0" : keys));
	if (!p8_loaded && !p8_loading) { LOG_INFO("p8: no cart loaded yet"); return; }
	if (p8_loaded) p8_newmachine();
	p8_benching = 1;
	p8_bench_secs = 0;
}
void p8_bench_step()
{
	if (!p8_benching || !p8_loaded) return;
	if (p8_gc_pending) { p8_gc(); return; }
	float t0 = gettime(GETTIME_HIRES);
	if (p8_frameno < p8_bench_n && !p8_haserr && !p8_stopped)
	{
		p8_step(p8_bench_key(p8_frameno));
		p8_bench_secs += gettime(GETTIME_HIRES) - t0;
	}
	if (p8_frameno >= p8_bench_n || p8_haserr || p8_stopped)
		p8_bench_end();
}
void p8_print_screen()
{
	if (!p8_loaded) { LOG_INFO("p8: no cart loaded yet"); return; }
	for (float y = 0; y < 128; ++y)
	{
		string t = "";
		for (float x = 0; x < 128; ++x) t = strcat(t, substring("0123456789abcdef", p8_pxg(p8_rows[y], x), 1));
		LOG_INFOF("p8| %s", t);
	}
}
#endif
