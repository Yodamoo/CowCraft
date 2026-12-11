-- Shared conservative BoE disposition. Price and auction history never decide this path.
local _, ns = ...
ns.DE_NEED_AGE = 2 * 86400
ns.DE_TRANSIT_AGE = 7 * 86400
local function Skill(c)
	for p, v in pairs(c and c.profs or {}) do
		if (ns.CanonicalProf and ns.CanonicalProf(p) or p) == "Enchanting" then
			return type(v) == "table" and v.skill or tonumber(v), type(v) == "table" and v.max or nil
		end
	end
end
function ns.OwnEnchanter(id)
	local need = ns.DE_ITEMS[id] and ns.DE_ITEMS[id][4] or 1
	local best, bestSk, bestFit, bestReason, hasOwn
	local outputs=ns.DisenchantOutputs(id)
	for _, k in ipairs(ns.Chars()) do
		local sk = Skill(ns.db.chars[k])
		if sk ~= nil then
			hasOwn = true
			if sk >= need then
				if k == ns.charKey then return k, true, "your own capable enchanter keeps it here" end
				-- Own transfer is a holding decision, not a sale or automatic DE.
				-- Prefer useful current learned leveling needs without making an
				-- unknown output set a new restriction on the established own route.
				local current=ns.CurrentEnchantNeeds(k,true)
				local active, matches=false,false
				for mat,n in pairs(current or {}) do
					if n>0 then
						active=true
						for _,row in ipairs(outputs or {}) do if row[1]==mat then matches=true end end
					end
				end
				local fit=matches and 2 or (active and not outputs and 1 or 0)
				if not bestSk or fit>bestFit or (fit==bestFit and sk>bestSk) then
					best,bestSk,bestFit=k,sk,fit
					bestReason=matches and "possible materials match current learned Enchanting leveling needs"
						or (fit==1 and "current Enchanting leveling needs; outputs unknown, holding for review")
						or "your own capable enchanter holds eligible gear for review"
				end
			end
		end
	end
	return best, hasOwn, bestReason
end
function ns.GearCopyKey(id, bag, slot)
	if bag == nil then return nil end
	if C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot then
		local ok, guid = pcall(function() return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
		if ok and type(guid)=="string" and guid~="" then return guid end
	end
	return "item:" .. id -- no stable copy identity: conservatively veto every copy of this item
end
function ns.GearVeto(id, bag, slot, off)
	ns.db.settings.gearVeto = ns.db.settings.gearVeto or {}
	local key = ns.GearCopyKey(id, bag, slot)
	if key then ns.db.settings.gearVeto[key] = off and id or nil end
end
function ns.DisenchantOutputs(id)
	local rows=ns.DE_OUTPUTS[id]
	if type(rows)~="table" or #rows==0 then return nil end
	for _, row in ipairs(rows) do
		if type(row[1])~="number" or type(row[2])~="number" or row[1]<=0 or row[2]<1 then return nil end
	end
	return rows
end
function ns.DisenchantMaterialText(id)
	local rows = ns.DisenchantOutputs(id)
	if not rows then return "materials unknown; no output promises" end
	local names = {}
	for _, row in ipairs(rows) do names[#names+1] = ns.ItemName(row[1]) end
	return "possible materials: " .. table.concat(names, ", ") .. " (random, not guaranteed)"
end
-- Current known skill-up recipes only. No future guide/whole-route wishes or price-dependent crafts.
-- At most three crafts' worth per material, net of account stock and outbound reservations.
function ns.CurrentEnchantNeeds(key, ownReview)
	local c = ns.db.chars[key]
	local sk, cap = Skill(c)
	local r
	for prof, recipes in pairs(c and c.recipes or {}) do
		if (ns.CanonicalProf and ns.CanonicalProf(prof) or prof)=="Enchanting" then r=recipes break end
	end
	local now = time()
	if not sk or not cap or sk >= cap or not r or r.at ~= sk or not r.when or r.when>now or now-r.when > ns.DE_NEED_AGE then return nil end
	local need = {}
	for rid, rec in pairs(r.list or {}) do
		if ns.RecipeReady(key, "Enchanting", rid, rec, r) and rec.diff and rec.diff >= 0 and rec.diff <= 2 then
			for _, m in ipairs(rec.mats or {}) do
				if not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[m[1]]) then need[m[1]] = math.max(need[m[1]] or 0, m[2]*math.min(3,cap-sk)) end
			end
		end
	end
	local potential = {}
	-- Sharing subtracts potential output in all owned gear, conservatively. Own
	-- recipient selection must not assume the very gear being routed is already
	-- disenchanted and thereby erase the current need before choosing its holder.
	if not ownReview then
		for id in pairs(ns.AllOwnedIDs()) do
			for _, row in ipairs(ns.DisenchantOutputs(id) or {}) do potential[row[1]] = (potential[row[1]] or 0)+(ns.Owned(id) or 0)*row[2] end
		end
	end
	for id, n in pairs(need) do
		need[id] = math.max(n-(ns.Owned(id) or 0)-(potential[id] or 0),0)
	end
	return need, sk, r.when
end
-- ctx supplies plan-local maximum-output reservations, including materials already promised by mail.
function ns.DisenchantVerdict(id, bag, slot, ctx, count)
	local _, _, q, lv, _, _, _, _, _, _, _, class, _, bind = ns.GetItemInfo(id)
	if class == nil and ns.GetItemInfoInstant then class=select(6,ns.GetItemInfoInstant(id)) end
	if (class ~= 2 and class ~= 4) and not ns.DE_ITEMS[id] then return nil end
	if not q then return {action="wait",why="item metadata not loaded: keep safe"} end
	if q < 2 then return nil end
	local bankable=false
	local function keep(why) return {action="wait", why=why, bank=bankable} end
	if (ns.db.settings.hold or {})[id] ~= nil then return keep("on your hold list") end
	if ns.ToolKeep(id) or ns.KeepDrink(id) then return keep("protected profession item") end
    local bound=bind==1
    if bag ~= nil then
        local info=C_Container.GetContainerItemInfo(bag,slot)
        if not info or info.itemID~=id or info.isLocked then return keep("copy unavailable or locked: keep safe") end
        if (ns.db.settings.gearVeto or {})[ns.GearCopyKey(id,bag,slot)] then return keep("unticked in the gear preview: keep this copy") end
        if info.isBound==nil then return keep("binding unknown: keep safe") end
        bound=info.isBound
    end
    if bound or (bind~=0 and bind~=2) then
        local d=ns.DE_ITEMS[id];local sk=Skill(ns.db.chars[ns.charKey])
        if bound and d and d[1]==class and d[2]==q and d[3]==lv and sk and sk>=d[4] then
            return {action="here",key=ns.charKey,why="bound copy: keep here on your enchanter for review; choose equipment, manual sale or disenchant later, never mail"}
        end
        return keep("bound or non-mailable gear: not profession banking stock here; keep for equipment or review manually at a vendor")
    end
	local d = ns.DE_ITEMS[id]
	if not d then return keep("disenchant eligibility unverified in the Forever snapshot (not a price check): keep safe") end
	if d[1] ~= class or d[2] ~= q or d[3] ~= lv then return keep("item changed since the eligibility snapshot: keep safe") end
	bankable=true -- only verified mailable waiting gear is eligible for profession banking
	local key, hasOwn, ownReason = ns.OwnEnchanter(id)
	local materials = ns.DisenchantMaterialText(id)
	if key then
		if key == ns.charKey then return {action="here",key=key,why="keep here on your own enchanter for review; choose manual sale or disenchant later; "..materials} end
		local to = ns.CharMailName(key)
		if not to or ns.MailSkipped(to) then return keep("your own enchanter is unticked or has no mail name: keep for your own; "..materials) end
		return {action="mail",key=key,to=to,why="hold on your own "..to.." for review; "..ownReason.."; choose manual sale or disenchant later; "..materials}
	end
	if hasOwn then return keep("your own enchanter cannot disenchant this yet: keep for your own") end
	if ns.db.settings.mailFriends == false or ns.db.settings.shareNeeds == false then return keep("no own enchanter; friend sharing is off") end
	local rows = ns.DisenchantOutputs(id)
	if not rows or #rows == 0 then return keep("no own enchanter; friend material tier unverified: keep safe; "..materials) end
	local names = {}
	for name in pairs(ns.db.friends or {}) do names[#names+1] = name end
	table.sort(names)
	for _, name in ipairs(names) do
		local f = ns.db.friends[name]
		local e = f.deNeed
		local now = ns.ServerNow and ns.ServerNow() or time()
		if ns.FriendMailable(name,f) and ns.FriendGetsProf(name,"Enchanting") and e and e.skill >= d[4]
			and e.skill == tonumber(f.profs and f.profs.Enchanting) and e.t <= now and now-e.t < ns.DE_NEED_AGE then
			local allowed = true
			for _, row in ipairs(rows) do
				local sent = f.deMailed and f.deMailed[row[1]]
				local inFlight = sent and time()-sent.t < ns.DE_TRANSIT_AGE and sent.n or 0
				local direct = f.mailed and f.mailed[row[1]]
				local mailed = direct and time()-direct.t < ns.DE_TRANSIT_AGE and direct.n or 0
				local reserved = ctx and ctx[name] and ctx[name][row[1]] or 0
				if (e.items[row[1]] or 0)-inFlight-mailed-reserved < row[2]*(count or 1) then allowed=false break end
			end
			if allowed then
				local reserve = {}
				for _, row in ipairs(rows) do reserve[row[1]]=row[2]*(count or 1) end
				local _,full=ns.FriendMailable(name,f)
				return {action="mail",to=full or name,friend=name,reserve=reserve,
					why="for "..name.."'s current Enchanting "..e.skill.." skill-up material needs; "..materials}
			end
		end
	end
	return keep("no fresh capable friend needs all possible materials for current Enchanting skill-ups; keep safe")
end
function ns.DisenchantGear(id) return ns.DisenchantVerdict(id) ~= nil end
-- Keep each physical copy separate: vetoing one copy never silently selects another one.
function ns.PlanDisenchantMail(stacks, existing)
	ns.mailKept=ns.mailKept or {}
	local ctx, out, per = {}, {}, {}
	for _, m in ipairs(existing or {}) do
		if not m.key then
			local name = m.friend or m.to
			ctx[name] = ctx[name] or {}
			for _, it in ipairs(m.items) do ctx[name][it.id]=(ctx[name][it.id] or 0)+it.count end
		end
	end
	for _, st in ipairs(stacks) do
		local v = ns.DisenchantVerdict(st.id,st.bag,st.slot,ctx,st.count)
		if v and v.action == "mail" then
			local m = per[v.to]
			if not m or #m.items >= (ATTACHMENTS_MAX_SEND or 12) then m={to=v.to,key=v.key,friend=v.friend,items={}} per[v.to]=m out[#out+1]=m end
			m.items[#m.items+1]={id=st.id,count=st.count,bag=st.bag,slot=st.slot,why=v.why,gear=true,copyKey=ns.GearCopyKey(st.id,st.bag,st.slot),deReserve=v.reserve}
			if v.friend then
				ctx[v.friend]=ctx[v.friend] or {}
				for id,n in pairs(v.reserve) do ctx[v.friend][id]=(ctx[v.friend][id] or 0)+n end
			end
		elseif v then
			local old = ns.mailKept[st.id]
			ns.mailKept[st.id]={n=(old and old.n or 0)+st.count,why=v.why}
		end
	end
	return out
end
