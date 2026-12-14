pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- Carry more than 64 captured cells through two closures and a collection.
local function factory()
 local a01,a02,a03,a04,a05,a06,a07,a08,a09,a10=1,2,3,4,5,6,7,8,9,10
 local a11,a12,a13,a14,a15,a16,a17,a18,a19,a20=11,12,13,14,15,16,17,18,19,20
 local a21,a22,a23,a24,a25,a26,a27,a28,a29,a30=21,22,23,24,25,26,27,28,29,30
 local a31,a32,a33,a34,a35,a36,a37,a38,a39,a40=31,32,33,34,35,36,37,38,39,40
 local a41,a42,a43,a44,a45,a46,a47,a48,a49,a50=41,42,43,44,45,46,47,48,49,50
 local a51,a52,a53,a54,a55,a56,a57,a58,a59,a60=51,52,53,54,55,56,57,58,59,60
 local a61,a62,a63,a64,a65,a66,a67,a68,a69,a70=61,62,63,64,65,66,67,68,69,70
 return function()
  return function()
   local total=a01+a02+a03+a04+a05+a06+a07+a08+a09+a10
   total+=a11+a12+a13+a14+a15+a16+a17+a18+a19+a20
   total+=a21+a22+a23+a24+a25+a26+a27+a28+a29+a30
   total+=a31+a32+a33+a34+a35+a36+a37+a38+a39+a40
   total+=a41+a42+a43+a44+a45+a46+a47+a48+a49+a50
   total+=a51+a52+a53+a54+a55+a56+a57+a58+a59+a60
   total+=a61+a62+a63+a64+a65+a66+a67+a68+a69+a70
   a65+=1
   return total
  end
 end
end
local sum=factory()()
local function arguments(...)
 assert(select("#",...)==70)
 for i=1,70 do assert(select(i,...)==i) end
 return ...
end
function _init()
 assert(sum()==2485)
 for i=1,4096 do local garbage={i} end
 assert(sum()==2486)
 local function tail() return 68,69,70 end
 local first=arguments(1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,
  21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,
  41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,
  61,62,63,64,65,66,67,tail())
 assert(first==1)
 printh("wide closure passed")
end
