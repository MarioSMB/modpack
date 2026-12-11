pico-8 cartridge // http://www.pico-8.com
version 41
__lua__
-- goat
-- by vicente romero
function _init()
  version="V1.1"
  cartdata("vteromero_goat_1_1")
  dfltcpal=split"1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,0"
  dfltbgcols=split"12,7,6,1,0"
  alldarkbluecpal=split"1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1"
  alldarkredcpal=split"2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2"
  redflashcpal=split"8,2,2,2,8,14,14,8,8,8,8,8,13,14,14,2"
  dir2dr=split"0,0,-1,1"
  dir2dc=split"-1,1,0,0"
  init_highscores()
  init_bg()
  init_particles()
  set_colorpal(dfltcpal)
  set_gstate("title_fadein")
end

function _update60()
  _upd()
end

function _draw()
  _drw()
end

function set_gstate(st)
  _ENV["init_"..st]()
  _upd=_ENV["upd_"..st]
  _drw=_ENV["drw_"..st]
end

function set_colorpal(cpal)
  colorpal=cpal
  colorpali=clone(dfltcpal)
  pal(cpal,1)
end

function start_game()
  dead=false
  score=0
  init_objects()
  init_scheduler()
  init_bmoves()
  init_board()
  init_player()
  init_hud()
  set_chapter(1)
end

function lerp(a,b,t)
  return a+(b-a)*t
end

-- fisher-yates
function shuffle(t)
  for i=#t,1,-1 do
    local j=flr(rnd(i))+1
    t[i],t[j]=t[j],t[i]
  end
  return t
end

function easeinquad(t)
  return t*t
end

function easeoutquad(t)
  t-=1
  return 1-t*t
end

function round(x)
  return flr(x+0.5)
end

function poutline(c)
  return function(s,x,y)
    for i=-1,1 do
      for j=-1,1 do
        print(s,x+i,y+j,c)
      end
    end
  end
end

function xcenter()
  return function(s)
    return 64-#s*2
  end
end

function xright(x)
  return function(s)
    return x-4*#s+2
  end
end

function mprint(s,x,y,c,sh,twot)
  local x=type(x)=="function" and x(s) or x
  if sh then
    if type(sh)=="function" then
      sh(s,x,y)
    else
      print(s,x+1,y+1,sh)
    end
  end
  if twot then
    print(s,x,y,twot)
    clip(0,0,127,y+3)
    print(s,x,y,c)
    clip()
  else
    print(s,x,y,c)
  end
end

function split2d(s)
  local arr={}
  for v in all(split(s,"|",false)) do
    add(arr,split(v))
  end
  return arr
end

function clone(t)
  local u={}
  for k,v in pairs(t) do
    u[k]=v
  end
  return u
end

function create_fadeani(wait,mage,pals)
  return create_ani(wait,mage,{
    pals=pals,
    upd=function(self,t)
      local idx=min(flr(t*#self.pals)+1,#self.pals)
      set_colorpal(self.pals[idx])
    end
  })
end

function init_objects()
  objlib={
    -- Object properties:
    -- breakable => 0:can't break; 1:breaks on charge; 2:breaks w/ lightning; 3:breaks w/ super power
    -- pickable => 0:no; 1:yes
    -- nextobj => obj to replace this with after breaking it/picking it up
    -- sta => stamina change on break/pick up
    -- score => score points you get on break/pick up
    -- hp => health points (lifes) change on break/pick up
    -- si => sprite index
    -- sanioff => sprite animation offset (in frames)
    -- sanicycle => sprite animation cycle (in frames)
    -- saniseq => sprite animation sequence
    -- sanispd => sprite animation speed
    -- onpickup => function called on pick up
    -- draw => function called to draw the object
    { -- 1:rock
      breakable=1,
      pickable=0,
      nextobj=0,
      sta=-2,
      score=50,
      si=1,
    },
    { -- 2:tree
      breakable=1,
      pickable=0,
      nextobj=0,
      sta=-1,
      score=20,
      si=2,
    },
    { -- 3:stamina ball
      breakable=0,
      pickable=1,
      pickupsfx=2,
      nextobj=0,
      sta=8,
      si=3,
      sanioff=100,
      sanicycle=300,
    },
    { -- 4:spiky tree
      breakable=2,
      pickable=0,
      nextobj=0,
      hp=-1,
      si=4,
    },
    { -- 5:heart
      breakable=0,
      pickable=1,
      pickupsfx=6,
      nextobj=0,
      hp=1,
      si=5,
      sanioff=130,
      sanicycle=300,
    },
    { -- 6:hard rock
      breakable=1,
      pickable=0,
      nextobj=1,
      sta=-1,
      score=30,
      si=6,
    },
    { -- 7:lightning pickup
      breakable=0,
      pickable=1,
      pickupsfx=7,
      nextobj=0,
      onpickup=function(self)
        start_lightning()
      end,
      si=7,
      sanioff=180,
      sanicycle=300,
    },
    { -- 8:gem rock
      breakable=1,
      pickable=0,
      nextobj=9,
      sta=-2,
      score=50,
      si=8,
    },
    { -- 9:gem
      breakable=0,
      pickable=1,
      pickupsfx=3,
      nextobj=0,
      score=100,
      scorepopupcols={9,4},
      si=9,
      sanioff=210,
      sanicycle=300,
    },
    { -- 10:fire ball
      breakable=3,
      pickable=0,
      nextobj=6,
      hp=-1,
      saniseq={10,11,12,13},
      sanispd=25,
      draw=function(self,x,y)
        local f=t()*60%self.sanispd
        local idx=flr(f/self.sanispd*#self.saniseq)+1
        spr(self.saniseq[idx],x,y)
      end,
      onbreak=function(self,x,y)
        spawn_smokep(x+4,y+4)
      end,
    },
    { -- 11: super power-up
      breakable=0,
      pickable=1,
      pickupsfx=4,
      nextobj=0,
      si=14,
      sanioff=235,
      sanicycle=300,
      onpickup=function(self)
        if player.powerups<player.maxpowerups then
          player.powerups+=1
          powerupblink=50
        end
      end,
    }
  }
  lightning={}
end

function draw_obj(o,x,y)
  if o.draw then
    o:draw(x,y)
  else
    if o.pickable==1 then
      x,y=pickuppos(x,y,o.sanioff,o.sanicycle)
    end
    spr(o.si,x,y)
  end
end

function pickup_objscore(o,x,y)
  local c0,c1=unpack(o.scorepopupcols or {4,2})
  increase_score(o.score)
  spawn_scorepopup(x,y,o.score,c0,c1)
end

function break_obj(o,r,c)
  local x,y=get_cell_pos(r,c,board)
  board.grid[r][c]=o.nextobj
  if o.score and o.score>0 then
    pickup_objscore(o,x,y)
  end
  if o.onbreak then
    o:onbreak(x,y)
  else
    spawn_breakp(x+5,y+5)
  end
end

function pickup_obj(o,r,c)
  local x,y=get_cell_pos(r,c,board)
  board.grid[r][c]=o.nextobj
  if o.sta and o.sta>0 then
    set_stamina(player.sta+o.sta)
  end
  if o.hp and o.hp>0 then
    set_hp(player.hp+o.hp)
  end
  if o.score and o.score>0 then
    pickup_objscore(o,x,y)
  end
  if o.onpickup then
    o:onpickup()
  end
  sfx(o.pickupsfx or 2)
end

function charge_obj(o,dr,dc)
  local r,c=player.r+dr,player.c+dc
  if player.super>0 and o.breakable>0 then
    if o.nextobj==0 then -- pass through
      player.ani=create_playerani("charge",dr,dc)
      player.r=r
      player.c=c
    else
      player.ani=create_playerani("charge_bounce",dr,dc)
    end
    break_obj(o,r,c)
    sfx(1)
  elseif o.breakable==1 then
    if player.sta>=abs(o.sta) then
      if o.sta==-1 and o.nextobj==0 then -- pass through
        player.ani=create_playerani("charge",dr,dc)
        player.r=r
        player.c=c
      else
        player.ani=create_playerani("charge_bounce",dr,dc)
      end
      set_stamina(player.sta+o.sta)
      break_obj(o,r,c)
    else
      player.ani=create_playerani("charge_bounce",dr,dc)
    end
    sfx(1)
  elseif o.pickable==1 then
    player.ani=create_playerani("move",dr,dc)
    player.r=r
    player.c=c
    pickup_obj(o,r,c)
  else
    player.ani=create_playerani("charge_bounce",dr,dc)
    if o.hp<0 and player.invul==0 then
      set_hp(player.hp+o.hp)
      sfx(5)
    end
  end
end

function move_obj(o,dr,dc)
  if o.pickable==1 then
    pickup_obj(o,player.r,player.c)
  else
    player.ani=create_playerani("push",dr,dc)
    player.r+=dr
    player.c+=dc
    if o.hp and o.hp<0 and player.invul==0 and player.super==0 then
      set_hp(player.hp+o.hp)
      sfx(5)
    end
  end
end

function pickuppos(x,y,offt,cyct)
  local f=(t()*60+offt)%cyct
  if f<10 then
    local yy=f<5 and lerp(y,y-3,(f+1)/5) or lerp(y-3,y,(f-4)/5)
    return x,yy
  else
    return x,y
  end
end

function start_lightning()
  for i=1,15 do
    add(lightning,{wait=flr(rnd(30))})
  end
end

function update_lightning()
  local breakable={}
  for i=1,board.rows do
    for j=1,board.cols do
      local oi=board.grid[i][j]
      if oi>0 and (objlib[oi].breakable==1 or objlib[oi].breakable==2) then
        add(breakable,{oi,i,j})
      end
    end
  end
  shuffle(breakable)
  for l in all(lightning) do
    l.wait-=1
    if l.wait<=0 then
      del(lightning,l)
      local o=deli(breakable)
      if o then
        local oi,r,c=unpack(o)
        local x,y=get_cell_pos(r,c,board)
        spawn_lightning(x+5,y+5)
        break_obj(objlib[oi],r,c)
        sfx(8)
      end
    end
  end
end

function init_player()
  btnp2dir=split"0,1,2,0,3,0,0,3,4,0,0,4,0,1,2,0"
  player={
    r=4,
    c=2,
    sta=10,
    maxsta=10,
    hp=3,
    maxhp=3,
    ani=nil,
    x=0,
    y=0,
    spr=16,
    dir=1,
    fliph=false,
    invul=0,
    flash=0,
    super=0,
    maxsuper=360,
    powerups=1,
    maxpowerups=3,
  }
  playeranilib={
    idle={
      seq=split2d"16,0,0,25|17,0,0,50",
      loop=true
    },
    move={
      seq=split2d"16,0.1,0.1,3|18,0.1,0.1,5|16,0.1,0.1,7|18,0.1,0.1,10",
    },
    charge={
      seq=split2d"19,0,0,5|20,0.2,0.2,10",
    },
    charge_bounce={
      seq=split2d"19,0,0,4|20,0.1,0.1,7|20,-0.1,-0.1,10",
    },
    push={
      seq=split2d"16,0,0,5|16,0.142,0.142,12",
    },
    fall0={
      seq=split2d"16,0.1,0.1,3|18,0.1,0.1,5|16,0.1,0.1,7|18,0.1,0.1,10|16,0,0,20|50,0,0,27|51,0,0,30|52,0,0,33",
      chain="fall1",
    },
    fall1={
      seq={{0,0,0,60}},
      loop=true,
    },
    dead={
      seq={{21,0,0,60}},
      loop=true
    },
  }
  ploutlines=split2d[[
    64,16,10,9|
    75,16,10,9|
    86,16,10,9|
    97,16,10,9
  ]]
  plsi2outline={[16]=1,[17]=2,[18]=1,[19]=3,[20]=4}
  dustparts={}
  board.grid[player.r][player.c]=0
  player.x,player.y=get_cell_pos(player.r,player.c,board)
  player.ani=create_playerani("idle",0,0)
end

function update_player()
  if player.ani then
    local ani=player.ani
    ani.age+=1
    if ani.age>ani.seq[ani.seqi].mage then
      ani.seqi+=1
      if ani.loop and ani.seqi>#ani.seq then
        ani.seqi=1
        ani.age=0
      end
    end
    if ani.seqi>#ani.seq then
      if ani.chain then
        player.ani=create_playerani(ani.chain,0,0)
      else
        player.x,player.y=get_cell_pos(player.r,player.c,board)
        player.ani=create_playerani(dead and "dead" or "idle",0,0)
      end
    else
      local seq=ani.seq[ani.seqi]
      player.spr=seq.spr
      player.x+=seq.dx
      player.y+=seq.dy
    end
  else
    player.x,player.y=get_cell_pos(player.r,player.c,board)
    player.spr=16
  end
  player.invul=max(0,player.invul-1)
  player.flash=max(0,player.flash-1)
  player.super=max(0,player.super-1)
  update_anis(dustparts)
end

function draw_player()
  draw_anis(dustparts)
  if player.super>0 then
    if player.super\5%2==0 then
      pal(14,player.super<100 and 10 or 7)
    end
    draw_playeroutline(player.x,player.y)
    pal(colorpali)
    spr(player.spr,player.x+1,player.y+1,1,1,player.fliph)
  elseif player.invul==0 or player.invul\3%2==0 then
    if player.flash>0 then
      pal(redflashcpal)
    end
    spr(player.spr,player.x+1,player.y+1,1,1,player.fliph)
    pal(colorpali)
  end
end

function draw_playeroutline(x,y)
  local si=plsi2outline[player.spr]
  if si then
    local sx,sy,sw,sh=unpack(ploutlines[si])
    sspr(sx,sy,sw,sh,x,y,sw,sh,player.fliph)
  end
end

function create_playerani(name,dr,dc)
  local data=playeranilib[name]
  local seq={}
  for s in all(data.seq) do
    local spr,ddx,ddy,mage=unpack(s)
    local dx,dy=ddx*dc*board.cellsz,ddy*dr*board.cellsz
    add(seq,{spr=spr,dx=dx,dy=dy,mage=mage})
  end
  return {
    loop=data.loop,
    chain=data.chain,
    seq=seq,
    seqi=1,
    age=0
  }
end

function move_player()
  local dir=btnp2dir[1+btnp()&0b1111]
  if dir==0 then
    return
  end
  player.dir=dir
  player.fliph=dir==1 or (player.fliph and dir~=2)
  player.x,player.y=get_cell_pos(player.r,player.c,board) -- TODO: review this
  local dr,dc=dir2dr[dir],dir2dc[dir]
  local r,c=player.r+dr,player.c+dc
  if r<1 or r>board.rows or c<1 or c>board.cols then
    player.ani=create_playerani("fall0",dr,dc)
    dead=true
  else
    local oi=board.grid[r][c]
    if oi==0 then
      player.ani=create_playerani("move",dr,dc)
      player.r+=dr
      player.c+=dc
    else
      charge_obj(objlib[oi],dr,dc)
    end
  end
  spawn_dust(player.x+4,player.y+8)
  if player.hp==0 then
    dead=true
  end
end

function push_player(dir)
  if dead then
    return
  end
  player.x,player.y=get_cell_pos(player.r,player.c,board) -- TODO: review this
  local dr,dc=dir2dr[dir],dir2dc[dir]
  local oi=board.grid[player.r][player.c]
  if oi>0 then
    move_obj(objlib[oi],dr,dc)
  end
  if player.r<1 or player.r>board.rows or player.c<1 or player.c>board.cols then
    player.ani=create_playerani("fall0",dr,dc)
    dead=true
  end
  if player.hp==0 then
    dead=true
  end
end

function set_stamina(n)
  local m=mid(0,n,player.maxsta)
  spawn_stabarani(m)
  player.sta=m
end

function set_hp(n)
  local m=mid(0,n,player.maxhp)
  if m<player.hp then
    player.invul=60
    player.flash=10
  elseif m>player.hp then
    lifeblink=50
  end
  player.hp=m
end

function spawn_dust(x,y)
  for i=1,5 do
    add(dustparts,create_ani(0,9+flr(rnd(4)),{
      x=x,
      y=y,
      dx=rnd()*0.5-0.25,
      dy=-0.25*rnd(),
      col=6,
      upd=function(self,t)
        self.x+=self.dx
        self.y+=self.dy
        self.col=t>0.5 and 6 or 7
      end,
      drw=function(self)
        pset(self.x,self.y,self.col)
      end
    }))
  end
end

function init_board()
  board={rows=7,cols=7,x=29,y=24,cellsz=10,grid={},ani=nil}
  bstats={freqs={},lastseen={}}
  for i=1,board.rows do
    local row={}
    for j=1,board.cols do
      add(row,0)
    end
    add(board.grid,row)
  end
  update_bstats()
end

function update_board()
  board.ani=update_ani(board.ani) and board.ani or nil
end

function draw_board()
  local b=board.ani or board
  for i=1,#b.grid do
    for j=1,#b.grid[i] do
      local oi=b.grid[i][j]
      if oi>0 then
        local x,y=get_cell_pos(i,j,b)
        draw_obj(objlib[oi],x+1,y+1)
      end
    end
  end
end

function reset_stats()
  for i=1,#objlib do
    bstats.lastseen[i]=bmoves.count
  end
end

function update_bstats()
  local freqs={}
  for i=1,board.rows do
    for j=1,board.cols do
      local obj=board.grid[i][j]
      freqs[obj]=freqs[obj] and freqs[obj]+1 or 1
      bstats.lastseen[obj]=bmoves.count
    end
  end
  bstats.freqs=freqs
end

function get_cell_pos(r,c,b)
  return b.x+b.cellsz*(c-1),b.y+b.cellsz*(r-1)
end

function move_bleft(newvals)
  for i=1,board.rows do
    for j=1,board.cols-1 do
      board.grid[i][j]=board.grid[i][j+1]
    end
  end
  for i=1,board.rows do
    board.grid[i][board.cols]=newvals[i]
  end
end

function move_bright(newvals)
  for i=1,board.rows do
    for j=board.cols,2,-1 do
      board.grid[i][j]=board.grid[i][j-1]
    end
  end
  for i=1,board.rows do
    board.grid[i][1]=newvals[i]
  end
end

function move_bup(newvals)
  for i=1,board.rows-1 do
    for j=1,board.cols do
      board.grid[i][j]=board.grid[i+1][j]
    end
  end
  for i=1,board.cols do
    board.grid[board.rows][i]=newvals[i]
  end
end

function move_bdown(newvals)
  for i=board.rows,2,-1 do
    for j=1,board.cols do
      board.grid[i][j]=board.grid[i-1][j]
    end
  end
  for i=1,board.cols do
    board.grid[1][i]=newvals[i]
  end
end

function new_bmoveani(mage,x,y,dx,dy,cellsz)
  return create_ani(0,mage,{
    grid={},x=x,y=y,dx=dx,dy=dy,cellsz=cellsz,
    upd=function(self,t)
      self.x+=self.dx
      self.y+=self.dy
    end,
  })
end

function set_bleftani(newvals)
  local x,y,cellsz=board.x,board.y,board.cellsz
  board.ani=new_bmoveani(10,x,y,-cellsz/10,0,cellsz)
  for i=1,board.rows do
    local row={}
    for j=1,board.cols do
      add(row,board.grid[i][j])
    end
    add(row,newvals[i])
    add(board.ani.grid,row)
  end
end

function set_brightani(newvals)
  local x,y,cellsz=board.x,board.y,board.cellsz
  board.ani=new_bmoveani(10,x-cellsz,y,cellsz/10,0,cellsz)
  for i=1,board.rows do
    local row={}
    add(row,newvals[i])
    for j=1,board.cols do
      add(row,board.grid[i][j])
    end
    add(board.ani.grid,row)
  end
end

function set_bupani(newvals)
  local x,y,cellsz=board.x,board.y,board.cellsz
  board.ani=new_bmoveani(10,x,y,0,-cellsz/10,cellsz)
  for i=1,board.rows do
    local row={}
    for j=1,board.cols do
      add(row,board.grid[i][j])
    end
    add(board.ani.grid,row)
  end
  add(board.ani.grid,newvals)
end

function set_bdownani(newvals)
  local x,y,cellsz=board.x,board.y,board.cellsz
  board.ani=new_bmoveani(10,x,y-cellsz,0,cellsz/10,cellsz)
  add(board.ani.grid,newvals)
  for i=1,board.rows do
    local row={}
    for j=1,board.cols do
      add(row,board.grid[i][j])
    end
    add(board.ani.grid,row)
  end
end

function move_board(dir)
  if dir==1 then
    local newvals=new_objline(board.rows)
    set_bleftani(newvals)
    move_bleft(newvals)
  elseif dir==2 then
    local newvals=new_objline(board.rows)
    set_brightani(newvals)
    move_bright(newvals)
  elseif dir==3 then
    local newvals=new_objline(board.cols)
    set_bupani(newvals)
    move_bup(newvals)
  elseif dir==4 then
    local newvals=new_objline(board.cols)
    set_bdownani(newvals)
    move_bdown(newvals)
  end
end

function init_scheduler()
  -- objects:
  -- 0: empty cell
  -- 1: rock
  -- 2: tree
  -- 3: stamina ball
  -- 4: spiky tree
  -- 5: heart
  -- 6: hard rock
  -- 7: ligghtning
  -- 8: gem rock
  -- 9: gem
  -- 10: fire ball
  -- 11: super power-up
  chapters={
    {
      title="DO NOT FALL",
      objdist=split"0,0,0,0,0,0,0,0,1,1,1,1,1,2,2,2,2,2,6,6,6,8",
      objextra={
        {obj=3,freq=1,sincelast=1},
        {obj=7,freq=1,sincelast=8},
        {obj=11,freq=1,sincelast=30},
      },
      spd=100,
      acc=1,
      moves=50,
      pal=split"1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,0",
      bgcols=split"12,7,6,1,0",
      goverfade1=split2d[[
        129,130,131,2,133,6,15,8,134,15,134,5,141,14,15,0|
        129,130,131,2,133,6,15,8,5,134,134,5,141,14,134,0|
        129,130,1,2,133,6,134,8,5,5,5,5,141,14,134,0
      ]],
      goverfade2=split2d[[
        129,128,129,130,130,134,5,141,133,133,133,133,130,141,5,0|
        129,128,128,128,128,5,130,130,128,128,128,128,128,130,130,0|
        129,0,0,0,0,130,0,0,0,0,0,0,0,128,128,0|
        0,0,0,0,0,128,0,0,0,0,0,0,0,0,0,0|
        0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
      ]],
    }, {
      title="DO NOT DIE",
      objdist=split"0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,4,4,4,4,4,6,6,6,8",
      objextra={
        {obj=3,freq=1,sincelast=1},
        {obj=5,freq=1,sincelast=3},
        {obj=7,freq=1,sincelast=8},
        {obj=11,freq=1,sincelast=25},
      },
      spd=100,
      acc=1,
      moves=60,
      pal=split"1,2,3,4,133,134,15,8,9,10,11,140,5,14,6,0",
      bgcols=split"12,7,6,1,0",
      goverfade1=split2d[[
        129,130,131,2,133,6,15,8,134,15,134,140,141,14,134,0|
        129,130,131,2,133,6,134,8,5,134,134,1,141,14,134,0|
        129,130,1,2,133,6,134,8,5,5,5,1,141,14,5,0
      ]],
      goverfade2=split2d[[
        129,128,129,130,130,134,5,141,133,133,133,129,130,141,5,0|
        129,128,128,128,128,5,130,130,128,128,128,128,128,130,130,0|
        129,0,0,0,0,130,0,0,0,0,0,0,0,128,128,0|
        0,0,0,0,0,128,0,0,0,0,0,0,0,0,0,0|
        0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
      ]],
    }, {
      title="HELL",
      objdist=split"0,0,0,0,0,0,0,0,1,1,1,2,2,2,4,4,4,6,6,6,8,10,10,10,10",
      objextra={
        {obj=3,freq=1,sincelast=1},
        {obj=5,freq=1,sincelast=3},
        {obj=7,freq=1,sincelast=8},
        {obj=11,freq=1,sincelast=25},
      },
      spd=90,
      acc=1,
      moves=60,
      pal=split"1,2,3,4,133,134,15,8,9,10,11,130,5,14,6,0",
      bgcols=split"0,13,5,12,0",
      bgani="stars",
      goverfade1=split2d[[
        129,130,131,2,133,6,15,8,134,15,134,130,141,14,134,0|
        129,130,131,2,133,6,134,8,5,134,134,130,141,14,134,0|
        129,130,1,2,133,6,134,8,5,5,5,130,141,14,5,0
      ]],
      goverfade2=split2d[[
        129,128,129,130,130,134,5,141,133,133,133,128,130,141,5,0|
        129,128,128,128,128,5,130,130,128,128,128,128,128,130,130,0|
        129,0,0,0,0,130,0,0,0,0,0,0,0,128,128,0|
        0,0,0,0,0,128,0,0,0,0,0,0,0,0,0,0|
        0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
      ]],
    }
  }
  mv2bmvdist=split2d[[
    1,1,1,1,2,3,3,4,4|
    1,2,2,2,2,3,3,4,4|
    1,1,2,2,3,3,3,3,4|
    1,1,2,2,3,4,4,4,4
  ]]
end

function set_chapter(n)
  chapter=mid(1,n,#chapters)
  local ch=chapters[chapter]
  chapter_title=ch.title
  objdist=ch.objdist
  objextra=ch.objextra
  chapter_moves=ch.moves
  bmoves.spd=ch.spd
  bmoves.acc=ch.acc
  bgcols=ch.bgcols
  goverfade1=ch.goverfade1
  goverfade2=ch.goverfade2
  set_colorpal(ch.pal)
  set_bgani(ch.bgani)
  set_gstate("chapter_intro")
end

function new_objline(len)
  local row={}
  for sch in all(objextra) do
    local o=sch.obj
    local freq=bstats.freqs[o] or 0
    local lastseen=bstats.lastseen[o] or 0
    if freq<sch.freq and bmoves.count-lastseen>=sch.sincelast then
      add(row,o)
    end
  end
  for i=#row+1,len do
    add(row,rnd(objdist))
  end
  shuffle(row)
  return row
end

function new_bmove(last)
  if last then
    return rnd(mv2bmvdist[last])
  else
    return rnd({1,2,3,4})
  end
end

function init_bmoves()
  bmoves={next=new_bmove(),count=0,minspd=30,spd=120,acc=1,fr=0}
  bmovearrows={}
end

function update_bmoves()
  bmoves.fr=(bmoves.fr+1)%bmoves.spd
  if bmoves.fr==0 then
    local dir=bmoves.next
    bmoves.next=new_bmove(bmoves.next)
    bmoves.count+=1
    bmoves.spd=max(bmoves.minspd,bmoves.spd-bmoves.acc)
    move_board(dir)
    update_bstats()
    push_player(dir)
    return true
  end
  return false
end

function update_nextbmovehint()
  local spawnr={0.4,0.7,0.95}
  for i=1,#spawnr do
    local fr=flr(spawnr[i]*bmoves.spd)
    if bmoves.fr==fr then
      if bmoves.next==1 then
        spawn_bmovearrowsl(i)
      elseif bmoves.next==2 then
        spawn_bmovearrowsr(i)
      elseif bmoves.next==3 then
        spawn_bmovearrowsu(i)
      elseif bmoves.next==4 then
        spawn_bmovearrowsd(i)
      end
    end
  end
  update_anis(bmovearrows)
end

function draw_nextbmovehint()
  draw_anis(bmovearrows)
end

function new_bmovearrow(si,x,y)
  return create_ani(0,30,{
    spr=si,x=x,y=y,cols={10,9,4},coli=1,
    upd=function(self,t)
      self.coli=min(#self.cols,flr(#self.cols*t)+1)
    end,
    drw=function(self)
      pal(2,self.cols[self.coli])
      spr(self.spr,self.x,self.y)
      pal(colorpali)
    end,
  });
end

function spawn_bmovearrowsl(step)
  local x=board.x+board.cols*board.cellsz+(3-step)*4+1
  for i=1,board.rows do
    local y=board.y+(i-1)*board.cellsz+1
    add(bmovearrows,new_bmovearrow(32,x,y))
  end
end

function spawn_bmovearrowsr(step)
  local x=board.x-(3-step)*4-5
  for i=1,board.rows do
    local y=board.y+(i-1)*board.cellsz+1
    add(bmovearrows,new_bmovearrow(33,x,y))
  end
end

function spawn_bmovearrowsu(step)
  local y=board.y+board.rows*board.cellsz+(3-step)*4+1
  for i=1,board.cols do
    local x=board.x+(i-1)*board.cellsz+1
    add(bmovearrows,new_bmovearrow(34,x,y))
  end
end

function spawn_bmovearrowsd(step)
  local y=board.y-(3-step)*4-6
  for i=1,board.cols do
    local x=board.x+(i-1)*board.cellsz+1
    add(bmovearrows,new_bmovearrow(35,x,y))
  end
end

function reset_bmovearrows()
  bmovearrows={}
end

function init_particles()
  part={}
end

function update_particles()
  update_anis(part)
end

function draw_particles()
  draw_anis(part)
end

function upd_pos(p)
  p.x+=p.dx
  p.y+=p.dy
end

function spawn_breakp(x,y)
  for i=1,5 do
    add(part,create_ani(0,15,{
      x=x,
      y=y,
      dx=rnd()*2-1,
      dy=rnd()*2-1,
      upd=upd_pos,
      drw=function(self)
        pset(self.x,self.y,5)
      end,
    }))
  end
end

function spawn_smokep(x,y)
  for i=1,5 do
    add(part,create_ani(0,20+rnd(20),{
      x=x,
      y=y,
      r=rnd(0.5),
      dx=rnd(0.2)-0.1,
      dy=-rnd(0.2),
      dr=0.1,
      fillp=nil,
      upd=upd_smokep,
      drw=drw_smokep,
    }))
  end
end

function spawn_dustcloud(x,y)
  for i=1,20 do
    local ang=rnd()
    local dx,dy=cos(ang),sin(ang)
    add(part,create_ani(0,20,{
      x=x+4*dx,
      y=y+4*dy,
      r=rnd(0.3),
      dx=0.5*dx,
      dy=0.5*dy,
      dr=0.1,
      fillp=nil,
      upd=upd_smokep,
      drw=drw_smokep,
    }))
  end
end

function upd_smokep(p)
  local f=p.mage-p.age
  p.x+=p.dx+((board and board.ani) and board.ani.dx or 0)
  p.y+=p.dy+((board and board.ani) and board.ani.dy or 0)
  p.r+=p.dr
  if f<5 then
    p.fillp=0b0111111111011111.1
  elseif f<10 then
    p.fillp=0b1010010110100101.1
  end
end

function drw_smokep(p)
  local x0,x1=p.x-p.r,p.x+p.r
  local y0,y1=p.y-p.r,p.y+p.r
  if p.fillp then
    fillp(p.fillp)
  end
  ovalfill(x0,y0,x1,y1,13)
  ovalfill(x0,y0,x1-1,y1-1,6)
  fillp()
end

function spawn_scorepopup(x,y,val,c0,c1)
  add(part,create_ani(0,20,{
    s=tostr(val),
    x=x,
    y=y,
    c0=c0,
    c1=c1,
    upd=function(self)
      self.y-=0.5
    end,
    drw=function(self)
      mprint(self.s,self.x,self.y,self.c0,nil,self.c1)
    end
  }))
end

function spawn_lightning(x,y)
  add(part,create_ani(0,20,{
    x=x,
    y=y,
    r=0,
    upd=function(self,t)
      self.r=flr(5*t)
    end,
    drw=function(self)
      circ(self.x,self.y,self.r,9)
      line(self.x-1,0,self.x-1,self.y,10)
      line(self.x,0,self.x,self.y,9)
      line(self.x+1,0,self.x+1,self.y,10)
    end,
  }))
end

function spawn_fallp(x,y,c)
  add(part,create_ani(flr(rnd(12)),5+flr(rnd(7)),{
    x=x,
    y=y,
    c=c,
    dx=0,
    dy=0.6,
    upd=upd_pos,
    drw=function(self)
      pset(self.x,self.y,self.c)
    end,
  }))
end

function init_hud()
  scoreani=nil
  stabarani=nil
  powerupblink=0
  lifeblink=0
end

function update_hud()
  scoreani=update_ani(scoreani) and scoreani or nil
  stabarani=update_ani(stabarani) and stabarani or nil
  powerupblink=max(0,powerupblink-1)
  lifeblink=max(0,lifeblink-1)
end

function draw_hud(opts)
  local opts=opts or {}
  draw_stabar()
  draw_powerups()
  draw_hp()
  if opts.showtitle then
    local x=71-#chapter_title*2
    mprint(chapter_title,x,2,9,poutline(2))
  end
  if opts.showscore then
    print("MOVES",3,110,6)
    numprint(chapter_moves,3,117)
    print("SCORE",105,110,6)
    numrprint(scoreani and scoreani.score or score,125,117)
  end
end

function draw_stabar()
  local anista=(stabarani and stabarani.sta) or player.sta
  local stax0=3+35*min(player.sta,anista)/player.maxsta
  local stax1=3+35*max(player.sta,anista)/player.maxsta
  rectfill(3,3,38,6,13)
  rectfill(3,3,stax1,6,10)
  rectfill(3,3,stax0,6,14)
  rect(3,3,38,6,player.super>0 and 10 or 2)
end

function draw_powerups()
  local y=9
  if player.super>0 then
    local x1=3+35*(player.super/player.maxsuper)
    line(3,y,38,y,2)
    line(3,y,x1,y,10)
    y+=3
  end
  for i=1,player.powerups do
    if i<player.powerups or powerupblink==0 or powerupblink\6%2==0 then
      spr(53,2+(i-1)*7,y)
    end
  end
end

function draw_hp()
  for i=1,player.maxhp do
    local x=126-i*8
    if i>player.hp then
      spr(48,x,3)
    elseif i<player.hp or lifeblink==0 or lifeblink\6%2==0 then
      spr(49,x,3)
    end
  end
end

function increase_score(n)
  scoreani=create_ani(0,60,{
    score0=score,
    score=score,
    upd=function(self,t)
      self.score=flr(lerp(self.score0,score,easeoutquad(t)))
    end,
  })
  score+=n
end

function spawn_stabarani(n)
  stabarani=create_ani(0,30,{
    sta0=player.sta,
    sta=n,
    upd=function(self,t)
      self.sta=lerp(self.sta0,n,easeoutquad(t))
    end
  })
end

function numprint(n,x,y)
  local chars=split(tostr(n),1)
  for i=1,#chars do
    local si=144+tonum(chars[i])
    spr(si,x+(i-1)*8,y)
  end
end

function numrprint(n,x,y)
  local chars=split(tostr(n),1)
  for i=#chars,1,-1 do
    local si=144+tonum(chars[i])
    spr(si,x-(#chars-i+1)*8,y)
  end
end

function create_ani(wait,mage,data)
  local tb={}
  for k,v in pairs(data) do
    tb[k]=v
  end
  tb.wait=wait
  tb.mage=mage
  tb.age=0
  return tb
end

function update_ani(a)
  if a then
    if a.wait>0 then
      a.wait-=1
    else
      a.age+=1
      if a.age>a.mage then
        return false
      else
        a:upd(a.age/a.mage)
      end
    end
    return true
  else
    return false
  end
end

function update_anis(anis)
  for ani in all(anis) do
    if not update_ani(ani) then
      del(anis,ani)
    end
  end
end

function draw_anis(anis)
  for ani in all(anis) do
    if ani.drw then
      ani:drw()
    end
  end
end

function init_bg()
  clouds=split2d[[
    15,38,20,1,10,19,0.03|
    45,41,20,1,40,49,0.03|
    75,42,16,1,70,79,0.03|
    95,40,8,1,90,99,0.03|
    115,38,18,1,110,119,0.03|
    12,58,25,2,10,19,-0.03|
    45,57,20,2,43,52,-0.03|
    75,56,22,2,73,82,-0.03|
    110,61,28,2,108,117,-0.03
  ]]
  bgcols=dfltbgcols
  bgstars={}
end

function update_bg()
  update_bgstars()
  for i=1,#clouds do
    local x,y,r,ci,x0,x1,dx=unpack(clouds[i])
    x+=dx
    if x>=x1 or x<=x0 then
      dx=-dx
    end
    clouds[i]={x,y,r,ci,x0,x1,dx}
  end
end

function draw_bg(opts)
  local opts=opts or {}
  local sky,cld1,cld2,mnt1,mnt2=unpack(bgcols)
  cls(sky)
  draw_anis(bgstars)
  for cl in all(clouds) do
    local x,y,r,ci=unpack(cl)
    circfill(x,y,r,ci==1 and cld1 or cld2)
  end
  pal(1,mnt1)
  pal(14,mnt2)
  map(16,0,0,opts.mounty or 40)
  pal(colorpali)
  map(0,0,29,opts.towery or 24)
end

function set_bgani(name)
  if name=="stars" then
    spawn_bgstars()
  else
    bgstars={}
  end
end

function spawn_bgstars()
  for i=1,40 do
    local c0=rnd({1,5,13})
    add(bgstars,create_ani(100+flr(rnd(200)),300+flr(rnd(200)),{
      x=rnd(128),
      y=rnd(32),
      c0=c0,
      c=c0,
      upd=function(self)
        if self.age==1 then
          self.c=rnd({6,7,15})
        elseif self.age>30 then
          self.c=self.c0
        end
      end,
      drw=function(self)
        pset(self.x,self.y,self.c)
      end
    }))
  end
end

function update_bgstars()
  for a in all(bgstars) do
    if not update_ani(a) then
      a.age=0
    end
  end
end

function init_highscores()
  hscorechars="abcdefghijklmnopqrstuvwxyz-"
  hscorecharsnav=calculate_charsnav(hscorechars)
  hscoretbtmpl=split2d"go-,10000|ont,8000|a-o,5000|t-w,3000|-ae,2000|--r,1000"
  if dget(0)==0 then
    reset_scores()
    dset(0,pack_initials("aaa"))
  end
end

function draw_highscores(c0,c1,c2,hpos)
  mprint("high scores",xcenter(),40,c0,c1)
  for i=1,6 do
    local initials=unpack_initials(dget(i*2))
    local score=dget(i*2+1)
    local y=50+(i-1)*7
    local c2=hpos==i and c2 or nil
    mprint(tostr(i),35,y,c0,c1,c2)
    mprint(initials,43,y,c0,c1,c2)
    mprint(tostr(score),xright(90),y,c0,c1,c2)
  end
end

function reset_scores()
  for i=1,#hscoretbtmpl do
    local initials,score=unpack(hscoretbtmpl[i])
    dset(i*2,pack_initials(initials))
    dset(i*2+1,score)
  end
end

function init_inputinitials()
  initials=split(unpack_initials(dget(0)),1,false)
  initialsidx=1
end

function update_inputinitials()
  if btnp(5) then
    if initialsidx==3 then
      return initials[1]..initials[2]..initials[3]
    else
      initialsidx+=1
    end
  end
  if btnp(4) and initialsidx>1 then
    initialsidx-=1
  end
  if btnp(2) then
    initials[initialsidx]=hscorecharsnav[initials[initialsidx]].prev
  end
  if btnp(3) then
    initials[initialsidx]=hscorecharsnav[initials[initialsidx]].next
  end
  return nil
end

function draw_inputinitials(score,c0,c1)
  mprint("score: "..score,xcenter(),50,c0,c1)
  for i=1,3 do
    local c=initialsidx<i and "_" or initials[i]
    mprint("\^w\^t"..c,50+(i-1)*10,60,c0,c1)
  end
end

function get_highscorepos(score)
  for i=1,6 do
    if score>dget(i*2+1) then
      return i
    end
  end
  return 0
end

function add_highscore(initials,score,pos)
  local prev1,prev2=dget(pos*2),dget(pos*2+1)
  dset(pos*2,pack_initials(initials))
  dset(pos*2+1,score)
  for i=pos+1,6 do
    local tmp1,tmp2=dget(i*2),dget(i*2+1)
    dset(i*2,prev1)
    dset(i*2+1,prev2)
    prev1,prev2=tmp1,tmp2
  end
  dset(0,pack_initials(initials))
end

function pack_initials(txt)
  local c1,c2,c3=ord(txt,1,3)
  return (c1<<8)|c2|(c3>>8)
end

function unpack_initials(n)
  local c1=(n>>8)&0xff
  local c2=n&0xff
  local c3=(n<<8)&0xff
  return chr(c1,c2,c3)
end

function calculate_charsnav(str)
  local charsnav={}
  for i=1,#str do
    local c=str[i]
    local p=i==1 and #str or i-1
    local n=i==#str and 1 or i+1
    charsnav[c]={prev=str[p],next=str[n]}
  end
  return charsnav
end

function init_title_fadein()
  titlefade=split2d[[
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0|
    129,128,128,128,128,128,130,128,128,128,128,128,128,128,130,0|
    129,128,129,129,130,141,5,130,141,5,141,141,130,141,5,0|
    129,130,131,132,133,134,15,141,5,134,134,5,141,5,134,0|
    129,130,131,132,133,134,15,141,134,15,134,5,141,134,15,0|
    1,130,3,4,5,6,7,8,9,10,11,12,13,134,15,0
  ]]
  fadeani=create_fadeani(0,20,titlefade)
  bgcols=dfltbgcols
  set_bgani(nil)
  init_idlegoat()
  menuitem(1,"reset scores",reset_scores)
  music(16)
end

function upd_title_fadein()
  if not update_ani(fadeani) then
    set_gstate("title_main")
  end
  update_idlegoat()
  update_bg()
end

function drw_title_fadein()
  draw_bg({mounty=50,towery=128})
  draw_idlegoat()
  draw_title()
  draw_subtitle()
end

function init_title_main()
  blink=0
  swing=0
end

function upd_title_main()
  if btnp(5) then
    set_gstate("title_trans")
  end
  if btnp(1) then
    set_gstate("title_hscores")
  end
  update_idlegoat()
  update_bg()
  blink=(blink+1)%50
  swing=(swing+1)%60
end

function drw_title_main()
  draw_bg({mounty=50,towery=128})
  draw_idlegoat()
  draw_title()
  draw_subtitle()
  if blink<25 then
    mprint("press ❎ to start",xcenter(),90,14,2)
  end
  mprint("scores",xright(112),3,15,2)
  mprint("➡️",117+round(2*sin(swing/60)),3,15,2)
  print("BY vICENTE rOMERO",2,121,1)
  mprint(version,xright(125),121,1)
end

function init_title_hscores()
  slideage=40
  slidefr=0
  camx=0
  trstate=0
end

function upd_title_hscores()
  if trstate==0 then
    slidefr+=1
    if slidefr==slideage then
      trstate=1
    end
  elseif trstate==1 then
    if btnp(0) then
      trstate=2
    end
  elseif trstate==2 then
    slidefr-=1
    if slidefr==0 then
      camera()
      set_gstate("title_main")
    end
  end
  camx=128*slidefr/slideage
  update_idlegoat()
  update_bg()
  swing=(swing+1)%60
end

function drw_title_hscores()
  camera()
  draw_bg({mounty=50,towery=128})
  camera(camx,0)
  draw_idlegoat()
  draw_title()
  draw_subtitle()
  camera(camx-128,0)
  draw_highscores(15,2)
  if trstate==1 then
    mprint("⬅️",4+round(2*sin(swing/60)),3,15,2)
    mprint("back",15,3,15,2)
  end
end

function init_title_trans()
  titleani=create_ani(0,70,{
    h=12,
    upd=function(self,t)
      if self.age%4==0 and self.h>0 then
        self.h-=1
        for i=0,50 do
          local x=38+i
          local y=48+self.h
          spawn_fallp(x,y,pget(x,y))
        end
      end
    end
  })
  scroll1ani=create_ani(70,20,{
    y0=128,
    y1=24,
    y=128,
    upd=function(self,t)
      self.y=lerp(self.y0,self.y1,t)
    end,
  })
  scroll2ani=create_ani(70,20,{
    y0=50,
    y1=40,
    y=50,
    upd=function(self,t)
      self.y=lerp(self.y0,self.y1,t)
    end,
  })
  fallani=create_ani(90,80,{
    y0=40,
    y1=55,
    y=40,
    si=16,
    upd=function(self)
      if self.age<=10 then
        self.y=lerp(self.y0,self.y1,self.age/10)
      elseif self.age<=50 then
        if self.age==11 then
          spawn_dustcloud(44,59)
          sfx(0)
        end
        self.y=self.y1
        self.si=17
      else
        self.si=16
      end
    end,
  })
  music(-1,2000)
end

function upd_title_trans()
  titleani=update_ani(titleani) and titleani or nil
  scroll1ani=update_ani(scroll1ani) and scroll1ani or nil
  scroll2ani=update_ani(scroll2ani) and scroll2ani or nil
  fallani=update_ani(fallani) and fallani or nil
  if not scroll1ani and not scroll2ani and not fallani then
    start_game()
  end
  update_bg()
  update_particles()
end

function drw_title_trans()
  draw_bg({
    towery=scroll1ani and scroll1ani.y,
    mounty=scroll2ani and scroll2ani.y,
  })
  spr(fallani.si,40,fallani.y)
  if titleani then
    draw_title(titleani.h)
  end
  draw_particles()
end

function init_idlegoat()
  eyeblink=10
  eyeblinkfreq=200
end

function update_idlegoat()
  eyeblink=(eyeblink+1)%eyeblinkfreq
end

function draw_idlegoat()
  if eyeblink<3 then
    pal(4,7)
  end
  spr(16,40,40)
  pal(colorpali)
end

function draw_title(sh)
  local sh=sh or 12
  pal(alldarkredcpal)
  sspr(64,96,51,sh,39,49)
  pal(colorpali)
  sspr(64,96,51,sh,38,48)
end

function draw_subtitle()
  mprint("(gOAT oN a tOWER)",xcenter(),65,4)
end

function init_chapter_intro()
  chintroani=create_ani(0,160,{
    y0=64,
    y1=64,
    chtext=chapter==#chapters and "final chapter" or "chapter "..chapter,
    showtext=false,
    upd=function(self,t)
      if t<=0.25 then
        local tt=t/0.25
        local dy=15*easeoutquad(tt)
        self.y0=64-dy
        self.y1=64+dy
      else
        self.showtext=true
      end
    end,
    drw=function(self)
      rectfill(0,self.y0,127,self.y1,2)
      line(0,self.y0,127,self.y0,0)
      line(0,self.y1,127,self.y1,0)
      if self.showtext then
        mprint(self.chtext,xcenter(),57,4)
        mprint(chapter_title,xcenter(),66,9)
      end
    end
  })
  menuitem(1)
  music(0)
end

function upd_chapter_intro()
  if update_ani(chintroani) then
    update_player()
    update_board()
    update_hud()
    update_bg()
    update_lightning()
    update_particles()
  else
    set_gstate("chapter")
  end
end

function drw_chapter_intro()
  draw_bg()
  draw_board()
  draw_player()
  draw_particles()
  draw_hud({showscore=true})
  chintroani:drw()
end

function init_chapter()
  reset_stats()
  reset_bmovearrows()
  set_stamina(player.maxsta)
  reset_stastreak()
end

function upd_chapter()
  if chapter_moves==0 then
    if chapter==#chapters then
      set_gstate("gwon_fadein")
    else
      set_chapter(chapter+1)
    end
  else
    if btnp(4) and player.powerups>0 and player.super==0 then
      player.powerups-=1
      player.super=player.maxsuper
    end
    move_player()
    if update_bmoves() then
      chapter_moves-=1
      update_stastreak()
    end
    if dead then
      set_gstate("gover_fadein")
    else
      update_player()
      update_board()
      update_nextbmovehint()
      update_hud()
      update_bg()
      update_lightning()
      update_particles()
    end
  end
end

function drw_chapter()
  draw_bg()
  draw_nextbmovehint()
  draw_board()
  draw_player()
  draw_particles()
  draw_hud({showtitle=true,showscore=true})
end

function reset_stastreak()
  stastreak={sta=player.sta,moves=0}
end

function update_stastreak()
  if stastreak.sta==player.sta then
    stastreak.moves+=1
  else
    stastreak.moves=0
    stastreak.sta=player.sta
  end
  if stastreak.moves == 3 then
    set_stamina(player.sta+1)
    reset_stastreak()
  end
end

function init_gover_fadein()
  goverchars=split2d[[
    160,-34,26,23,30,30|
    161,-25,35,23,30,30|
    162,-16,44,23,30,30|
    163,-7,53,23,30,30|
    164,128,69,23,30,30|
    165,137,78,23,30,30|
    163,146,87,23,30,30|
    166,155,96,23,30,30
  ]]
  fadeani=create_fadeani(0,50,goverfade1)
  govercharanis={}
  for ch in all(goverchars) do
    local si,x0,x1,y,wait,age=unpack(ch)
    add(govercharanis,create_ani(wait,age,{
      x0=x0,
      x1=x1,
      x=x0,
      y=y,
      si=si,
      upd=function(self,t)
        self.x=lerp(self.x0,self.x1,easeoutquad(t))
      end,
      drw=function(self)
        draw_sproutline(self.si,self.x,self.y)
        spr(self.si,self.x,self.y)
      end
    }))
  end
  scorepos=get_highscorepos(score)
  music(-1,3000)
  sfx(9)
end

function upd_gover_fadein()
  update_goverbg()
  fadeani=update_ani(fadeani) and fadeani or nil
  update_anis(govercharanis)
  if not fadeani and #govercharanis==0 then
    set_gstate(scorepos>0 and "gover_input" or "gover_hscores")
  end
end

function drw_gover_fadein()
  draw_goverbg()
  draw_anis(govercharanis)
end

function init_gover_input()
  init_inputinitials()
end

function upd_gover_input()
  local initials=update_inputinitials()
  if initials then
    add_highscore(initials,score,scorepos)
    set_gstate("gover_hscores")
  end
  update_goverbg()
end

function drw_gover_input()
  draw_goverbg()
  draw_govertitle()
  draw_inputinitials(score,6,1)
end

function init_gover_hscores()
  blink=0
end

function upd_gover_hscores()
  if btnp(5) then
    set_gstate("gover_fadeout")
  end
  update_goverbg()
  blink=(blink+1)%50
end

function drw_gover_hscores()
  draw_goverbg()
  draw_govertitle()
  draw_highscores(6,1,14,scorepos)
  if blink<25 then
    mprint("press ❎",xcenter(),100,6,1)
  end
end

function init_gover_fadeout()
  fadeani=create_fadeani(0,20,goverfade2)
end

function upd_gover_fadeout()
  if not update_ani(fadeani) then
    set_gstate("title_fadein")
  end
end

function drw_gover_fadeout()
end

function update_goverbg()
  update_player()
  update_board()
  update_hud()
  update_bg()
  update_lightning()
  update_particles()
end

function draw_goverbg()
  colorpali[4]=3
  colorpali[6]=9
  colorpali[8]=13
  colorpali[14]=9
  pal(colorpali)
  draw_bg()
  draw_board()
  draw_player()
  draw_particles()
  draw_hud()
  colorpali[4]=4
  colorpali[6]=6
  colorpali[8]=8
  colorpali[14]=14
  pal(colorpali)
end

function draw_govertitle()
  for ch in all(goverchars) do
    local si,_,x,y=unpack(ch)
    draw_sproutline(si,x,y)
    spr(si,x,y)
  end
end

function draw_sproutline(si,x,y)
  pal(alldarkbluecpal)
  for i=-1,1 do
    for j=-1,1 do
      spr(si,x+i,y+j)
    end
  end
  pal(colorpali)
end

function init_gwon_fadein()
  gwonfade1=split2d[[
    129,130,3,131,133,134,15,141,134,10,11,130,141,134,134,0|
    129,130,3,131,133,5,134,141,5,10,11,130,141,5,134,0|
    129,130,3,131,133,5,134,141,5,10,11,130,141,5,5,0
  ]]
  gwonfade2=split2d[[
    129,128,131,129,130,133,5,130,133,134,134,128,130,133,5,0|
    129,128,129,128,128,128,130,128,128,5,5,128,128,128,130,0|
    129,0,128,0,0,0,0,0,0,130,130,0,0,0,0,0|
    0,0,0,0,0,0,0,0,0,128,128,0,0,0,0,0|
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
  ]]
  gwonchars=split2d[[
    176,38,23|
    177,46,23|
    178,54,23|
    179,70,23|
    180,78,23|
    181,85,23
  ]]
  gwonanis={}
  fadeani=create_fadeani(30,50,gwonfade1)
  add(gwonanis,fadeani)
  for ch in all(gwonchars) do
    local si,x,y=unpack(ch)
    add(gwonanis,create_ani(60,30,{
      x=x,
      y0=-10,
      y1=y,
      y=-10,
      si=si,
      upd=function(self,t)
        self.y=lerp(self.y0,self.y1,easeoutquad(t))
      end,
      drw=function(self)
        draw_sproutline(self.si,self.x,self.y)
        spr(self.si,self.x,self.y)
      end
    }))
  end
  for i=1,board.rows do
    for j=1,board.cols do
      if board.grid[i][j]>0 then
        local x,y=get_cell_pos(i,j,board)
        add(gwonanis,create_ani(flr(rnd(15)),1,{
          x=x+4,
          y=y+4,
          r=i,
          c=j,
          upd=function(self)
            spawn_breakp(self.x,self.y)
            board.grid[self.r][self.c]=0
            sfx(8)
          end
        }))
      end
    end
  end
  gwontitlefr=0
  scorepos=get_highscorepos(score)
  music(-1,3000)
  sfx(10)
end

function upd_gwon_fadein()
  update_gwonbg()
  update_anis(gwonanis)
  if #gwonanis==0 then
    set_gstate(scorepos>0 and "gwon_input" or "gwon_hscores")
  end
end

function drw_gwon_fadein()
  draw_gwonbg(fadeani.wait==0)
  draw_anis(gwonanis)
end

function init_gwon_input()
  init_inputinitials()
end

function upd_gwon_input()
  local initials=update_inputinitials()
  if initials then
    add_highscore(initials,score,scorepos)
    set_gstate("gwon_hscores")
  end
  update_gwonbg()
  gwontitlefr=(gwontitlefr+1)%100
end

function drw_gwon_input()
  draw_gwonbg(true)
  draw_gwontitle(gwontitlefr)
  draw_inputinitials(score,10,1)
end

function init_gwon_hscores()
  blink=0
end

function upd_gwon_hscores()
  if btnp(5) then
    set_gstate("gwon_fadeout")
  end
  update_gwonbg()
  gwontitlefr=(gwontitlefr+1)%100
  blink=(blink+1)%50
end

function drw_gwon_hscores()
  draw_gwonbg(true)
  draw_gwontitle(gwontitlefr)
  draw_highscores(10,1,11,scorepos)
  if blink<25 then
    mprint("press ❎",xcenter(),100,10,1)
  end
end

function init_gwon_fadeout()
  fadeani=create_fadeani(0,20,gwonfade2)
end

function upd_gwon_fadeout()
  if not update_ani(fadeani) then
    set_gstate("title_fadein")
  end
end

function drw_gwon_fadeout()
end

function update_gwonbg()
  update_player()
  update_board()
  update_hud()
  update_bg()
  update_lightning()
  update_particles()
end

function draw_gwonbg(changecols)
  if changecols then
    colorpali[3]=1
    colorpali[4]=1
    colorpali[10]=7
    colorpali[11]=7
    pal(colorpali)
  end
  draw_bg()
  draw_board()
  draw_player()
  draw_particles()
  draw_hud()
  if changecols then
    colorpali[3]=3
    colorpali[4]=4
    colorpali[10]=10
    colorpali[11]=11
    pal(colorpali)
  end
end

function draw_gwontitle(fr)
  for i=1,#gwonchars do
    local ch=gwonchars[i]
    local si,x,y=unpack(ch)
    local t=mid(0,fr-(i-1)*5,30)/30
    local xx=x-2*cos(t)
    local yy=y+2*sin(t)
    draw_sproutline(si,xx,yy)
    spr(si,xx,yy)
  end
end

__gfx__
00000000001110000001100000000000000002080000000000111000001111100011100000001000001110000001110000100000000111000000000000000000
0000000001677100001331000001100008020dd000110110015dd10001d9fa1001ad710000017100018881000018881001811100001888100001100000000000
00000000166667100133b310001e710001dd00d001881f8115555d10019fa1001ad66a10001aa710189a981001898181181188100189a981001ee10000000000
00000000166666610133331001eee710001001dd0188888115555551019fa1001d66d6710019aa1018a99981189981101888998101899a8101eaae1000000000
0000000016666661133b333101eeee10001d1d020018881015555551001a1000166dad6100149a101899888118a9981018999a810118998101eaae1000000000
000000001556666115333b31001ee1000201dd000001810011155551001a100015daad610001410001881181189a98100189a98118189810001ee10000000000
000000000155551001555510000110000001d0000000100001111110000100000155551000001000001118100188810000188810018881000001100000000000
00000000001111000011110000000000000110000000000000111100000000000011110000000000000001000011100000011100001110000000000000000000
00001010000000000000101000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00001010000010100000101000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
01111110000010100111111000001010000001010000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
177d474101111110177d474101111110001111110000101000000000000000000000000000000000000000000000000000000000000000000000000000000000
177d7760177d4741177d7760177d11110177d1110111111000000000000000000000000000000000000000000000000000000000000000000000000000000000
d777d710177d7760d777d710177d47400177d4741777111100000000000000000000000000000000000000000000000000000000000000000000000000000000
50501d005050d71050501d00d777d7100d777d71d777676000000000000000000000000000000000000000000000000000000000000000000000000000000000
1010100010101d000101010010101d00101010d017171d0000000000000000000000000000000000000000000000000000000000000000000000000000000000
002200002200000000220000220022000000000000000000000000000000000000000e0e00000000000000000000000000000000000000000000000000000000
02220000222000000222200022222200000000000000000000000000000000000000eeeee0000000e0e000000000000000000000000000000000000000000000
222000000222000022222200022220000000000000000000000000000000000000eeeeeee000000eeeee0000000e0e000000000e0e0000000000000000000000
22200000022200002200220000220000000000000000000000000000000000000eeeeeeee0000eeeeeee0000eeeeeee00000eeeeeee000000000000000000000
0222000022200000000000000000000000000000000000000000000000000000eeeeeeeeee00eeeeeeee000eeeeeeee0000eeeeeeee000000000000000000000
0022000022000000000000000000000000000000000000000000000000000000eeeeeeeee00eeeeeeeeee0eeeeeeeeee00eeeeeeeee000000000000000000000
0000000000000000000000000000000000000000000000000000000000000000eeeeeeeee00eeeeeeeee00eeeeeeeee000eeeeeeeee000000000000000000000
0000000000000000000000000000000000000000000000000000000000000000eeeeeeee000eeeeeeeee00eeeeeeeee000eeeeeeeee000000000000000000000
0220220002202200000000000000000000000000000000000000000000000000eeeeeee0000eeeeeeee000eeeeeeee000eeeeeeeee0000000000000000000000
2dd2dd202882f8200000000000000000000000000002200000000000000000000000000000000000000000000000000000000000000000000000000000000000
2ddddd2028888820000d00000000000000000000002ee20000000000000000000000000000000000000000000000000000000000000000000000000000000000
02ddd2000288820000ddd000000d00000000000002eaae2000000000000000000000000000000000000000000000000000000000000000000000000000000000
002d20000028200000ddd00000ddd0000000000002eaae2000000000000000000000000000000000000000000000000000000000000000000000000000000000
000200000002000000ddd00000ddd00000000000002ee20000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000000000000000d0000000d0000000d00000002200000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000000000000000d0000000d0000000d00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0fffffffffff0000ffffffffffffff00ffffffffffffffffffffffffffffffffffffff00ffffffffffffffffffffffff00000000000000000000000000000000
fffffffffffff000ffffffffffffff00ffffffffff3f3fffffffffffffffffffffffff00ffffffffffffffffffffffff00000000000000000000000000000000
ffffffffffffff00ffffffffffffff00fffffffffff3fffffffff3ffffffffffffffff00ffffffffffffffffffffffff00000000000000000000000000000000
ffffffffffffff00ffffffffffffff00fffffffffffffffffffff3f3ffffffffffffff00ffffffffffffffffffffffff00000000000000000000000000000000
ffffffffffffff00ffffffffffffff00f3ff3fffffffffffffffff3fdffffffff3ffff00ffffffffff3fffffff3f3fff00000000000000000000000000000000
ffffffffffffff00ffffffffffffff00f3f3ffffffffffffffffffffddfffffff3f3fd00ffffffffff33f3fffff3ffff00000000000000000000000000000000
ffffffffffffff00ffffffffffffff00ffffffffffffffffffffffffdddddddddddddd00dddddddddddddddddddddddd00000000000000000000000000000000
ffffffffffffff00ffffffffffffff00ffffffffffffffffffffffffdddddddddddddd00dddddddddddddddddddddddd00000000000000000000000000000000
dddd11111111dddddddd11111111dddddddd11111111dddddddd11111111ddddddddd10000000000000000000000000000000000000000000000000000000000
11111111111111111111111111111111111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000
1111155d15511111111115555d111111111115555551111111111155555111111111110000000000000000000000000000000000000000000000000000000000
5555555d15555555d15555555d15555555d15555555d15555555d15555555d155555550000000000000000000000000000000000000000000000000000000000
5555555d15555555d15555555d15555555d15555555d15555555d15555555d155555550000000000000000000000000000000000000000000000000000000000
5555555d15555555d15555555d15555555d15555555d15555555d15555555d155555550000000000000000000000000000000000000000000000000000000000
11111111111111111111111111111111111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000
dddd1dddddddd1dddddddd1dddddddd1dddddddd1dddddddd1dddddddd1dddddddd1dd0000000000000000000000000000000000000000000000000000000000
555d15555555d155555ddd15555555d15555555d15555555d1dd55555d15555555d1550000000000000000000000000000000000000000000000000000000000
555d15555555d15555d11d15555555d15555555d15555555dd11d5555d15555555d1550000000000000000000000000000000000000000000000000000000000
555d15555555d1555d1111d5555555d15555555d15555555d1111d555d15555555d1550000000000000000000000000000000000000000000000000000000000
11111111111111111d1111d1111111111111111111111111d1111d11111111111111110000000000000000000000000000000000000000000000000000000000
dddddddd1ddddddddd1111dddd1dddddddd1dddddddd1dddd1111ddddddddd1ddddddd0000000000000000000000000000000000000000000000000000000000
5555555d15555555dd1111d55d15555555d15555555d1555d1111d5555555d155555550000000000000000000000000000000000000000000000000000000000
5555555d15555555dd1111d55d15555555d15555555d1555d1111d5555555d155555550000000000000000000000000000000000000000000000000000000000
5555555d15555555dd1111d55d15555555d15555555d1555d1111d5555555d155555550000000000000000000000000000000000000000000000000000000000
11111111111111111d1111d1111111111111111111111111d1111d11111111111111110000000000000000000000000000000000000000000000000000000000
dddd1dddddddd1dddd1111ddddddddd1dddddddd1dddddddd1111ddddd1dddddddd1dd0000000000000000000000000000000000000000000000000000000000
555d15555555d1555d1111d5555555d15555555d15555555d1111d555d15555555d1550000000000000000000000000000000000000000000000000000000000
555d15555555d1555d1111d5555555d15555555d15555555d1111d555d15555555d1550000000000000000000000000000000000000000000000000000000000
555d15555555d1555d1111d5555555d15555555d15555555d1111d555d15555555d1550000000000000000000000000000000000000000000000000000000000
11111111111111111d1111d1111111111111111111111111d1111d11111111111111110000000000000000000000000000000000000000000000000000000000
dddddddd1ddddddddd1111dddd1dddddddd1dddddddd1dddd1111ddddddddd1ddddddd0000000000000000000000000000000000000000000000000000000000
5555555d15555555ddddddd55d15555555d15555555d1555dddddd5555555d155555550000000000000000000000000000000000000000000000000000000000
5555555d15555555d15555555d15555555d15555555d15555555d15555555d155555550000000000000000000000000000000000000000000000000000000000
5555555d15555555d15555555d15555555d15555555d15555555d15555555d155555550000000000000000000000000000000000000000000000000000000000
11111111111111111111111111111111111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000
dddd1dddddddd1dddddddd1dddddddd1dddddddd1dddddddd1dddddddd1dddddddd1dd0000000000000000000000000000000000000000000000000000000000
555d15555555d15555555d15555555d15555555d15555555d15555555d15555555d1550000000000000000000000000000000000000000000000000000000000
555d15555555d15555555d15555555d15555555d15555555d15555555d15555555d1550000000000000000000000000000000000000000000000000000000000
555d15555555d15555555d15555555d15555555d15555555d15555555d15555555d1550000000000000000000000000000000000000000000000000000000000
11111111111111111111111111111111111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000
0aaaaa0000aaa000aaaaaa00aaaaaa00000aaa00aaaaaaa00aaaaaa0aaaaaaa00aaaaa000aaaaa00000000000000000000000000000000000000000000000000
aaaaaaa00aaaa000aaaaaaa0aaaaaaa000aaaa00aaaaaaa0aaaaaaa0aaaaaaa0aaaaaaa0aaaaaaa0000000000000000000000000000000000000000000000000
aaa0aaa0aaaaa0000000aaa00000aaa000aaaa00aaa00000aaa0000000000aa0aaa0aaa0aaa0aaa0000000000000000000000000000000000000000000000000
aaa0aaa000aaa0000aaaaaa000aaaaa00aa0aa00aaaaa000aaaaaa000000aaa0aaaaaaa0aaaaaaa0000000000000000000000000000000000000000000000000
aaa0aaa000aaa000aaaaaa0000aaaaa0aaa0aaa000aaaa00aaaaaaa0000aaa00aaaaaaa00aaaaaa0000000000000000000000000000000000000000000000000
99909990009990009990000000009990999999900009999099909990009990009990999000009990000000000000000000000000000000000000000000000000
99999990009990009999999099999990999999909999999099999990009900009999999099999990000000000000000000000000000000000000000000000000
04444400444444404444444044444400000444004444440004444400004400000444440044444400000000000000000000000000000000000000000000000000
06666660006660006600066006666660066666006600066066666600000000000000000000000000000000000000000000000000000000000000000000000000
66666660066666006660666066666660666666606600066066666660000000000000000000000000000000000000000000000000000000000000000000000000
66000000066066006666666066600000660006606600066066000660000000000000000000000000000000000000000000000000000000000000000000000000
ee000000ee000ee0ee0e0ee0eeeee000ee000ee0ee000ee0ee000ee0000000000000000000000000000000000000000000000000000000000000000000000000
88000880880008808800088088888000880008808880888088888800000000000000000000000000000000000000000000000000000000000000000000000000
88000880888888808800088088800000880008808888888088888800000000000000000000000000000000000000000000000000000000000000000000000000
88888880880008808800088088888880888888800888880088008880000000000000000000000000000000000000000000000000000000000000000000000000
04444400440004404400044004444440044444000044400044000440000000000000000000000000000000000000000000000000000000000000000000000000
aa000aa00aaaaa00aa000aa0aa000aa0aaaaaa00aa000aa000000000000000000000000000000000000000000000000000000000000000000000000000000000
aa000aa0aaaaaaa0aa000aa0aa000aa0aaaaaa00aaa00aa000000000000000000000000000000000000000000000000000000000000000000000000000000000
aaa0aaa0aa000aa0aa000aa0aa000aa000aa0000aaaa0aa000000000000000000000000000000000000000000000000000000000000000000000000000000000
0bbbbb00bb000bb0bb000bb0bb0b0bb000bb0000bbbbbbb000000000000000000000000000000000000000000000000000000000000000000000000000000000
00333000330003303300033033030330003300003333333000000000000000000000000000000000000000000000000000000000000000000000000000000000
00333000330003303300033033333330003300003303333000000000000000000000000000000000000000000000000000000000000000000000000000000000
00333000333333303333333033333330333333003300333000000000000000000000000000000000000000000000000000000000000000000000000000000000
00444000044444000444440004444400444444004400044000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000000000000000000000000000000000000eee00000000000000000000003333b3bb0000033333bbb0000033333b000003333333bb3bb0000000000000
0000000000000000000000000000000000000000e111ee0000000000000000000034343443000003343444b000003434430000044343444434b0000000000000
000e00000000000000000000000000000000000e111111e0000000000000000033444434440003344440044000333400443b0004444444443440000000000000
00e1e0000000000000000e00000000000000000e1111111e00000000000000004444444444000444444004400044340044440004444444444440000000000000
0e111e00000000000000eee000000000000000ee11111111ee000000000000004444000000000444400004400044440044440000000544400000000000000000
eee111e000000000000ee11e0000000000000eeee111111111e00000000000005444000000000554400004400055440044440000000654400000000000000000
ee1e111ee0000000000eee11ee00000000000eee1e111111111e0000000000006544000000000665400005400066544445440000000e65500000000000000000
e1e1e1111e00000000eee1e111e000000000eeee11e111111111ee0000000000e544000000000ee65000065000ee655556540000000ee6600000000000000000
ee1e111111e000000eee1e11111e0000000eeeeee11e1111111111e000000000e6540000e6000eee60000e6000eee600ee650000000eeee00000000000000000
e1e11111111e0000eeeee1e11111e000000eeeeeeee111111111111e00000000ee540000ee0005eee0000ee0005e5e00eee600000005e5500000000000000000
ee1e11111111e00eeeee1e1111111e0000eeeeeeeeee1e1111111111ee000000ee65ee65ee00065e5e665ee00065ee005eee0000000e56600000000000000000
e1e1e11111111eeeeeeee111111111ee0eeeeeeeeeeee1111111111111e00000eee65ee65e000e65eeee65e000e65e0065ee000000056ee00000000000000000
ee1e1e1111111eeeeeee1e1111111111eeeeeeeeeeeeeee1e1111111111e00000000000000000000000000000000000000000000000000000000000000000000
eeeee1e11111eeeeeee1e11111111111eeeeeeeeeeeeeeee1e1111111111ee000000000000000000000000000000000000000000000000000000000000000000
eeeeee1e111eeeeeeeee1e1e11111111eeeeeeeeeeeeeeeee1e11111111111e00000000000000000000000000000000000000000000000000000000000000000
eeeeeee1e1eeeeeeeeeee1e111111111eeeeeeeeeeeeeeeeee1e11111111111e0000000000000000000000000000000000000000000000000000000000000000
eeeeeeee1eeeeeeeeeeeee1e11111111eeeeeeeeeeeeeeeeeee1e1e1111111110000000000000000000000000000000000000000000000000000000000000000
eeeeeeeeeeeeeeeeeeeeeee1e1111111eeeeeeeeeeeeeeeeeeee1e1e111111110000000000000000000000000000000000000000000000000000000000000000
eeeeeeeeeeeeeeeeeeeeeeee1e1e1e11eeeeeeeeeeeeeeeeeeeeeee1e1e111110000000000000000000000000000000000000000000000000000000000000000
eeeeeeeeeeeeeeeeeeeeeeeee1e1e1e1eeeeeeeeeeeeeeeeeeeeeeeeee1e11110000000000000000000000000000000000000000000000000000000000000000
eeeeeeeeeeeeeeeeeeeeeeeeee1e1e1eeeeeeeeeeeeeeeeeeeeeeeeeeee1e1110000000000000000000000000000000000000000000000000000000000000000
eeeeeeeeeeeeeeeeeeeeeeeeeee1e1e1eeeeeeeeeeeeeeeeeeeeeeeeeeee1e110000000000000000000000000000000000000000000000000000000000000000
eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee1e10000000000000000000000000000000000000000000000000000000000000000
eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee1e0000000000000000000000000000000000000000000000000000000000000000
eeeeeeee00000000ee0000000eeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
eeeeeeee0000000011eeeeeeeeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
eeeeeeee0000000e1111e1e1eeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
eeeeeeee000000ee111e1e1eeeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
eeeeeeee00000eee11e1e1eeeeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
eeeeeeee0000eeee1e1e1eeeeeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
eeeeeeee000eeeeee1e1eeeeeeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
eeeeeeee00eeeeee1e1eeeeeeeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
__map__
40424242424442424100000000000000c0c1c2c3c4c5c6c70000c2c3c4c5c6c7000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
42464242424242424300000000000000d0d1d2d3d4d5d6d700f1d2d3d4d5d6d7000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
42424242454246424300000000000000e0e1e2e3e4e5e6e7f2f3e2e3e4e5e6e7000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
42454242424242424300000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
42424242424242424300000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
42424246424442464300000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
46424442424242424300000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
42424242424542424300000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
474a494b49494a494800000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
50515253545556575800000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
60616263646566676800000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
70717273747576777800000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
80818283848586878800000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000000000000000000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000000000000000000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000000000000000000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000000000000000000000000000f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
__sfx__
a1010000000540005500055000550f000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
a10100001173516635097350070505700057000370500700057040070009700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700
010300000d53010530145301550000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500
01040000287302d730327203370033700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700
0104000013530175301a5301a52000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
01030000111540c745077450070400700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700007000070000700
010300001173014730185300050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500
0102000015544175350750005500055000550005500055000c5001150000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500005000050000500
010400000504300000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
d114100015132111320c1320703207722070220771207012077120701207712070120010200102001020010200102001020010200102001020010200102001020010200102001020010200102001020010200102
3110100000000000000000000000187242d0422d5322d5222d5222d5122d5122d5122d5122d511005000050000500005000050000500005000050000500005000050000500005000050000500000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
011200200013300125001250011500133001250012500115001330012500125001150013300125001250011500133001250012500115001330012500125001150013300125001250011500133001250012500115
011200200e0350e0350e0250e025000001103511035110350e0350e0350e0250e025000001303513035130350e0350e0350e0250e025000001103511035110350e0350e0350e0250e02500000150351303511035
011200200e0340e0350e0240e025000001103411030110350e0340e0350e0240e025000001303413030130350e0340e0350e0240e025000001103411030110350e0340e0350e0240e02500000150351303511035
011200201152513525135251450511525115251352515525185251a5251a5251e5051d5251d5251a525155251250513525135251352511525125051352515525195051a5251a5251d5251d5251e5051a52515525
001200201a0201a0251d5201d52521500245002b50529505210202102524520245252b5002d50000505005051d0201d0251f5201f52524500215002b5052950521520215251f5201f52529500265000050500505
011200201152513525135251450511525115251352515525185251a5251a5251e5051d5251d5251a525155251250513525135251352511525125051352515525195051a5251f5251f5251d5251e5051a52515525
891400200e0250e0250e0150e015000001102511025110250e0250e0250e0150e015000001302513025130250e0250e0250e0150e015000001102511025110250e0250e0250e0150e01500000150251302511025
891400201151513515135151450511515115151351515515185151a5151a5151e5051d5151d5151a515155151250513515135151351511515125051351515515195051a5151a5151d5151d5151e5051a51515515
891400201151513515135151450511515115151351515515185151a5151a5151e5051d5151d5151a515155151250513515135151351511515125051351515515195051a5151f5151f5151d5151e5051a51515515
__music__
00 0f104344
00 0f104344
01 0f101244
00 0f101244
00 0f101444
00 0f101244
00 0f114344
00 0f114344
00 0f101244
00 0f101244
00 0f101444
00 0f101344
02 0f101344
00 41424344
00 41424344
00 41424344
01 154f4344
00 15555544
00 15165244
00 15165244
00 15175244
02 15165244

