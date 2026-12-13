pico-8 cartridge // http://www.pico-8.com
version 43
__lua__
-- Permanent #include regression fixture (verified in Education 0.2.7 and DarkPlaces)
local pass, fail = 0, 0
local function check(name, ok, detail)
 if ok then
  pass += 1
 else
  fail += 1
  printh("FAIL "..name..": "..tostr(detail))
 end
end

-- 1. Plain .lua include + indented subdirectory include
#include include-lib.lua
  #include include-sub/nested.lua
check("lua_and_sub", inc_add(inc_from_lua, inc_from_sub) == 42, tostr(inc_from_lua)..","..tostr(inc_from_sub))

-- 2. Full .p8 include (only __lua__, skipping header and __gfx__)
#include include-tabs.p8
check("p8_all_tabs", inc_tab0_hits == 1 and inc_tab1_hits == 1 and inc_tab2_hits == 1,
 tostr(inc_tab0_hits)..","..tostr(inc_tab1_hits)..","..tostr(inc_tab2_hits))

-- 3. Single-tab .p8 include (:1 increments only tab 1)
#include include-tabs.p8:1
check("p8_tab1_only", inc_tab0_hits == 1 and inc_tab1_hits == 2 and inc_tab2_hits == 1,
 tostr(inc_tab0_hits)..","..tostr(inc_tab1_hits)..","..tostr(inc_tab2_hits))

-- 4. #include inside multiline string and block comment must NOT expand
local raw_str = [[
#include include-tabs.p8:0
]]
--[[
#include include-tabs.p8:2
]]
check("no_expand_in_str", raw_str == "#include include-tabs.p8:0\n" and inc_tab0_hits == 1, raw_str)
check("no_expand_in_cmt", inc_tab2_hits == 1, tostr(inc_tab2_hits))

cls(fail == 0 and 11 or 8)
printh("INCLUDE_TEST pass="..pass.." fail="..fail)
printh("p8d done")
function _draw()
 cls(fail == 0 and 11 or 8)
end
