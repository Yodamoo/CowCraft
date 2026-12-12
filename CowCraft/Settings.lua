-- Discoverable controls; existing settings keep their saved values and defaults.
local _,ns=...
local function age(t) return t and (ns.AgeText and ns.AgeText(math.max(0,time()-t)) or "recorded") or "never scanned" end
function ns.ContextText(key,prof)
	key=key or ns.charKey;local c=ns.db.chars[key] or {};local parts={}
	for _,p in ipairs(ns.PROF_ORDER) do if c.profs and c.profs[p] and (not prof or p==prof) then
		parts[#parts+1]=p.." / "..(ns.RouteOf(key,p)=="easiest" and "Easiest" or "Tested").." / "..ns.StepsAhead(key,p).." step(s)"
	end end
	local snapshot=prof and c.recipes and c.recipes[prof]
	return (ns.CharMailName(key) or c.name or "Unknown")..(key==ns.charKey and " (acting here)" or " (viewing alt; actions use logged-in character)")
		.." | "..table.concat(parts,"; ").." | bags "..age(c.bagsSeen)..", bank "..age(c.bankSeen)..(prof and (", recipes "..age(snapshot and snapshot.when)) or "")
end
function ns.CompactActionContext()
	local p=ns.BuyProf();local c=ns.db.chars[ns.charKey];local r=p and c.recipes and c.recipes[p]
	return (ns.CharMailName(ns.charKey) or c.name).." [acting here]\n"..(p and (p.." / "..(ns.RouteOf(ns.charKey,p)=="easiest" and "Easiest" or "Tested").." / "..ns.StepsAhead(ns.charKey,p).." steps") or (ns.BuyProfLabel() .. " / per-profession routes & steps")).."\nBags "..age(c.bagsSeen).."; bank "..age(c.bankSeen).."\nRecipes "..(p and age(r and r.when) or "see Settings per profession")
end
function ns.PickSellingCharacter()
	local rows={}
	for _,key in ipairs(ns.Chars()) do
		local name=ns.CharMailName(key)
		if name then rows[#rows+1]={cells={name,key},action={text="Pick",tip="Use this exact own character; category switches stay unchanged",fn=function() ns.SetSellingTarget(key);ns.ShowSellingCharacter() end}} end
	end
	ns.Dialog({title="Choose your selling character",sub="Full known own identities. Log in a missing character once first.",cols={{"Full name",280},{"Recorded identity",240}},rows=rows,accept="Close",info=true})
end
local function recovery(label,field)
	local rows={};local settings=ns.db.settings
	for key,value in pairs(settings[field] or {}) do
		rows[#rows+1]={cells={type(key)=="number" and ns.ItemName(key) or tostring(value),tostring(key)},action={text="Undo",tip="Restore this one exclusion/hold",fn=function() settings[field][key]=nil;ns.Changed();ns.ShowSettings() end}}
	end
	ns.Dialog({title=label,sub="Account-local recovery; restore individual entries.",cols={{"Item / recipient",310},{"Key",190}},rows=rows,accept="Close",info=true})
end
function ns.ShowSettings(key,prof)
	key=key or ns.charKey;local settings=ns.db.settings;local rows={}
	local function row(label,value,fn,text) rows[#rows+1]={cells={label,value or ""},action=fn and {text=text or "Edit",tip=label,fn=fn}} end
	row("Selected context",ns.ContextText(key,prof))
	for _,p in ipairs(ns.PROF_ORDER) do if ns.db.chars[key].profs[p] then
		row(p.." route / steps",(ns.RouteOf(key,p)=="easiest" and "Easiest" or "Tested").." / "..ns.StepsAhead(key,p),function()
			local choices={}
			for _,r in ipairs({"easiest","tested"}) do if r=="tested" or ns.EASIEST_GUIDES[p] then choices[#choices+1]={cells={ns.RouteName(r)},action={text="Use",fn=function() ns.SetRoute(key,p,r);ns.ShowSettings(key,p) end}} end end
			for n=1,ns.MAX_STEPS do choices[#choices+1]={cells={n.." selected step(s)"},action={text="Use",fn=function() ns.SetStepsAhead(key,p,n);ns.ShowSettings(key,p) end}} end
			ns.Dialog({title=p.." on "..ns.CharMailName(key),sub="Easiest is a fixed craft-count guide; actual cost, travel and access vary. Both routes remain reserved for donations.",cols={{"Choice",500}},rows=choices,accept="Close",info=true})
		end)
	end end
	local function toggle(label,field,default)
		local enabled=settings[field];if enabled==nil then enabled=default end
		row(label,enabled and "ON" or "OFF",function() settings[field]=not enabled;ns.Changed();if ns.RouteNeedsChanged then ns.RouteNeedsChanged() end;ns.ShowSettings(key,prof) end,"Toggle")
	end
	toggle("Current + next tier reserve (OFF = full route)","tierKeep",true)
	toggle("Friends receive eligible materials","mailFriends",true)
	toggle("Share profession needs","shareNeeds",true)
	toggle("Share native / optional scan prices","sharePrices",true)
	toggle("Automatic native scan on AH open","autoScan",false)
	toggle("Confirm ordinary material mail","mailConfirm",true)
	row("Selling character / independent sale switches",select(2,ns.SellingTarget()) or "OFF / unconfigured",ns.ShowSellingCharacter)
	row("Typed mail recipients","Account-local priority overrides",ns.ShowRecipients)
	row("Persistent requests","Until fulfilled or canceled; inspect age / refresh",ns.ShowRequests)
	for _,entry in ipairs({{"Held items","hold"},{"No-deposit items","noDeposit"},{"Excluded recipients","mailSkip"},{"Excluded selling items","sellingSkip"},{"Excluded gear copies","gearVeto"}}) do row(entry[1],"Restore individually",function() recovery(entry[1],entry[2]) end) end
	row("Position / scale recovery","Only layout; does not clear materials or preferences",function()
		settings.scale={};settings.dock={}
		for _,f in ipairs({"frame","bankPanel","ahPanel","craftPanelPos","mailPanelPos","mailRecipientsPos"}) do settings[f]=nil end
		for _,name in ipairs({"CowCraftFrame","CowCraftBankPanel","CowCraftAHPanel","CowCraftCraftPanel","CowCraftMailPanel","CowCraftMailRecipients","CowCraftSellingCharacter","CowCraftRequests"}) do
			local f=_G[name];if f then f:SetScale(1);f:ClearAllPoints();f:SetPoint("CENTER",UIParent,"CENTER",0,0) end
		end
		if CowCraftFrame then CowCraftFrame:SetSize(760,560) end
		ns.say("Panel positions and scales reset. Reopen panels; docking defaults apply after /reload.")
	end,"Reset")
	if Auctionator and Auctionator.API then row("Optional Auctionator export","Uses the same selected shopping plan",function() if prof then ns.SendToAuctionator(key,prof,false) else ns.say("Choose a profession in the Guide first.") end end,"Export") end
	ns.Dialog({title="CowCraft Settings / Recovery",sub="Changes apply only when you click a row. Existing saved choices and OFF defaults are preserved.",cols={{"Setting / scope",310},{"Value / explanation",370}},rows=rows,accept="Close",info=true})
end
