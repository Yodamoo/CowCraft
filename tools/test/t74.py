# Ask-friends requests are re-sent: forced timer re-send, whisper reply to a friend's hello (Q),
# reply doesn't eat the guild change-detection, and a re-sent list keeps mats still in the mail
import sys, os, runpy
sys.argv=['x']
g=runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)),'harness.py'))
lua=g['lua']
r = lua.execute(r'''
local ns = NS
SENT = {}
function UnitName() return "Pinky" end
function GetBuildInfo() return "1.16","1","x",16001 end
C_ChatInfo = { SendAddonMessage=function(p, m, ch, t) SENT[#SENT+1] = ch .. "|" .. (t or "") .. "|" .. m end, RegisterAddonMessagePrefix=function() end }
function IsInGuild() return true end
function IsInRaid() return false end
function IsInGroup() return false end
local function flush() local n=0; while #PENDING>0 and n<400 do local f=table.remove(PENDING,1); f(); n=n+1 end end
local function take() flush() local s = SENT SENT = {} return s end
local res = {}
-- a request: Mana Potion x2 needs Silk (have 5+12 owned), ask for more
ns.AddRequest({ rid = 3452, prof = "Alchemy", name = "Mana Potion", out = 3827, mats = { {4306, 20} } }, 2)
local s1 = take()
local nR = 0 for _, m in ipairs(s1) do if m:find("|R:") then nR = nR + 1 end end
res[#res+1] = "first send R msgs=" .. nR
ns.SendRequests() res[#res+1] = "unchanged resend msgs=" .. #take()
ns.SendRequests(true) local s3 = take() res[#res+1] = "forced resend msgs=" .. #s3 .. " first=" .. tostring(s3[1])
-- friend logs in, says Q on GUILD
ns.ReplyRequests("Ruga Stone-Forever") local s4 = take()
local wh = 0 for _, m in ipairs(s4) do if m:sub(1,8) == "WHISPER|" then wh = wh + 1 end end
res[#res+1] = "reply msgs=" .. #s4 .. " whispered=" .. wh .. " first=" .. tostring(s4[1])
ns.ReplyRequests("Ruga Stone-Forever") res[#res+1] = "second reply within 5 min msgs=" .. #take()
ns.SendRequests() res[#res+1] = "after reply, unchanged guild msgs=" .. #take()
-- receiver side: friend Ruga asks 30 Silk; we mail 10; a re-sent list (not picked up yet) still says 30
ns.db.friends = ns.db.friends or {}
ns._OnRequestMsg("R", "Ruga Stone:2s:1:2zz:1/1:" .. ns._B36(4306) .. "," .. ns._B36(30) .. ";", "Ruga")
local f = ns.db.friends["Ruga Stone"]
local rid = 2*36+28
f.requests[rid].sent = { [4306] = 10 } f.requests[rid].sentAt = time()
ns._OnRequestMsg("R", "Ruga Stone:2s:1:2zz:1/1:" .. ns._B36(4306) .. "," .. ns._B36(30) .. ";", "Ruga")
res[#res+1] = "in transit, resend keeps sent=" .. tostring(f.requests[rid].sent and f.requests[rid].sent[4306])
-- Ruga picked up 10, list now 20
ns._OnRequestMsg("R", "Ruga Stone:2s:1:2zz:1/1:" .. ns._B36(4306) .. "," .. ns._B36(20) .. ";", "Ruga")
res[#res+1] = "picked up, sent=" .. tostring(f.requests[rid].sent and f.requests[rid].sent[4306])
-- picked up 4 of a 10 send split in two mails (6 still coming): list 26 -> keep 6
f.requests[rid].sent = { [4306] = 10 } f.requests[rid].sentAt = time() f.requests[rid].mats[4306] = 30
ns._OnRequestMsg("R", "Ruga Stone:2s:1:2zz:1/1:" .. ns._B36(4306) .. "," .. ns._B36(26) .. ";", "Ruga")
res[#res+1] = "partly picked up, sent=" .. tostring(f.requests[rid].sent and f.requests[rid].sent[4306])
-- Q handler: SendNeeds rate limited on GUILD -> whispers instead, plus requests
take()
CHAT = ns.CC
ns.SendNeeds("GUILD") take()
ns.CC = ns.CC
-- a friend's hello on GUILD within 10 min of our own guild needs: they get needs + requests whispered
ns._OnNeeds("Q", "GUILD", "Bertha Moo-Forever") local s5 = take()
local wn, wr, gu = 0, 0, 0
for _, m in ipairs(s5) do
  if m:find("^WHISPER|Bertha Moo%-Forever|[CW]:") then wn = wn + 1 end
  if m:find("^WHISPER|Bertha Moo%-Forever|[RL]:") then wr = wr + 1 end
  if m:find("^GUILD") then gu = gu + 1 end
end
res[#res+1] = "hello on guild: needs whispered=" .. wn .. " requests whispered=" .. wr .. " guild=" .. gu

return table.concat(res, "\n")
''')
print(r)

assert "first send R msgs=1" in r
assert "unchanged resend msgs=0" in r
assert "second reply within 5 min msgs=0" in r
assert "after reply, unchanged guild msgs=0" in r
assert "in transit, resend keeps sent=10" in r
assert "picked up, sent=nil" in r
assert "partly picked up, sent=6" in r
assert "requests whispered=3 guild=0" in r
