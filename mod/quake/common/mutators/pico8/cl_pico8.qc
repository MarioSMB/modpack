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

const float P8_NIL = 0, P8_BOOL = 1, P8_NUM = 2, P8_STR = 3, P8_TAB = 4, P8_FUN = 5, P8_BUI = 6, P8_CELL = 7, P8_THR = 8;
const float P8_STEP_LIMIT = 50000;
const float P8_INIT_YIELD = 8000;
const float P8_INIT_TOTAL_LIMIT = 8000000;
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
.string p8_str;                       // a string
.float p8_hash, p8_bin;               // its hash (-1 before needed); p8_bin > 0 when NUL-escaped (exact byte length)
.float p8_id, p8_len, p8_maxk, p8_amax;   // table/closure id, length, max numeric key, chunked array page count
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
float p8_ex, p8_xhi, p8_xlo;          // exact 32-bit 16.16 hi/lo for expression temporaries that lose bits in 24-bit float
float p8_rc;                          // a call's number of values; past one they are in p8_rf, from slot 0
entity p8_rf;
entity p8_root_frames;                // extra frames rooted across loop bodies (O_GENFOR / B_FOREACH) for mid-frame GC
float p8_safe_gc;                     // 1 at statement boundaries outside expression evaluation (safe for mid-frame GC)
float p8_flow;                        // 0 on, 1 break, 2 return, 3 goto (p8_golab), 4 error
entity p8_golab;
string p8_errmsg;
float p8_steps, p8_depth;
entity p8_G;                          // the globals' table
entity p8_freeframes;
entity p8_gall;                       // everything made while running, for the garbage collector
float p8_galloc, p8_gcount, p8_idc, p8_gc_pending, p8_midgc_next;
entity p8_tombs;
entity p8_hb[1024];
entity p8_rows[128];                  // the screen: a row an entity, a pixel a float
entity p8_gfx[128];                   // the sprite sheet
entity p8_maprow[32];                 // the map's upper half (the lower half is the sprite sheet's lower half)
entity p8_ext_rows[128];              // extended RAM 0x8000..0xffff (128 entities x 128 floats x 2 bytes/float = 32KB)
float p8_gff[256];
float p8_dirty[128];
// drawing state
float p8_dpal[16];
float p8_spal[16];
float p8_palt[16];
float p8_pmap[16];
float p8_dpal_id, p8_palt_single;
void p8_sync_pal()
{
	float did = 1, psingle = -1, pcnt = 0;
	for (float k = 0; k < 16; ++k)
	{
		float dv = p8_dpal[k] & 15;
		if (dv != k) did = 0;
		if (p8_palt[k])
		{
			p8_pmap[k] = -1;
			psingle = k;
			pcnt += 1;
		}
		else p8_pmap[k] = dv;
	}
	p8_dpal_id = did;
	p8_palt_single = ((pcnt == 1) ? psingle : -1);
}
float p8_dmem[64];
string p8_cartdata_id;
float p8_camx, p8_camy, p8_clx0, p8_cly0, p8_clx1, p8_cly1, p8_pen, p8_curx, p8_cury, p8_seed;
float p8_fillp_mask, p8_fillp_trans, p8_fillp_raw, p8_draw_misc, p8_line_valid, p8_line_x, p8_line_y;
float p8_tline_mx, p8_tline_my, p8_tline_ox, p8_tline_oy;
float p8_gfx_page, p8_scr_page, p8_map_page, p8_map_width, p8_print_attr, p8_btnp_delay, p8_btnp_interval;
entity p8_cur_co, p8_co_stack;        // active coroutine (p8_kind == 12) and unwind continuation stack (p8_kind == 13)
float p8_target_fps;
float p8_buttons, p8_held0, p8_held1, p8_held2, p8_held3, p8_held4, p8_held5;
float p8_outn, p8_outh;               // printh and error lines: how many, a sum of their characters
float p8_started, p8_init_total;
entity p8_init_fr, p8_init_stmt;      // active _init() frame & next statement when yielding heavy _init() across engine ticks
// Incremental _init() yield/resume stack (p8_flow == 5) so heavy decompressors (e.g. PX9, terra) stay far below DarkPlaces' 10M jump limit
float p8_y_len;
float p8_y_kind[48];                  // 1 = O_NUMFOR, 2 = BLOCK_NEXT, 3 = CALL_END, 4 = O_WHILE, 5 = O_REPEAT, 6 = O_GENFOR
entity p8_y_node[48];
entity p8_y_fr[48];
entity p8_y_tmp[48];
float p8_y_fi[48];
float p8_y_fb[48];
float p8_y_fc[48];
void p8_y_push(float k, entity nd, entity fr, float fi, float fb, float fc)
{
	if (p8_y_len >= 48) return;
	p8_y_kind[p8_y_len] = k; p8_y_node[p8_y_len] = nd; p8_y_fr[p8_y_len] = fr; p8_y_tmp[p8_y_len] = NULL;
	p8_y_fi[p8_y_len] = fi; p8_y_fb[p8_y_len] = fb; p8_y_fc[p8_y_len] = fc;
	p8_y_len += 1;
}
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

// ---- numbers (exact 16.16 hi/lo split; expression results use p8_ex/p8_xhi/p8_xlo with zero alloc, boxed into kind==9 only if stored)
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
void p8_tohilo_e(float x, entity e)
{
	if (e && e.p8_kind == 9) { p8_hi = e.p8_i0; p8_lo = e.p8_i1; return; }
	p8_tohilo(x);
}
float p8_fromhilo(float h, float l)
{
	h = floor(h) & 65535; l = floor(l) & 65535;
	if (h >= 32768) h -= 65536;
	return p8_fix(h + l / 65536);
}
void p8_set_hilo(float h, float l)
{
	h = floor(h) & 65535; l = floor(l) & 65535;
	float sh = ((h >= 32768) ? h - 65536 : h);
	float approx = p8_fix(sh + l / 65536);
	p8_t = P8_NUM; p8_n = approx; p8_e = NULL;
	float rh = floor(approx);
	float rl = floor((approx - rh) * 65536) & 65535;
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
		float d = pow(2, n - 16);
		float sh = ((sign) ? h - 65536 : h);
		float nl = floor(sh / d); nl = nl - 65536 * floor(nl / 65536);
		p8_set_hilo(((sign) ? 65535 : 0), nl);
		return;
	}
	float d = pow(2, n), inv = pow(2, 16 - n), mask = d - 1;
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
		float mask = pow(2, 32 - n) - 1;
		p8_set_hilo(((l & mask) * pow(2, n - 16)) & 65535, 0);
		return;
	}
	float m = pow(2, n), d = pow(2, 16 - n), mask = d - 1;
	float nh = (((h & mask) * m) | floor(l / d)) & 65535;
	float nl = ((l & mask) * m) & 65535;
	p8_set_hilo(nh, nl);
}
void p8_lshr_hl(float h, float l, float n)
{
	n = floor(n); if (n < 0) { p8_shl_hl(h, l, -n); return; } if (n >= 32) { p8_set_hilo(0, 0); return; }
	if (n == 0) { p8_set_hilo(h, l); return; }
	if (n >= 16) { p8_set_hilo(0, floor(h / pow(2, n - 16)) & 65535); return; }
	float d = pow(2, n), inv = pow(2, 16 - n), mask = d - 1;
	float nh = floor(h / d) & 65535;
	float nl = (floor(l / d) | ((h & mask) * inv)) & 65535;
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
float p8_div(float a, float b) { if (b == 0) return ((a < 0) ? -32767 : 32767); return p8_fix(a / b); }
float p8_idiv(float a, float b) { if (b == 0) return ((a < 0) ? -32767 : 32767); return p8_fix(floor(a / b)); }
float p8_mod(float a, float b) { if (b == 0) return 0; float q = floor(a / b); return p8_fix(a - q * b); }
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
		if (ce && ce.p8_kind == 2 && !ce.p8_bin && ce.p8_str == s) return ce;
		entity e = p8_alloc(2); e.p8_str = strzone(s); e.p8_hash = -1; e.p8_bin = 0;
		if (e != p8_oom_ent) p8_scache[b] = e;
		return e;
	}
	entity e = p8_alloc(2); e.p8_str = strzone(s); e.p8_hash = -1; e.p8_bin = 0; return e;
}
// Binary NUL-safe string helpers (0x00 -> 0x01 0x01, 0x01 -> 0x01 0x02)
string p8_bin_enc(string s)
{
	string o = ""; float n = strlen(s);
	for (float k = 0; k < n; ++k)
	{
		float c = str2chr(s, k);
		if (c == 1) o = strcat(o, "\x01\x02");
		else o = strcat(o, chr2str(c));
	}
	return o;
}
entity p8_newbinstr(string enc, float blen)
{
	entity e = p8_alloc(2); e.p8_str = strzone(enc); e.p8_hash = -1; e.p8_bin = blen; return e;
}
void p8_retbinstr(string enc, float blen) { p8_t = P8_STR; p8_n = 0; p8_e = p8_newbinstr(enc, blen); p8_ex = 0; }
float p8_strhash(entity e)
{
	if (e.p8_hash >= 0) return e.p8_hash;
	float h = 0, n = strlen(e.p8_str);
	for (float k = 0; k < n; ++k) h = (h * 31 + str2chr(e.p8_str, k)) - 65521 * floor((h * 31 + str2chr(e.p8_str, k)) / 65521);
	if (e.p8_bin) h = (h * 31 + 17) - 65521 * floor((h * 31 + 17) / 65521);
	e.p8_hash = h; return h;
}
string p8_tostr(float t, float n, entity e)
{
	if (t == P8_NIL) return "[nil]";
	if (t == P8_BOOL) return ((n) ? "true" : "false");
	if (t == P8_NUM) return p8_numtext(n);
	if (t == P8_STR) return e.p8_str;
	if (t == P8_TAB) return "[table]";
	if (t == P8_THR) return "[thread]";
	return "[function]";
}
void p8_retstr(string s) { p8_t = P8_STR; p8_n = 0; p8_e = p8_newstr(s); p8_ex = 0; }
float p8_digit(float c) { if (c >= 48 && c <= 57) return c - 48; if (c >= 97 && c <= 102) return c - 87; if (c >= 65 && c <= 70) return c - 55; return -1; }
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
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL;
	float i = 0, neg = 0, base = 10, v = 0, any = 0, c, d, sc;
	// Only trim true ASCII whitespace (space, tab, LF, VT, FF, CR) — control bytes like 0x04 in binary strings (e.g. smb 1-4 firebars) are NOT whitespace!
	while (i < n) { c = str2chr(s, i); if (c != 32 && (c < 9 || c > 13)) break; ++i; }
	while (n > i) { c = str2chr(s, n - 1); if (c != 32 && (c < 9 || c > 13)) break; --n; }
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
// Parse 32-bit signed integer string (decimal or hex) and shift right by 16 bits into exact 16.16 fixed-point (tonum flag 0x2)
void p8_tonum_i32(string s, float is_hex)
{
	p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0;
	float n = strlen(s), i = 0, neg = 0, any = 0, c, d, hi = 0, lo = 0;
	while (i < n) { c = str2chr(s, i); if (c != 32 && (c < 9 || c > 13)) break; ++i; }
	while (n > i) { c = str2chr(s, n - 1); if (c != 32 && (c < 9 || c > 13)) break; --n; }
	if (i < n && str2chr(s, i) == 45) { neg = 1; ++i; }
	if (is_hex && i + 1 < n && str2chr(s, i) == 48 && (str2chr(s, i + 1) == 120 || str2chr(s, i + 1) == 88)) i += 2;
	float base = ((is_hex) ? 16 : 10);
	for (; i < n; ++i)
	{
		d = p8_digit(str2chr(s, i));
		if (d < 0 || d >= base) return;
		any = 1;
		if (is_hex)
		{
			hi = ((hi * 16) + floor(lo / 4096)) & 65535;
			lo = ((lo * 16) + d) & 65535;
		}
		else
		{
			float nl = lo * 10 + d;
			float carry = floor(nl / 65536);
			lo = nl - carry * 65536;
			hi = (hi * 10 + carry) & 65535;
		}
	}
	if (!any) return;
	if (neg)
	{
		lo = (65536 - lo) & 65535;
		hi = (65535 - hi + ((lo == 0) ? 1 : 0)) & 65535;
	}
	p8_set_hilo(hi, lo);
}

// ---- tables (O(1) 32-slot direct integer array 0..31 in s32..s63 + 64-element chunked pages for 32..16383 + 16 inline pairs + overflow hash chain)
entity p8_newtable() { entity t = p8_alloc(3); p8_idc += 1; t.p8_id = p8_idc; t.p8_first = t.p8_last = t.p8_meta = t.p8_tnx = t.p8_arr = NULL; t.p8_len = 0; t.p8_maxk = 0; t.p8_amax = 0; t.p8_tomb = 0; t.p8_i0 = 0; t.p8_i1 = 0; return t; }
void p8_clear64_e(entity d)
{
	d.p8_nx = NULL;
	for (float i = 0; i < 64; ++i) { p8_slotf(i); d.(p8_gfe) = NULL; }
}
void p8_clear64_t(entity ch)
{
	for (float i = 0; i < 64; ++i) { p8_slotf(i); ch.(p8_gft) = P8_NIL; ch.(p8_gfe) = NULL; }
}
entity p8_arr_chunk_get(entity t, float off)
{
	entity d = t.p8_arr;
	if (!d) return NULL;
	float pg = floor(off / 64);
	if (pg >= t.p8_amax) return NULL;
	if (pg < 8)
	{
		if (pg < 4)
		{
			if (pg < 2) return ((pg == 0) ? d.p8_s0e : d.p8_s1e);
			return ((pg == 2) ? d.p8_s2e : d.p8_s3e);
		}
		if (pg < 6) return ((pg == 4) ? d.p8_s4e : d.p8_s5e);
		return ((pg == 6) ? d.p8_s6e : d.p8_s7e);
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
	return ke.p8_id;
}
float p8_bucket(entity t, float kt, float kn, entity ke) { float v = t.p8_id * 7 + p8_khash(kt, kn, ke); return floor(v) & 1023; }
float p8_keyeq_raw(float akt, float akn, entity ake, float kt, float kn, entity ke)
{
	if (akt != kt) return false;
	if (kt == P8_STR) return ake.p8_bin == ke.p8_bin && ake.p8_str == ke.p8_str;
	if (kt == P8_NUM || kt == P8_BOOL) return akn == kn;
	if (kt == P8_BUI) return akn == kn && ake == ke;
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
	if (kt == P8_STR && !ke.p8_bin)
	{
		string ks = ke.p8_str;
		if (t.p8_s0t == P8_STR && !t.p8_s0e.p8_bin && t.p8_s0e.p8_str == ks) return 0;
		if (ic <= 1) return -1;
		if (t.p8_s1t == P8_STR && !t.p8_s1e.p8_bin && t.p8_s1e.p8_str == ks) return 1;
		if (ic <= 2) return -1;
		if (t.p8_s2t == P8_STR && !t.p8_s2e.p8_bin && t.p8_s2e.p8_str == ks) return 2;
		if (ic <= 3) return -1;
		if (t.p8_s3t == P8_STR && !t.p8_s3e.p8_bin && t.p8_s3e.p8_str == ks) return 3;
		if (ic <= 4) return -1;
		if (t.p8_s4t == P8_STR && !t.p8_s4e.p8_bin && t.p8_s4e.p8_str == ks) return 4;
		if (ic <= 5) return -1;
		if (t.p8_s5t == P8_STR && !t.p8_s5e.p8_bin && t.p8_s5e.p8_str == ks) return 5;
		if (ic <= 6) return -1;
		if (t.p8_s6t == P8_STR && !t.p8_s6e.p8_bin && t.p8_s6e.p8_str == ks) return 6;
		if (ic <= 7) return -1;
		if (t.p8_s7t == P8_STR && !t.p8_s7e.p8_bin && t.p8_s7e.p8_str == ks) return 7;
		if (ic <= 8) return -1;
		if (t.p8_s8t == P8_STR && !t.p8_s8e.p8_bin && t.p8_s8e.p8_str == ks) return 8;
		if (ic <= 9) return -1;
		if (t.p8_s9t == P8_STR && !t.p8_s9e.p8_bin && t.p8_s9e.p8_str == ks) return 9;
		if (ic <= 10) return -1;
		if (t.p8_s10t == P8_STR && !t.p8_s10e.p8_bin && t.p8_s10e.p8_str == ks) return 10;
		if (ic <= 11) return -1;
		if (t.p8_s11t == P8_STR && !t.p8_s11e.p8_bin && t.p8_s11e.p8_str == ks) return 11;
		if (ic <= 12) return -1;
		if (t.p8_s12t == P8_STR && !t.p8_s12e.p8_bin && t.p8_s12e.p8_str == ks) return 12;
		if (ic <= 13) return -1;
		if (t.p8_s13t == P8_STR && !t.p8_s13e.p8_bin && t.p8_s13e.p8_str == ks) return 13;
		if (ic <= 14) return -1;
		if (t.p8_s14t == P8_STR && !t.p8_s14e.p8_bin && t.p8_s14e.p8_str == ks) return 14;
		if (ic <= 15) return -1;
		if (t.p8_s15t == P8_STR && !t.p8_s15e.p8_bin && t.p8_s15e.p8_str == ks) return 15;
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
		if (en.p8_tab == p8_G && en.p8_kt == P8_STR && en.p8_ke.p8_str == ks)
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
			if (en.p8_tab == p8_G && en.p8_kt == P8_STR && en.p8_ke.p8_str == ks)
			{
				n.p8_sl = en; n.p8_i0 = p8_g_ver;
				return;
			}
	}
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
			if (kn == 1) { if (t.p8_s33t) { p8_t = t.p8_s33t; p8_n = t.p8_s33n; p8_e = t.p8_s33e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 2) { if (t.p8_s34t) { p8_t = t.p8_s34t; p8_n = t.p8_s34n; p8_e = t.p8_s34e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 3) { if (t.p8_s35t) { p8_t = t.p8_s35t; p8_n = t.p8_s35n; p8_e = t.p8_s35e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 4) { if (t.p8_s36t) { p8_t = t.p8_s36t; p8_n = t.p8_s36n; p8_e = t.p8_s36e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 5) { if (t.p8_s37t) { p8_t = t.p8_s37t; p8_n = t.p8_s37n; p8_e = t.p8_s37e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 6) { if (t.p8_s38t) { p8_t = t.p8_s38t; p8_n = t.p8_s38n; p8_e = t.p8_s38e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 7) { if (t.p8_s39t) { p8_t = t.p8_s39t; p8_n = t.p8_s39n; p8_e = t.p8_s39e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			if (kn == 8) { if (t.p8_s40t) { p8_t = t.p8_s40t; p8_n = t.p8_s40n; p8_e = t.p8_s40e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
			p8_slotf(32 + kn);
			float avt = t.(p8_gft);
			if (avt) { p8_t = avt; p8_n = t.(p8_gfn); p8_e = t.(p8_gfe); } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
			return;
		}
		if (kn >= 32 && kn < 16384 && kn == floor(kn))
		{
			entity ch = p8_arr_chunk_get(t, kn - 32);
			if (!ch) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; }
			p8_slotf((kn - 32) & 63);
			float cvt = ch.(p8_gft);
			if (cvt) { p8_t = cvt; p8_n = ch.(p8_gfn); p8_e = ch.(p8_gfe); } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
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
										if (ic > 8)
										{
											if (t.p8_s8t == P8_STR && t.p8_s8e.p8_str == ks) { if (t.p8_s24t) { p8_t = t.p8_s24t; p8_n = t.p8_s24n; p8_e = t.p8_s24e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
											if (ic > 9)
											{
												if (t.p8_s9t == P8_STR && t.p8_s9e.p8_str == ks) { if (t.p8_s25t) { p8_t = t.p8_s25t; p8_n = t.p8_s25n; p8_e = t.p8_s25e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
												if (ic > 10)
												{
													if (t.p8_s10t == P8_STR && t.p8_s10e.p8_str == ks) { if (t.p8_s26t) { p8_t = t.p8_s26t; p8_n = t.p8_s26n; p8_e = t.p8_s26e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
													if (ic > 11)
													{
														if (t.p8_s11t == P8_STR && t.p8_s11e.p8_str == ks) { if (t.p8_s27t) { p8_t = t.p8_s27t; p8_n = t.p8_s27n; p8_e = t.p8_s27e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
														if (ic > 12)
														{
															if (t.p8_s12t == P8_STR && t.p8_s12e.p8_str == ks) { if (t.p8_s28t) { p8_t = t.p8_s28t; p8_n = t.p8_s28n; p8_e = t.p8_s28e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
															if (ic > 13)
															{
																if (t.p8_s13t == P8_STR && t.p8_s13e.p8_str == ks) { if (t.p8_s29t) { p8_t = t.p8_s29t; p8_n = t.p8_s29n; p8_e = t.p8_s29e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
																if (ic > 14)
																{
																	if (t.p8_s14t == P8_STR && t.p8_s14e.p8_str == ks) { if (t.p8_s30t) { p8_t = t.p8_s30t; p8_n = t.p8_s30n; p8_e = t.p8_s30e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
																	if (ic > 15 && t.p8_s15t == P8_STR && t.p8_s15e.p8_str == ks) { if (t.p8_s31t) { p8_t = t.p8_s31t; p8_n = t.p8_s31n; p8_e = t.p8_s31e; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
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
	if (k >= 0 && k < 32 && k == floor(k))
	{
		if (k >= t.p8_i1) return false;
		p8_slotf(32 + k);
		return t.(p8_gft) != 0;
	}
	if (k >= 32 && k < 16384 && k == floor(k))
	{
		entity ch = p8_arr_chunk_get(t, k - 32);
		if (!ch) return false;
		p8_slotf((k - 32) & 63);
		return ch.(p8_gft) != 0;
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
			if (kn == 1) { t.p8_s33t = vt; t.p8_s33n = vn; t.p8_s33e = ve; }
			else if (kn == 2) { t.p8_s34t = vt; t.p8_s34n = vn; t.p8_s34e = ve; }
			else if (kn == 3) { t.p8_s35t = vt; t.p8_s35n = vn; t.p8_s35e = ve; }
			else if (kn == 4) { t.p8_s36t = vt; t.p8_s36n = vn; t.p8_s36e = ve; }
			else if (kn == 5) { t.p8_s37t = vt; t.p8_s37n = vn; t.p8_s37e = ve; }
			else if (kn == 6) { t.p8_s38t = vt; t.p8_s38n = vn; t.p8_s38e = ve; }
			else if (kn == 7) { t.p8_s39t = vt; t.p8_s39n = vn; t.p8_s39e = ve; }
			else if (kn == 8) { t.p8_s40t = vt; t.p8_s40n = vn; t.p8_s40e = ve; }
			else { p8_slotf(32 + kn); t.(p8_gft) = vt; t.(p8_gfn) = vn; t.(p8_gfe) = ve; }
			if (kn > t.p8_maxk) t.p8_maxk = kn;
			if (kn == t.p8_len + 1)
			{
				t.p8_len += 1;
				if (t.p8_len < t.p8_maxk)
					while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1;
			}
			return;
		}
		if (kn >= 32 && kn < 16384 && kn == floor(kn))
		{
			if (vt == P8_NIL)
			{
				entity ch0 = p8_arr_chunk_get(t, kn - 32);
				if (!ch0) return;
				p8_slotf((kn - 32) & 63);
				if (!ch0.(p8_gft)) return;
				ch0.(p8_gft) = P8_NIL; ch0.(p8_gfn) = 0; ch0.(p8_gfe) = NULL;
				if (kn == t.p8_len) { t.p8_len -= 1; while (t.p8_len > 0 && !p8_hasnum(t, t.p8_len)) t.p8_len -= 1; }
				return;
			}
			entity ch1 = p8_arr_chunk_ensure(t, kn - 32);
			if (!ch1) return;
			if (ve) ch1.p8_x = 1;
			p8_slotf((kn - 32) & 63);
			ch1.(p8_gft) = vt; ch1.(p8_gfn) = vn; ch1.(p8_gfe) = ve;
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
		if (kt == P8_NUM && kn == t.p8_len + 1) { t.p8_len += 1; while (p8_hasnum(t, t.p8_len + 1)) t.p8_len += 1; }
		return;
	}
	float ii = p8_ifind(t, kt, kn, ke);
	if (ii >= 0)
	{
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
entity p8_names_n, p8_names_index, p8_names_newindex, p8_names_call, p8_names_eq, p8_names_lt, p8_names_le, p8_names_concat, p8_names_unm, p8_names_len, p8_names_tostring;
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
	fr.p8_free = NULL; fr.p8_cl = NULL; fr.p8_va = NULL; fr.p8_vac = 0; fr.p8_apv = NULL; fr.p8_i1 = 0; fr.p8_nx = NULL;
	return fr;
}
void p8_release(entity fr) { if (!fr || fr == p8_oom_ent) return; if (fr.p8_nx) { p8_release(fr.p8_nx); fr.p8_nx = NULL; } if (fr.p8_va) { p8_release(fr.p8_va); fr.p8_va = NULL; } fr.p8_apv = NULL; fr.p8_i1 = 0; fr.p8_free = p8_freeframes; p8_freeframes = fr; }
void p8_y_clear()
{
	for (float i = 0; i < p8_y_len; ++i)
	{
		if (p8_y_kind[i] == 3 && p8_y_fr[i]) p8_release(p8_y_fr[i]);
		if (p8_y_kind[i] == 6 && p8_y_tmp[i]) p8_release(p8_y_tmp[i]);
		p8_y_node[i] = NULL; p8_y_fr[i] = NULL; p8_y_tmp[i] = NULL;
	}
	p8_y_len = 0;
}
void p8_getslot(entity fr, float k)
{
	while (k >= 64) { fr = fr.p8_nx; if (!fr) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; return; } k -= 64; }
	p8_slotf(k); p8_t = fr.(p8_gft); p8_n = fr.(p8_gfn); p8_e = fr.(p8_gfe);
}
void p8_setslot(entity fr, float k, float t, float n, entity e)
{
	while (k >= 64)
	{
		if (!fr.p8_nx) fr.p8_nx = p8_frame();
		fr = fr.p8_nx;
		k -= 64;
	}
	p8_slotf(k); fr.(p8_gft) = t; fr.(p8_gfn) = n; fr.(p8_gfe) = e;
}

void p8_eval(entity n);
void p8_evmulti(entity n);
void p8_execblock(entity s, entity fr);
void p8_call(float ft, float fn, entity fe, entity args, float argc);

float p8_truthy(float t, float n) { return !(t == P8_NIL || (t == P8_BOOL && n == 0)); }
string p8_typename(float t) { if (t == P8_NIL) return "nil"; if (t == P8_BOOL) return "boolean"; if (t == P8_NUM) return "number"; if (t == P8_STR) return "string"; if (t == P8_TAB) return "table"; if (t == P8_THR) return "thread"; return "function"; }

// a list's values into dest from place base on: each node at its own place (its p8_pt fields), the last one's values
// all counted when it gives many; returns how many
float p8_evlist(entity first, entity dest, float base)
{
	float cnt = base, k;
	float was_safe = p8_safe_gc; p8_safe_gc = 0;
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
		if (eop == O_STR)
		{
			dest.(e.p8_pt) = P8_STR; dest.(e.p8_pn) = 0; dest.(e.p8_pe) = e.p8_k; cnt += 1;
			continue;
		}
		if (eop == O_UPVAL)
		{
			entity uc = fr.p8_cl.(e.p8_fe);
			dest.(e.p8_pt) = uc.p8_vt; dest.(e.p8_pn) = uc.p8_vn; dest.(e.p8_pe) = uc.p8_ve; cnt += 1;
			continue;
		}
		if (!e.p8_nx && e.p8_multi)
		{
			p8_evmulti(e); if (p8_flow) { p8_safe_gc = was_safe; return cnt; }   // a call or ...: all its values in p8_rc / p8_rf
			if (p8_ex) p8_box_num();
			if (p8_rc == 1) { p8_setslot(dest, cnt, p8_t, p8_n, p8_e); cnt += 1; }
			else if (p8_rc > 1)
			{
				entity src = p8_rf;
				for (k = 0; k < p8_rc; ++k) { p8_getslot(src, k); p8_setslot(dest, cnt + k, p8_t, p8_n, p8_e); }
				cnt += p8_rc;
			}
			p8_safe_gc = was_safe; return cnt;
		}
		p8_eval(e); if (p8_flow) { p8_safe_gc = was_safe; return cnt; }
		if (p8_ex) p8_box_num();
		dest.(e.p8_pt) = p8_t; dest.(e.p8_pn) = p8_n; dest.(e.p8_pe) = p8_e; cnt += 1;
	}
	p8_safe_gc = was_safe; return cnt;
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
					float L = ((oe.p8_bin) ? oe.p8_bin : strlen(ss)), idx = floor(kn);
					if (idx < 0) idx = L + idx + 1;
					if (idx >= 1 && idx <= L)
					{
						if (!oe.p8_bin) { p8_retstr(substring(ss, idx - 1, 1)); return; }
						float elen = strlen(ss), bi = 0;
						for (float sk = 0; sk < elen; ++sk)
						{
							float ch = str2chr(ss, sk);
							if (ch == 1 && sk + 1 < elen) { sk += 1; ch = str2chr(ss, sk) - 1; }
							bi += 1;
							if (bi == idx) { if (ch == 0) p8_retbinstr("\x01\x01", 1); else p8_retstr(chr2str(ch)); return; }
						}
					}
				}
				p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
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
void p8_retb(float v) { p8_t = P8_BOOL; p8_n = ((v) ? 1 : 0); p8_e = NULL; p8_ex = 0; }
void p8_retn(float v) { p8_t = P8_NUM; p8_n = v; p8_e = NULL; p8_ex = 0; }
void p8_binop(float op, float at, float an, entity ae, float bt, float bn, entity be)
{
	p8_ex = 0;
	if (at == P8_NUM && bt == P8_NUM && !ae && !be)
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
		eq = (at == bt && (at == P8_NIL || (an == bn && ae == be)));
		if (!eq && at == P8_STR && bt == P8_STR) eq = (ae.p8_bin == be.p8_bin && ae.p8_str == be.p8_str);
		if (at == P8_NUM && bt == P8_NUM)
		{
			if (ae || be) { p8_tohilo_e(an, ae); float ah = p8_hi, al = p8_lo; p8_tohilo_e(bn, be); eq = (ah == p8_hi && al == p8_lo); }
			else eq = (an == bn);
		}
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
		if ((at == P8_STR || at == P8_NUM) && (bt == P8_STR || bt == P8_NUM))
		{
			float ab = (at == P8_STR && ae.p8_bin), bb = (bt == P8_STR && be.p8_bin);
			if (!ab && !bb) { p8_retstr(strcat(p8_tostr(at, an, ae), p8_tostr(bt, bn, be))); return; }
			string sa = ((ab) ? ae.p8_str : p8_bin_enc(p8_tostr(at, an, ae)));
			string sb = ((bb) ? be.p8_str : p8_bin_enc(p8_tostr(bt, bn, be)));
			float la = ((ab) ? ae.p8_bin : strlen(p8_tostr(at, an, ae)));
			float lb = ((bb) ? be.p8_bin : strlen(p8_tostr(bt, bn, be)));
			p8_retbinstr(strcat(sa, sb), la + lb); return;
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
	p8_t = P8_NUM; p8_e = NULL;
	if (op == 1) p8_n = p8_fix(x + y);
	else if (op == 2) p8_n = p8_fix(x - y);
	else if (op == 3) p8_n = p8_fix(x * y);
	else if (op == 4) p8_n = p8_div(x, y);
	else if (op == 5) p8_n = p8_idiv(x, y);
	else if (op == 6) p8_n = p8_mod(x, y);
	else if (op == 7) p8_n = p8_fix(pow(x, y));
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
		if (at == P8_STR) { p8_retn(((ae.p8_bin) ? ae.p8_bin : strlen(ae.p8_str))); return; }
		if (at == P8_TAB)
		{
			p8_metaget(at, ae, p8_names_len);
			if (p8_t) { entity a1 = p8_frame(); a1.p8_s0t = at; a1.p8_s0n = an; a1.p8_s0e = ae; p8_call(p8_t, p8_n, p8_e, a1, 1); return; }
			p8_retn(ae.p8_len); return;
		}
		p8_err(strcat("attempt to get length of a ", p8_typename(at), " value")); return;
	}
	x = p8_arith(at, an, ae);
	if (op == 4)
	{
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
	else if (tg.p8_op == O_UPVAL) { entity u = fr.p8_cl.(tg.p8_fe); u.p8_vt = t; u.p8_vn = n; u.p8_ve = e; }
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
void p8_eval(entity n)
{
	entity fr = p8_fr, c;
	float op = n.p8_op, at, an, kt, kn;
	entity ae, ke;
	if (op == O_LOCAL)
	{
		p8_ex = 0;
		if (n.p8_x)
		{
			entity lf = ((n.p8_x & 2) ? p8_fr_of(fr, n.p8_num) : fr);
			if (n.p8_x & 1) { c = lf.(n.p8_fe); p8_t = c.p8_vt; p8_n = c.p8_vn; p8_e = c.p8_ve; }
			else { p8_t = lf.(n.p8_ft); p8_n = lf.(n.p8_fn); p8_e = lf.(n.p8_fe); }
		}
		else { p8_t = fr.(n.p8_ft); p8_n = fr.(n.p8_fn); p8_e = fr.(n.p8_fe); }
		return;
	}
	if (op == O_NUM) { p8_t = P8_NUM; p8_n = n.p8_num; p8_e = NULL; p8_ex = 0; return; }
	if (op == O_GLOBAL)
	{
		p8_ex = 0;
		if (n.p8_i0 == p8_g_ver)
		{
			entity ge = n.p8_sl;
			if (ge.p8_vt) { p8_t = ge.p8_vt; p8_n = ge.p8_vn; p8_e = ge.p8_ve; } else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; }
			return;
		}
		p8_getglobal_node(n); return;
	}
	if (op == O_UPVAL) { p8_ex = 0; c = fr.p8_cl.(n.p8_fe); p8_t = c.p8_vt; p8_n = c.p8_vn; p8_e = c.p8_ve; return; }
	if (op == O_STR) { p8_t = P8_STR; p8_n = 0; p8_e = n.p8_k; p8_ex = 0; return; }
	if (op == O_NIL) { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
	if (op == O_TRUE) { p8_retb(1); return; }
	if (op == O_FALSE) { p8_retb(0); return; }
	if (op == O_PAREN) { p8_eval(n.p8_a); return; }
	if (op == O_VARARG) { p8_ex = 0; if (fr.p8_vac > 0) p8_getslot(fr.p8_va, 0); else { p8_t = P8_NIL; p8_n = 0; p8_e = NULL; } return; }
	float was_safe = p8_safe_gc; p8_safe_gc = 0;
	if (op == O_BIN)
	{
		entity na = n.p8_a, nb = n.p8_b;
		float aop = na.p8_op, aex = 0, ahi = 0, alo = 0, bex = 0, bhi = 0, blo = 0;
		if (aop == O_LOCAL && !na.p8_x) { at = fr.(na.p8_ft); an = fr.(na.p8_fn); ae = fr.(na.p8_fe); }
		else if (aop == O_NUM) { at = P8_NUM; an = na.p8_num; ae = NULL; }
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
		else { p8_eval(na); if (p8_flow) { p8_safe_gc = was_safe; return; } at = p8_t; an = p8_n; ae = p8_e; if (at == P8_NUM && p8_ex) { aex = 1; ahi = p8_xhi; alo = p8_xlo; p8_ex = 0; } }
		float bop = nb.p8_op;
		if (bop == O_LOCAL && !nb.p8_x) { kt = fr.(nb.p8_ft); kn = fr.(nb.p8_fn); ke = fr.(nb.p8_fe); }
		else if (bop == O_NUM) { kt = P8_NUM; kn = nb.p8_num; ke = NULL; }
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
		else { p8_eval(nb); if (p8_flow) { p8_safe_gc = was_safe; return; } kt = p8_t; kn = p8_n; ke = p8_e; if (kt == P8_NUM && p8_ex) { bex = 1; bhi = p8_xhi; blo = p8_xlo; p8_ex = 0; } }
		float bin = n.p8_num;
		if (at == P8_NUM && kt == P8_NUM)
		{
			if (!aex && !bex && !ae && !ke && bin <= 14)
			{
				if (bin == 1) { float r = an + kn; p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r)); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 2) { float r = an - kn; p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r)); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 3) { float r = an * kn; p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r)); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 9) { p8_t = P8_BOOL; p8_n = (an == kn); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 10) { p8_t = P8_BOOL; p8_n = (an != kn); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 11) { p8_t = P8_BOOL; p8_n = (an < kn); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 12) { p8_t = P8_BOOL; p8_n = (an <= kn); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 13) { p8_t = P8_BOOL; p8_n = (an > kn); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 14) { p8_t = P8_BOOL; p8_n = (an >= kn); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 4 && kn != 0) { float r = an / kn; p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r)); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 5 && kn != 0) { float r = floor(an / kn); p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? r : p8_fix(r)); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
				if (bin == 6 && kn != 0) { float r = an - floor(an / kn) * kn; p8_t = P8_NUM; p8_n = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r)); p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
			}
			if (bin >= 15 && bin <= 22)
			{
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
				p8_safe_gc = was_safe; return;
			}
		}
		if (aex && !ae) { ae = p8_alloc(9); ae.p8_i0 = ahi; ae.p8_i1 = alo; }
		if (bex && !ke) { ke = p8_alloc(9); ke.p8_i0 = bhi; ke.p8_i1 = blo; }
		p8_binop(bin, at, an, ae, kt, kn, ke); p8_safe_gc = was_safe; return;
	}
	if (op == O_INDEX)
	{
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
		else if (aop == O_UPVAL) { c = fr.p8_cl.(na.p8_fe); at = c.p8_vt; an = c.p8_vn; ae = c.p8_ve; }
		else { p8_eval(na); if (p8_flow) { p8_safe_gc = was_safe; return; } at = p8_t; an = p8_n; ae = p8_e; p8_ex = 0; }
		float bop = nb.p8_op;
		if (bop == O_STR) { kt = P8_STR; kn = 0; ke = nb.p8_k; }
		else if (bop == O_LOCAL && !nb.p8_x) { kt = fr.(nb.p8_ft); kn = fr.(nb.p8_fn); ke = fr.(nb.p8_fe); }
		else if (bop == O_NUM) { kt = P8_NUM; kn = nb.p8_num; ke = NULL; }
		else if (bop == O_GLOBAL)
		{
			if (nb.p8_i0 == p8_g_ver)
			{
				entity gb = nb.p8_sl;
				if (gb.p8_vt) { kt = gb.p8_vt; kn = gb.p8_vn; ke = gb.p8_ve; } else { kt = P8_NIL; kn = 0; ke = NULL; }
			}
			else { p8_getglobal_node(nb); kt = p8_t; kn = p8_n; ke = p8_e; }
		}
		else { p8_eval(nb); if (p8_flow) { p8_safe_gc = was_safe; return; } kt = p8_t; kn = p8_n; ke = p8_e; p8_ex = 0; }
		p8_ex = 0;
		if (at == P8_TAB) { p8_rawget(ae, kt, kn, ke); if (p8_t || !ae.p8_meta) { p8_safe_gc = was_safe; return; } }
		p8_index(at, an, ae, kt, kn, ke); p8_safe_gc = was_safe; return;
	}
	if (op == O_CALL || op == O_METHOD) { p8_evmulti(n); p8_safe_gc = was_safe; return; }
	if (op == O_AND) { p8_eval(n.p8_a); if (p8_flow) { p8_safe_gc = was_safe; return; } if (p8_truthy(p8_t, p8_n)) p8_eval(n.p8_b); p8_safe_gc = was_safe; return; }
	if (op == O_OR) { p8_eval(n.p8_a); if (p8_flow) { p8_safe_gc = was_safe; return; } if (!p8_truthy(p8_t, p8_n)) p8_eval(n.p8_b); p8_safe_gc = was_safe; return; }
	if (op == O_UN)
	{
		p8_eval(n.p8_a); if (p8_flow) { p8_safe_gc = was_safe; return; }
		if (n.p8_num == 2) { float tr = (p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0)); p8_t = P8_BOOL; p8_n = tr; p8_e = NULL; p8_ex = 0; p8_safe_gc = was_safe; return; }
		p8_unop(n.p8_num, p8_t, p8_n, p8_e); p8_safe_gc = was_safe; return;
	}
	if (op == O_TABLE)
	{
		entity t = p8_newtable();
		if (!n.p8_a) { p8_t = P8_TAB; p8_n = 0; p8_e = t; p8_ex = 0; p8_safe_gc = was_safe; return; }
		float k = 1, j;
		for (entity it = n.p8_a; it; it = it.p8_nx)
		{
			if (it.p8_op == O_KEYITEM)
			{
				p8_eval(it.p8_a); if (p8_flow) { p8_safe_gc = was_safe; return; } if (p8_ex) p8_box_num(); kt = p8_t; kn = p8_n; ke = p8_e;
				p8_eval(it.p8_b); if (p8_flow) { p8_safe_gc = was_safe; return; } if (p8_ex) p8_box_num();
				p8_rawset(t, kt, kn, ke, p8_t, p8_n, p8_e); if (p8_flow) { p8_safe_gc = was_safe; return; }
			}
			else if (!it.p8_nx && it.p8_a.p8_multi)
			{
				p8_evmulti(it.p8_a); if (p8_flow) { p8_safe_gc = was_safe; return; } if (p8_ex) p8_box_num();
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
			else { p8_eval(it.p8_a); if (p8_flow) { p8_safe_gc = was_safe; return; } if (p8_ex) p8_box_num(); p8_rawset(t, P8_NUM, k, NULL, p8_t, p8_n, p8_e); k += 1; }
		}
		p8_t = P8_TAB; p8_n = 0; p8_e = t; p8_ex = 0; p8_safe_gc = was_safe; return;
	}
	if (op == O_FUNC)
	{
		entity P = n.p8_a, cl = p8_alloc(4); p8_idc += 1; cl.p8_id = p8_idc; cl.p8_proto = P;
		for (entity u = P.p8_b; u; u = u.p8_nx)
		{
			if (u.p8_x) cl.(u.p8_pe) = fr.p8_cl.(u.p8_fe);
			else { entity uf = ((u.p8_num >= 64) ? p8_fr_of(fr, u.p8_num) : fr); cl.(u.p8_pe) = uf.(u.p8_fe); }
		}
		p8_t = P8_FUN; p8_n = 0; p8_e = cl; p8_ex = 0; p8_safe_gc = was_safe; return;
	}
	p8_safe_gc = was_safe;
	p8_err(strcat("node ", ftos(op)));
}
void p8_co_push(float op, entity fr, entity nb, entity nc, entity nd, float vnum, float vi0, float vi1, float vx)
{
	entity cn = p8_alloc(13);
	if (cn == p8_oom_ent) return;
	cn.p8_op = op; cn.p8_a = fr; cn.p8_b = nb; cn.p8_c = nc; cn.p8_d = nd;
	cn.p8_num = vnum; cn.p8_i0 = vi0; cn.p8_i1 = vi1; cn.p8_x = vx; cn.p8_src_line = vx;
	cn.p8_nx = p8_co_stack; p8_co_stack = cn;
}
void p8_co_free_chain(entity cn)
{
	while (cn)
	{
		entity nx = cn.p8_nx; cn.p8_nx = NULL;
		if (cn.p8_op == 1 && cn.p8_a) { p8_release(cn.p8_a); cn.p8_a = NULL; }
		else if ((cn.p8_op == 6 || cn.p8_op == 7 || cn.p8_op == 8) && cn.p8_c) { p8_release(cn.p8_c); cn.p8_c = NULL; }
		if (cn.p8_op == 8 && cn.p8_d) { p8_release(cn.p8_d); cn.p8_d = NULL; }
		cn = nx;
	}
}
void p8_builtin(float id, entity st, entity a, float argc);
void p8_pset(float x, float y, float c);
void p8_rectfill(float x0, float y0, float x1, float y1, float c);
void p8_spr(float n, float x, float y, float w, float h, float fx, float fy);
float p8_pget(float x, float y);
float p8_sget(float x, float y);
float p8_mget(float x, float y);
void p8_mset(float x, float y, float v);
float p8_pressed(float i);
float p8_peek(float a);
void p8_poke(float a, float v);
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
			if (na.p8_i0 == p8_g_ver)
			{
				entity ge = na.p8_sl;
				if (ge.p8_vt) { ft = ge.p8_vt; fn = ge.p8_vn; fe = ge.p8_ve; } else { ft = P8_NIL; fn = 0; fe = NULL; }
			}
			else { p8_getglobal_node(na); ft = p8_t; fn = p8_n; fe = p8_e; }
		}
		else if (na.p8_op == O_LOCAL && !na.p8_x) { ft = fr.(na.p8_ft); fn = fr.(na.p8_fn); fe = fr.(na.p8_fe); }
		else if (na.p8_op == O_UPVAL) { entity uc = fr.p8_cl.(na.p8_fe); ft = uc.p8_vt; fn = uc.p8_vn; fe = uc.p8_ve; }
		else { p8_eval(na); if (p8_flow) return; ft = p8_t; fn = p8_n; fe = p8_e; }
		// Zero-frame-allocation inline fast paths for hottest PICO-8 builtins
		if (ft == P8_BUI)
		{
			entity a0 = n.p8_b;
			if (a0)
			{
				entity a1 = a0.p8_nx;
				if (!a1)
				{
					if ((fn >= 30 && fn <= 36) || fn == 26 || fn == 27 || fn == 84 || fn == 85) // B_FLR..B_COS, B_BTN(26), B_BTNP(27), B_PEEK(84), 1-arg B_POKE(85)
					{
						p8_eval(a0); if (p8_flow) return;
						if (p8_t == P8_NUM && !p8_ex)
						{
							float vx = p8_n;
							if (fn == 85) { p8_poke(vx, 0); p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
							p8_rc = 1; p8_e = NULL; p8_ex = 0;
							if (fn == 26 || fn == 27)
							{
								float bi = floor(vx);
								p8_t = P8_BOOL;
								if (bi < 0 || bi >= 6) p8_n = 0;
								else if (fn == 26) p8_n = ((p8_buttons & ((bi == 0) ? 1 : ((bi == 1) ? 2 : ((bi == 2) ? 4 : ((bi == 3) ? 8 : ((bi == 4) ? 16 : 32)))))) != 0);
								else p8_n = p8_pressed(bi);
								return;
							}
							p8_t = P8_NUM;
							if (fn == 30) { p8_n = floor(vx); return; }
							if (fn == 32) { p8_n = ((vx == -32768) ? -32768 : fabs(vx)); return; }
							if (fn == 84) { p8_n = p8_peek(vx); return; }
							if (fn == 31) { p8_n = ((vx > 32767) ? p8_fix(ceil(vx)) : ceil(vx)); return; }
							if (fn == 33) { p8_n = ((vx < 0) ? -1 : 1); return; }
							if (fn == 34) { p8_n = ((vx <= 0) ? 0 : p8_fix(sqrt(vx))); return; }
							if (fn == 35) { p8_n = p8_fix(-sin(vx * 6.2831853)); return; }
							p8_n = p8_fix(cos(vx * 6.2831853)); return;
						}
						if (p8_ex) p8_box_num();
						args = p8_frame(); args.p8_s0t = p8_t; args.p8_s0n = p8_n; args.p8_s0e = p8_e;
						p8_rc = 1; p8_builtin(fn, fe, args, 1);
						if (p8_rf != args) p8_release(args);
						return;
					}
				}
				else
				{
					entity a2 = a1.p8_nx;
					if (!a2)
					{
						if (fn == 38 || fn == 39 || fn == 16 || fn == 3 || fn == 12 || fn == 85) // B_MIN, B_MAX, B_SGET, B_PGET, B_MGET, B_POKE(85)
						{
							p8_eval(a0); if (p8_flow) return; if (p8_ex) p8_box_num();
							float t0 = p8_t, n0 = p8_n; entity e0 = p8_e;
							p8_eval(a1); if (p8_flow) return; if (p8_ex) p8_box_num();
							if (t0 == P8_NUM && p8_t == P8_NUM)
							{
								float vx2 = n0, vy2 = p8_n;
								if (fn == 85) { p8_poke(vx2, vy2); p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return; }
								p8_rc = 1; p8_t = P8_NUM; p8_e = NULL; p8_ex = 0;
								if (fn == 38) { p8_n = ((vx2 < vy2) ? vx2 : vy2); return; }
								if (fn == 39) { p8_n = ((vx2 > vy2) ? vx2 : vy2); return; }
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
					}
					else
					{
						entity a3 = a2.p8_nx;
						if (!a3 && (fn == 2 || fn == 9 || fn == 13 || fn == 40)) // B_PSET(2), B_SPR(9), B_MSET(13), B_MID(40)
						{
							p8_eval(a0); if (p8_flow) return; if (p8_ex) p8_box_num();
							float t0b = p8_t, n0b = p8_n; entity e0b = p8_e;
							p8_eval(a1); if (p8_flow) return; if (p8_ex) p8_box_num();
							float t1b = p8_t, n1b = p8_n; entity e1b = p8_e;
							p8_eval(a2); if (p8_flow) return; if (p8_ex) p8_box_num();
							if (t0b == P8_NUM && t1b == P8_NUM && p8_t == P8_NUM)
							{
								float vx3 = n0b, vy3 = n1b, vz3 = p8_n;
								if (fn == 13)
								{
									p8_mset(vx3, vy3, vz3);
									p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
								}
								if (fn == 2)
								{
									p8_pen = vz3; p8_pset(vx3, vy3, vz3);
									p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
								}
								if (fn == 9)
								{
									p8_spr(vx3, vy3, vz3, 1, 1, 0, 0);
									p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
								}
								p8_rc = 1; p8_t = P8_NUM; p8_e = NULL; p8_ex = 0;
								if (vx3 > vy3) p8_n = ((vy3 > vz3) ? vy3 : ((vx3 < vz3) ? vx3 : vz3));
								else p8_n = ((vx3 > vz3) ? vx3 : ((vy3 < vz3) ? vy3 : vz3));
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
						if (a3 && fn == 4 && a3.p8_nx && !a3.p8_nx.p8_nx) // B_RECTFILL(4) with 5 args
						{
							entity a4 = a3.p8_nx;
							p8_eval(a0); if (p8_flow) return; if (p8_ex) p8_box_num();
							float rt0 = p8_t, rn0 = p8_n; entity re0 = p8_e;
							p8_eval(a1); if (p8_flow) return; if (p8_ex) p8_box_num();
							float rt1 = p8_t, rn1 = p8_n; entity re1 = p8_e;
							p8_eval(a2); if (p8_flow) return; if (p8_ex) p8_box_num();
							float rt2 = p8_t, rn2 = p8_n; entity re2 = p8_e;
							p8_eval(a3); if (p8_flow) return; if (p8_ex) p8_box_num();
							float rt3 = p8_t, rn3 = p8_n; entity re3 = p8_e;
							p8_eval(a4); if (p8_flow) return; if (p8_ex) p8_box_num();
							if (rt0 == P8_NUM && rt1 == P8_NUM && rt2 == P8_NUM && rt3 == P8_NUM && p8_t == P8_NUM)
							{
								p8_pen = p8_n;
								p8_rectfill(rn0, rn1, rn2, rn3, p8_n);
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
							return;
						}
					}
				}
			}
		}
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
		float caller_line = p8_cur_line;
		args.p8_src_line = caller_line;
		if (P.p8_src_line) p8_cur_line = P.p8_src_line;
		args.p8_apv = p8_fr; p8_fr = args;
		p8_execblock(P.p8_a, args);
		p8_fr = args.p8_apv; args.p8_apv = NULL;
		if (p8_flow != 4) p8_cur_line = caller_line;
		if (p8_flow == 5)
		{
			p8_y_push(3, NULL, args, 0, 0, 0);
			if (p8_depth > 0) p8_depth -= 1;
			return;
		}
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
		if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
		if (s.p8_src_line) p8_cur_line = s.p8_src_line;
		float sop = s.p8_op;
		if (sop == O_ASSIGN && s.p8_x == 1 && !s.p8_b.p8_nx && !s.p8_b.p8_multi)
		{
			entity T = s.p8_a;
			float top = T.p8_op;
			if (top == O_LOCAL && !T.p8_x)
			{
				p8_eval(s.p8_b);
				if (!p8_flow) { if (p8_ex) p8_box_num(); fr.(T.p8_ft) = p8_t; fr.(T.p8_fn) = p8_n; fr.(T.p8_fe) = p8_e; }
			}
			else if (top == O_GLOBAL)
			{
				p8_eval(s.p8_b);
				if (!p8_flow)
				{
					if (p8_ex) p8_box_num();
					if (T.p8_i0 == p8_g_ver && p8_t != P8_NIL) { entity ge = T.p8_sl; ge.p8_vt = p8_t; ge.p8_vn = p8_n; ge.p8_ve = p8_e; }
					else p8_setglobal_node(T, p8_t, p8_n, p8_e);
				}
			}
			else p8_exec(s, fr);
		}
		else if (sop == O_CALLST) p8_evmulti(s.p8_a);
		else if (sop == O_IF)
		{
			p8_eval(s.p8_a);
			if (!p8_flow) { if (!(p8_t == P8_NIL || (p8_t == P8_BOOL && p8_n == 0))) p8_execblock(s.p8_b, fr); else if (s.p8_x) p8_execblock(s.p8_c, fr); }
		}
		else p8_exec(s, fr);
		if (p8_flow)
		{
			if (p8_flow == 5) { p8_y_push(2, s.p8_nx, fr, 0, 0, 0); return; }
			if (p8_flow == 6) { p8_co_push(2, fr, s.p8_nx, first, NULL, 0, 0, 0, 0); return; }
			if (p8_flow != 3) return;
			entity at = first; while (at && !(at.p8_op == O_LABEL && at.p8_k == p8_golab)) at = at.p8_nx;
			if (!at) return;
			p8_flow = 0; s = at; continue;
		}
		// Safe mid-frame GC between statements only when free pool is empty and edict pressure is high
		if (p8_safe_gc && !p8_spare && p8_max_edict >= 26000 && p8_galloc >= p8_midgc_next)
		{
			p8_gc();
			p8_steps += 4000;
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
				else if (ta.p8_op == O_GLOBAL)
				{
					if (ta.p8_i0 == p8_g_ver) { entity ga = ta.p8_sl; if (ga.p8_vt) { at = ga.p8_vt; an = ga.p8_vn; ae = ga.p8_ve; } else { at = P8_NIL; an = 0; ae = NULL; } }
					else { p8_getglobal_node(ta); at = p8_t; an = p8_n; ae = p8_e; }
				}
				else if (ta.p8_op == O_UPVAL) { entity cc = fr.p8_cl.(ta.p8_fe); at = cc.p8_vt; an = cc.p8_vn; ae = cc.p8_ve; }
				else { p8_eval(ta); if (p8_flow) return; at = p8_t; an = p8_n; ae = p8_e; }
				if (tb.p8_op == O_STR) { kt = P8_STR; kn = 0; ke = tb.p8_k; }
				else if (tb.p8_op == O_LOCAL && !tb.p8_x) { kt = fr.(tb.p8_ft); kn = fr.(tb.p8_fn); ke = fr.(tb.p8_fe); }
				else if (tb.p8_op == O_NUM) { kt = P8_NUM; kn = tb.p8_num; ke = NULL; }
				else { p8_eval(tb); if (p8_flow) return; kt = p8_t; kn = p8_n; ke = p8_e; }
				if (nb.p8_op == O_LOCAL && !nb.p8_x) { p8_t = fr.(nb.p8_ft); p8_n = fr.(nb.p8_fn); p8_e = fr.(nb.p8_fe); p8_ex = 0; }
				else if (nb.p8_op == O_NUM) { p8_t = P8_NUM; p8_n = nb.p8_num; p8_e = NULL; p8_ex = 0; }
				else { p8_eval(nb); if (p8_flow) return; if (p8_ex) p8_box_num(); }
				if (at == P8_TAB && !ae.p8_meta) { p8_rawset(ae, kt, kn, ke, p8_t, p8_n, p8_e); return; }
				p8_setindex(at, an, ae, kt, kn, ke, p8_t, p8_n, p8_e); return;
			}
			p8_eval(n.p8_b); if (p8_flow) return; if (p8_ex) p8_box_num();
			p8_assignto(T, p8_t, p8_n, p8_e, fr); return;
		}
		// Fast path for 2-target parallel assignment (e.g. e, n[d] = n[d], e) with zero frame allocation
		if (n.p8_x == 2 && n.p8_b && n.p8_b.p8_nx && !n.p8_b.p8_nx.p8_nx && !n.p8_b.p8_nx.p8_multi)
		{
			entity T0 = n.p8_a, T1 = T0.p8_nx, R0 = n.p8_b, R1 = R0.p8_nx;
			float o0t = 0, o0n = 0, k0t = 0, k0n = 0, o1t = 0, o1n = 0, k1t = 0, k1n = 0;
			entity o0e = NULL, k0e = NULL, o1e = NULL, k1e = NULL;
			if (T0.p8_op == O_INDEX)
			{
				entity t0a = T0.p8_a, t0b = T0.p8_b;
				if (t0a.p8_op == O_LOCAL && !t0a.p8_x) { o0t = fr.(t0a.p8_ft); o0n = fr.(t0a.p8_fn); o0e = fr.(t0a.p8_fe); }
				else { p8_eval(t0a); if (p8_flow) return; if (p8_ex) p8_box_num(); o0t = p8_t; o0n = p8_n; o0e = p8_e; }
				if (t0b.p8_op == O_LOCAL && !t0b.p8_x) { k0t = fr.(t0b.p8_ft); k0n = fr.(t0b.p8_fn); k0e = fr.(t0b.p8_fe); }
				else { p8_eval(t0b); if (p8_flow) return; if (p8_ex) p8_box_num(); k0t = p8_t; k0n = p8_n; k0e = p8_e; }
			}
			if (T1.p8_op == O_INDEX)
			{
				entity t1a = T1.p8_a, t1b = T1.p8_b;
				if (t1a.p8_op == O_LOCAL && !t1a.p8_x) { o1t = fr.(t1a.p8_ft); o1n = fr.(t1a.p8_fn); o1e = fr.(t1a.p8_fe); }
				else { p8_eval(t1a); if (p8_flow) return; if (p8_ex) p8_box_num(); o1t = p8_t; o1n = p8_n; o1e = p8_e; }
				if (t1b.p8_op == O_LOCAL && !t1b.p8_x) { k1t = fr.(t1b.p8_ft); k1n = fr.(t1b.p8_fn); k1e = fr.(t1b.p8_fe); }
				else { p8_eval(t1b); if (p8_flow) return; if (p8_ex) p8_box_num(); k1t = p8_t; k1n = p8_n; k1e = p8_e; }
			}
			float v0t, v0n, v1t, v1n; entity v0e, v1e;
			if (R0.p8_op == O_LOCAL && !R0.p8_x) { v0t = fr.(R0.p8_ft); v0n = fr.(R0.p8_fn); v0e = fr.(R0.p8_fe); }
			else { p8_eval(R0); if (p8_flow) return; if (p8_ex) p8_box_num(); v0t = p8_t; v0n = p8_n; v0e = p8_e; }
			if (R1.p8_op == O_LOCAL && !R1.p8_x) { v1t = fr.(R1.p8_ft); v1n = fr.(R1.p8_fn); v1e = fr.(R1.p8_fe); }
			else { p8_eval(R1); if (p8_flow) return; if (p8_ex) p8_box_num(); v1t = p8_t; v1n = p8_n; v1e = p8_e; }
			if (T0.p8_op == O_LOCAL && !T0.p8_x) { fr.(T0.p8_ft) = v0t; fr.(T0.p8_fn) = v0n; fr.(T0.p8_fe) = v0e; }
			else if (T0.p8_op == O_INDEX) { if (o0t == P8_TAB && !o0e.p8_meta) p8_rawset(o0e, k0t, k0n, k0e, v0t, v0n, v0e); else p8_setindex(o0t, o0n, o0e, k0t, k0n, k0e, v0t, v0n, v0e); }
			else p8_assignto(T0, v0t, v0n, v0e, fr);
			if (p8_flow) return;
			if (T1.p8_op == O_LOCAL && !T1.p8_x) { fr.(T1.p8_ft) = v1t; fr.(T1.p8_fn) = v1n; fr.(T1.p8_fe) = v1e; }
			else if (T1.p8_op == O_INDEX) { if (o1t == P8_TAB && !o1e.p8_meta) p8_rawset(o1e, k1t, k1n, k1e, v1t, v1n, v1e); else p8_setindex(o1t, o1n, o1e, k1t, k1n, k1e, v1t, v1n, v1e); }
			else p8_assignto(T1, v1t, v1n, v1e, fr);
			return;
		}
		entity tg = p8_frame(); float j = 0;   // each target's table and key at 2j and 2j + 1
		for (s = n.p8_a; s; s = s.p8_nx)
		{
			if (s.p8_op == O_INDEX)
			{
				p8_eval(s.p8_a); if (p8_flow) { p8_release(tg); return; } if (p8_ex) p8_box_num(); p8_setslot(tg, 2 * j, p8_t, p8_n, p8_e);
				p8_eval(s.p8_b); if (p8_flow) { p8_release(tg); return; } if (p8_ex) p8_box_num(); p8_setslot(tg, 2 * j + 1, p8_t, p8_n, p8_e);
			}
			j += 1;
		}
		tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(8, fr, n, tmp, tg, cnt, 0, 0, 0); return; }
			p8_release(tg); p8_release(tmp); return;
		}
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
			entity lf = ((sl.p8_x & 2) ? p8_fr_of(fr, sl.p8_num) : fr);
			if (sl.p8_x & 1) { entity cc = lf.(sl.p8_fe); cc.p8_vt = p8_t; cc.p8_vn = p8_n; cc.p8_ve = p8_e; }
			else { lf.(sl.p8_ft) = p8_t; lf.(sl.p8_fn) = p8_n; lf.(sl.p8_fe) = p8_e; }
			return;
		}
		if (!n.p8_a.p8_nx && !n.p8_b) { p8_declare(fr, n.p8_a, P8_NIL, 0, NULL); return; }
		if (!n.p8_a.p8_nx && !n.p8_b.p8_nx && !n.p8_b.p8_multi) { p8_eval(n.p8_b); if (p8_flow) return; if (p8_ex) p8_box_num(); p8_declare(fr, n.p8_a, p8_t, p8_n, p8_e); return; }
		tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(7, fr, n, tmp, NULL, cnt, 0, 0, 0); return; }
			p8_release(tmp); return;
		}
		k = 0;
		for (s = n.p8_a; s; s = s.p8_nx) { if (k < cnt) { p8_getslot(tmp, k); p8_declare(fr, s, p8_t, p8_n, p8_e); } else p8_declare(fr, s, P8_NIL, 0, NULL); k += 1; }
		p8_release(tmp); return;
	}
	if (op == O_OPSET)
	{
		entity T2 = n.p8_a;
		if ((n.p8_num == 1 || n.p8_num == 2) && T2.p8_op == O_LOCAL && !T2.p8_x && fr.(T2.p8_ft) == P8_NUM && !fr.(T2.p8_fe))
		{
			entity rh = n.p8_b;
			if (rh.p8_op == O_NUM)
			{
				float r = fr.(T2.p8_fn) + ((n.p8_num == 1) ? rh.p8_num : -rh.p8_num);
				fr.(T2.p8_fn) = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r));
				return;
			}
			if (rh.p8_op == O_LOCAL && !rh.p8_x && fr.(rh.p8_ft) == P8_NUM && !fr.(rh.p8_fe))
			{
				float r = fr.(T2.p8_fn) + ((n.p8_num == 1) ? fr.(rh.p8_fn) : -fr.(rh.p8_fn));
				fr.(T2.p8_fn) = ((r >= -32768 && r < 32768) ? floor(r * 65536) / 65536 : p8_fix(r));
				return;
			}
		}
		if ((n.p8_num == 1 || n.p8_num == 2) && T2.p8_op == O_GLOBAL && T2.p8_i0 == p8_g_ver)
		{
			entity g2 = T2.p8_sl;
			if (g2.p8_vt == P8_NUM && !g2.p8_ve)
			{
				entity rh2 = n.p8_b;
				if (rh2.p8_op == O_NUM)
				{
					float r2 = g2.p8_vn + ((n.p8_num == 1) ? rh2.p8_num : -rh2.p8_num);
					g2.p8_vn = ((r2 >= -32768 && r2 < 32768) ? floor(r2 * 65536) / 65536 : p8_fix(r2));
					return;
				}
			}
		}
		if (T2.p8_op == O_INDEX)
		{
			entity ia = T2.p8_a, ib = T2.p8_b, ir = n.p8_b;
			if (ia.p8_op == O_LOCAL && !ia.p8_x) { at = fr.(ia.p8_ft); an = fr.(ia.p8_fn); ae = fr.(ia.p8_fe); }
			else if (ia.p8_op == O_GLOBAL)
			{
				if (ia.p8_i0 == p8_g_ver) { entity ga = ia.p8_sl; if (ga.p8_vt) { at = ga.p8_vt; an = ga.p8_vn; ae = ga.p8_ve; } else { at = P8_NIL; an = 0; ae = NULL; } }
				else { p8_getglobal_node(ia); at = p8_t; an = p8_n; ae = p8_e; }
			}
			else { p8_eval(ia); if (p8_flow) return; at = p8_t; an = p8_n; ae = p8_e; }
			if (ib.p8_op == O_STR) { kt = P8_STR; kn = 0; ke = ib.p8_k; }
			else if (ib.p8_op == O_LOCAL && !ib.p8_x) { kt = fr.(ib.p8_ft); kn = fr.(ib.p8_fn); ke = fr.(ib.p8_fe); }
			else { p8_eval(ib); if (p8_flow) return; kt = p8_t; kn = p8_n; ke = p8_e; }
			if (at == P8_TAB && !ae.p8_meta) p8_rawget(ae, kt, kn, ke);
			else { p8_index(at, an, ae, kt, kn, ke); if (p8_flow) return; }
			float ot = p8_t, on = p8_n; entity oe = p8_e;
			if (ir.p8_op == O_NUM) { p8_t = P8_NUM; p8_n = ir.p8_num; p8_e = NULL; p8_ex = 0; }
			else if (ir.p8_op == O_LOCAL && !ir.p8_x) { p8_t = fr.(ir.p8_ft); p8_n = fr.(ir.p8_fn); p8_e = fr.(ir.p8_fe); p8_ex = 0; }
			else { p8_eval(ir); if (p8_flow) return; if (p8_ex) p8_box_num(); }
			if (ot == P8_NUM && p8_t == P8_NUM && !oe && !p8_e && (n.p8_num == 1 || n.p8_num == 2))
			{
				float r3 = on + ((n.p8_num == 1) ? p8_n : -p8_n);
				p8_n = ((r3 >= -32768 && r3 < 32768) ? floor(r3 * 65536) / 65536 : p8_fix(r3));
				if (at == P8_TAB && !ae.p8_meta) { p8_rawset(ae, kt, kn, ke, P8_NUM, p8_n, NULL); return; }
				p8_setindex(at, an, ae, kt, kn, ke, P8_NUM, p8_n, NULL); return;
			}
			p8_binop(n.p8_num, ot, on, oe, p8_t, p8_n, p8_e); if (p8_flow) return; if (p8_ex) p8_box_num();
			if (at == P8_TAB && !ae.p8_meta) { p8_rawset(ae, kt, kn, ke, p8_t, p8_n, p8_e); return; }
			p8_setindex(at, an, ae, kt, kn, ke, p8_t, p8_n, p8_e); return;
		}
		p8_eval(T2); if (p8_flow) return; if (p8_ex) p8_box_num(); at = p8_t; an = p8_n; ae = p8_e;
		p8_eval(n.p8_b); if (p8_flow) return; if (p8_ex) p8_box_num();
		p8_binop(n.p8_num, at, an, ae, p8_t, p8_n, p8_e); if (p8_flow) return; if (p8_ex) p8_box_num();
		p8_assignto(T2, p8_t, p8_n, p8_e, fr); return;
	}
	if (op == O_RETURN)
	{
		if (!n.p8_a) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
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
		entity fsl = n.p8_sl;
		if (!fsl.p8_x && c == 1 && a == floor(a) && b < 32767 && !(p8_started == 1 && p8_depth <= 12))
		{
			.float sft = fsl.p8_ft, sfn = fsl.p8_fn;
			.entity sfe = fsl.p8_fe;
			entity body = n.p8_d;
			for (float i = a; i <= b; i += 1)
			{
				if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
				fr.(sft) = P8_NUM; fr.(sfn) = i; fr.(sfe) = NULL;
				p8_execblock(body, fr);
				if (p8_flow)
				{
					if (p8_flow == 6)
					{
						float ni0 = i + 1;
						p8_co_push(3, fr, n, NULL, NULL, ni0, b, 1, (ni0 > b));
						return;
					}
					if (p8_flow == 1) { p8_flow = 0; break; }
					return;
				}
			}
			return;
		}
		for (float i = a; ((c > 0) ? i <= b : i >= b); i = p8_fix(i + c))
		{
			if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
			{
				p8_y_push(1, n, fr, i, b, c);
				p8_flow = 5; return;
			}
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_declare(fr, n.p8_sl, P8_NUM, i, NULL);
			p8_execblock(n.p8_d, fr);
			if (p8_flow)
			{
				if (p8_flow == 5)
				{
					float ni = p8_fix(i + c);
					if (!((i + c > 32767.99 && c > 0) || (i + c < -32768 && c < 0)) && ((c > 0) ? ni <= b : ni >= b))
						p8_y_push(1, n, fr, ni, b, c);
					return;
				}
				if (p8_flow == 6)
				{
					float ni2 = p8_fix(i + c);
					float done2 = ((i + c > 32767.99 && c > 0) || (i + c < -32768 && c < 0) || !((c > 0) ? ni2 <= b : ni2 >= b));
					p8_co_push(3, fr, n, NULL, NULL, ni2, b, c, done2);
					return;
				}
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
			if (i + c > 32767.99 && c > 0) break;
			if (i + c < -32768 && c < 0) break;
		}
		return;
	}
	if (op == O_WHILE)
	{
		for (;;)
		{
			if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
			{
				p8_y_push(4, n, fr, 0, 0, 0);
				p8_flow = 5; return;
			}
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_eval(n.p8_a); if (p8_flow) return;
			if (!p8_truthy(p8_t, p8_n)) break;
			p8_execblock(n.p8_b, fr);
			if (p8_flow)
			{
				if (p8_flow == 5) { p8_y_push(4, n, fr, 0, 0, 0); return; }
				if (p8_flow == 6) { p8_co_push(4, fr, n, NULL, NULL, 0, 0, 0, 0); return; }
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
		}
		return;
	}
	if (op == O_GENFOR)
	{
		tmp = p8_frame(); cnt = p8_evlist(n.p8_b, tmp, 0);
		if (p8_flow) { p8_release(tmp); return; }
		if (cnt < 1) { tmp.p8_s0t = P8_NIL; tmp.p8_s0n = 0; tmp.p8_s0e = NULL; }
		if (cnt < 2) { tmp.p8_s1t = P8_NIL; tmp.p8_s1n = 0; tmp.p8_s1e = NULL; }
		if (cnt < 3) { tmp.p8_s2t = P8_NIL; tmp.p8_s2n = 0; tmp.p8_s2e = NULL; }
		tmp.p8_i1 = 3; tmp.p8_apv = p8_root_frames; p8_root_frames = tmp;
		for (;;)
		{
			if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
			{
				p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
				p8_y_push(6, n, fr, 0, 0, 0);
				if (p8_y_len > 0) p8_y_tmp[p8_y_len - 1] = tmp;
				p8_flow = 5; return;
			}
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); break; }
			entity args = p8_frame();
			args.p8_s0t = tmp.p8_s1t; args.p8_s0n = tmp.p8_s1n; args.p8_s0e = tmp.p8_s1e;
			args.p8_s1t = tmp.p8_s2t; args.p8_s1n = tmp.p8_s2n; args.p8_s1e = tmp.p8_s2e;
			p8_call(tmp.p8_s0t, tmp.p8_s0n, tmp.p8_s0e, args, 2); if (p8_flow) break;
			if (p8_rc == 0 || p8_t == P8_NIL) break;
			if (p8_ex) p8_box_num();
			tmp.p8_s2t = p8_t; tmp.p8_s2n = p8_n; tmp.p8_s2e = p8_e;
			float rc = p8_rc; k = 0;
			for (s = n.p8_a; s; s = s.p8_nx)
			{
				if (k == 0) p8_declare(fr, s, tmp.p8_s2t, tmp.p8_s2n, tmp.p8_s2e);
				else if (k < rc) { p8_getslot(p8_rf, k); p8_declare(fr, s, p8_t, p8_n, p8_e); }
				else p8_declare(fr, s, P8_NIL, 0, NULL);
				k += 1;
			}
			p8_execblock(n.p8_d, fr);
			if (p8_flow) { if (p8_flow == 1) { p8_flow = 0; break; } break; }
		}
		p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
		if (p8_flow == 5)
		{
			p8_y_push(6, n, fr, 0, 0, 0);
			if (p8_y_len > 0) p8_y_tmp[p8_y_len - 1] = tmp;
			return;
		}
		if (p8_flow == 6) { p8_co_push(6, fr, n, tmp, NULL, 0, 0, 0, 0); return; }
		p8_release(tmp);
		return;
	}
	if (op == O_DO) { p8_execblock(n.p8_a, fr); return; }
	if (op == O_REPEAT)
	{
		for (;;)
		{
			if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
			{
				p8_y_push(5, n, fr, 0, 0, 0);
				p8_flow = 5; return;
			}
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_execblock(n.p8_a, fr);
			if (p8_flow)
			{
				if (p8_flow == 5) { p8_y_push(5, n, fr, 0, 0, 0); return; }
				if (p8_flow == 6) { p8_co_push(5, fr, n, NULL, NULL, 0, 0, 0, 0); return; }
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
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

void p8_execblock_from(entity start, entity first, entity fr)
{
	for (entity s = start; s; )
	{
		if (s.p8_src_line) p8_cur_line = s.p8_src_line;
		float sop = s.p8_op;
		if (sop == O_CALLST) p8_evmulti(s.p8_a);
		else if (sop == O_IF)
		{
			p8_eval(s.p8_a);
			if (!p8_flow) { if (p8_truthy(p8_t, p8_n)) p8_execblock(s.p8_b, fr); else if (s.p8_x) p8_execblock(s.p8_c, fr); }
		}
		else p8_exec(s, fr);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(2, fr, s.p8_nx, first, NULL, 0, 0, 0, 0); return; }
			if (p8_flow != 3) return;
			entity at = first; while (at && !(at.p8_op == O_LABEL && at.p8_k == p8_golab)) at = at.p8_nx;
			if (!at) return;
			p8_flow = 0; s = at; continue;
		}
		s = s.p8_nx;
	}
}
void p8_co_resume_chain(entity cn)
{
	entity sub = cn.p8_nx; cn.p8_nx = NULL;
	float op = cn.p8_op;
	entity fr = cn.p8_a;
	if (op == 1) // CO_CALL
	{
		float caller_line = cn.p8_src_line;
		cn.p8_a = NULL;
		p8_depth += 1;
		fr.p8_apv = p8_fr; p8_fr = fr;
		if (sub) p8_co_resume_chain(sub);
		p8_fr = fr.p8_apv; fr.p8_apv = NULL;
		if (p8_flow != 4) p8_cur_line = caller_line;
		if (p8_flow == 6)
		{
			p8_co_push(1, fr, NULL, NULL, NULL, 0, 0, 0, caller_line);
			if (p8_depth > 0) p8_depth -= 1;
			return;
		}
		if (p8_flow == 2) p8_flow = 0;
		else if (p8_flow == 1 || p8_flow == 3) { p8_flow = 0; p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
		else if (!p8_flow) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
		if (p8_depth > 0) p8_depth -= 1;
		if (p8_rf != fr) p8_release(fr);
		return;
	}
	if (op == 2) // CO_BLOCK
	{
		entity next_s = cn.p8_b, first = cn.p8_c;
		if (sub) p8_co_resume_chain(sub);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(2, fr, next_s, first, NULL, 0, 0, 0, 0); return; }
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
		float fi = cn.p8_num, fb = cn.p8_i0, fc = cn.p8_i1, fdone = cn.p8_x;
		if (sub) p8_co_resume_chain(sub);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(3, fr, nd, NULL, NULL, fi, fb, fc, fdone); return; }
			if (p8_flow == 1) { p8_flow = 0; return; }
			return;
		}
		if (fdone) return;
		for (float i = fi; ((fc > 0) ? i <= fb : i >= fb); i = p8_fix(i + fc))
		{
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_declare(fr, nd.p8_sl, P8_NUM, i, NULL);
			p8_execblock(nd.p8_d, fr);
			if (p8_flow)
			{
				if (p8_flow == 6)
				{
					float ni = p8_fix(i + fc);
					float ndone = ((i + fc > 32767.99 && fc > 0) || (i + fc < -32768 && fc < 0) || !((fc > 0) ? ni <= fb : ni >= fb));
					p8_co_push(3, fr, nd, NULL, NULL, ni, fb, fc, ndone);
					return;
				}
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
			if (i + fc > 32767.99 && fc > 0) break;
			if (i + fc < -32768 && fc < 0) break;
		}
		return;
	}
	if (op == 4) // CO_WHILE
	{
		entity nd = cn.p8_b;
		if (sub) p8_co_resume_chain(sub);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(4, fr, nd, NULL, NULL, 0, 0, 0, 0); return; }
			if (p8_flow == 1) { p8_flow = 0; return; }
			return;
		}
		p8_exec(nd, fr);
		return;
	}
	if (op == 5) // CO_REPEAT
	{
		entity nd = cn.p8_b;
		if (sub) p8_co_resume_chain(sub);
		if (p8_flow)
		{
			if (p8_flow == 6) { p8_co_push(5, fr, nd, NULL, NULL, 0, 0, 0, 0); return; }
			if (p8_flow == 1) { p8_flow = 0; return; }
			return;
		}
		p8_eval(nd.p8_b); if (p8_flow) return;
		if (p8_truthy(p8_t, p8_n)) return;
		p8_exec(nd, fr);
		return;
	}
	if (op == 6) // CO_GENFOR
	{
		entity nd = cn.p8_b, tmp = cn.p8_c;
		cn.p8_c = NULL;
		tmp.p8_apv = p8_root_frames; p8_root_frames = tmp;
		if (sub) p8_co_resume_chain(sub);
		if (p8_flow)
		{
			p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
			if (p8_flow == 6) { p8_co_push(6, fr, nd, tmp, NULL, 0, 0, 0, 0); return; }
			p8_release(tmp);
			if (p8_flow == 1) p8_flow = 0;
			return;
		}
		for (;;)
		{
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); break; }
			entity args = p8_frame();
			args.p8_s0t = tmp.p8_s1t; args.p8_s0n = tmp.p8_s1n; args.p8_s0e = tmp.p8_s1e;
			args.p8_s1t = tmp.p8_s2t; args.p8_s1n = tmp.p8_s2n; args.p8_s1e = tmp.p8_s2e;
			p8_call(tmp.p8_s0t, tmp.p8_s0n, tmp.p8_s0e, args, 2); if (p8_flow) break;
			if (p8_rc == 0 || p8_t == P8_NIL) break;
			if (p8_ex) p8_box_num();
			tmp.p8_s2t = p8_t; tmp.p8_s2n = p8_n; tmp.p8_s2e = p8_e;
			float rc = p8_rc, gk = 0;
			for (entity gs = nd.p8_a; gs; gs = gs.p8_nx)
			{
				if (gk == 0) p8_declare(fr, gs, tmp.p8_s2t, tmp.p8_s2n, tmp.p8_s2e);
				else if (gk < rc) { p8_getslot(p8_rf, gk); p8_declare(fr, gs, p8_t, p8_n, p8_e); }
				else p8_declare(fr, gs, P8_NIL, 0, NULL);
				gk += 1;
			}
			p8_execblock(nd.p8_d, fr);
			if (p8_flow) { if (p8_flow == 1) { p8_flow = 0; break; } break; }
		}
		p8_root_frames = tmp.p8_apv; tmp.p8_apv = NULL;
		if (p8_flow == 6) { p8_co_push(6, fr, nd, tmp, NULL, 0, 0, 0, 0); return; }
		p8_release(tmp);
		return;
	}
	if (op == 7 || op == 8) // CO_LOCALS (7) / CO_ASSIGN (8)
	{
		entity nd = cn.p8_b, tmp = cn.p8_c, tg = cn.p8_d;
		float base_cnt = cn.p8_num;
		cn.p8_c = NULL; cn.p8_d = NULL;
		if (sub)
		{
			p8_co_resume_chain(sub);
			if (p8_flow)
			{
				if (p8_flow == 6) { p8_co_push(op, fr, nd, tmp, tg, base_cnt, 0, 0, 0); return; }
				p8_release(tmp); if (tg) p8_release(tg);
				return;
			}
		}
		float cnt = base_cnt;
		if (p8_ex) p8_box_num();
		if (p8_rc == 1) { p8_setslot(tmp, cnt, p8_t, p8_n, p8_e); cnt += 1; }
		else if (p8_rc > 1)
		{
			entity rsrc = p8_rf;
			for (float rk = 0; rk < p8_rc; ++rk) { p8_getslot(rsrc, rk); p8_setslot(tmp, cnt + rk, p8_t, p8_n, p8_e); }
			cnt += p8_rc;
		}
		if (op == 7)
		{
			float lk = 0;
			for (entity ls = nd.p8_a; ls; ls = ls.p8_nx)
			{
				if (lk < cnt) { p8_getslot(tmp, lk); p8_declare(fr, ls, p8_t, p8_n, p8_e); }
				else p8_declare(fr, ls, P8_NIL, 0, NULL);
				lk += 1;
			}
			p8_release(tmp);
			return;
		}
		float aj = 0;
		for (entity as = nd.p8_a; as; as = as.p8_nx)
		{
			float vt = P8_NIL, vn = 0; entity ve = NULL;
			if (aj < cnt) { p8_getslot(tmp, aj); vt = p8_t; vn = p8_n; ve = p8_e; }
			if (as.p8_op == O_INDEX)
			{
				p8_getslot(tg, 2 * aj); float at2 = p8_t, an2 = p8_n; entity ae2 = p8_e;
				p8_getslot(tg, 2 * aj + 1);
				p8_setindex(at2, an2, ae2, p8_t, p8_n, p8_e, vt, vn, ve);
			}
			else p8_assignto(as, vt, vn, ve, fr);
			if (p8_flow) break;
			aj += 1;
		}
		if (tg) p8_release(tg);
		p8_release(tmp);
		return;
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
	float ps = p8_palt_single;
	if (ps >= 0)
	{
		if (p8_dpal_id)
		{
			p8_c0 = ((p8_b0 == ps) ? -1 : p8_b0); p8_c1 = ((p8_b1 == ps) ? -1 : p8_b1);
			p8_c2 = ((p8_b2 == ps) ? -1 : p8_b2); p8_c3 = ((p8_b3 == ps) ? -1 : p8_b3);
			p8_c4 = ((p8_b4 == ps) ? -1 : p8_b4); p8_c5 = ((p8_b5 == ps) ? -1 : p8_b5);
			p8_c6 = ((p8_b6 == ps) ? -1 : p8_b6); p8_c7 = ((p8_b7 == ps) ? -1 : p8_b7);
		}
		else
		{
			p8_c0 = ((p8_b0 == ps) ? -1 : p8_pmap[p8_b0]); p8_c1 = ((p8_b1 == ps) ? -1 : p8_pmap[p8_b1]);
			p8_c2 = ((p8_b2 == ps) ? -1 : p8_pmap[p8_b2]); p8_c3 = ((p8_b3 == ps) ? -1 : p8_pmap[p8_b3]);
			p8_c4 = ((p8_b4 == ps) ? -1 : p8_pmap[p8_b4]); p8_c5 = ((p8_b5 == ps) ? -1 : p8_pmap[p8_b5]);
			p8_c6 = ((p8_b6 == ps) ? -1 : p8_pmap[p8_b6]); p8_c7 = ((p8_b7 == ps) ? -1 : p8_pmap[p8_b7]);
		}
	}
	else
	{
		p8_c0 = p8_pmap[p8_b0]; p8_c1 = p8_pmap[p8_b1]; p8_c2 = p8_pmap[p8_b2]; p8_c3 = p8_pmap[p8_b3];
		p8_c4 = p8_pmap[p8_b4]; p8_c5 = p8_pmap[p8_b5]; p8_c6 = p8_pmap[p8_b6]; p8_c7 = p8_pmap[p8_b7];
	}
	if (p8_c0 < 0 && p8_c1 < 0 && p8_c2 < 0 && p8_c3 < 0 && p8_c4 < 0 && p8_c5 < 0 && p8_c6 < 0 && p8_c7 < 0) return;
	if (dsx & 1) p8_row_blit8_odd(r, floor(dsx / 2));
	else p8_row_blit8_even(r, floor(dsx / 2));
}

float p8_fillbit(float sx, float sy)
{
	float bx = sx & 3, by = sy & 3;
	return (p8_fillp_mask & pow(2, 15 - (by * 4 + bx))) != 0;
}
void p8_putpx(float sx, float sy, float col)
{
	if (p8_scr_page == 0) { p8_pxs(p8_gfx[sy], sx, col); return; }
	p8_pxs(p8_rows[sy], sx, col); p8_dirty[sy] = 1; p8_scr_dirty = 1;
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
		if (a > b || top > u) return;
		float cc = p8_dpal[floor(c) & 15] & 15;
		for (float y = top; y <= u; ++y)
		{
			entity r = ((p8_scr_page == 0) ? p8_gfx[y] : p8_rows[y]);
			p8_row_fill_span(r, a, b, cc);
			if (p8_scr_page != 0) p8_dirty[y] = 1;
		}
		if (p8_scr_page != 0) p8_scr_dirty = 1;
	}
	else
	{
		if (a > b || top > u) return;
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
		if (p8_scr_page != 0) p8_scr_dirty = 1;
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
	if (j0 >= j1 || i0 >= i1) return;
	float dsx = dx - p8_camx, dsy = dy - p8_camy;
	// Fast path for exact integer-upscaled sspr (e.g. scaled outline text in elephant.p8): loop over source pixels & skip transparent blocks
	if (dw >= sw * 2 && dh >= sh * 2 && p8_scr_page != 0 && p8_gfx_page != 96)
	{
		float scx = floor(dw / sw), scy = floor(dh / sh);
		if (scx * sw == dw && scy * sh == dh)
		{
			for (float v = 0; v < sh; ++v)
			{
				float py = sy + ((fy) ? (sh - 1 - v) : v);
				if (py < 0 || py >= 128) continue;
				float ry0 = max(p8_cly0, dsy + v * scy);
				float ry1 = min(p8_cly1 - 1, dsy + (v + 1) * scy - 1);
				if (ry0 > ry1) continue;
				entity srow = p8_gfx[py];
				for (float u = 0; u < sw; ++u)
				{
					float px = sx + ((fx) ? (sw - 1 - u) : u);
					if (px < 0 || px >= 128) continue;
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
	float unscaled = (sw == dw && sh == dh);
	for (float j = j0; j < j1; ++j)
	{
		float v = ((unscaled) ? j : floor((j * sh) / dh)); if (fy) v = sh - 1 - v;
		float py = sy + v; if (py < 0 || py >= 128) continue;
		float dpy = dsy + j;
		entity row = ((p8_gfx_page == 96) ? p8_rows[py] : p8_gfx[py]);
		entity drow = ((p8_scr_page == 0) ? p8_gfx[dpy] : p8_rows[dpy]);
		float drew = 0;
		if (unscaled && !fx)
		{
			for (float i = i0; i < i1; ++i)
			{
				float px = sx + i; if (px < 0 || px >= 128) continue;
				float c = p8_pxg(row, px); if (p8_palt[c]) continue;
				p8_pxs(drow, dsx + i, p8_dpal[c] & 15); drew = 1;
			}
		}
		else
		{
			for (float i = i0; i < i1; ++i)
			{
				float u = ((unscaled) ? i : floor((i * sw) / dw)); if (fx) u = sw - 1 - u;
				float px = sx + u; if (px < 0 || px >= 128) continue;
				float c = p8_pxg(row, px); if (p8_palt[c]) continue;
				p8_pxs(drow, dsx + i, p8_dpal[c] & 15); drew = 1;
			}
		}
		if (drew && p8_scr_page != 0) { p8_dirty[dpy] = 1; p8_scr_dirty = 1; }
	}
}
void p8_spr(float n, float x, float y, float w, float h, float fx, float fy)
{
	n = floor(n); if (n < 0 || n > 255) return;
	// Fast path for 1x1 sprites & map tiles (reads 8 pixels in 1 switch instead of 8 p8_slotf calls)
	if (w == 1 && h == 1 && !fx && !fy)
	{
		float dsx = floor(x) - p8_camx, dsy = floor(y) - p8_camy;
		if (dsx + 8 <= p8_clx0 || dsx >= p8_clx1 || dsy + 8 <= p8_cly0 || dsy >= p8_cly1) return;
		float sx_ch = n - 16 * floor(n / 16);
		float sy0 = floor(n / 16) * 8;
		float j0 = max(0, p8_cly0 - dsy), j1 = min(8, p8_cly1 - dsy);
		if (dsx >= p8_clx0 && dsx + 8 <= p8_clx1)
		{
			for (float j = j0; j < j1; ++j)
			{
				entity sr = ((p8_gfx_page == 96) ? p8_rows[sy0 + j] : p8_gfx[sy0 + j]);
				entity dr = ((p8_scr_page == 0) ? p8_gfx[dsy + j] : p8_rows[dsy + j]);
				p8_row_read8(sr, sx_ch);
				p8_row_blit8_at(dr, dsx);
				if (p8_scr_page != 0) p8_dirty[dsy + j] = 1;
			}
			if (p8_scr_page != 0) p8_scr_dirty = 1;
			return;
		}
	}
	p8_blit((n - 16 * floor(n / 16)) * 8, floor(n / 16) * 8, w * 8, h * 8, x, y, w * 8, h * 8, fx, fy);
}
float p8_peek(float a);
void p8_poke(float a, float v);
float p8_mget(float x, float y)
{
	x = floor(x); y = floor(y);
	if (p8_map_page == 32 && p8_map_width == 128)
	{
		if (x < 0 || y < 0 || x >= 128 || y >= 64) return 0;
		if (y < 32) return p8_pxg(p8_maprow[y], x);
		float i = (y - 32) * 128 + x, px = (i - 64 * floor(i / 64)) * 2, py = 64 + floor(i / 64);
		return p8_pxg(p8_gfx[py], px) + 16 * p8_pxg(p8_gfx[py], px + 1);
	}
	float mw = ((p8_map_width > 0) ? p8_map_width : 256);
	float base = p8_map_page * 256;
	float mh = floor((65536 - base) / mw);
	if (x < 0 || y < 0 || x >= mw || y >= mh) return 0;
	float addr = base + y * mw + x;
	if (addr >= 32768)
	{
		float ei = addr - 32768;
		float w = p8_pxg(p8_ext_rows[floor(ei / 256)], floor((ei & 255) / 2));
		return ((ei & 1) ? floor(w / 256) : (w & 255));
	}
	return p8_peek(addr);
}
void p8_mset(float x, float y, float v)
{
	x = floor(x); y = floor(y); v = floor(v) & 255;
	if (p8_map_page == 32 && p8_map_width == 128)
	{
		if (x < 0 || y < 0 || x >= 128 || y >= 64) return;
		if (y < 32) { p8_pxs(p8_maprow[y], x, v); return; }
		float i = (y - 32) * 128 + x, px = (i - 64 * floor(i / 64)) * 2, py = 64 + floor(i / 64);
		p8_pxs(p8_gfx[py], px, v & 15); p8_pxs(p8_gfx[py], px + 1, floor(v / 16));
		return;
	}
	float mw = ((p8_map_width > 0) ? p8_map_width : 256);
	float base = p8_map_page * 256;
	float mh = floor((65536 - base) / mw);
	if (x < 0 || y < 0 || x >= mw || y >= mh) return;
	float addr = base + y * mw + x;
	if (addr >= 32768)
	{
		float ei = addr - 32768;
		entity er = p8_ext_rows[floor(ei / 256)];
		float slot = floor((ei & 255) / 2);
		float w = p8_pxg(er, slot);
		if (ei & 1) p8_pxs(er, slot, (w & 255) + v * 256);
		else p8_pxs(er, slot, v + floor(w / 256) * 256);
		return;
	}
	p8_poke(addr, v);
}
void p8_map(float cx, float cy, float sx, float sy, float cw, float ch, float layers)
{
	cx = floor(cx); cy = floor(cy); sx = floor(sx); sy = floor(sy); cw = floor(cw); ch = floor(ch); layers = floor(layers);
	float std_map = (p8_map_page == 32 && p8_map_width == 128);
	float mw = ((std_map) ? 128 : ((p8_map_width > 0) ? p8_map_width : 256));
	float mh = ((std_map) ? 64 : floor((65536 - p8_map_page * 256) / mw));
	float dsy0 = sy - p8_camy, dsx0 = sx - p8_camx;
	float j0 = max(0, floor((p8_cly0 - dsy0 - 7) / 8)), j1 = min(ch, ceil((p8_cly1 - dsy0) / 8));
	float i0 = max(0, floor((p8_clx0 - dsx0 - 7) / 8)), i1 = min(cw, ceil((p8_clx1 - dsx0) / 8));
	for (float j = j0; j < j1; ++j)
	{
		float my = cy + j;
		if (my < 0 || my >= mh) continue;
		float ty = dsy0 + j * 8;
		if (ty + 8 <= p8_cly0 || ty >= p8_cly1) continue;
		entity mrow = ((std_map && my < 32) ? p8_maprow[my] : NULL);
		for (float i = i0; i < i1; ++i)
		{
			float mx = cx + i;
			if (mx < 0 || mx >= mw) continue;
			float tx = dsx0 + i * 8;
			if (tx + 8 <= p8_clx0 || tx >= p8_clx1) continue;
			float t = ((mrow) ? p8_pxg(mrow, mx) : p8_mget(mx, my));
			if (!t) continue;
			if (layers && (p8_gff[t] & layers) != layers) continue;
			p8_spr(t, sx + i * 8, sy + j * 8, 1, 1, 0, 0);
		}
	}
}
void p8_tline(float x0, float y0, float x1, float y1, float mx, float my, float mdx, float mdy, float layers)
{
	x0 = floor(x0) - p8_camx; y0 = floor(y0) - p8_camy;
	x1 = floor(x1) - p8_camx; y1 = floor(y1) - p8_camy;
	layers = floor(layers);
	float mw = p8_tline_mx, mh = p8_tline_my, ox = p8_tline_ox, oy = p8_tline_oy;
	float draw0 = (p8_draw_misc & 8);
	float ltx = -999999, lty = -999999, tid = 0;
	if (y0 == y1)
	{
		if (y0 < p8_cly0 || y0 >= p8_cly1) return;
		float sx = ((x0 <= x1) ? 1 : -1);
		float steps = min(512, fabs(x1 - x0));
		entity drow = ((p8_scr_page == 0) ? p8_gfx[y0] : p8_rows[y0]);
		float drew = 0;
		for (float s = 0; s <= steps; ++s)
		{
			float ix = x0 + s * sx;
			if (ix >= p8_clx0 && ix < p8_clx1)
			{
				float tx = floor(mx), ty = floor(my);
				float px = floor((mx - tx) * 8) & 7, py = floor((my - ty) * 8) & 7;
				if (mw > 0) { tx = tx - mw * floor(tx / mw); if (tx < 0) tx += mw; }
				if (mh > 0) { ty = ty - mh * floor(ty / mh); if (ty < 0) ty += mh; }
				tx += ox; ty += oy;
				if (tx != ltx || ty != lty) { ltx = tx; lty = ty; tid = p8_mget(tx, ty); }
				if ((tid != 0 || draw0) && (!layers || (p8_gff[tid] & layers) == layers))
				{
					float col = p8_sget((tid & 15) * 8 + px, floor(tid / 16) * 8 + py);
					if (!p8_palt[col]) { p8_pxs(drow, ix, p8_dpal[col] & 15); drew = 1; }
				}
			}
			mx += mdx; my += mdy;
		}
		if (drew && p8_scr_page != 0) { p8_dirty[y0] = 1; p8_scr_dirty = 1; }
		return;
	}
	float dx = x1 - x0, dy = y1 - y0;
	float steps = min(512, max(fabs(dx), fabs(dy)));
	float sx_step = ((steps > 0) ? dx / steps : 0);
	float sy_step = ((steps > 0) ? dy / steps : 0);
	float sx = x0, sy = y0;
	for (float s = 0; s <= steps; ++s)
	{
		float ix = floor(sx + 0.5), iy = floor(sy + 0.5);
		if (ix >= p8_clx0 && iy >= p8_cly0 && ix < p8_clx1 && iy < p8_cly1)
		{
			float tx = floor(mx), ty = floor(my);
			float px = floor((mx - tx) * 8) & 7, py = floor((my - ty) * 8) & 7;
			if (mw > 0) { tx = tx - mw * floor(tx / mw); if (tx < 0) tx += mw; }
			if (mh > 0) { ty = ty - mh * floor(ty / mh); if (ty < 0) ty += mh; }
			tx += ox; ty += oy;
			if (tx != ltx || ty != lty) { ltx = tx; lty = ty; tid = p8_mget(tx, ty); }
			if ((tid != 0 || draw0) && (!layers || (p8_gff[tid] & layers) == layers))
			{
				float col = p8_sget((tid & 15) * 8 + px, floor(tid / 16) * 8 + py);
				if (!p8_palt[col]) p8_putpx(ix, iy, p8_dpal[col] & 15);
			}
		}
		sx += sx_step; sy += sy_step;
		mx += mdx; my += mdy;
	}
}
float p8_p8param(float c)
{
	if (c >= 48 && c <= 57) return c - 48;
	if (c >= 97 && c <= 122) return c - 87;
	if (c >= 65 && c <= 90) return c - 55;
	return 0;
}
float p8_glyph(float ch, float x, float y, float c, float sx, float sy, float bg)
{
	float use_custom = ((p8_print_attr & 129) == 129 && ch >= 16);
	float cw = ((ch < 128) ? 4 : 8), chH = 6;
	if (use_custom)
	{
		float cw0 = p8_peek(((ch < 128) ? 22016 : 22017));
		if (cw0 > 0) cw = cw0;
		float ch0 = p8_peek(22018);
		if (ch0 > 0) chH = ch0;
	}
	float w = cw * sx;
	if (bg >= 0) p8_rectfill(x, y, x + w - 1, y + chH * sy - 1, bg);
	if (use_custom)
	{
		float ox = p8_peek(22019); if (ox >= 128) ox -= 256;
		float oy = p8_peek(22020); if (oy >= 128) oy -= 256;
		float base = 22016 + ch * 8;
		for (float r = 0; r < 8; ++r)
		{
			float bits = p8_peek(base + r);
			for (float k = 0; k < 8 && bits; ++k)
			{
				if (bits & 1)
				{
					for (float dy = 0; dy < sy; ++dy)
						for (float dx = 0; dx < sx; ++dx)
							p8_pset(x + ox + k * sx + dx, y + oy + r * sy + dy, c);
				}
				bits = floor(bits / 2);
			}
		}
		return w;
	}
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
float p8_print_did_poke, p8_print_end_y;
float p8_print_ex(string s, float is_bin, float x, float y, float c)
{
	float xx = floor(x), yy = floor(y), n = strlen(s), fg = c, bg = -1, sx = 1, sy = 1;
	float lineH = (((p8_print_attr & 129) == 129 && p8_peek(22018) > 0) ? p8_peek(22018) : 6);
	float max_x = xx, ended_nul = 0;
	p8_print_did_poke = 0;
	for (float k = 0; k < n; ++k)
	{
		float ch = str2chr(s, k);
		if (is_bin && ch == 1 && k + 1 < n) { k += 1; ch = str2chr(s, k) - 1; }
		if (ch == 0) { ended_nul = 1; break; }
		if (ch == 1 && k + 2 < n)
		{
			k += 1; float cb = str2chr(s, k); if (is_bin && cb == 1 && k + 1 < n) { k += 1; cb = str2chr(s, k) - 1; }
			k += 1; float rb = str2chr(s, k); if (is_bin && rb == 1 && k + 1 < n) { k += 1; rb = str2chr(s, k) - 1; }
			float cnt = p8_p8param(cb);
			for (float rr = 0; rr < cnt; ++rr) if (rb >= 16) xx += p8_glyph(rb & 255, xx, yy, fg, sx, sy, bg);
			if (xx > max_x) max_x = xx;
			continue;
		}
		if (ch == 10) { if (xx > max_x) max_x = xx; xx = floor(x); yy += lineH * sy; continue; }
		if (ch == 8) { xx -= 4 * sx; continue; }
		if (ch == 12 && k + 1 < n) { k += 1; float hb = str2chr(s, k); if (is_bin && hb == 1 && k + 1 < n) { k += 1; hb = str2chr(s, k) - 1; } float h = p8_digit(hb); if (h >= 0) { fg = h; p8_pen = h; } continue; }
		if (ch == 2 && k + 1 < n) { k += 1; float hb = str2chr(s, k); if (is_bin && hb == 1 && k + 1 < n) { k += 1; hb = str2chr(s, k) - 1; } float h = p8_digit(hb); if (h >= 0) bg = h; continue; }
		if (ch == 3 && k + 1 < n) { k += 1; float pb = str2chr(s, k); if (is_bin && pb == 1 && k + 1 < n) { k += 1; pb = str2chr(s, k) - 1; } xx += p8_p8param(pb) - 16; continue; }
		if (ch == 4 && k + 1 < n) { k += 1; float pb = str2chr(s, k); if (is_bin && pb == 1 && k + 1 < n) { k += 1; pb = str2chr(s, k) - 1; } yy += p8_p8param(pb) - 16; continue; }
		if (ch == 5 && k + 2 < n)
		{
			k += 1; float p0 = str2chr(s, k); if (is_bin && p0 == 1 && k + 1 < n) { k += 1; p0 = str2chr(s, k) - 1; }
			k += 1; float p1 = str2chr(s, k); if (is_bin && p1 == 1 && k + 1 < n) { k += 1; p1 = str2chr(s, k) - 1; }
			xx += p8_p8param(p0) - 16; yy += p8_p8param(p1) - 16; continue;
		}
		if (ch == 6 && k + 1 < n)
		{
			k += 1; float cmd = str2chr(s, k), off = 0;
			if (is_bin && cmd == 1 && k + 1 < n) { k += 1; cmd = str2chr(s, k) - 1; }
			if (cmd == 33)
			{
				// \^!XXXX<raw bytes>: poke remaining bytes to RAM starting at hex address 0xXXXX
				float addr = 0, ad;
				for (float ai = 0; ai < 4 && k + 1 < n; ++ai)
				{
					k += 1; float ab = str2chr(s, k); if (is_bin && ab == 1 && k + 1 < n) { k += 1; ab = str2chr(s, k) - 1; }
					ad = p8_digit(ab); if (ad < 0) ad = 0;
					addr = addr * 16 + ad;
				}
				while (k + 1 < n)
				{
					k += 1; float pb = str2chr(s, k); if (is_bin && pb == 1 && k + 1 < n) { k += 1; pb = str2chr(s, k) - 1; }
					p8_poke(addr, pb); addr += 1;
				}
				p8_print_did_poke = 1;
				p8_print_end_y = yy;
				return xx;
			}
			if (cmd == 106 && k + 2 < n)
			{
				k += 1; float p0 = str2chr(s, k); if (is_bin && p0 == 1 && k + 1 < n) { k += 1; p0 = str2chr(s, k) - 1; }
				k += 1; float p1 = str2chr(s, k); if (is_bin && p1 == 1 && k + 1 < n) { k += 1; p1 = str2chr(s, k) - 1; }
				xx = p8_p8param(p0) * 4; yy = p8_p8param(p1) * 4; continue;
			}
			if (cmd == 46)
			{
				// \^.<8 bytes>: inline 8x8 1-bit sprite
				for (float gr = 0; gr < 8 && k + 1 < n; ++gr)
				{
					k += 1; float bits = str2chr(s, k); if (is_bin && bits == 1 && k + 1 < n) { k += 1; bits = str2chr(s, k) - 1; }
					for (float gb = 0; gb < 8 && bits; ++gb)
					{
						if (bits & 1)
						{
							for (float dy = 0; dy < sy; ++dy)
								for (float dx = 0; dx < sx; ++dx)
									p8_pset(xx + gb * sx + dx, yy + gr * sy + dy, fg);
						}
						bits = floor(bits / 2);
					}
				}
				xx += 8 * sx; if (xx > max_x) max_x = xx; continue;
			}
			if (cmd == 45 && k + 1 < n) { off = 1; k += 1; cmd = str2chr(s, k); if (is_bin && cmd == 1 && k + 1 < n) { k += 1; cmd = str2chr(s, k) - 1; } }
			if (cmd == 119) sx = ((off) ? 1 : 2);
			else if (cmd == 116) sy = ((off) ? 1 : 2);
			else if (cmd == 112) { sx = ((off) ? 1 : 2); sy = ((off) ? 1 : 2); }
			else if (cmd == 105) { float tmp = fg; fg = ((bg >= 0) ? bg : 0); bg = tmp; }
			continue;
		}
		if (ch < 16) continue;
		xx += p8_glyph(ch & 255, xx, yy, fg, sx, sy, bg);
		if (xx > max_x) max_x = xx;
	}
	if (xx > max_x) max_x = xx;
	p8_print_end_y = ((ended_nul) ? yy : yy + lineH * sy);
	return max_x;
}
// memory, including audio RAM (0x3100..0x42ff), draw-state (0x5f00..0x5f5d), and extended RAM (0x8000..0xffff)
entity p8_user_rows[54];
float p8_peek(float a)
{
	a = floor(a); a = a - 65536 * floor(a / 65536); float i;
	if (a < 8192) { i = a - 64 * floor(a / 64); float y = floor(a / 64); return p8_pxg(p8_gfx[y], i * 2) + 16 * p8_pxg(p8_gfx[y], i * 2 + 1); }
	if (a < 12288) { i = a - 8192; if (i < 4096) return p8_pxg(p8_maprow[floor(i / 128)], i - 128 * floor(i / 128)); return p8_mget(i - 128 * floor(i / 128), floor(i / 128)); }
	if (a < 12544) return p8_gff[a - 12288];
	if (a < 12800) return p8_audio_peek_music(a - 12544);
	if (a < 17152) return p8_audio_peek_sfx(a - 12800);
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
	if (a == 24369) return p8_fillp_mask & 255;
	if (a == 24370) return floor(p8_fillp_mask / 256) & 255;
	if (a == 24371) return ((p8_fillp_trans) ? 1 : 0);
	if (a == 24374) return p8_draw_misc;
	if (a == 24376) return p8_tline_mx;
	if (a == 24377) return p8_tline_my;
	if (a == 24378) return p8_tline_ox;
	if (a == 24379) return p8_tline_oy;
	if (a == 24380) return floor(p8_line_x) & 255;
	if (a == 24381) { float u = floor(p8_line_x); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a == 24382) return floor(p8_line_y) & 255;
	if (a == 24383) { float u = floor(p8_line_y); if (u < 0) u += 65536; return floor(u / 256) & 255; }
	if (a == 24404) return p8_gfx_page;
	if (a == 24405) return p8_scr_page;
	if (a == 24406) return p8_map_page;
	if (a == 24407) return p8_map_width;
	if (a == 24408) return p8_print_attr;
	if (a == 24412) return p8_btnp_delay;
	if (a == 24413) return p8_btnp_interval;
	if (a >= 24576 && a < 32768) { i = a - 24576; float x = (i - 64 * floor(i / 64)) * 2, y = floor(i / 64); return p8_pxg(p8_rows[y], x) + 16 * p8_pxg(p8_rows[y], x + 1); }
	if (a >= 32768)
	{
		i = a - 32768;
		float w = p8_pxg(p8_ext_rows[floor(i / 256)], floor((i & 255) / 2));
		return ((i & 1) ? floor(w / 256) : (w & 255));
	}
	return 0;
}
void p8_poke(float a, float v)
{
	a = floor(a); a = a - 65536 * floor(a / 65536); v = floor(v) & 255; float i, x, y, u;
	if (a < 8192) { i = a - 64 * floor(a / 64); y = floor(a / 64); p8_pxs(p8_gfx[y], i * 2, v & 15); p8_pxs(p8_gfx[y], i * 2 + 1, floor(v / 16)); }
	else if (a < 12288) { i = a - 8192; if (i < 4096) p8_pxs(p8_maprow[floor(i / 128)], i - 128 * floor(i / 128), v); else p8_poke(i - 4096 + 4096, v); }
	else if (a < 12544) p8_gff[a - 12288] = v;
	else if (a < 12800) p8_audio_poke_music(a - 12544, v);
	else if (a < 17152) p8_audio_poke_sfx(a - 12800, v);
	else if (a >= 17152 && a < 24064) { i = a - 17152; p8_pxs(p8_user_rows[floor(i / 128)], i & 127, v); }
	else if (a >= 24320 && a < 24336) { p8_dpal[a - 24320] = v & 15; p8_palt[a - 24320] = ((v & 16) != 0); p8_sync_pal(); }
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
	else if (a == 24369) { p8_fillp_mask = floor(p8_fillp_mask / 256) * 256 + v; p8_fillp_raw = p8_fromhilo(p8_fillp_mask, ((p8_fillp_trans) ? 32768 : 0)); }
	else if (a == 24370) { p8_fillp_mask = (p8_fillp_mask & 255) + v * 256; p8_fillp_raw = p8_fromhilo(p8_fillp_mask, ((p8_fillp_trans) ? 32768 : 0)); }
	else if (a == 24371) { p8_fillp_trans = ((v & 1) != 0); p8_fillp_raw = p8_fromhilo(p8_fillp_mask, ((p8_fillp_trans) ? 32768 : 0)); }
	else if (a == 24374) p8_draw_misc = v;
	else if (a == 24376) p8_tline_mx = v;
	else if (a == 24377) p8_tline_my = v;
	else if (a == 24378) p8_tline_ox = v;
	else if (a == 24379) p8_tline_oy = v;
	else if (a == 24380) { u = floor(p8_line_x); if (u < 0) u += 65536; u = floor(u / 256) * 256 + v; p8_line_x = ((u >= 32768) ? u - 65536 : u); p8_line_valid = 1; }
	else if (a == 24381) { u = (floor(p8_line_x) & 255) + v * 256; p8_line_x = ((u >= 32768) ? u - 65536 : u); p8_line_valid = 1; }
	else if (a == 24382) { u = floor(p8_line_y); if (u < 0) u += 65536; u = floor(u / 256) * 256 + v; p8_line_y = ((u >= 32768) ? u - 65536 : u); p8_line_valid = 1; }
	else if (a == 24383) { u = (floor(p8_line_y) & 255) + v * 256; p8_line_y = ((u >= 32768) ? u - 65536 : u); p8_line_valid = 1; }
	else if (a == 24404) p8_gfx_page = v;
	else if (a == 24405) p8_scr_page = v;
	else if (a == 24406) p8_map_page = v;
	else if (a == 24407) p8_map_width = v;
	else if (a == 24408) p8_print_attr = v;
	else if (a == 24412) p8_btnp_delay = v;
	else if (a == 24413) p8_btnp_interval = v;
	else if (a >= 24576 && a < 32768) { i = a - 24576; x = (i - 64 * floor(i / 64)) * 2; y = floor(i / 64); p8_pxs(p8_rows[y], x, v & 15); p8_pxs(p8_rows[y], x + 1, floor(v / 16)); p8_dirty[y] = 1; p8_scr_dirty = 1; }
	else if (a >= 32768)
	{
		i = a - 32768;
		entity er = p8_ext_rows[floor(i / 256)];
		float slot = floor((i & 255) / 2);
		float w = p8_pxg(er, slot);
		if (i & 1) p8_pxs(er, slot, (w & 255) + v * 256);
		else p8_pxs(er, slot, v + floor(w / 256) * 256);
	}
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
entity p8_typestr[9];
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
			p8_row_fill_all(r, c);
			if (p8_scr_page != 0) p8_dirty[y] = 1;
		}
		if (p8_scr_page != 0) p8_scr_dirty = 1;
		p8_curx = p8_cury = 0; p8_none(); return;
	}
	if (id == B_PRINT)
	{
		string s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		float is_bin = (a.p8_s0t == P8_STR && a.p8_s0e.p8_bin > 0);
		float ex;
		if (a.p8_s1t != P8_NIL && a.p8_s2t != P8_NIL)
		{
			p8_curx = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)); p8_cury = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
			if (a.p8_s3t != P8_NIL) p8_pen = p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e);
			ex = p8_print_ex(s, is_bin, p8_curx, p8_cury, p8_pen);
		}
		else
		{
			if (a.p8_s1t != P8_NIL) p8_pen = p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e);
			ex = p8_print_ex(s, is_bin, p8_curx, p8_cury, p8_pen);
			if (!p8_print_did_poke) p8_cury = p8_print_end_y;
		}
		a.p8_s0t = P8_NUM; a.p8_s0n = ex; a.p8_s0e = NULL;
		a.p8_s1t = P8_NUM; a.p8_s1n = p8_print_end_y; a.p8_s1e = NULL;
		p8_result_frame(a, 2); return;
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
	if (id == B_MAP)
	{
		float def_w = ((p8_map_page == 32 && p8_map_width == 128) ? 128 : ((p8_map_width > 0) ? p8_map_width : 256));
		float def_h = ((p8_map_page == 32 && p8_map_width == 128) ? 64 : floor((65536 - p8_map_page * 256) / def_w));
		p8_map(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, 0), p8_D(a.p8_s4t, a.p8_s4n, a.p8_s4e, def_w), p8_D(a.p8_s5t, a.p8_s5n, a.p8_s5e, def_h), p8_D(a.p8_s6t, a.p8_s6n, a.p8_s6e, 0));
		p8_none(); return;
	}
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
		float ox = p8_clx0, oy = p8_cly0, ow = p8_clx1 - p8_clx0, oh = p8_cly1 - p8_cly0;
		if (a.p8_s0t == P8_NIL) { p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128; }
		else
		{
			x = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); y = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e));
			float w = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)), h = floor(p8_N(a.p8_s3t, a.p8_s3n, a.p8_s3e));
			float nx0 = max(0, x), ny0 = max(0, y), nx1 = min(128, x + w), ny1 = min(128, y + h);
			if (p8_truthy(a.p8_s4t, a.p8_s4n)) { nx0 = max(nx0, ox); ny0 = max(ny0, oy); nx1 = min(nx1, ox + ow); ny1 = min(ny1, oy + oh); }
			if (nx1 < nx0) nx1 = nx0;
			if (ny1 < ny0) ny1 = ny0;
			p8_clx0 = nx0; p8_cly0 = ny0; p8_clx1 = nx1; p8_cly1 = ny1;
		}
		a.p8_s0t = P8_NUM; a.p8_s0n = ox; a.p8_s0e = NULL;
		a.p8_s1t = P8_NUM; a.p8_s1n = oy; a.p8_s1e = NULL;
		a.p8_s2t = P8_NUM; a.p8_s2n = ow; a.p8_s2e = NULL;
		a.p8_s3t = P8_NUM; a.p8_s3n = oh; a.p8_s3e = NULL;
		p8_result_frame(a, 4); return;
	}
	if (id == B_PAL)
	{
		if (a.p8_s0t == P8_NIL) { for (k = 0; k < 16; ++k) { p8_dpal[k] = k; p8_spal[k] = k; p8_palt[k] = (k == 0); } p8_sync_pal(); p8_none(); return; }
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
			if (!scr) p8_sync_pal();
			p8_none(); return;
		}
		if (a.p8_s1t == P8_NIL)
		{
			if (p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e) == 1) { for (k = 0; k < 16; ++k) p8_spal[k] = k; }
			else { for (k = 0; k < 16; ++k) { p8_dpal[k] = k; p8_palt[k] = (k == 0); } p8_sync_pal(); }
			p8_none(); return;
		}
		float c0 = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 15, c1 = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
		if (p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 0) == 1)
		{
			float sv = p8_spal[c0];
			float prev_s = ((sv >= 16) ? 128 + (sv - 16) : sv);
			p8_spal[c0] = ((c1 & 128) ? 16 + (c1 & 15) : (c1 & 15));
			p8_retn(prev_s); return;
		}
		float prev_d = p8_dpal[c0] & 15;
		p8_dpal[c0] = c1 & 15; p8_sync_pal();
		p8_retn(prev_d); return;
	}
	if (id == B_PALT)
	{
		if (a.p8_s0t == P8_NIL) { for (k = 0; k < 16; ++k) p8_palt[k] = (k == 0); p8_sync_pal(); p8_none(); return; }
		if (a.p8_s1t == P8_NIL) { float m = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)); for (k = 0; k < 16; ++k) p8_palt[k] = ((m & pow(2, 15 - k)) != 0); p8_sync_pal(); p8_none(); return; }
		float ci = floor(p8_N(a.p8_s0t, a.p8_s0n, a.p8_s0e)) & 15;
		float prev_t = p8_palt[ci];
		p8_palt[ci] = p8_truthy(a.p8_s1t, a.p8_s1n); p8_sync_pal();
		p8_retb(prev_t); return;
	}
	if (id == B_FILLP)
	{
		float prev_fp = p8_fillp_raw;
		float p = p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0);
		p8_fillp_raw = p;
		p8_tohilo(p);
		p8_fillp_mask = p8_hi & 65535;
		p8_fillp_trans = ((p8_lo & 32768) != 0);
		p8_retn(prev_fp); return;
	}
	if (id == B_TLINE)
	{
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
float p8_held(float i) { if (i == 0) return p8_held0; if (i == 1) return p8_held1; if (i == 2) return p8_held2; if (i == 3) return p8_held3; if (i == 4) return p8_held4; return p8_held5; }
float p8_pressed(float i)
{
	float h = p8_held(i);
	if (h == 1) return true;
	if (p8_btnp_delay == 255) return false;
	float dl = ((p8_btnp_delay > 0) ? p8_btnp_delay : 15);
	float iv = ((p8_btnp_interval > 0) ? p8_btnp_interval : 4);
	if (h > dl) { h = h - dl; return (h - iv * floor(h / iv)) == 1; }
	return false;
}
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
float p8_rom_peek(float a);
void p8_data_builtins(float id, entity st, entity a, float argc)
{
	float k, i, j, n, cnt;
	entity t = a.p8_s0e;
	string s;
	if (id == B_SUB)
	{
		if (a.p8_s0t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		float is_bin = (a.p8_s0t == P8_STR && a.p8_s0e.p8_bin > 0);
		s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		n = ((is_bin) ? a.p8_s0e.p8_bin : strlen(s));
		i = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 1)); j = ((a.p8_s2t == P8_NIL) ? n : floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e)));
		if (i < 0) i = n + i + 1; if (j < 0) j = n + j + 1; if (i < 1) i = 1; if (j > n) j = n;
		if (i > j) { p8_retstr(""); p8_rc = 1; return; }
		if (!is_bin) { p8_retstr(substring(s, i - 1, j - i + 1)); p8_rc = 1; return; }
		float elen = strlen(s), bi = 0, has0 = 0;
		string out_raw = "", out_enc = "";
		for (k = 0; k < elen; ++k)
		{
			float ch = str2chr(s, k);
			if (ch == 1 && k + 1 < elen) { k += 1; ch = str2chr(s, k) - 1; }
			bi += 1;
			if (bi >= i && bi <= j)
			{
				if (ch == 0) { has0 = 1; out_enc = strcat(out_enc, "\x01\x01"); }
				else if (ch == 1) { out_raw = strcat(out_raw, "\x01"); out_enc = strcat(out_enc, "\x01\x02"); }
				else { string cc = chr2str(ch); out_raw = strcat(out_raw, cc); out_enc = strcat(out_enc, cc); }
			}
			if (bi >= j) break;
		}
		if (has0) p8_retbinstr(out_enc, j - i + 1);
		else p8_retstr(out_raw);
		p8_rc = 1; return;
	}
	if (id == B_TONUM)
	{
		float fl = ((a.p8_s1t == P8_NUM) ? floor(a.p8_s1n) : 0);
		if (a.p8_s0t == P8_NUM) { p8_retn(a.p8_s0n); return; }
		if (a.p8_s0t == P8_BOOL) { p8_retn(((a.p8_s0n) ? 1 : 0)); return; }
		if (a.p8_s0t == P8_STR)
		{
			if (fl & 2)
				p8_tonum_i32(a.p8_s0e.p8_str, (fl & 1));
			else if (fl & 1)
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
		a.p8_s2t = P8_BUI; a.p8_s2n = B_ALLIT; a.p8_s2e = fst;
		a.p8_i1 = 3; a.p8_apv = p8_root_frames; p8_root_frames = a;
		for (;;)
		{
			p8_allnext(fst); if (p8_rc == 0 || p8_t == P8_NIL) break;
			p8_call_simple(ft, fn, fe, p8_t, p8_n, p8_e, 1); if (p8_flow) break;
		}
		p8_root_frames = a.p8_apv; a.p8_apv = NULL; a.p8_i1 = 0;
		p8_none(); return;
	}
	if (id == B_NEXT)
	{
		if (a.p8_s0t != P8_TAB) { p8_err("bad argument to next"); return; }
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
		if (argc == 0) { p8_retstr(""); p8_rc = 1; return; }
		if (a.p8_s0t == P8_TAB && a.p8_s0e.p8_meta)
		{
			p8_metaget(P8_TAB, a.p8_s0e, p8_names_tostring);
			if (p8_t) { p8_call_simple(p8_t, p8_n, p8_e, P8_TAB, 0, a.p8_s0e, 1); return; }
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
		string raw = "", enc = ""; float has0 = 0;
		for (k = 0; k < argc; ++k)
		{
			p8_getslot(a, k);
			float cb = floor(p8_N(p8_t, p8_n, p8_e)) & 255;
			if (cb == 0) { has0 = 1; enc = strcat(enc, "\x01\x01"); }
			else if (cb == 1) { raw = strcat(raw, "\x01"); enc = strcat(enc, "\x01\x02"); }
			else { string cc = chr2str(cb); raw = strcat(raw, cc); enc = strcat(enc, cc); }
		}
		if (has0) p8_retbinstr(enc, argc);
		else p8_retstr(raw);
		p8_rc = 1; return;
	}
	if (id == B_ORD)
	{
		if (a.p8_s0t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		float is_bin = (a.p8_s0t == P8_STR && a.p8_s0e.p8_bin > 0);
		s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e);
		n = ((is_bin) ? a.p8_s0e.p8_bin : strlen(s));
		i = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 1));
		float ocnt = ((a.p8_s2t == P8_NIL) ? 1 : max(0, floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e))));
		if (!is_bin)
		{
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
		if (ocnt <= 0 || i > n || i + ocnt - 1 < 1) { p8_none(); p8_rc = 1; return; }
		entity ofr2 = ((ocnt > 1) ? p8_frame() : NULL);
		float elen = strlen(s), bi = 0, got = 0;
		cnt = 0;
		for (k = 0; k < elen; ++k)
		{
			float ch = str2chr(s, k);
			if (ch == 1 && k + 1 < elen) { k += 1; ch = str2chr(s, k) - 1; }
			bi += 1;
			if (bi >= i && bi < i + ocnt && cnt < 64)
			{
				if (ocnt == 1) { p8_retn(ch); return; }
				p8_setslot(ofr2, cnt, P8_NUM, ch, NULL); cnt += 1; got = 1;
			}
			if (bi >= i + ocnt - 1) break;
		}
		if (ocnt == 1) { p8_none(); p8_rc = 1; return; }
		if (got) p8_result_frame(ofr2, cnt);
		else { p8_release(ofr2); p8_none(); p8_rc = 1; }
		return;
	}
	if (id == B_SPLIT)
	{
		if (a.p8_s0t == P8_NIL) { p8_none(); p8_rc = 1; return; }
		s = p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e); n = strlen(s);
		float conv = ((a.p8_s2t == P8_NIL) ? 1 : p8_truthy(a.p8_s2t, a.p8_s2n));
		entity out = p8_newtable(); float idx = 1; string part, sep = ",";
		if (n == 0) { p8_rc = 1; p8_t = P8_TAB; p8_n = 0; p8_e = out; return; }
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
	if (id == B_TYPE) { float ty = a.p8_s0t; if (ty != P8_THR && ty > P8_FUN) ty = P8_FUN; p8_rc = 1; p8_t = P8_STR; p8_n = 0; p8_e = p8_typestr[ty]; return; }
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
	if (id == B_RAWLEN) { p8_retn(((a.p8_s0t == P8_TAB) ? t.p8_len : ((a.p8_s0t == P8_STR && a.p8_s0e.p8_bin) ? a.p8_s0e.p8_bin : strlen(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e))))); return; }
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
		entity up = p8_frame(), upcur = up; cnt = 0; float upcs = 0;
		for (k = i; k <= j; ++k)
		{
			if (upcs == 64) { upcur.p8_nx = p8_frame(); upcur = upcur.p8_nx; upcs = 0; }
			p8_rawget(t, P8_NUM, k, NULL);
			p8_slotf(upcs); upcur.(p8_gft) = p8_t; upcur.(p8_gfn) = p8_n; upcur.(p8_gfe) = p8_e;
			upcs += 1; cnt += 1;
		}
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
		if (a.p8_s1t == P8_NIL) { p8_retn(p8_peek(x)); return; }
		float pc = min(1024, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (pc <= 0) { p8_none(); return; }
		if (pc == 1) { p8_retn(p8_peek(x)); return; }
		entity pfr = p8_frame();
		for (k = 0; k < pc; ++k) p8_setslot(pfr, k, P8_NUM, p8_peek(x + k), NULL);
		p8_result_frame(pfr, pc); return;
	}
	if (id == B_PEEK2)
	{
		if (a.p8_s1t == P8_NIL) { p8_unop(6, P8_NUM, x, NULL); p8_rc = 1; return; }
		float pc2 = min(1024, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (pc2 <= 0) { p8_none(); return; }
		if (pc2 == 1) { p8_unop(6, P8_NUM, x, NULL); p8_rc = 1; return; }
		entity pfr2 = p8_frame();
		for (k = 0; k < pc2; ++k) { p8_unop(6, P8_NUM, x + k * 2, NULL); p8_setslot(pfr2, k, P8_NUM, p8_n, NULL); }
		p8_result_frame(pfr2, pc2); return;
	}
	if (id == B_POKE)
	{
		if (argc <= 1) p8_poke(x, 0);
		else for (k = 1; k < argc; ++k) { p8_getslot(a, k); p8_poke(x + k - 1, p8_N(p8_t, p8_n, p8_e)); }
		p8_none(); return;
	}
	if (id == B_POKE2)
	{
		if (argc <= 1) { p8_poke(x, 0); p8_poke(x + 1, 0); }
		else for (k = 1; k < argc; ++k)
		{
			p8_getslot(a, k);
			float v2 = floor(p8_N(p8_t, p8_n, p8_e)) & 65535;
			float pa = x + (k - 1) * 2;
			p8_poke(pa, v2 & 255); p8_poke(pa + 1, floor(v2 / 256));
		}
		p8_none(); return;
	}
	if (id == B_MEMCPY || id == B_MEMSET)
	{
		float d = floor(x), src = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)); n = floor(p8_N(a.p8_s2t, a.p8_s2n, a.p8_s2e));
		if (id == B_MEMSET)
		{
			float mv = floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)) & 255;
			if (d >= 0 && d + n <= 8192 && (d & 63) == 0 && (n & 63) == 0 && mv == 0)
			{
				for (float gr = floor(d / 64); gr < floor((d + n) / 64); ++gr) p8_row_fill_all(p8_gfx[gr], 0);
				p8_none(); return;
			}
			if (d >= 24576 && d + n <= 32768 && (d & 63) == 0 && (n & 63) == 0 && mv == 0)
			{
				for (float sr = floor((d - 24576) / 64); sr < floor((d + n - 24576) / 64); ++sr) { p8_row_fill_all(p8_rows[sr], 0); p8_dirty[sr] = 1; }
				p8_scr_dirty = 1;
				p8_none(); return;
			}
			for (k = 0; k < n; ++k) p8_poke(d + k, mv);
			p8_none(); return;
		}
		if (n > 0 && (d & 63) == 0 && (src & 63) == 0 && (n & 63) == 0)
		{
			if (src >= 0 && src + n <= 8192 && d >= 17152 && d + n <= 24064)
			{
				for (k = 0; k < n; k += 64)
				{
					float uo = (d + k) - 17152;
					p8_gfx_to_user_half(p8_gfx[floor((src + k) / 64)], p8_user_rows[floor(uo / 128)], (uo & 64) != 0);
				}
				p8_none(); return;
			}
			if (d >= 0 && d + n <= 8192 && src >= 17152 && src + n <= 24064)
			{
				for (k = 0; k < n; k += 64)
				{
					float uo = (src + k) - 17152;
					p8_user_half_to_gfx(p8_user_rows[floor(uo / 128)], (uo & 64) != 0, p8_gfx[floor((d + k) / 64)]);
				}
				p8_none(); return;
			}
		}
		if (n > 0 && d > src) { for (k = n - 1; k >= 0; --k) p8_poke(d + k, p8_peek(src + k)); }   // the same as a copy through a buffer
		else for (k = 0; k < n; ++k) p8_poke(d + k, p8_peek(src + k));
		p8_none(); return;
	}
	if (id == B_PEEK4)
	{
		if (a.p8_s1t == P8_NIL) { p8_unop(7, P8_NUM, x, NULL); p8_rc = 1; return; }
		float pc4 = min(1024, floor(p8_N(a.p8_s1t, a.p8_s1n, a.p8_s1e)));
		if (pc4 <= 0) { p8_none(); return; }
		if (pc4 == 1) { p8_unop(7, P8_NUM, x, NULL); p8_rc = 1; return; }
		entity pfr4 = p8_frame();
		for (k = 0; k < pc4; ++k) { p8_unop(7, P8_NUM, x + k * 4, NULL); if (p8_ex) p8_box_num(); p8_setslot(pfr4, k, p8_t, p8_n, p8_e); }
		p8_result_frame(pfr4, pc4); return;
	}
	if (id == B_POKE4)
	{
		if (argc <= 1) { p8_poke(x, 0); p8_poke(x + 1, 0); p8_poke(x + 2, 0); p8_poke(x + 3, 0); }
		else for (k = 1; k < argc; ++k)
		{
			p8_getslot(a, k);
			p8_tohilo_e(p8_N(p8_t, p8_n, p8_e), ((p8_t == P8_NUM) ? p8_e : NULL));
			float pa4 = x + (k - 1) * 4;
			p8_poke(pa4, p8_lo & 255); p8_poke(pa4 + 1, floor(p8_lo / 256));
			p8_poke(pa4 + 2, p8_hi & 255); p8_poke(pa4 + 3, floor(p8_hi / 256));
		}
		p8_none(); return;
	}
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
		if (a.p8_s0t != P8_NIL) p8_print_ex(p8_tostr(a.p8_s0t, a.p8_s0n, a.p8_s0e), (a.p8_s0t == P8_STR && a.p8_s0e.p8_bin > 0), p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, p8_curx), p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, p8_cury), p8_D(a.p8_s3t, a.p8_s3n, a.p8_s3e, p8_pen));
		p8_stopped = 1; p8_none(); return;
	}
	if (id == B_RELOAD)
	{
		if (argc == 0 || (a.p8_s0t == P8_NIL && a.p8_s1t == P8_NIL && a.p8_s2t == P8_NIL))
			p8_reload();
		else
		{
			float rdest = floor(p8_D(a.p8_s0t, a.p8_s0n, a.p8_s0e, 0));
			float rsrc = floor(p8_D(a.p8_s1t, a.p8_s1n, a.p8_s1e, 0));
			float rlen = min(17152, max(0, floor(p8_D(a.p8_s2t, a.p8_s2n, a.p8_s2e, 17152))));
			for (k = 0; k < rlen; ++k) p8_poke(rdest + k, p8_rom_peek(rsrc + k));
		}
		p8_none(); return;
	}
	if (id == B_STAT)
	{
		float si = floor(x);
		if (si == 0) { p8_retn(p8_fix(floor(p8_gcount * 0.25))); return; }
		if (si == 1 || si == 2) { p8_retn(p8_fix(p8_steps / 200000)); return; }
		if (si == 4 || si == 6 || si == 31) { p8_retstr(""); p8_rc = 1; return; }
		if (si == 7 || si == 8) { p8_retn(max(30, p8_target_fps)); return; }
		if (si == 24) { p8_retn(p8_audio_stat(54)); return; }
		if (si == 28 || si == 30 || si == 120) { p8_retb(0); return; }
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
		p8_flow = 6; return;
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
		entity new_stk = p8_co_stack;
		p8_cur_co = prev_co; p8_co_stack = prev_st; p8_fr = prev_fr; p8_root_frames = prev_roots;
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
			eres.p8_s1t = P8_STR; eres.p8_s1n = 0; eres.p8_s1e = p8_newstr(p8_errmsg);
			p8_result_frame(eres, 2); return;
		}
		co.p8_x = 3; p8_co_free_chain(new_stk); co.p8_st = NULL;
		p8_flow = 0; p8_cur_line = prev_line;
		entity dres = p8_frame();
		dres.p8_s0t = P8_BOOL; dres.p8_s0n = 1; dres.p8_s0e = NULL;
		float dcnt = p8_rc;
		if (dcnt == 1) { if (p8_ex) p8_box_num(); dres.p8_s1t = p8_t; dres.p8_s1n = p8_n; dres.p8_s1e = p8_e; }
		else if (dcnt > 1) { entity dsrc = p8_rf; for (k = 0; k < dcnt; ++k) { p8_getslot(dsrc, k); p8_setslot(dres, k + 1, p8_t, p8_n, p8_e); } }
		p8_result_frame(dres, 1 + dcnt); return;
	}
	p8_none();
}
void p8_builtin(float id, entity st, entity a, float argc)
{
	if (id == B_MAX && argc == 2 && a.p8_s0t == P8_NUM && a.p8_s1t == P8_NUM) { p8_t = P8_NUM; p8_n = ((a.p8_s0n > a.p8_s1n) ? a.p8_s0n : a.p8_s1n); p8_e = NULL; p8_ex = 0; return; }
	if (id == B_SGET && argc == 2 && a.p8_s0t == P8_NUM && a.p8_s1t == P8_NUM)
	{
		float sx = floor(a.p8_s0n), sy = floor(a.p8_s1n);
		p8_t = P8_NUM; p8_e = NULL; p8_ex = 0;
		p8_n = ((sx < 0 || sy < 0 || sx > 127 || sy > 127) ? 0 : p8_pxg(((p8_gfx_page == 96) ? p8_rows[sy] : p8_gfx[sy]), sx));
		return;
	}
	if (id == B_SSET && argc == 3 && a.p8_s0t == P8_NUM && a.p8_s1t == P8_NUM && a.p8_s2t == P8_NUM)
	{
		float sx = floor(a.p8_s0n), sy = floor(a.p8_s1n);
		if (sx >= 0 && sy >= 0 && sx < 128 && sy < 128) p8_pxs(p8_gfx[sy], sx, floor(a.p8_s2n) & 15);
		p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; return;
	}
	p8_cleanargs(a, argc);
	if (id <= B_FILLP || (id >= B_OVAL && id <= B_RRECTFILL) || id == B_TLINE) { p8_draw_builtins(id, a, argc); return; }
	if (id == B_NOTHING) { p8_none(); return; }
	if (id < B_TOSTR || id == B_TIME) { if (p8_num_builtins(id, a, argc)) return; }
	p8_data_builtins(id, st, a, argc);
}

// ---- garbage: mark-sweep both between frames and safely mid-frame at statement boundaries
float p8_epoch;
entity p8_grays;
void p8_markv(float t, entity e)
{
	if (!e) return;
	if (t != P8_STR && t != P8_TAB && t != P8_FUN && t != P8_CELL && t != P8_BUI && t != P8_THR && !(t == P8_NUM && e.p8_kind == 9)) return;
	if (e.p8_mark == p8_epoch) return;
	e.p8_mark = p8_epoch; e.p8_gray = p8_grays; p8_grays = e;
}
void p8_mark_frame(entity fr, float nslots)
{
	if (!fr) return;
	if (fr.p8_cl) p8_markv(P8_FUN, fr.p8_cl);
	entity cur = fr; float rem = nslots;
	while (cur && rem > 0)
	{
		float lim = min(64, rem);
		for (float k = 0; k < lim; ++k) { p8_slotf(k); p8_markv(cur.(p8_gft), cur.(p8_gfe)); }
		rem -= 64;
		cur = cur.p8_nx;
	}
	if (fr.p8_va && fr.p8_vac > 0)
	{
		entity va = fr.p8_va; float vrem = fr.p8_vac;
		while (va && vrem > 0)
		{
			float vlim = min(64, vrem);
			for (float v = 0; v < vlim; ++v) { p8_slotf(v); p8_markv(va.(p8_gft), va.(p8_gfe)); }
			vrem -= 64;
			va = va.p8_nx;
		}
	}
}
void p8_gc()
{
	float k;
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	p8_epoch += 1; p8_grays = NULL;
	p8_markv(P8_TAB, p8_G);
	if (p8_cur_co) p8_markv(P8_THR, p8_cur_co);
	for (entity cs = p8_co_stack; cs; cs = cs.p8_nx)
	{
		if (cs.p8_mark != p8_epoch) { cs.p8_mark = p8_epoch; cs.p8_gray = p8_grays; p8_grays = cs; }
	}
	if (p8_init_fr) p8_mark_frame(p8_init_fr, p8_init_fr.p8_i1);
	for (k = 0; k < p8_y_len; ++k)
	{
		if (p8_y_fr[k]) p8_mark_frame(p8_y_fr[k], p8_y_fr[k].p8_i1);
		if (p8_y_tmp[k]) p8_mark_frame(p8_y_tmp[k], p8_y_tmp[k].p8_i1);
	}
	for (entity cf = p8_fr; cf; cf = cf.p8_apv) p8_mark_frame(cf, cf.p8_i1);
	for (entity rf = p8_root_frames; rf; rf = rf.p8_apv) p8_mark_frame(rf, rf.p8_i1);
	if (p8_rf && p8_rc > 0) p8_mark_frame(p8_rf, p8_rc);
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
						if (ach && ach.p8_x)
						{
							for (float as = 0; as < 64; ++as)
							{
								p8_slotf(as);
								float avt = ach.(p8_gft);
								if (avt) p8_markv(avt, ach.(p8_gfe));
							}
						}
					}
					arem -= 64;
					ad = ad.p8_nx;
				}
			}
			for (entity en = g.p8_first; en; en = en.p8_lnx) { p8_markv(en.p8_kt, en.p8_ke); p8_markv(en.p8_vt, en.p8_ve); }
		}
		else if (g.p8_kind == 4) { for (entity u = g.p8_proto.p8_b; u; u = u.p8_nx) p8_markv(P8_CELL, g.(u.p8_pe)); }
		else if (g.p8_kind == 5) p8_markv(g.p8_vt, g.p8_ve);
		else if (g.p8_kind == 8) p8_markv(P8_TAB, g.p8_st);
		else if (g.p8_kind == 12)
		{
			p8_markv(g.p8_i0, g.p8_cl);
			for (entity cn = g.p8_st; cn; cn = cn.p8_nx)
			{
				if (cn.p8_mark != p8_epoch) { cn.p8_mark = p8_epoch; cn.p8_gray = p8_grays; p8_grays = cn; }
			}
		}
		else if (g.p8_kind == 13)
		{
			if (g.p8_op == 1 && g.p8_a) p8_mark_frame(g.p8_a, g.p8_a.p8_i1);
			else if (g.p8_op == 6 && g.p8_c) p8_mark_frame(g.p8_c, 3);
			else if ((g.p8_op == 7 || g.p8_op == 8) && g.p8_c) p8_mark_frame(g.p8_c, max(1, g.p8_num));
			if (g.p8_op == 8 && g.p8_d) p8_mark_frame(g.p8_d, 64);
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
			if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; if (e.p8_arr) p8_arr_free(e); for (entity en2 = e.p8_first; en2; ) { entity n2 = en2.p8_lnx; p8_unlink(en2); en2 = n2; } }
			else if (e.p8_kind == 2) { strunzone(e.p8_str); e.p8_bin = 0; }
			else if (e.p8_kind == 13)
			{
				if (e.p8_op == 1 && e.p8_a) { p8_release(e.p8_a); e.p8_a = NULL; }
				else if ((e.p8_op == 6 || e.p8_op == 7 || e.p8_op == 8) && e.p8_c) { p8_release(e.p8_c); e.p8_c = NULL; }
				if (e.p8_op == 8 && e.p8_d) { p8_release(e.p8_d); e.p8_d = NULL; }
			}
			p8_give(e);
		}
		e = nx;
	}
	float prev_count = p8_gcount;
	p8_gall = keep; p8_gcount = alive; p8_galloc = 0; p8_gc_pending = 0;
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
	p8_flow = 0; p8_fr = NULL; p8_root_frames = NULL; p8_safe_gc = 0; p8_ex = 0;
	p8_cur_co = NULL; p8_co_free_chain(p8_co_stack); p8_co_stack = NULL;
	if (p8_rf) { p8_release(p8_rf); p8_rf = NULL; }
	p8_y_clear();
	if (p8_init_fr) { p8_release(p8_init_fr); p8_init_fr = NULL; }
	p8_init_stmt = NULL;
	p8_droptombs();
}
void p8_callglobal(entity name)
{
	p8_rawget(p8_G, P8_STR, 0, name);
	if (p8_t != P8_NIL) p8_call(p8_t, p8_n, p8_e, p8_frame(), 0);
}
entity p8_name_update60, p8_name_update, p8_name_draw, p8_name_init;
void p8_resume_level(float lvl)
{
	float kind = p8_y_kind[lvl], fi = p8_y_fi[lvl], fb = p8_y_fb[lvl], fc = p8_y_fc[lvl];
	entity nd = p8_y_node[lvl], fr = p8_y_fr[lvl], ytmp = p8_y_tmp[lvl];
	if (kind == 3) // CALL_END
	{
		p8_depth += 1;
		fr.p8_apv = p8_fr; p8_fr = fr;
		if (lvl > 0) p8_resume_level(lvl - 1);
		p8_fr = fr.p8_apv; fr.p8_apv = NULL;
		if (p8_flow == 5)
		{
			p8_y_push(3, NULL, fr, 0, 0, 0);
			if (p8_depth > 0) p8_depth -= 1;
			return;
		}
		if (p8_flow == 2) p8_flow = 0;
		else if (p8_flow == 1 || p8_flow == 3) { p8_flow = 0; p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
		else if (!p8_flow) { p8_rc = 0; p8_t = P8_NIL; p8_n = 0; p8_e = NULL; p8_ex = 0; }
		if (p8_depth > 0) p8_depth -= 1;
		if (p8_rf != fr) p8_release(fr);
		return;
	}
	if (kind == 2) // BLOCK_NEXT
	{
		if (lvl > 0) p8_resume_level(lvl - 1);
		if (p8_flow)
		{
			if (p8_flow == 5) p8_y_push(2, nd, fr, 0, 0, 0);
			return;
		}
		if (nd) p8_execblock(nd, fr);
		return;
	}
	if (kind == 4) // O_WHILE
	{
		if (lvl > 0)
		{
			p8_resume_level(lvl - 1);
			if (p8_flow)
			{
				if (p8_flow == 5) p8_y_push(4, nd, fr, 0, 0, 0);
				else if (p8_flow == 1) p8_flow = 0;
				return;
			}
		}
		for (;;)
		{
			if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
			{
				p8_y_push(4, nd, fr, 0, 0, 0);
				p8_flow = 5; return;
			}
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_eval(nd.p8_a); if (p8_flow) return;
			if (!p8_truthy(p8_t, p8_n)) break;
			p8_execblock(nd.p8_b, fr);
			if (p8_flow)
			{
				if (p8_flow == 5) { p8_y_push(4, nd, fr, 0, 0, 0); return; }
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
		}
		return;
	}
	if (kind == 5) // O_REPEAT
	{
		if (lvl > 0)
		{
			p8_resume_level(lvl - 1);
			if (p8_flow)
			{
				if (p8_flow == 5) p8_y_push(5, nd, fr, 0, 0, 0);
				else if (p8_flow == 1) p8_flow = 0;
				return;
			}
			p8_eval(nd.p8_b); if (p8_flow) return;
			if (p8_truthy(p8_t, p8_n)) return;
		}
		for (;;)
		{
			if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
			{
				p8_y_push(5, nd, fr, 0, 0, 0);
				p8_flow = 5; return;
			}
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
			p8_execblock(nd.p8_a, fr);
			if (p8_flow)
			{
				if (p8_flow == 5) { p8_y_push(5, nd, fr, 0, 0, 0); return; }
				if (p8_flow == 1) { p8_flow = 0; break; }
				return;
			}
			p8_eval(nd.p8_b); if (p8_flow) return;
			if (p8_truthy(p8_t, p8_n)) break;
		}
		return;
	}
	if (kind == 6) // O_GENFOR
	{
		ytmp.p8_apv = p8_root_frames; p8_root_frames = ytmp;
		if (lvl > 0)
		{
			p8_resume_level(lvl - 1);
			if (p8_flow)
			{
				p8_root_frames = ytmp.p8_apv; ytmp.p8_apv = NULL;
				if (p8_flow == 5)
				{
					p8_y_push(6, nd, fr, 0, 0, 0);
					if (p8_y_len > 0) p8_y_tmp[p8_y_len - 1] = ytmp;
					return;
				}
				if (p8_flow == 1) p8_flow = 0;
				p8_release(ytmp);
				return;
			}
		}
		for (;;)
		{
			if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
			{
				p8_root_frames = ytmp.p8_apv; ytmp.p8_apv = NULL;
				p8_y_push(6, nd, fr, 0, 0, 0);
				if (p8_y_len > 0) p8_y_tmp[p8_y_len - 1] = ytmp;
				p8_flow = 5; return;
			}
			if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); break; }
			entity args = p8_frame();
			args.p8_s0t = ytmp.p8_s1t; args.p8_s0n = ytmp.p8_s1n; args.p8_s0e = ytmp.p8_s1e;
			args.p8_s1t = ytmp.p8_s2t; args.p8_s1n = ytmp.p8_s2n; args.p8_s1e = ytmp.p8_s2e;
			p8_call(ytmp.p8_s0t, ytmp.p8_s0n, ytmp.p8_s0e, args, 2); if (p8_flow) break;
			if (p8_rc == 0 || p8_t == P8_NIL) break;
			if (p8_ex) p8_box_num();
			ytmp.p8_s2t = p8_t; ytmp.p8_s2n = p8_n; ytmp.p8_s2e = p8_e;
			float rc = p8_rc, gk = 0;
			for (entity gs = nd.p8_a; gs; gs = gs.p8_nx)
			{
				if (gk == 0) p8_declare(fr, gs, ytmp.p8_s2t, ytmp.p8_s2n, ytmp.p8_s2e);
				else if (gk < rc) { p8_getslot(p8_rf, gk); p8_declare(fr, gs, p8_t, p8_n, p8_e); }
				else p8_declare(fr, gs, P8_NIL, 0, NULL);
				gk += 1;
			}
			p8_execblock(nd.p8_d, fr);
			if (p8_flow)
			{
				if (p8_flow == 5)
				{
					p8_root_frames = ytmp.p8_apv; ytmp.p8_apv = NULL;
					p8_y_push(6, nd, fr, 0, 0, 0);
					if (p8_y_len > 0) p8_y_tmp[p8_y_len - 1] = ytmp;
					return;
				}
				if (p8_flow == 1) { p8_flow = 0; break; }
				break;
			}
		}
		p8_root_frames = ytmp.p8_apv; ytmp.p8_apv = NULL; p8_release(ytmp);
		return;
	}
	// kind == 1: O_NUMFOR
	if (lvl > 0)
	{
		// Inner body was paused; finish it first, then continue from fi (already advanced on yield)
		p8_resume_level(lvl - 1);
		if (p8_flow)
		{
			if (p8_flow == 5) p8_y_push(1, nd, fr, fi, fb, fc);
			else if (p8_flow == 1) p8_flow = 0;
			return;
		}
	}
	for (float i = fi; ((fc > 0) ? i <= fb : i >= fb); i = p8_fix(i + fc))
	{
		if (p8_started == 1 && p8_safe_gc && p8_steps >= P8_INIT_YIELD && p8_depth <= 12 && p8_y_len == 0)
		{
			p8_y_push(1, nd, fr, i, fb, fc);
			p8_flow = 5; return;
		}
		if ((p8_steps += 1) > P8_STEP_LIMIT) { p8_err("the frame ran too long"); return; }
		p8_declare(fr, nd.p8_sl, P8_NUM, i, NULL);
		p8_execblock(nd.p8_d, fr);
		if (p8_flow)
		{
			if (p8_flow == 5)
			{
				float ni = p8_fix(i + fc);
				if (!((i + fc > 32767.99 && fc > 0) || (i + fc < -32768 && fc < 0)) && ((fc > 0) ? ni <= fb : ni >= fb))
					p8_y_push(1, nd, fr, ni, fb, fc);
				return;
			}
			if (p8_flow == 1) { p8_flow = 0; break; }
			return;
		}
		if (i + fc > 32767.99 && fc > 0) break;
		if (i + fc < -32768 && fc < 0) break;
	}
}
void p8_step(float mask)
{
	if (p8_haserr || p8_stopped) return;
	if (p8_started == 0)
	{
		p8_steps = 0; p8_flow = 0; p8_safe_gc = 1;
		entity cl = p8_alloc(4); cl.p8_proto = p8_main;
		p8_call(P8_FUN, 0, cl, p8_frame(), 0);
		p8_guard_end();
		if (p8_haserr || p8_stopped) { p8_started = 2; return; }
		p8_rawget(p8_G, P8_STR, 0, p8_name_init);
		if (p8_t == P8_FUN)
		{
			entity init_cl = p8_e, P = init_cl.p8_proto;
			entity ifr = p8_frame();
			for (float k = 0; k < P.p8_x; ++k) p8_setslot(ifr, k, P8_NIL, 0, NULL);
			ifr.p8_cl = init_cl; ifr.p8_i1 = P.p8_x;
			p8_init_fr = ifr; p8_init_stmt = P.p8_a; p8_started = 1; p8_init_total = 0;
			if (p8_galloc > 2000) p8_gc_pending = 1;
			return;
		}
		if (p8_t != P8_NIL) { p8_steps = 0; p8_flow = 0; p8_safe_gc = 1; p8_call(p8_t, p8_n, p8_e, p8_frame(), 0); p8_guard_end(); }
		p8_started = 2;
		if (p8_galloc > 2000) p8_gc_pending = 1;
		return;
	}
	if (p8_started == 1)
	{
		// Execute _init() incrementally so heavy decompressors (e.g. PX9) stay far below DarkPlaces' 10M jump limit
		p8_steps = 0; p8_flow = 0; p8_safe_gc = 1; p8_fr = p8_init_fr;
		if (p8_y_len > 0)
		{
			float top = p8_y_len - 1;
			p8_y_len = 0;
			p8_resume_level(top);
			if (p8_flow == 5)
			{
				p8_init_total += p8_steps;
				if (p8_init_total > P8_INIT_TOTAL_LIMIT) { p8_flow = 0; p8_err("_init ran too long"); p8_started = 2; p8_guard_end(); return; }
				p8_flow = 0; p8_fr = NULL; p8_safe_gc = 0; p8_ex = 0;
				if (p8_rf) { p8_release(p8_rf); p8_rf = NULL; }
				if (p8_galloc > 2000) p8_gc_pending = 1;
				return;
			}
			if (!p8_flow && !p8_stopped && p8_init_stmt) p8_init_stmt = p8_init_stmt.p8_nx;
		}
		while (p8_init_stmt && !p8_flow && !p8_stopped && p8_steps < P8_INIT_YIELD)
		{
			float sop = p8_init_stmt.p8_op;
			if (sop == O_CALLST) p8_evmulti(p8_init_stmt.p8_a);
			else p8_exec(p8_init_stmt, p8_init_fr);
			if (p8_flow == 5)
			{
				p8_init_total += p8_steps;
				if (p8_init_total > P8_INIT_TOTAL_LIMIT) { p8_flow = 0; p8_err("_init ran too long"); p8_started = 2; p8_guard_end(); return; }
				p8_flow = 0; p8_fr = NULL; p8_safe_gc = 0; p8_ex = 0;
				if (p8_rf) { p8_release(p8_rf); p8_rf = NULL; }
				if (p8_galloc > 2000) p8_gc_pending = 1;
				return;
			}
			if (p8_flow == 3)
			{
				entity at = p8_init_fr.p8_cl.p8_proto.p8_a;
				while (at && !(at.p8_op == O_LABEL && at.p8_k == p8_golab)) at = at.p8_nx;
				if (at) { p8_flow = 0; p8_init_stmt = at; continue; }
				break;
			}
			if (p8_flow) break;
			p8_init_stmt = p8_init_stmt.p8_nx;
		}
		if (p8_init_stmt && !p8_flow && !p8_stopped)
		{
			p8_init_total += p8_steps;
			if (p8_init_total > P8_INIT_TOTAL_LIMIT) { p8_err("_init ran too long"); p8_started = 2; p8_guard_end(); return; }
			p8_fr = NULL; p8_safe_gc = 0; p8_ex = 0;
			if (p8_rf) { p8_release(p8_rf); p8_rf = NULL; }
			if (p8_galloc > 2000) p8_gc_pending = 1;
			return;
		}
		if (p8_flow == 2 || p8_flow == 1) p8_flow = 0;
		p8_release(p8_init_fr); p8_init_fr = NULL; p8_init_stmt = NULL;
		p8_started = 2;
		p8_guard_end();
		if (p8_galloc > 2000) p8_gc_pending = 1;
		return;
	}
	if (p8_haserr || p8_stopped) return;
	p8_buttons = mask & 63;
	p8_held0 = ((mask & 1) ? p8_held0 + 1 : 0); p8_held1 = ((mask & 2) ? p8_held1 + 1 : 0); p8_held2 = ((mask & 4) ? p8_held2 + 1 : 0);
	p8_held3 = ((mask & 8) ? p8_held3 + 1 : 0); p8_held4 = ((mask & 16) ? p8_held4 + 1 : 0); p8_held5 = ((mask & 32) ? p8_held5 + 1 : 0);
	p8_rawget(p8_G, P8_STR, 0, p8_name_update60);
	if (p8_t != P8_NIL) p8_target_fps = 60;
	else { p8_target_fps = 30; p8_rawget(p8_G, P8_STR, 0, p8_name_update); }
	float ut = p8_t, un = p8_n; entity ue = p8_e;
	p8_steps = 0; p8_flow = 0; p8_safe_gc = 1;
	if (ut != P8_NIL) p8_call(ut, un, ue, p8_frame(), 0);
	if (!p8_flow && !p8_stopped) p8_callglobal(p8_name_draw);
	p8_guard_end();
	p8_frameno += 1;
	// Reclaim dead objects before p8_spare runs dry so we avoid DarkPlaces' O(num_edicts) PRVM_ED_Alloc scan during gameplay
	if (p8_galloc > 4000 || (!p8_spare && p8_galloc > 400))
	{
		if (p8_steps > 50000) p8_gc_pending = 1;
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
entity p8_const_unescape(string s)
{
	entity e = p8_new(); e.p8_kind = 2; e.p8_hash = -1; e.p8_bin = 0;
	if (strstrofs(s, "\\", 0) < 0) { e.p8_str = strzone(s); return e; }
	string raw = "", enc = ""; float n = strlen(s), blen = 0, has0 = 0;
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
		blen += 1;
		if (ch == 0) { has0 = 1; enc = strcat(enc, "\x01\x01"); }
		else if (ch == 1) { raw = strcat(raw, "\x01"); enc = strcat(enc, "\x01\x02"); }
		else { string cc = chr2str(ch); raw = strcat(raw, cc); enc = strcat(enc, cc); }
	}
	if (has0) { e.p8_str = strzone(enc); e.p8_bin = blen; }
	else { e.p8_str = strzone(raw); e.p8_bin = 0; }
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
		for (x = 0; x < 128; ++x) p8_pxs(p8_gfx[r], x, ((x < gl) ? max(0, p8_hexd(gr, x)) : 0));
	}
	for (r = 0; r < 32; ++r)
	{
		string mr = p8_maptext[r]; float ml = strlen(mr);
		for (x = 0; x < 128; ++x) p8_pxs(p8_maprow[r], x, ((x * 2 + 1 < ml) ? max(0, p8_hexd(mr, x * 2)) * 16 + max(0, p8_hexd(mr, x * 2 + 1)) : 0));
	}
	float fl = strlen(p8_gfftext);
	for (x = 0; x < 256; ++x) p8_gff[x] = ((x * 2 + 1 < fl) ? max(0, p8_hexd(p8_gfftext, x * 2)) * 16 + max(0, p8_hexd(p8_gfftext, x * 2 + 1)) : 0);
	p8_audio_reload();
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
void p8_def(string name, float id) { entity k = p8_alloc(2); k.p8_str = strzone(name); k.p8_hash = -1; k.p8_bin = 0; p8_rawset(p8_G, P8_STR, 0, k, P8_BUI, id, NULL); }
entity p8_const(string s) { entity k = p8_new(); k.p8_kind = 2; k.p8_str = strzone(s); k.p8_hash = -1; k.p8_bin = 0; return k; }
entity p8_gstr(string s) { entity k = p8_alloc(2); k.p8_str = strzone(s); k.p8_hash = -1; k.p8_bin = 0; return k; }
void p8_newmachine()   // the cart's world: globals, the API, the screen cleared, the drawing state reset
{
	float k, x;
	p8_y_clear();
	p8_cur_co = NULL; p8_co_free_chain(p8_co_stack); p8_co_stack = NULL;
	if (p8_init_fr) { p8_release(p8_init_fr); p8_init_fr = NULL; }
	p8_init_stmt = NULL;
	p8_droptombs();
	for (entity e = p8_gall; e; ) { entity nx = e.p8_gnx; if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; if (e.p8_arr) p8_arr_free(e); for (entity en = e.p8_first; en; ) { entity n2 = en.p8_lnx; p8_unlink(en); en = n2; } } else if (e.p8_kind == 2) strunzone(e.p8_str); else if (e.p8_kind == 13) { if (e.p8_op == 1 && e.p8_a) { p8_release(e.p8_a); e.p8_a = NULL; } else if ((e.p8_op == 6 || e.p8_op == 7 || e.p8_op == 8) && e.p8_c) { p8_release(e.p8_c); e.p8_c = NULL; } if (e.p8_op == 8 && e.p8_d) { p8_release(e.p8_d); e.p8_d = NULL; } } p8_give(e); e = nx; }
	p8_gall = NULL; p8_gcount = 0; p8_galloc = 0; p8_gc_pending = 0; p8_midgc_next = 1500;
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
	p8_def("rotr", B_ROTR); p8_def("tostr", B_TOSTR); p8_def("tonum", B_TONUM); p8_def("chr", B_CHR); p8_def("ord", B_ORD); p8_def("sub", B_SUB);
	p8_def("split", B_SPLIT); p8_def("add", B_ADD); p8_def("del", B_DEL); p8_def("deli", B_DELI); p8_def("count", B_COUNT); p8_def("all", B_ALL);
	p8_def("foreach", B_FOREACH); p8_def("next", B_NEXT); p8_def("pairs", B_PAIRS); p8_def("ipairs", B_IPAIRS); p8_def("type", B_TYPE);
	p8_def("time", B_TIME); p8_def("t", B_TIME); p8_def("stat", B_STAT); p8_def("sfx", B_SFX); p8_def("music", B_MUSIC); p8_def("flip", B_NOTHING);
	p8_def("menuitem", B_NOTHING); p8_def("extcmd", B_NOTHING); p8_def("cstore", B_NOTHING); p8_def("serial", B_NOTHING); p8_def("load", B_NOTHING); p8_def("reload", B_RELOAD); p8_def("printh", B_PRINTH);
	p8_def("setmetatable", B_SETMETA); p8_def("getmetatable", B_GETMETA); p8_def("rawget", B_RAWGET); p8_def("rawset", B_RAWSET);
	p8_def("rawequal", B_RAWEQUAL); p8_def("rawlen", B_RAWLEN); p8_def("select", B_SELECT); p8_def("unpack", B_UNPACK); p8_def("pack", B_PACK);
	p8_def("assert", B_ASSERT); p8_def("error", B_ERROR); p8_def("peek", B_PEEK); p8_def("poke", B_POKE); p8_def("peek2", B_PEEK2);
	p8_def("poke2", B_POKE2); p8_def("peek4", B_PEEK4); p8_def("poke4", B_POKE4); p8_def("memcpy", B_MEMCPY); p8_def("memset", B_MEMSET);
	p8_def("cartdata", B_CARTDATA); p8_def("dget", B_DGET); p8_def("dset", B_DSET); p8_def("stop", B_STOP);
	p8_def("tline", B_TLINE); p8_def("cocreate", B_COCREATE); p8_def("coresume", B_CORESUME); p8_def("costatus", B_COSTATUS); p8_def("yield", B_YIELD);
	// the button glyphs are names whose values are the buttons (pico-8.js GLYPH_GLOBALS)
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(139)), P8_NUM, 0, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(145)), P8_NUM, 1, NULL);
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(148)), P8_NUM, 2, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(131)), P8_NUM, 3, NULL);
	p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(142)), P8_NUM, 4, NULL); p8_rawset(p8_G, P8_STR, 0, p8_gstr(chr2str(151)), P8_NUM, 5, NULL);
	for (k = 0; k < 16; ++k) { p8_dpal[k] = k; p8_spal[k] = k; p8_palt[k] = (k == 0); }
	p8_sync_pal();
	p8_camx = p8_camy = 0; p8_clx0 = p8_cly0 = 0; p8_clx1 = p8_cly1 = 128; p8_pen = 6; p8_curx = p8_cury = 0; p8_seed = 1; p8_frameno = 0;
	p8_fillp_mask = 0; p8_fillp_trans = 0; p8_fillp_raw = 0; p8_draw_misc = 0; p8_line_valid = 0; p8_line_x = 0; p8_line_y = 0;
	p8_tline_mx = p8_tline_my = p8_tline_ox = p8_tline_oy = 0;
	p8_gfx_page = 0; p8_scr_page = 96; p8_map_page = 32; p8_map_width = 128; p8_print_attr = 0; p8_btnp_delay = 15; p8_btnp_interval = 4;
	p8_cur_co = NULL; p8_co_stack = NULL;
	p8_stopped = 0; p8_target_fps = 30; p8_ex = 0; p8_root_frames = NULL; p8_safe_gc = 0;
	p8_buttons = p8_held0 = p8_held1 = p8_held2 = p8_held3 = p8_held4 = p8_held5 = 0;
	p8_outn = p8_outh = 0; p8_started = 0; p8_init_total = 0; p8_haserr = 0; p8_depth = 0; p8_flow = 0;
	if (p8_init_fr) { p8_release(p8_init_fr); p8_init_fr = NULL; }
	p8_init_stmt = NULL;
	for (k = 0; k < 64; ++k) p8_dmem[k] = 0;
	strcpy(p8_cartdata_id, "");
	for (k = 0; k < 54; ++k) p8_row_fill_all(p8_user_rows[k], 0);
	for (k = 0; k < 128; ++k) p8_row_fill_all(p8_ext_rows[k], 0);
	for (k = 0; k < 128; ++k) { p8_row_fill_all(p8_rows[k], 0); p8_dirty[k] = 1; }
	p8_scr_dirty = 1;
	p8_audio_stop_all();
	p8_reload();
}
void p8_startload(string cart)
{
	float k;
	if (p8_file >= 0) { fclose(p8_file); p8_file = -1; }
	p8p_cleanup();
	strcpy(p8_cart, cart); strcpy(p8_why, "");
	p8_y_clear();
	p8_cur_co = NULL; p8_co_free_chain(p8_co_stack); p8_co_stack = NULL;
	if (p8_init_fr) { p8_release(p8_init_fr); p8_init_fr = NULL; }
	p8_init_stmt = NULL;
	p8_droptombs();
	// the last cart's program and objects go
	for (entity e = p8_gall; e; ) { entity nx = e.p8_gnx; if (e.p8_kind == 3) { e.p8_i0 = 0; e.p8_i1 = 0; if (e.p8_arr) p8_arr_free(e); for (entity en = e.p8_first; en; ) { entity n2 = en.p8_lnx; p8_unlink(en); en = n2; } } else if (e.p8_kind == 2) strunzone(e.p8_str); else if (e.p8_kind == 13) { if (e.p8_op == 1 && e.p8_a) { p8_release(e.p8_a); e.p8_a = NULL; } else if ((e.p8_op == 6 || e.p8_op == 7 || e.p8_op == 8) && e.p8_c) { p8_release(e.p8_c); e.p8_c = NULL; } if (e.p8_op == 8 && e.p8_d) { p8_release(e.p8_d); e.p8_d = NULL; } } p8_give(e); e = nx; }
	p8_gall = NULL; p8_gcount = 0; p8_galloc = 0; p8_gc_pending = 0; p8_midgc_next = 1500;
	for (k = 0; k < 1024; ++k) p8_scache[k] = NULL;
	if (p8_oom_ent) { p8_oom_ent.p8_i0 = 0; p8_oom_ent.p8_i1 = 0; p8_oom_ent.p8_arr = NULL; p8_oom_ent.p8_amax = 0; p8_oom_ent.p8_first = p8_oom_ent.p8_last = NULL; }
	for (k = 0; k < 1024; ++k) p8_hb[k] = NULL;
	for (k = 0; k < 128; ++k) strcpy(p8_gfxtext[k], "");
	for (k = 0; k < 32; ++k) strcpy(p8_maptext[k], "");
	strcpy(p8_gfftext, "");
	p8_audio_reset();
	if (p8_nodes_buf >= 0) { for (k = 0; k < p8_nnodes; ++k) p8_give(p8_node(k)); buf_del(p8_nodes_buf); }
	if (p8_strings_buf >= 0) { for (k = 0; k < p8_nstrings; ++k) { entity se = ftoe(stof(bufstr_get(p8_strings_buf, k))); strunzone(se.p8_str); p8_give(se); } buf_del(p8_strings_buf); }
	p8_nodes_buf = buf_create(); p8_strings_buf = buf_create(); p8_nnodes = 0; p8_nstrings = 0; p8_mainidx = -1;
	p8_loaded = 0; p8_running = 0; p8_lines = 0; p8_resolving = 0; p8_benching = 0;
	// Prefer native plain-text .p8 cartridge parsed directly in QuakeC; fall back to precompiled .txt
	if (p8p_start(cart)) return;
	p8_file = fopen(strcat("p8/", cart, ".txt"), FILE_READ);
	if (p8_file < 0) { p8_loading = 0; strcpy(p8_why, strcat("no cart: data/p8/", cart, ".p8 or .txt")); return; }
	string head = fgets(p8_file);
	if (head != "p8prog 1" && head != "p8prog 2") { fclose(p8_file); p8_file = -1; p8_loading = 0; strcpy(p8_why, "not a PICO-8 program made by tools/pico-8/pico-8.js"); return; }
	p8_loading = 1;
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
			entity e = p8_new(); e.p8_kind = 1; e.p8_multi = 0; e.p8_k = NULL; e.p8_vararg = 0;
			e.p8_op = stof(argv(0)); e.p8_num = stof(argv(1)); e.p8_is = stof(argv(2)); e.p8_x = stof(argv(3));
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
		if (p8_resolving >= p8_nnodes) { p8_loading = 0; p8_main = p8_node(p8_mainidx); p8_loaded = 1; p8_newmachine(); p8_running = 1; }
	}
}

// ---- zero-string 2D-merged rectangle builder & direct 3D drawer for the Game Boy LCD
// Packs up to 64 disjoint rects per chunk entity (p8_sKt = x0 + x1*256 + col*65536, p8_sKn = y0 + y1*256).
// Skips the dominant background color (drawn once as a solid backing quad) and greedily merges vertically
// matching runs across consecutive rows in O(1) per run with zero strings or per-pixel p8_slotf calls.
float p8_lastspal = -1;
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
	if (p8_rcount >= 8192) return;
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
	v = r.p8_s##k##t; if (v != v0) { if (v0 != bg_raw) { mc = p8_spal[v0] & 31; if (mc != bg) p8_emit_run(x0, x, y, mc); } x0 = x; v0 = v; } \
	v = r.p8_s##k##n; if (v != v0) { if (v0 != bg_raw) { mc = p8_spal[v0] & 31; if (mc != bg) p8_emit_run(x0, (x) + 1, y, mc); } x0 = (x) + 1; v0 = v; }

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
	v = r.p8_s0n; if (v != v0) { if (v0 != bg_raw) { mc = p8_spal[v0] & 31; if (mc != bg) p8_emit_run(x0, 1, y, mc); } x0 = 1; v0 = v; }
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
	if (v0 != bg_raw) { mc = p8_spal[v0] & 31; if (mc != bg) p8_emit_run(x0, 128, y, mc); }
}

#undef P8_SCAN_PAIR_ID
#undef P8_SCAN_PAIR_PAL

void p8_prepare_rects()
{
	float y, k, sp = 0, spal_id = 1;
	for (k = 0; k < 16; ++k)
	{
		float sv = p8_spal[k] & 31;
		if (sv != k) spal_id = 0;
		sp = sp * 37 + sv + 1;
		sp = sp - 65521 * floor(sp / 65521);
	}
	if (sp != p8_lastspal) { p8_lastspal = sp; p8_scr_dirty = 1; }
	if (!p8_scr_dirty) return;
	p8_scr_dirty = 0;
	for (y = 0; y < 128; ++y) p8_dirty[y] = 0;

	// Fast 128-point sample across 16 rows to pick dominant background color
	for (k = 0; k < 32; ++k) p8_bg_cnt[k] = 0;
	for (y = 0; y < 128; y += 8)
	{
		entity rs = p8_rows[y];
		if (spal_id)
		{
			p8_bg_cnt[rs.p8_s0t] += 1;  p8_bg_cnt[rs.p8_s8t] += 1;  p8_bg_cnt[rs.p8_s16t] += 1; p8_bg_cnt[rs.p8_s24t] += 1;
			p8_bg_cnt[rs.p8_s32t] += 1; p8_bg_cnt[rs.p8_s40t] += 1; p8_bg_cnt[rs.p8_s48t] += 1; p8_bg_cnt[rs.p8_s56t] += 1;
		}
		else
		{
			p8_bg_cnt[p8_spal[rs.p8_s0t] & 31] += 1;  p8_bg_cnt[p8_spal[rs.p8_s8t] & 31] += 1;
			p8_bg_cnt[p8_spal[rs.p8_s16t] & 31] += 1; p8_bg_cnt[p8_spal[rs.p8_s24t] & 31] += 1;
			p8_bg_cnt[p8_spal[rs.p8_s32t] & 31] += 1; p8_bg_cnt[p8_spal[rs.p8_s40t] & 31] += 1;
			p8_bg_cnt[p8_spal[rs.p8_s48t] & 31] += 1; p8_bg_cnt[p8_spal[rs.p8_s56t] & 31] += 1;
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
	if (spal_id)
		for (y = 0; y < 128; ++y) p8_scan_row_id(y, p8_rows[y], best_c);
	else
	{
		float bg_raw = -1;
		for (k = 0; k < 16; ++k) if ((p8_spal[k] & 31) == best_c) { bg_raw = k; break; }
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
	if (!p8_G) return 30;
	p8_rawget(p8_G, P8_STR, 0, p8_name_update60);
	return ((p8_t != P8_NIL) ? 60 : 30);
}
void p8_init_tables()
{
	float k;
	for (k = 0; k < 1280; ++k) p8_font[k] = p8_digit(str2chr(P8_FONT, k * 2)) * 16 + p8_digit(str2chr(P8_FONT, k * 2 + 1));
	for (k = 0; k < 128; ++k) { p8_rows[k] = new_pure(p8_row); p8_gfx[k] = new_pure(p8_row); p8_ext_rows[k] = new_pure(p8_row); }
	for (k = 0; k < 32; ++k) p8_maprow[k] = new_pure(p8_row);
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
	string bn = "__add __sub __mul __div __idiv __mod __pow __concat __eq __eq __lt __le __lt __le";
	tokenize_console(bn); for (k = 0; k < 14; ++k) p8_binnames[k + 1] = p8_const(argv(k));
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
