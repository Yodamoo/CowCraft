-- Information and user-clicked map pins only. Never gathers, moves or changes plans.
local _,ns=...
local professions={skin="Skinning",herb="Herbalism",mine="Mining",fish="Fishing"}
local sessionStart=time()
local function Location(e)
    return (e.zone or "Location unverified")..(e.hasPin and (" ("..e.x..", "..e.y..")") or " (pin unavailable)")
end
local function Faction(c)
    return c and (c.faction=="Alliance" and "A" or c.faction=="Horde" and "H") or nil
end
local function Prof(c,name)
    for p,v in pairs(c and c.profs or {}) do
        if (ns.CanonicalProf(p) or p)==name then return v end
    end
end
local function Age(t)
    if type(t)~="number" or t<=0 then return "age unknown" end
    local age=math.max(0,time()-t)
    if age<60 then return "just scanned" end
    if age<3600 then return math.floor(age/60).."m old" end
    if age<86400 then return math.floor(age/3600).."h old" end
    return math.floor(age/86400).."d old"
end
-- Only ordinary skinning uses this published rule. Bosses/special targets must
-- not silently inherit it; fishing and herb/mining requirements are separate.
function ns.SkinSkillForLevel(level)
    if not level or level<1 then return nil end
    if level<=10 then return 1 end
    if level<20 then return (level-10)*10 end
    return level*5
end
local outputs
local function Processing(id,key)
    if not outputs then
        outputs={}
        for rid,r in pairs(ns.ALL_RECIPES or {}) do
            if r[2] then outputs[r[2]]=outputs[r[2]] or {};table.insert(outputs[r[2]],{rid=rid,r=r}) end
        end
        for _,list in pairs(outputs) do table.sort(list,function(a,b) return a.rid<b.rid end) end
    end
    local result={}
    local c=ns.db.chars[key]
    for _,v in ipairs(outputs[id] or {}) do
        local prof=v.r[1];local snap=c and c.recipes and c.recipes[prof]
        local rec=snap and snap.list and snap.list[v.rid]
        local ready=ns.RecipeReady(key,prof,v.rid,rec,snap)
        local mats={}
        for _,m in ipairs(v.r[4] or {}) do mats[#mats+1]=m[2].." "..ns.ItemName(m[1]) end
        result[#result+1]={kind="process",name=prof.." recipe #"..v.rid,
            why=(ready and "Recorded learned on this character" or "Learning / access not confirmed on this character").."; makes "..(v.r[3] or 1).." from "..table.concat(mats,", ")}
    end
    return result
end

function ns.FarmPlan(id,key)
    key=key or ns.charKey
    local c=ns.db.chars[key];local faction=Faction(c)
    local level=c and tonumber(c.level)
    if key==ns.charKey and UnitLevel then
        local live=UnitLevel("player");if live and live>0 then level=live end
    end
    if level and level<=0 then level=nil end
    local p={id=id,key=key,candidates={},alternatives={},level=level}
    p.context=(ns.CharMailName(key) or key or "Unknown character").." — level "..(level or "unknown")
        ..(key==ns.charKey and " (logged in)" or " (recorded alt; level "..Age(c and c.levelSeen)..")")
    if ns.TrainerDataSupported and not ns.TrainerDataSupported() then
        p.alternatives={{kind="unknown",name="Client ruleset unverified",why="These source relations/maps are for Forever; no exact farming recommendation is verified for this client ruleset."}}
        return p
    end
    for _,src in ipairs(ns.FARM_DATA[id] or {}) do
        local e={} for k,v in pairs(src) do e[k]=v end
        e.hasPin=type(e.map)=="number" and e.map>0 and e.map<math.huge and e.map%1==0 and type(e.x)=="number" and type(e.y)=="number"
            and e.x>=0 and e.x<=100 and e.y>=0 and e.y<=100
        e.reasons={};e.blocked=false;e.uncertain=false;e.caution=false
        local function reason(s) e.reasons[#e.reasons+1]=s end
        local function block(s) e.blocked=true;e.blockReason=e.blockReason or s;reason(s) end
        if not e.hasPin then e.uncertain=true;reason("location / pin unavailable") end
        if faction and (e.friendly or ""):find(faction,1,true) then
            block("friendly to this faction: cannot farm this target")
        elseif not faction then e.uncertain=true;reason("character faction unknown") end
        local prof=professions[e.kind];e.prof=prof
        local skill=prof and Prof(c,prof)
        if prof then
            if key~=ns.charKey or not (skill and type(skill.seen)=="number" and skill.seen>=sessionStart) then
                e.uncertain=true;reason("recorded gathering snapshot: log in and /cc scan to refresh")
            end
            if not skill then block("learn "..prof.." first (not recorded)")
            elseif type(skill.skill)~="number" then e.uncertain=true;reason(prof.." skill unknown")
            else
                local need=e.skill
                if e.kind=="skin" and (e.rank or 0)==0 then need=ns.SkinSkillForLevel(e.hi) end
                e.required=need;e.skillSeen=skill.seen
                if need then
                    reason("recorded "..prof.." requirement "..need.."; your scan "..skill.skill.." ("..Age(skill.seen)..")")
                    if skill.skill<need then
                        block("more gathering skill needed"..(type(skill.max)=="number" and need>skill.max and "; train the next rank too" or ""))
                    end
                else e.uncertain=true;reason(prof.." requirement unverified; recorded "..skill.skill.." ("..Age(skill.seen)..")") end
            end
        end
        local danger=e.hi;local elite=(e.rank or 0)~=0
        if e.kind=="herb" or e.kind=="mine" or e.kind=="fish" then
            local risk=faction and e["risk"..faction]
            danger=risk and risk.hi;elite=risk and risk.elite
            reason(risk and ("nearby recorded enemies up to "..risk.hi.."; approximate area") or "nearby enemy levels unknown")
            if not risk then e.uncertain=true end
        end
        if not level then e.uncertain=true;reason("character level unknown: suitability unverified")
        elseif not danger then e.uncertain=true;reason("target / area combat level unverified")
        elseif danger>level+2 then block("too high for the default solo level fit (up to "..danger..")")
        elseif danger>level then e.caution=true;reason("above your level (up to "..danger.."): cautious pulls")
        else reason("within recorded level fit; combat safety is not guaranteed") end
        if elite then e.uncertain=true;reason("elite / special target nearby: group, gear and special requirements need review") end
        if not e.editorial then e.uncertain=true;reason("source lead, not a verified fastest farm") end
        if e.kind=="lead" then reason("loot versus skinning source mode unverified; check actual acquisition requirements") end
        e.status=e.blocked and "Unavailable / review" or e.uncertain and "Verify first" or e.caution and "Caution" or "Recorded fit"
        e.shortReason=e.blockReason or (e.caution and ("enemies up to "..danger..", your level "..level))
            or (e.uncertain and "verify source, scans and access") or "level and recorded skill fit"
        -- Eligibility/danger first. Editorial preference is an ordinal source
        -- choice, not a fabricated yield/hour. Travel only breaks comparable fits.
        e.fit=e.blocked and 3 or e.uncertain and 2 or e.caution and 1 or 0
        e.score=(danger and level and math.max(0,danger-level)*10 or 20)
            -(e.priority or 0)*4+(e.prefer and faction and e.prefer~=faction and 2 or 0)
        e.why=table.concat(e.reasons,"; ")
        p.candidates[#p.candidates+1]=e
    end
    if key==ns.charKey and ns.SortNearest then
        pcall(ns.SortNearest,p.candidates,function(e) return e.map,e.x,e.y end)
    end
    for i,e in ipairs(p.candidates) do e.travel=i end
    table.sort(p.candidates,function(a,b)
        if a.fit~=b.fit then return a.fit<b.fit end
        if a.score~=b.score then return a.score<b.score end
        if key==ns.charKey and a.travel~=b.travel then return a.travel<b.travel end
        if a.zone~=b.zone then return (a.zone or "")<(b.zone or "") end
        return a.id<b.id
    end)
    p.best=p.candidates[1]
    if ns.VENDOR_REAGENTS[id] then p.alternatives[#p.alternatives+1]={kind="vendor",name="Reagent vendor",why="Recorded vendor reagent; check the merchant's actual stock and price."} end
    local ac=ns.FARM_ACQUISITION[id] or {}
    for _,v in ipairs(ac.vendors or {}) do
        if not faction or (v.friendly or ""):find(faction,1,true) then
            p.alternatives[#p.alternatives+1]={kind="vendor",name=v.name,why="Inherited vendor source; limited stock, faction/access and live availability unverified."}
        end
    end
    for _,v in ipairs(Processing(id,key)) do p.alternatives[#p.alternatives+1]=v end
    for _,q in ipairs(ac.quests or {}) do p.alternatives[#p.alternatives+1]={kind="quest",name=q.name.." #"..q.id,why="Recorded quest reward; prerequisites/faction/current reward not evaluated. Not a repeatable farm."} end
    if ns.FARM_NOTES[id] then p.alternatives[#p.alternatives+1]={kind="source",name="Source / access note",why=ns.FARM_NOTES[id]} end
    local legacy=ns.MATSRC and ns.MATSRC[id]
    if legacy and legacy.g then p.alternatives[#p.alternatives+1]={kind="lead",name="Legacy zone hints",why=table.concat(legacy.g,", ")..". No verified farm coordinates or speed from these hints alone."} end
    if #p.alternatives==0 then p.alternatives[1]={kind="unknown",name="No verified acquisition source",why="No verified farm/pin or alternative in current inputs. Check current item sources, another player or the AH; no availability/price guarantee."} end
    return p
end

function ns.FarmText(id,key)
    if not (ns.REAGENTS[id] or ns.FARM_DATA[id] or ns.FARM_NOTES[id] or (ns.MATSRC and ns.MATSRC[id])) then return nil end
    local p=ns.FarmPlan(id,key);local b=p.best
    if b then return b.status..": "..Location(b).." — "..b.target..". "..b.shortReason.."; /cc farm "..id.." for alternatives and sources." end
    return "No verified farm/pin. "..p.alternatives[1].name.."; /cc farm "..id.." for acquisition Details."
end

function ns.ShowFarm(id,key,details)
    id=tonumber(id);if not id then return ns.say("Use /cc farm <item ID or item link>, or click a guide/Mats material.") end
    key=key or ns.charKey
    local p=ns.FarmPlan(id,key);local rows={}
    if not details then
        rows[#rows+1]={cells={"Farming character",ns.CharMailName(key) or key,"Change only this advice view"},action={text="Choose",tip="Choose a known own character; does not change guides, stock or mail",fn=function()
            local chars={}
            for _,k in ipairs(ns.Chars()) do
                local chosen=k;local ch=ns.db.chars[k];local skills={}
                for _,prof in ipairs({"Skinning","Mining","Herbalism","Fishing"}) do local s=Prof(ch,prof);if s then skills[#skills+1]=prof.." "..(s.skill or "?") end end
                chars[#chars+1]={cells={ns.CharMailName(k) or k,"Level "..(ch.level or "?"),table.concat(skills,", ")},action={text="Use",fn=function() ns.ShowFarm(id,chosen) end}}
            end
            ns.Dialog({title="Choose farming character",sub="Own character snapshots; log in to refresh old level/skill data.",cols={{"Full name",240},{"Level",80},{"Recorded gathering",290}},rows=chars,info=true,accept="Close"})
        end}}
        rows[#rows+1]={cells={"Details / all sources","",""},action={text="Details",fn=function() ns.ShowFarm(id,key,true) end}}
    end
    local seen={}
    for _,e in ipairs(p.candidates) do
        local bucket=(e.zone or "unknown")..":"..e.status
        if details or not seen[bucket] then
            seen[bucket]=true
            local loc=Location(e)
            local fit=e.status.."; "..e.shortReason..(e.required and ("; "..e.prof.." "..e.required) or "")
            rows[#rows+1]={tip=e.why.."\n"..(e.note or "").."\n"..e.confidence.."\n"..e.source..(e.requirementSource and ("\nSkill source: "..e.requirementSource) or ""),cells={e.target,loc,details and (e.why.." | "..(e.note or "").." | "..e.confidence.." | "..e.source..(e.requirementSource and (" | Skill source: "..e.requirementSource) or "")) or fit},
                action=e.hasPin and {text="Pin",tip="Recorded source point only; verify access and enemies before travelling",fn=function()
                    local link=ns.PinLink(e.target.." — recorded source, verify access",e.zone,e.x,e.y,e.map)
                    local n=link:match("cowcraft:pin:(%d+)");if n then ns.SetPin(n) end
                end} or nil}
            if not details and #rows>=6 then break end
        end
    end
    if #p.candidates==0 then rows[#rows+1]={cells={"No verified farm/pin","","See acquisition sources below"}} end
    for i,a in ipairs(p.alternatives) do
        if details or i<=3 then rows[#rows+1]={cells={a.name,a.kind,a.why}} end
    end
    ns.Dialog({title=ns.ItemName(id).." — "..(details and "source Details" or "farm / acquisition"),sub=p.context,
        cols={{"Target / source",170},{"Location / type",185},{"Fit / reason (hover for full text)",260}},rows=rows,info=true,accept="Close",
        note=details and "Pins are recorded spawn points, not guaranteed live spawns or complete routes. Converted legacy data and phase/access gaps remain. Approximate nearby-enemy data is incomplete. No measured global fastest ranking, live crowding, yield/hour or safety guarantee. Information only."
          or "Best supported fit among recorded candidates. Hover reasons; Details keeps ages, alternatives and provenance. /cc scan refreshes logged-in stats; log in alts to refresh theirs. Pins only; no travel/gather automation."})
end
