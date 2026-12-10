"""Offline multi-prefix traffic and recovery through real handlers; mocked APIs only."""
import os
import runpy
import sys
from pathlib import Path

sys.argv = ['test']
lua = runpy.run_path(os.environ.get('COWCRAFT_TEST_HARNESS', str(Path(__file__).with_name('harness.py'))))['lua']
lua.execute(r'''
local ns = NS
local clock, timers, sent, errors = 1000, {}, {}, 0
GetTime = function() return clock end
function GetBuildInfo() return "1.60.1", "71309", "", 16001 end
function UnitName() return "Tester", "Person" end
function IsInGuild() return true end
function IsInGroup() return false end
function IsInRaid() return false end
local function event(e, ...)
 for _, f in ipairs(FRAMES) do if rawget(f,"_events") and f._events[e] and f._OnEvent then f._OnEvent(f,e,...) end end
end
C_Timer.After = function(delay, fn) timers[#timers+1]={at=clock+delay,fn=fn} end
local function advance(seconds)
 local stop=clock+seconds
 for _=1,10000 do
  local idx
  for i,t in ipairs(timers) do if t.at<=stop and (not idx or t.at<timers[idx].at) then idx=i end end
  if not idx then clock=stop return end
  local t=table.remove(timers,idx) clock=t.at t.fn()
 end
 error("timer avalanche")
end
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
local offline = false
C_ChatInfo = {RegisterAddonMessagePrefix=function() end, SendAddonMessage=function(p,m,ch,to)
 sent[#sent+1]={prefix=p,msg=m,ch=ch,to=to,at=clock}
 if ch=="WHISPER" and to=="Example Peer" and offline then
  errors=errors+1
  C_Timer.After(.05,function() event("CHAT_MSG_SYSTEM",ERR_CHAT_PLAYER_NOT_FOUND_S:format(to)) end)
 end
end}
local function count(to)
 local n=0 for _,m in ipairs(sent) do if m.to==to then n=n+1 end end return n
end
-- A substantial real account snapshot (including known recipes) produces a
-- whisper fallback when another login Q arrives after our guild broadcast.
for i=1,8 do
 local list={}
 for j=1,120 do list[j]={name="Synthetic Recipe "..i.." "..j} end
 ns.db.chars['Synthetic'..i]={name='Synthetic '..i,profs={Alchemy={skill=150}},bags={},bank={},recipes={Alchemy={when=time(),list=list}}}
end
ns.SendNeeds("GUILD") advance(400) sent={}
ns._OnNeeds("Q","GUILD","Example Peer")
offline=true advance(90)
if not ns.CommQueue then
 assert(errors>=45 and errors<=90, 'baseline must demonstrate roughly a minute of offline sends')
 print('BASELINE: '..errors..' offline sends across '..(sent[#sent].at-sent[1].at)..' simulated seconds')
 return
end
assert(errors==1, 'first failed send must cancel remaining real needs/recipe packets')
local n=count('Example Peer') advance(20) assert(count('Example Peer')==n,'no automatic retries')
-- New Q bypasses the old ten-minute recipient cooldown and generates a fresh
-- snapshot, never replaying the abandoned tail. Repeated Q remains throttled.
offline=false
ns._OnNeeds('Q','GUILD','Example Peer') advance(100)
assert(count('Example Peer')>n+40,'reconnect Q must resume full snapshot')
n=count('Example Peer') ns._OnNeeds('Q','GUILD','Example Peer') advance(5)
assert(count('Example Peer')==n,'duplicate hello must not create another exchange')

-- Pending needs, scan, version and other peers coexist in the same transport.
sent={} errors=0 offline=true
for i=1,400 do ns.AHStore()[10000+i]={m=500,q=2,t=time()} end
for i=1,60 do ns._Queue('K:test:'..i,'WHISPER','Example Peer') end
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','R:0','WHISPER','Example Peer')
event('CHAT_MSG_ADDON','CowCraft','HI:0.0.1:','GUILD','Example Peer')
ns._Queue('other','WHISPER','Example Other') ns._Queue('broadcast','GUILD')
advance(80)
assert(errors==1 and count('Example Peer')==1,'purge must span every prefix')
assert(count('Example Other')==1,'other surname must continue')
assert(sent[#sent].msg=='broadcast','broadcast must continue')
for i=2,#sent do assert(sent[i].at-sent[i-1].at>=1,'global one-second rate limit') end

-- Exact full-name matching and escaping localized punctuation; unrelated manual
-- errors, bare first names, malformed event payloads cannot cancel another peer.
offline=false sent={}
ns.CommPeerSeen('Example-Other')
ns._Queue('first','WHISPER','Example-Other')
ns._Queue('second','WHISPER','Example Other')
event('CHAT_MSG_SYSTEM',ERR_CHAT_PLAYER_NOT_FOUND_S:format('Example'))
event('CHAT_MSG_SYSTEM',ERR_CHAT_PLAYER_NOT_FOUND_S:format('Manual Only'))
event('CHAT_MSG_SYSTEM',{}) event('CHAT_MSG_SYSTEM',nil)
advance(3) assert(#sent==2,'must not guess first-name recipient')
ERR_CHAT_PLAYER_NOT_FOUND_S="[Test]. Le joueur (%s) n'est pas là +?"
ns._Queue('first','WHISPER','Example-Other') ns._Queue('tail','WHISPER','Example Other')
event('CHAT_MSG_SYSTEM',ERR_CHAT_PLAYER_NOT_FOUND_S:format('Example Other'))
advance(3) assert(#sent==3,'localized exact full name must cancel hyphen/space alias')
assert(not ns.CommQueue('CowCraft','V','WHISPER','Example Other'),'backoff applies to new prefixes')
advance(65) assert(#sent==3,'expiry must not replay')
ns._Queue('future','WHISPER','Example Other') advance(2) assert(#sent==4,'future requests not permanently blocked')

-- A positional localized placeholder and absent/malformed format strings.
ERR_CHAT_PLAYER_NOT_FOUND_S='(%1$s) introuvable.'
ns._Queue('first','WHISPER','Locale Peer') ns._Queue('tail','WHISPER','Locale Peer')
event('CHAT_MSG_SYSTEM','(Locale Peer) introuvable.') advance(2)
assert(count('Locale Peer')==1,'positional localized placeholder')
ERR_CHAT_PLAYER_NOT_FOUND_S=nil
ns._Queue('first','WHISPER','Missing Peer') ns._Queue('tail','WHISPER','Missing Peer')
event('CHAT_MSG_SYSTEM','unrecognized error') advance(3)
assert(count('Missing Peer')==2,'missing localization must fail safely')
ERR_CHAT_PLAYER_NOT_FOUND_S='%s %s'
event('CHAT_MSG_SYSTEM','Missing Peer Other')

-- Missing/broken/incomplete APIs are unknown. Explicit offline roster state
-- cancels unsent packets; a new Q can precede the roster refresh at login.
C_FriendList={GetNumFriends=function() return 1 end,GetFriendInfoByIndex=function() return {name='Roster Peer',connected=false} end}
sent={} ns._Queue('offline','WHISPER','Roster Peer') advance(2) assert(#sent==0)
ns.CommPeerSeen('Roster Peer')
for i=1,10 do ns._Queue('login','WHISPER','Roster Peer') end
advance(12) assert(#sent==10,'stale offline roster must not truncate login exchange')
ns._Queue('roster-first','WHISPER','Roster Peer') ns._Queue('roster-tail','WHISPER','Roster Peer')
event('FRIENDLIST_UPDATE') advance(3) assert(#sent==11,'fresh offline roster cancels queued tail')
C_FriendList.GetFriendInfoByIndex=function() error('unavailable') end
ns._Queue('unknown','WHISPER','Unknown Peer') advance(2) assert(#sent==12)
C_FriendList=nil
GetNumGuildMembers=function() return 1 end
GetGuildRosterInfo=function() return 'Guild Peer',nil,nil,nil,nil,nil,nil,nil,false end
ns._Queue('offline','WHISPER','Guild Peer') advance(2) assert(#sent==12)
GetGuildRosterInfo=nil GetNumGuildMembers=nil

-- A synchronous API exception also cancels only this recipient with no retry.
local send=C_ChatInfo.SendAddonMessage
C_ChatInfo.SendAddonMessage=function(p,m,ch,to) if to=='Throw Peer' then error('send unavailable') end return send(p,m,ch,to) end
ns._Queue('first','WHISPER','Throw Peer') ns._Queue('tail','WHISPER','Throw Peer')
assert(not ns.CommQueue('CowCraft','V','WHISPER','Throw Peer'))
advance(70) C_ChatInfo.SendAddonMessage=send

-- Real prices still traverse the scan serializer, bounded at 400.
ns.db.settings.sharePrices=true
for i=1,400 do ns.AHStore()[10000+i]={m=500,q=2,t=time()} end
sent={}
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','R:Forever~16001:Alliance:0','WHISPER','Price Peer') advance(100)
local started,ended,data=false,false,0
for _,m in ipairs(sent) do if m.prefix=='CowCraftAH' then
 if m.msg:sub(1,2)=='S:' then started=true end
 if m.msg=='E' then ended=true end
 if m.msg:sub(1,2)=='D:' then for _ in m.msg:gmatch(';') do data=data+1 end end
end end
assert(started and ended and data==400,'price snapshot intact')
-- Fail an outgoing price request, then accept a genuinely new offer immediately
-- instead of retaining the global ten-minute request throttle for that peer.
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
for _,p in pairs(ns.AHStore()) do p.t=time()-7200 end
sent={}
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','O:Forever~16001:Alliance:0:400','GUILD','Offer Peer')
event('CHAT_MSG_SYSTEM',ERR_CHAT_PLAYER_NOT_FOUND_S:format('Offer Peer')) advance(2)
local first=count('Offer Peer') assert(first==1)
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','O:Forever~16001:Alliance:0:400','GUILD','Offer Peer')
advance(2) assert(count('Offer Peer')==2,'new price offer must recover failed request')
print('FIXED: one offline failure; reconnect, all prefixes, localization, names, rate and price sharing passed')
''')
