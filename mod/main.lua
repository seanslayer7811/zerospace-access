-- ZeroSpace Access 0.2. Reads the game's menus with NVDA.
--
-- Every 150 ms the visible widget tree is walked from each on-screen root
-- widget, collecting controls (buttons, tabs, check boxes, sliders, combo
-- boxes, text fields) with the text inside them, and the static text of the
-- screen. Every 50 ms the focused or hovered control is checked and spoken
-- when it changes. F6 turns on browse mode, where Tab and the arrows move
-- keyboard focus between the controls so Enter can press them.
local VERSION="0.2"
local script=debug.getinfo(1,"S").source:gsub("^@","")
local directory=assert(script:match("^(.*[/\\])"),"Cannot locate the mod folder")
local pump=assert(package.loadlib(directory.."ZeroSpaceAccess.dll","luaopen_zsa_pump"))
local command=assert(package.loadlib(directory.."ZeroSpaceAccess.dll","luaopen_zsa_command"))
pump() -- Creates the log folder; nothing else yet.
local base=assert(os.getenv("LOCALAPPDATA")).."/ZeroSpace Access/"

local function log(message)
    local f=io.open(base.."access.log","a")
    if f then f:write(os.date("%H:%M:%S")," ",message,"\n");f:close() end
end
local function packet(kind,text)
    local f=assert(io.open(base.."packet.txt","wb"))
    f:write(kind,"\n",tostring(text or ""));f:close();command()
end
local function clean(value)
    if type(value)=="userdata" then local ok,text=pcall(function()return value:ToString()end);if ok then value=text end end
    local text=tostring(value or "")
    -- A property that does not exist, or an empty text, comes back as an opaque object.
    if text:find("^TrivialObject") then return "" end
    return text:gsub("<[^>]*>",""):gsub("[%c]"," "):gsub("%s+"," "):match("^%s*(.-)%s*$")
end
local lastSpoken=""
local function say(text,queue)
    text=clean(text)
    if text=="" then return end
    local cut=utf8.offset(text,4001);if cut then text=text:sub(1,cut-1) end
    lastSpoken=text;log((queue and "queue: " or "say: ")..text)
    packet(queue and "queue" or "speak",text)
end
-- "CB_Tab_GameMode_C" -> "Tab Game Mode", "WBP_MainMenu_C_3" -> "Main Menu".
local function humanize(name)
    name=tostring(name or ""):match("([^%.:]+)$") or ""
    name=name:gsub("_C$",""):gsub("_%d+$",""):gsub("_C$","")
    name=name:gsub("^[Ww][Bb][Pp]_",""):gsub("^[Uu][Ii]_",""):gsub("^[Bb][Pp]_",""):gsub("^[Cc][Bb]_",""):gsub("^[Ww]_",""):gsub("^[Bb][Tt][Nn]_",""):gsub("^Button_",""):gsub("^Nova",""):gsub("^Ironward","")
    name=name:gsub("_"," "):gsub("(%l)(%u)","%1 %2"):gsub("(%u)(%u%l)","%1 %2"):gsub("(%d)(%a)","%1 %2"):gsub("(%a)(%d)","%1 %2")
    return clean(name)
end

local function valid(obj) return obj and obj:IsValid() end
-- Objects still being constructed (this game builds menu widgets on a worker
-- thread), being destroyed, or that are class defaults and templates are never
-- touched: calling functions on them can crash the game.
local unsafeFlags=0x200|0x400|0x1000|0x8000|0x10000|0x10|0x20  -- NeedInitialization, NeedLoad, NeedPostLoad, BeginDestroyed, FinishDestroyed, ClassDefaultObject, ArchetypeObject
local unsafeInternal=(1<<26)|(1<<27)|(1<<28)|(1<<29)            -- Async, AsyncLoading, Unreachable, PendingKill
local function safe(obj)
    if not (obj and obj:IsValid()) then return false end
    local ok,bad=pcall(function()return obj:HasAnyFlags(unsafeFlags) or obj:HasAnyInternalFlags(unsafeInternal)end)
    return ok and not bad
end
local typePaths={
    Widget="/Script/UMG.Widget",PanelWidget="/Script/UMG.PanelWidget",UserWidget="/Script/UMG.UserWidget",
    WidgetSwitcher="/Script/UMG.WidgetSwitcher",ListViewBase="/Script/UMG.ListViewBase",
    TextBlock="/Script/UMG.TextBlock",RichTextBlock="/Script/UMG.RichTextBlock",
    EditableTextBox="/Script/UMG.EditableTextBox",EditableText="/Script/UMG.EditableText",
    MultiLineEditableText="/Script/UMG.MultiLineEditableText",MultiLineEditableTextBox="/Script/UMG.MultiLineEditableTextBox",
    Button="/Script/UMG.Button",CheckBox="/Script/UMG.CheckBox",Slider="/Script/UMG.Slider",SpinBox="/Script/UMG.SpinBox",
    ComboBoxString="/Script/UMG.ComboBoxString",ComboBoxKey="/Script/UMG.ComboBoxKey",ProgressBar="/Script/UMG.ProgressBar",
    Image="/Script/UMG.Image",
    CommonButtonBase="/Script/CommonUI.CommonButtonBase",CommonRotator="/Script/CommonUI.CommonRotator",
    CommonActivatableWidgetContainer="/Script/CommonUI.CommonActivatableWidgetContainerBase",
    CommonActivatableWidget="/Script/CommonUI.CommonActivatableWidget",
    DynamicEntryBox="/Script/UMG.DynamicEntryBoxBase",
    -- The game's own classes; any that do not exist in this build are ignored.
    NovaFrontendActionButton="/Script/RTS.NovaFrontendActionButton",NovaUILookButton="/Script/RTS.NovaUILookButton",
    NovaRadialButton="/Script/RTS.NovaRadialButton",NovaHeroPortraitButton="/Script/RTS.NovaHeroPortraitButton",
    NovaTutorialButton="/Script/RTS.NovaTutorialButton",NovaTooltipWidget="/Script/RTS.NovaTooltipWidget",
}
local typeClass={}
local classTypes={} -- class address -> set of type names that class satisfies
local function resolveTypes()
    typeClass={};classTypes={}
    for name,path in pairs(typePaths) do
        local ok,c=pcall(StaticFindObject,path)
        if ok and valid(c) then typeClass[name]=c end
    end
    local missing={}
    for name in pairs(typePaths) do if not typeClass[name] then missing[#missing+1]=name end end
    table.sort(missing)
    log("Types resolved; missing: "..(#missing>0 and table.concat(missing,", ") or "none"))
end
local function typesOf(obj)
    local key=obj:GetClass():GetAddress()
    local set=classTypes[key]
    if not set then
        set={}
        for name,c in pairs(typeClass) do if obj:IsA(c) then set[name]=true end end
        set.className=obj:GetClass():GetFName():ToString()
        classTypes[key]=set
    end
    return set
end
local function is(obj,name) return valid(obj) and typesOf(obj)[name]==true end
-- List rows: a control inside one is named together with the row's text
-- ("Sean, Invite"), and a row that no on-screen panel owns is left over in
-- the game's row pool from a list that has closed.
local function isListRow(cls)
    return cls:find("ListItem") or cls:find("List_Item") or cls:find("_Item_C$") or cls:find("Entry_C$") or cls:find("ListEntry")
        or cls:find("TileIcon") or cls:find("LobbyTeamPlayer")
end
-- A name for a list item that has no text on screen (a faction tile is only
-- a picture): the first text found in the item's data, or in the data
-- objects it points to, preferring properties called something like "Name".
local function describeItem(item,depth)
    depth=depth or 0
    local best,any
    pcall(function()
        local cls=item:GetClass()
        while valid(cls) and not best do
            local clsName=cls:GetFName():ToString()
            if clsName=="Object" then break end
            cls:ForEachProperty(function(prop)
                if best then return end
                local ptype=prop:GetClass():GetFName():ToString()
                local pname=prop:GetFName():ToString()
                if ptype=="TextProperty" or ptype=="StrProperty" or ptype=="NameProperty" then
                    local ok,v=pcall(function()return clean(item[pname])end)
                    if ok and v~="" and v~="None" then
                        if pname:find("Name") then best=v elseif not any then any=v end
                    end
                elseif ptype=="ObjectProperty" and depth<1 and not any then
                    local ok,o=pcall(function()return item[pname]end)
                    if ok and valid(o) then
                        local inner=describeItem(o,depth+1)
                        if inner then any=inner end
                    end
                end
            end)
            cls=cls:GetSuperStruct()
        end
    end)
    return best or any
end

-- Role of a widget as spoken, or nil when it is not a control.
local function classify(obj,types)
    local cls=types.className or ""
    if types.EditableTextBox or types.EditableText or types.MultiLineEditableText or types.MultiLineEditableTextBox then return "text field" end
    if types.CheckBox then return "check box" end
    if types.Slider then return "slider" end
    if types.SpinBox then return "spin box" end
    if types.ComboBoxString or types.ComboBoxKey then return "combo box" end
    if types.CommonRotator then return "selector" end
    if types.CommonButtonBase then
        -- The game's check boxes are toggleable CommonUI buttons (W_CB_CheckboxButton_C).
        if cls:lower():find("checkbox") then return "check box" end
        if cls=="HeroSelectEntry_C" then return "option" end -- one hero of the hero picker
        if cls=="W_CB_PerkEntry_C" then return "option" end -- one talent of the talent window
        -- A row of talents is only their holder; the talents in it are the controls.
        if cls=="W_CB_PerkLayerEntry_C" then return nil end
        if isListRow(cls) then return "list item" end -- a replay row, pressed to select it
        -- Faction and difficulty pickers: one of a set, with a selected state.
        if cls:find("Selection") then return "option" end
        if cls:find("Tab") then return "tab" end
        local ok,toggle=pcall(function()return obj.bToggleable end)
        if ok and toggle==true then return "toggle button" end
        return "button"
    end
    if types.Button then
        local okn,fname=pcall(function()return obj:GetFName():ToString()end)
        fname=okn and fname or ""
        -- The dimmed backdrop behind a popup closes it on a click; the popup's
        -- own Close button does the same, so the backdrop is not offered.
        if fname:find("Scrim") or fname:find("Blur") then return nil end
        -- The button face of a row of talents, which only holds them.
        if fname=="InternalRootButtonBase" then
            local holder
            pcall(function()
                local tree=obj:GetOuter()
                local owner=valid(tree) and tree:GetOuter()
                if valid(owner) then holder=owner:GetClass():GetFName():ToString() end
            end)
            if holder=="W_CB_PerkLayerEntry_C" then return nil end
        end
        -- Plain buttons used as a row of tabs (the player profile's BTN_Tab1..6).
        if fname:match("^[Bb][Tt][Nn]_Tab%d") then return "tab" end
        return "button"
    end
    if types.NovaFrontendActionButton or types.NovaUILookButton or types.NovaRadialButton or types.NovaHeroPortraitButton or types.NovaTutorialButton then return "button" end
    if types.UserWidget and cls:find("Button") and not cls:find("Container") and not cls:find("List") then return "button" end
end
-- The data object behind a list row, which the list view selects by.
local entryLibrary=nil
local function listItemOf(entry)
    if entry.item~=nil then return entry.item or nil end
    entry.item=false
    pcall(function()
        if not valid(entryLibrary) then entryLibrary=StaticFindObject("/Script/UMG.Default__UserObjectListEntryLibrary") end
        local item=entryLibrary:GetListItemObject(entry.obj)
        if valid(item) then entry.item=item end
    end)
    return entry.item or nil
end
-- calls.txt: engine calls made on new widgets, for finding which one crashes.
-- Switched on for a few ticks whenever a new panel appears.
local traceCalls=0
local function callTrace(entry,what)
    if traceCalls<=0 then return end
    local f=io.open(base.."calls.txt","a")
    if f then f:write(what," on ",entry.label or "?"," ",entry.name or "?","\n");f:close() end
end
local function state(entry)
    local obj,role=entry.obj,entry.role
    local parts={}
    callTrace(entry,"state "..tostring(role))
    if entry.kind then -- a settings row: the value comes from its own widgets
        if role=="key binding" then
            parts[#parts+1]=(entry.key and entry.key~="") and entry.key or "not bound"
        elseif role=="slider" then
            local text
            if valid(entry.field) then local okf,t=pcall(function()return clean(entry.field:GetText())end);if okf and t~="" then text=t end end
            if not text and valid(entry.slider) then local oks,v=pcall(function()return entry.slider:GetValue()end);if oks and type(v)=="number" then text=string.format("%.4g",v) end end
            local oku,unit=pcall(function()return clean(obj.Unit)end)
            if text then parts[#parts+1]=text..((oku and unit~="") and (" "..(unit=="%" and "percent" or unit)) or "") end
        elseif role=="selector" then
            local okt,t=pcall(function()return clean(obj.SettingValueTextBlock:GetText())end)
            if okt and t~="" then parts[#parts+1]=t end
        elseif role=="combo box" and valid(entry.combo) then
            local okt,t=pcall(function()return clean(entry.combo:GetSelectedOption())end)
            if okt and t~="" then parts[#parts+1]=t end
        elseif role=="text field" and valid(entry.field) then
            local okt,t=pcall(function()return clean(entry.field:GetText())end)
            if okt then parts[#parts+1]=t~="" and t or "blank" end
        elseif role=="check box" and valid(entry.toggle) then
            local okc,sel=pcall(function()return entry.toggle:GetSelected()end)
            if not okc then okc,sel=pcall(function()return entry.toggle:IsChecked()end) end
            if okc then parts[#parts+1]=sel and "checked" or "not checked" end
        end
        return table.concat(parts,", ")
    end
    if entry.tile then
        -- Selected when it is what your player row shows: "Protectorate | Endari".
        local picked=entry.root and entry.root.pickedFaction
        if picked then
            local faction,merc=picked:match("^(.-)%s*|%s*(.-)$")
            local mine=entry.groupName=="Mercenary" and merc or faction
            if mine and entry.label:lower()==mine:lower() then return "selected" end
        end
        return ""
    end
    if role=="list item" then
        local item=listItemOf(entry)
        if item then
            local oks,selected=pcall(function()return entry.listView:BP_GetSelectedItem()end)
            if oks and valid(selected) and selected:GetAddress()==item:GetAddress() then parts[#parts+1]="selected" end
        end
        return table.concat(parts,", ")
    end
    local ok,enabled=pcall(function()return obj:GetIsEnabled()end)
    if ok and enabled==false then parts[#parts+1]="unavailable" end
    local common=is(obj,"CommonButtonBase")
    if common then
        local ok2,interactive=pcall(function()return obj:IsInteractionEnabled()end)
        if ok2 and interactive==false and parts[1]~="unavailable" then parts[#parts+1]="unavailable" end
        local ok3,selected=pcall(function()return obj:GetSelected()end)
        if ok3 and role=="check box" then parts[#parts+1]=selected and "checked" or "not checked"
        elseif ok3 and selected==true then parts[#parts+1]="selected" end
    end
    if role=="check box" and not common then
        local ok4,checked=pcall(function()return obj:IsChecked()end)
        if ok4 then parts[#parts+1]=checked and "checked" or "not checked" end
    elseif role=="slider" or role=="spin box" then
        local ok4,value=pcall(function()return obj:GetValue()end)
        if ok4 and type(value)=="number" then
            local ok5,lo,hi=pcall(function()return obj.MinValue,obj.MaxValue end)
            if ok5 and type(lo)=="number" and type(hi)=="number" and hi>lo and value>=lo and value<=hi then
                parts[#parts+1]=string.format("%.3g, %d percent",value,math.floor((value-lo)/(hi-lo)*100+0.5))
            elseif role=="slider" and value>=0 and value<=1 then parts[#parts+1]=string.format("%d percent",math.floor(value*100+0.5))
            else parts[#parts+1]=string.format("%.4g",value) end
        end
    elseif role=="combo box" then
        local ok4,option=pcall(function()return clean(obj:GetSelectedOption())end)
        if ok4 and option~="" then parts[#parts+1]=option end
    elseif role=="selector" then
        local ok4,text=pcall(function()return clean(obj:GetSelectedText())end)
        if ok4 and text~="" then parts[#parts+1]=text end
    elseif role=="text field" then
        local ok4,password=pcall(function()return obj:GetIsPassword()end)
        if ok4 and password==true then parts[#parts+1]="protected text"
        else
            local ok5,text=pcall(function()return clean(obj:GetText())end)
            if ok5 then parts[#parts+1]=text~="" and text or "blank" end
        end
    end
    return table.concat(parts,", ")
end

-- Spoken names for screens whose class names do not read well.
local screenTitles={
    W_Menu_Frontend_ZS_C="Main menu",
    W_Menu_EarlyAccessWelcome_C="Early Access welcome",
    W_OptionsMenu_C="Settings",
    CoopInfo_Popup_C="Galactic War season info",
    GalaxyMapDetailOverlay_C="Planet details",
    ShipMenu_C="Galactic War ship",
    W_Lobby_MatchSettings_C="Match settings",
    W_Popup_PlayerProfile_C="Player profile",
    W_ConfirmWidget_C="Confirm",
    W_Menu_GameLobby_C="Game lobby",
    HeroSelectWidget_C="Select a hero",
    W_UITutorialPopup_C="Tutorial",
    W_Combat_PerkSelector_C="Talents",
    PrologueNoSharePopup_C="New campaign",
    W_MissionTransition_C="Mission briefing",
}
-- Screens with nothing to read that still need saying when they appear.
local rootAnnouncements={
    CampaignCutsceneVidOverlay_C="Cutscene. Hold Space to skip.",
}
-- "Hero will spawn in 19s" as it should be heard: "in 19 seconds".
local function seconds(text)
    return (text:gsub("(%d+)s%f[%W]",function(n) return n=="1" and "1 second" or (n.." seconds") end))
end
-- Screens inside a match that take the arrow keys while they are up, as a
-- menu would (they are plain widgets, not CommonUI menu layers).
local matchScreens={
    HeroSelectWidget_C=true,
    W_Combat_PerkSelector_C=true, -- the talent window, inside the match HUD
}
-- Match screens that live inside the HUD rather than on their own: each is
-- walked as a screen of its own while it is shown, before the HUD.
local embeddedScreens={W_Combat_PerkSelector_C=true}
-- The game opens the talent window by itself when a talent point comes in.
-- The player decides when to open it: a window nobody asked for (no "/" in
-- the last two seconds) is closed again and the point is announced instead.
local talentUserUntil=0      -- until when an opening counts as asked for
local talentUserOpen=false   -- the window on screen was opened by the player
local talentAutoOpened=false -- the game has just opened it on its own
-- What a screen's controls are called when it opens ("4 heroes").
local countWords={HeroSelectWidget_C="heroes",W_Combat_PerkSelector_C="talents"}
-- What a screen says when it opens, beyond its name, when its own texts
-- are too many to read out.
local screenIntros={
    -- "Game lobby. Total Annihilation, 8 players. Select your faction and mercenary."
    W_Menu_GameLobby_C=function(r)
        local parts={}
        for i,t in ipairs(r.texts) do
            local n=t:match("^(%d+)p$")
            if n and r.texts[i-1] then parts[#parts+1]=r.texts[i-1]..", "..n.." players" end
        end
        for _,t in ipairs(r.texts) do if t:find("^Select your") then parts[#parts+1]=t end end
        if r.pickedFaction then parts[#parts+1]="You have "..r.pickedFaction:gsub("%s*|%s*"," with ") end
        return parts
    end,
    -- "Talents. Level 1. 2 talents." The window shows one level's talents;
    -- its level counts from 0.
    W_Combat_PerkSelector_C=function(r)
        local parts={}
        local ok,level=pcall(function()return r.obj:GetCurrentDisplayedLevel()end)
        if ok and type(level)=="number" then parts[#parts+1]="Level "..math.floor(level+1) end
        -- Talent points to spend, from the talent panel (out parameters come
        -- back filled into the tables passed for them, keyed by name).
        pcall(function()
            local tree=r.obj:GetOuter()
            local panel=valid(tree) and tree:GetOuter()
            if not valid(panel) then return end
            local a,b,c,d={},{},{},{}
            panel:GetTotalSkillpointsData(a,b,c,d)
            local n=tonumber(b["Total Skillpoints Available"])
            if n then parts[#parts+1]=n==0 and "No talent points to spend" or (n==1 and "1 talent point to spend" or (math.floor(n).." talent points to spend")) end
        end)
        return parts
    end,
    -- "New campaign. Touchdown, prologue. Consul Sherman has ordered you…
    -- Difficulty: Normal." The last text is the difficulty chosen.
    PrologueNoSharePopup_C=function(r)
        local t=r.texts
        local parts={}
        local mission,chapter
        for i,x in ipairs(t) do
            if x=="Prologue" or x:find("^Chapter") then chapter=x;mission=t[i-1] end
        end
        if mission and chapter then parts[#parts+1]=mission..", "..chapter:lower() end
        for _,x in ipairs(t) do if #x>60 then parts[#parts+1]=x;break end end
        local last=t[#t]
        if last and #last<20 and last~="Select difficulty" then parts[#parts+1]="Difficulty: "..last end
        return parts
    end,
    -- "Select a hero. Hero will spawn in 19 seconds. 4 heroes."
    HeroSelectWidget_C=function(r)
        local parts={}
        for _,t in ipairs(r.texts) do if t:lower()~=r.title:lower() then parts[#parts+1]=seconds(t) end end
        return parts
    end,
}
-- Popups in the order they appeared; the newest takes the arrow keys.
local popupOrder,popupSeq={},0
local tileLogged=false
local anchorLogged=false
-- Faction classes whose names differ from what the game shows (the Learn
-- tab and the faction overview use these names).
local factionNames={
    Legion="The Legion",
    Xol="The Xol",
    Kingdom="Cha'Kru Kingdom",
}
-- How a list's rows read, by row class, when their bare texts are unclear.
local rowFormats={
    -- Map name, player count, mode: "Canyon, 2 players, 1v1". A mode that
    -- repeats the map's name ("Survival, Survival") is said once.
    CB_HostGameListEntry_C=function(t)
        if #t>=3 then
            local text=t[1]..", "..t[2]..(t[2]=="1" and " player" or " players")
            if t[3]:lower()~=t[1]:lower() then text=text..", "..t[3] end
            return text
        end
    end,
}
-- Results of the last tree walk.
local roots={}          -- root widgets seen since start, refreshed by FindAllOf and NotifyOnNewObject
local controls={}       -- {obj,name,label,role,root,rootName}
local texts={}          -- static texts per root name, in paint order
local rootsVisible={}   -- rootName -> {name,obj,controls,texts,popup}
local rootOrder={}
local screen=""         -- root the user is in
local announcedRoots={}
local scanError=0
local pendingDump=false

local function textOf(obj)
    local ok,text=pcall(function()return clean(obj:GetText())end)
    return ok and text or ""
end
-- Your own player name in the lobby, to tell your slot from the others.
local function lobbyLocalName(lobby)
    local name
    pcall(function()
        local ps=lobby.LocalNovaPlayerState
        if valid(ps) then name=clean(ps:GetPlayerName()) end
    end)
    return name
end
local function parentKeyOf(obj)
    local ok,key=pcall(function()local p=obj:GetParent();return valid(p) and p:GetAddress() or 0 end)
    return ok and key or 0
end
local function traverse()
    local found={controls={},roots={},order={}}
    local seen={}
    local rootOf={} -- user widget address -> the root entry it was reached from
    local stack={} -- controls currently enclosing the walk
    local listAnchors={} -- list view address -> where its rows belong in its panel
    local anchorSeq=0 -- order the lists were reached in, for lists at the same place
    local widgetStack={} -- class names of the user widgets enclosing the walk
    local rowStack={} -- list rows enclosing the walk: {texts={}}
    -- Decides what a settings row is from the controls inside it.
    local function finalizeRow(row,rootEntry)
        local function child(roleWanted,namePattern)
            for _,c in ipairs(row.children) do
                if (not roleWanted or c.role==roleWanted) and (not namePattern or c.fname:find(namePattern)) then return c.obj end
            end
        end
        local kind=row.kind
        if kind=="Hotkey" then
            -- A hotkey row holds the action's name and its key. A row with one
            -- all-caps text is a section heading, not a binding.
            -- A binding with no key ("Open talent tree") has only its name:
            -- the row's data says whether it is a heading.
            local texts=row.labels
            local header
            pcall(function()
                if not valid(entryLibrary) then entryLibrary=StaticFindObject("/Script/UMG.Default__UserObjectListEntryLibrary") end
                local item=entryLibrary:GetListItemObject(row.obj)
                if valid(item) then header=item.IsHeader==true end
            end)
            if header==nil then header=#texts<=1 and (texts[1] or "")==(texts[1] or ""):upper() end
            if header or #texts==0 then
                if texts[1] then rootEntry.heading=texts[1] end
                return
            end
            row.role="key binding";row.action=texts[1];row.key=texts[2]
            row.button=child("button")
            found.controls[#found.controls+1]=row
            rootEntry.controls[#rootEntry.controls+1]=row
            return
        end
        if kind=="Slider" then row.role="slider";row.slider=child("slider");row.field=child("text field")
        elseif kind=="Discrete" then row.role="selector";row.prev=child(nil,"Previous");row.next=child(nil,"Next")
        elseif kind=="Dropdown" then row.role="combo box";row.combo=child("combo box")
        elseif kind=="Textbox" then row.role="text field";row.field=child("text field")
        elseif kind:find("Toggle") or kind:find("Check") then row.role="check box";row.toggle=child("check box") or child("toggle button") or child("button")
        elseif #row.children==1 then row.role=row.children[1].role;row.inner=row.children[1].obj
        else
            -- An unknown kind of row with several controls: offer them one by one.
            for _,c in ipairs(row.children) do
                local e={obj=c.obj,name=c.obj:GetFullName(),role=c.role,root=rootEntry,labels={},images={},depth=row.depth+1,parent=parentKeyOf(c.obj),heading=row.heading}
                found.controls[#found.controls+1]=e;rootEntry.controls[#rootEntry.controls+1]=e
            end
            return
        end
        found.controls[#found.controls+1]=row
        rootEntry.controls[#rootEntry.controls+1]=row
    end
    local visit
    -- Walks one list row. A row with only text (the Host Game map list) is
    -- one list item: its texts are its label, and pressing selects it.
    -- Rows the walk only finds afterwards, as parentless widgets, are put back
    -- where their list sits in the panel (the Host game map list goes after its
    -- sort buttons, not after the chat bar at the end).
    local function placeRows(rootEntry,listView,first)
        local anchor=valid(listView) and listAnchors[listView:GetAddress()]
        if not anchor or anchor.root~=rootEntry then return end
        for i=first,#rootEntry.controls do anchor.items[#anchor.items+1]=rootEntry.controls[i] end
        for i=#rootEntry.controls,first,-1 do rootEntry.controls[i]=nil end
    end
    -- Whether a list view shows this row widget now. Unknown (the list's
    -- rows could not be read) counts as shown.
    local displayedSets={}
    local function isDisplayed(listView,row)
        local key=listView:GetAddress()
        local set=displayedSets[key]
        if not set then
            set={}
            pcall(function()
                local ws=listView:GetDisplayedEntryWidgets()
                if type(ws)=="table" then
                    for _,e in ipairs(ws) do
                        local ok,w=pcall(function()return e:get()end)
                        w=(ok and w) or e
                        if valid(w) then set[w:GetAddress()]=true end
                    end
                else ws:ForEach(function(_,e) local w=e:get();if valid(w) then set[w:GetAddress()]=true end end) end
            end)
            displayedSets[key]=set
        end
        return next(set)==nil or set[row:GetAddress()]==true
    end
    local function visitRow(row,listView,depth,rootEntry,deferred)
        local controlsBefore,textsBefore,seqBefore=#rootEntry.controls,#rootEntry.texts,anchorSeq
        visit(row,depth,rootEntry)
        if deferred and not valid(listView) then
            pcall(function()
                local lib=StaticFindObject("/Script/UMG.Default__UserListEntryLibrary")
                local lv=lib:GetOwningListView(row)
                if valid(lv) then listView=lv end
            end)
        end
        if #rootEntry.controls~=controlsBefore then
            -- Talents are numbered within their own list ("1 of 2"), and
            -- picked through the row of talents that holds that list.
            if valid(listView) then
                for i=controlsBefore+1,#rootEntry.controls do
                    local c=rootEntry.controls[i]
                    if c.perk then c.parent=listView:GetAddress();c.listView=listView end
                end
            end
            -- A row with its own buttons (a friend's Invite and View Profile).
            if deferred then
                -- A row its list no longer holds an item for is an old copy
                -- (the lobby keeps one each time it rebuilds a player's row).
                local okl,data=pcall(function()
                    if not entryLibrary or not valid(entryLibrary) then entryLibrary=StaticFindObject("/Script/UMG.Default__UserObjectListEntryLibrary") end
                    return entryLibrary:GetListItemObject(row)
                end)
                -- So is a row the list no longer shows (the hotkey list keeps the
                -- rows of the category shown before, still holding their items).
                if (okl and not valid(data)) or (valid(listView) and not isDisplayed(listView,row)) then
                    for i=#rootEntry.controls,controlsBefore+1,-1 do rootEntry.controls[i]=nil end
                    for i=#rootEntry.texts,textsBefore+1,-1 do rootEntry.texts[i]=nil;rootEntry.textEntries[i]=nil end
                    -- Lists inside the old copy go with it.
                    for addr,a in pairs(listAnchors) do if a.seq>seqBefore then listAnchors[addr]=nil end end
                    return
                end
                placeRows(rootEntry,listView,controlsBefore+1)
            end
            return
        end
        local pictureOnly=#rootEntry.texts<=textsBefore
        if pictureOnly and not row:GetClass():GetFName():ToString():find("TileIcon") then return end
        if not valid(listView) then
            pcall(function()
                local lib=StaticFindObject("/Script/UMG.Default__UserListEntryLibrary")
                local lv=lib:GetOwningListView(row)
                if valid(lv) then listView=lv end
            end)
        end
        if not valid(listView) then return end
        -- A list the game keeps but does not show (the lobby's OLD_FactionTileView).
        local okv,shown=pcall(function()return listView:IsVisible()end)
        if okv and not shown then return end
        local labels={}
        for i=#rootEntry.texts,textsBefore+1,-1 do
            table.insert(labels,1,table.remove(rootEntry.texts,i))
            table.remove(rootEntry.textEntries,i)
        end
        local item={obj=row,name=row:GetFullName(),role="list item",root=rootEntry,labels=labels,images={},depth=depth,
            parent=listView:GetAddress(),listView=listView,heading=rootEntry.heading}
        -- A row the list no longer holds an item for is left over from an
        -- earlier visit to this screen: it is neither read nor offered.
        if not listItemOf(item) then return end
        local lvName=listView:GetFName():ToString()
        if pictureOnly then
            -- A faction or mercenary tile: named from its data, one of a set.
            -- The lobby's tile data points at the faction's class
            -- (Faction_Protectorate_C), whose name is the faction's.
            local data=listItemOf(item)
            local name
            pcall(function()
                local deck=data.DeckConfigInfo
                if valid(deck) then
                    local cls=deck:GetClass():GetFName():ToString()
                    name=humanize(cls:gsub("^Faction_",""):gsub("^Merc_",""):gsub("^Mercenary_",""))
                    name=factionNames[name] or name
                    item.deckClass=cls
                end
            end)
            name=name or describeItem(data)
            if not name then
                if not tileLogged then tileLogged=true;log("Faction tile without a name: "..tostring(row:GetFullName())) end
                return
            end
            item.labels={name};item.role="option";item.tile=true
            item.groupName=lvName:find("Merc") and "Mercenary" or "Faction"
        end
        rootEntry.controls[#rootEntry.controls+1]=item
        if deferred then placeRows(rootEntry,listView,#rootEntry.controls) end
    end
    visit=function(obj,depth,rootEntry)
        if depth>64 or not safe(obj) then return end
        local key=obj:GetAddress()
        if seen[key] then return end
        seen[key]=true
        local okVisible,shown=pcall(function()return obj:IsVisible()end)
        if not okVisible or not shown then return end
        local types=typesOf(obj)
        -- A separator in a tab row is a gap, not a control; nothing inside it is either.
        if types.CommonButtonBase and (types.className or ""):find("Separator") then return end
        local listRow=types.UserWidget and isListRow(types.className or "")
        if types.UserWidget then rootOf[key]=rootEntry;widgetStack[#widgetStack+1]=types.className end
        if listRow then
            local row={texts={}}
            -- A lobby player row belongs to a team box: its controls are
            -- announced under the team's name ("Team 03").
            if (types.className or ""):find("LobbyTeamPlayer") then
                pcall(function()
                    local tree=obj:GetOuter()
                    local box=valid(tree) and tree:GetOuter()
                    if valid(box) then
                        local t=clean(box.TeamName:GetText())
                        if t~="" then row.group=t end
                    end
                end)
            end
            rowStack[#rowStack+1]=row
        end
        local role=classify(obj,types)
        local entry
        local outer=stack[#stack]
        -- A settings row (W_OptionsMenuSetting_Slider_C and friends) is one
        -- control: its name, value and buttons are read and worked together.
        local rowKind=types.UserWidget and ((types.className or ""):match("OptionsMenuSetting_(%a+)") or ((types.className or ""):find("BindHotKey") and "Hotkey") or nil)
        if rowKind then
            entry={obj=obj,name=obj:GetFullName(),role="row",kind=rowKind,root=rootEntry,labels={},images={},children={},depth=depth,parent=parentKeyOf(obj),heading=rootEntry.heading}
            stack[#stack+1]=entry
        elseif role and outer and outer.role=="row" then
            outer.children[#outer.children+1]={obj=obj,role=role,fname=obj:GetFName():ToString()}
        elseif role then
            -- A button inside a button is the same control (CommonUI buttons wrap an inner Button).
            local pressable=role=="button" or role=="tab" or role=="toggle button" or role=="option"
            if not (outer and pressable and (outer.role=="button" or outer.role=="tab" or outer.role=="toggle button" or outer.role=="check box" or outer.role=="option")) then
                entry={obj=obj,name=obj:GetFullName(),role=role,root=rootEntry,labels={},images={},depth=depth,parent=parentKeyOf(obj),heading=rootEntry.heading,rowContext=rowStack[#rowStack]}
                found.controls[#found.controls+1]=entry
                rootEntry.controls[#rootEntry.controls+1]=entry
                stack[#stack+1]=entry
                if types.className=="HeroSelectEntry_C" then entry.hero=true end
                if types.className=="W_CB_PerkEntry_C" then entry.perk=true end
            elseif types.Button and not outer.inner then
                -- The plain Button inside a CommonUI button is the widget that
                -- takes keyboard focus and reacts to Enter.
                outer.inner=obj
            end
        end
        if types.TextBlock or types.RichTextBlock then
            local text=textOf(obj)
            if text~="" then
                local owner=stack[#stack]
                if owner then owner.labels[#owner.labels+1]=text
                else
                    rootEntry.texts[#rootEntry.texts+1]=text
                    local row=rowStack[#rowStack]
                    if row then
                        row.texts[#row.texts+1]=text
                        -- "Protectorate | Endari": the faction and mercenary a player has picked.
                        if text:find(" | ",1,true) and row.group and not rootEntry.pickedFaction then rootEntry.pickedFaction=text end
                    end
                    -- Remembered with its panel, so a text sitting beside a
                    -- nameless button can become that button's label.
                    rootEntry.textEntries[#rootEntry.textEntries+1]={text=text,parent=parentKeyOf(obj),widget=widgetStack[#widgetStack]}
                    -- A short text on its own is the heading of what follows ("Camera").
                    if #text<=32 and text:find("%a") and not text:find("[%.%%:]") then rootEntry.heading=text end
                end
            end
        elseif types.Image then
            -- An icon's name ("Icon_Refresh") or its texture's name is the last
            -- resort for a button with no text.
            local owner=stack[#stack]
            if owner then
                owner.images[#owner.images+1]=obj:GetFName():ToString()
                pcall(function()
                    local texture=obj.Brush.ResourceObject
                    if valid(texture) then owner.images[#owner.images+1]=texture:GetFName():ToString() end
                end)
            end
        end
        if types.UserWidget then
            local ok,root=pcall(function()return obj.WidgetTree.RootWidget end)
            if ok then visit(root,depth+1,rootEntry) end
        end
        if types.WidgetSwitcher then
            local ok,active=pcall(function()return obj:GetChildAt(obj:GetActiveWidgetIndex())end)
            if ok then visit(active,depth+1,rootEntry) end
        elseif types.PanelWidget then
            local ok,count=pcall(function()return obj:GetChildrenCount()end)
            if ok then for i=0,count-1 do local ok2,child=pcall(function()return obj:GetChildAt(i)end);if ok2 then visit(child,depth+1,rootEntry) end end end
        end
        if types.DynamicEntryBox then
            -- Entries made at runtime (the hero buttons of the hero picker),
            -- which are not children in the widget tree.
            pcall(function()
                -- The array comes back as a Lua table of parameter wrappers,
                -- each holding the entry widget.
                local all=obj:GetAllEntries()
                local list={}
                if type(all)=="table" then
                    for _,e in ipairs(all) do
                        local ok,w=pcall(function()return e:get()end)
                        list[#list+1]=(ok and w) or e
                    end
                else all:ForEach(function(_,e) list[#list+1]=e:get() end) end
                for _,e in ipairs(list) do if valid(e) then visit(e,depth+1,rootEntry) end end
            end)
        end
        if types.CommonActivatableWidgetContainer then
            local ok,active=pcall(function()return obj:GetActiveWidget()end)
            if ok then visit(active,depth+1,rootEntry) end
        end
        if types.ListViewBase then
            anchorSeq=anchorSeq+1
            listAnchors[obj:GetAddress()]={root=rootEntry,index=#rootEntry.controls,items={},seq=anchorSeq}
            local rows={}
            pcall(function()
                obj:GetDisplayedEntryWidgets():ForEach(function(_,element)
                    local row=element:get()
                    if valid(row) then rows[#rows+1]=row end
                end)
            end)
            for _,row in ipairs(rows) do visitRow(row,obj,depth+1,rootEntry) end
        end
        if entry then
            stack[#stack]=nil
            if entry.role=="row" then finalizeRow(entry,rootEntry) end
            -- A talent is named by its name alone; its effect and hotkey are its description.
            if entry.perk then
                local function field(n) local ok,t=pcall(function()return clean(obj[n]:GetText())end);return ok and t or "" end
                local name=field("TB_PerkName")
                if name~="" then entry.labels={name} end
                entry.perkDesc=field("TB_PerkDescription2")
                entry.perkKey=field("TB_Hotkey")
            end
        end
        if types.UserWidget then widgetStack[#widgetStack]=nil end
        if listRow then
            local row=rowStack[#rowStack]
            rowStack[#rowStack]=nil
            -- Every lobby slot other than your own gets "Move to this slot":
            -- the keyboard way to change team (on screen it is drag and drop).
            if row.group and (types.className or ""):find("LobbyTeamPlayer") then
                local localName=lobbyLocalName(rootEntry.obj)
                if row.texts[1] and row.texts[1]~=localName then
                    local move={obj=obj,name=obj:GetFullName().."#move",role="button",root=rootEntry,labels={"Move to this slot"},images={},
                        depth=depth,parent=parentKeyOf(obj),rowContext=row,virtual="move"}
                    rootEntry.controls[#rootEntry.controls+1]=move
                end
                if row.texts[1]==localName then row.you=true end
            end
        end
    end
    -- A CommonUI activatable widget that is not activated is off screen even
    -- when its visibility says otherwise (the Galactic War panels stay loaded
    -- behind the other tabs).
    local function activated(root)
        if not is(root,"CommonActivatableWidget") then return true end
        local ok,active=pcall(function()return root:IsActivated()end)
        return not ok or active~=false
    end
    local function addRoot(root,floating)
        if seen[root:GetAddress()] then return end
        local name=root:GetFullName()
        local cls=root:GetClass():GetFName():ToString()
        local rootEntry={name=name,class=cls,title=screenTitles[cls] or humanize(cls):gsub("^Menu ",""),obj=root,controls={},texts={},textEntries={},floating=floating,
            activatable=is(root,"CommonActivatableWidget"),active=activated(root),
            popup=(cls:find("Popup") or cls:find("Dialog") or cls:find("Modal") or cls:find("Confirm") or cls:find("Prompt") or cls:find("MessageBox") or cls:find("Welcome") or matchScreens[cls])~=nil,
            noise=(cls:find("Notification") or cls:find("Toast") or cls:find("Cursor") or cls:find("Tooltip") or cls:find("Loading") or cls:find("Fade") or cls:find("Debug") or cls:find("Transition") or cls:find("DialogHolder"))~=nil}
        -- The mission briefing ("Press any key to continue") is read in full,
        -- though its class is named a transition.
        if cls=="W_MissionTransition_C" then rootEntry.noise=false;rootEntry.popup=true end
        if rootEntry.noise then rootEntry.popup=false end
        visit(root,1,rootEntry)
        -- A floating widget with nothing to press is decoration (the campaign
        -- map alone has eighty node overlays); only popups keep their text.
        if floating and #rootEntry.controls==0 and not rootEntry.popup then return end
        -- A panel named after its layout ("Container 03 BG Material") is better
        -- called by its heading: the first short text inside it.
        if not screenTitles[cls] and (cls:find("Container") or cls:find("BGMaterial") or cls:find("Panel") or cls:find("Frame") or cls:find("Page")) then
            for _,t in ipairs(rootEntry.texts) do
                if #t<=40 and t:find("%a") then rootEntry.title=t;break end
            end
        end
        found.roots[name]=rootEntry;found.order[#found.order+1]=name
    end
    -- A screen inside the HUD (the talent window) that is shown all the way
    -- up to a widget in the viewport is walked first, as a screen of its own;
    -- the HUD's walk then passes over it.
    local anyEmbedded=false
    for _,w in ipairs(roots) do
        if safe(w) then
            local okc,cls=pcall(function()return w:GetClass():GetFName():ToString()end)
            if okc and embeddedScreens[cls] then
                local okv,shown=pcall(function()
                    local p=w
                    for _=1,40 do
                        if not p:IsVisible() then return false end
                        local parent=p:GetParent()
                        if valid(parent) then p=parent
                        else
                            -- The top of a widget's own tree: on to the widget that owns the tree.
                            local tree=p:GetOuter()
                            local owner=valid(tree) and tree:GetClass():GetFName():ToString()=="WidgetTree" and tree:GetOuter()
                            if not valid(owner) or not is(owner,"UserWidget") then return p:IsInViewport() end
                            if owner:IsInViewport() then return owner:IsVisible() end
                            p=owner
                        end
                    end
                    return false
                end)
                if okv and shown then
                    anyEmbedded=true
                    if cls~="W_Combat_PerkSelector_C" or talentUserOpen or os.clock()<talentUserUntil then
                        if cls=="W_Combat_PerkSelector_C" then talentUserOpen=true end
                        addRoot(w,false)
                    else talentAutoOpened=true end
                end
            end
        end
    end
    if not anyEmbedded then talentUserOpen=false end
    -- Roots added to the viewport first, in the order the game created them.
    local floating={}
    for _,root in ipairs(roots) do
        if safe(root) then
            local ok,inViewport=pcall(function()return root:IsInViewport()end)
            if ok and inViewport then addRoot(root,false)
            else
                -- A visible user widget with no UMG parent that has been laid out
                -- (non-zero desired size) is on screen some other way: pushed onto a
                -- CommonUI stack, created into a slot at runtime, or drawn by a widget
                -- component in the menu scene. Walk it as a root of its own.
                local ok2,isFloating=pcall(function()
                    if not root:IsVisible() or valid(root:GetParent()) then return false end
                    local size=root:GetDesiredSize()
                    return size.X>0 and size.Y>0
                end)
                if ok2 and isFloating then floating[#floating+1]=root end
            end
        end
    end
    -- Objects are named with a counter that runs downwards, so a higher number
    -- means created earlier: list rows come out in the order the game made them.
    table.sort(floating,function(a,b)
        local na=tonumber((a:GetFName():ToString():match("_(%d+)$"))) or 0
        local nb=tonumber((b:GetFName():ToString():match("_(%d+)$"))) or 0
        return na>nb
    end)
    for _,root in ipairs(floating) do
        -- A floating widget created by a panel that is on screen (list rows,
        -- content slotted in at runtime) belongs to that panel: it is walked
        -- as part of it, in order. Anything else is a root of its own.
        local owner
        pcall(function()
            local outer=root:GetOuter()
            if valid(outer) and outer:GetClass():GetFName():ToString()=="WidgetTree" then outer=outer:GetOuter() end
            if valid(outer) then owner=rootOf[outer:GetAddress()] end
        end)
        -- One that belongs to a panel which is not on screen (the faction
        -- overview of a tab that is not selected) is skipped with it.
        local hiddenOwner=false
        if not owner then
            pcall(function()
                local tree=root:GetOuter()
                if valid(tree) and tree:GetClass():GetFName():ToString()=="WidgetTree" then
                    local panel=tree:GetOuter()
                    if valid(panel) and is(panel,"UserWidget") then hiddenOwner=true end
                end
            end)
        end
        local rootClass=root:GetClass():GetFName():ToString()
        local rowClass=isListRow(rootClass)
        -- A tooltip the game keeps made (the hero picker's hero cards) is
        -- read with its button, not as part of the panel.
        if rootClass:find("Tooltip") then
        elseif owner and rowClass then visitRow(root,nil,2,owner,true)
        elseif owner then visit(root,2,owner)
        elseif not rowClass and not hiddenOwner then addRoot(root,true) end
    end
    -- Put the late rows in at their lists' places, the furthest first so the
    -- earlier places keep their positions.
    local anchors={}
    for addr,a in pairs(listAnchors) do
        if #a.items>0 then
            anchors[#anchors+1]=a
            -- Rows come out in the order the game created them, which after a
            -- sort is not the order on screen: list items go by their index in the list.
            local lv=a.items[1].listView
            local position={}
            for i,item in ipairs(a.items) do
                local idx
                if item.role=="list item" and valid(lv) then
                    pcall(function()idx=lv:GetIndexForItem(listItemOf(item))end)
                end
                position[item]=(type(idx)=="number" and idx>=0) and idx or (100000+i)
            end
            table.sort(a.items,function(x,y)return position[x]<position[y] end)
        end
    end
    -- Lists at the same place (one team box after another) keep the order
    -- they were reached in: the later one goes in first, so it ends up after.
    table.sort(anchors,function(a,b)
        if a.index~=b.index then return a.index>b.index end
        return a.seq>b.seq
    end)
    -- A list inside a row that was itself moved (an HUD list in a list row)
    -- can point past the end of its panel's controls: it then goes at the end.
    for _,a in ipairs(anchors) do
        if a.index>#a.root.controls and not anchorLogged then
            anchorLogged=true
            pcall(function()log("List placed at the end of "..a.root.class..": "..a.items[1].listView:GetFullName().." ("..a.index.." > "..#a.root.controls..")")end)
        end
        for i,item in ipairs(a.items) do table.insert(a.root.controls,math.min(a.index+i,#a.root.controls+1),item) end
    end
    -- Team boxes stand in two columns (01, 03, 05… then 02, 04…); they are
    -- read in team number order instead.
    for _,name in ipairs(found.order) do
        local list=found.roots[name].controls
        local places,teamControls={},{}
        for i,c in ipairs(list) do
            local n=c.rowContext and c.rowContext.group and tonumber(c.rowContext.group:match("(%d+)"))
            if n then places[#places+1]=i;teamControls[#teamControls+1]={c=c,n=n,i=i} end
        end
        if #teamControls>1 then
            table.sort(teamControls,function(a,b) if a.n~=b.n then return a.n<b.n end return a.i<b.i end)
            for k,p in ipairs(places) do list[p]=teamControls[k].c end
        end
    end
    -- The browse order is each panel's controls in turn.
    found.controls={}
    for _,name in ipairs(found.order) do
        for _,c in ipairs(found.roots[name].controls) do found.controls[#found.controls+1]=c end
    end
    -- A popup on screen is modal: it comes first, and only its controls are
    -- offered to browse mode while it is open. The same goes for an activated
    -- CommonUI layer (Settings, the season info panel): CommonUI activates the
    -- layer that takes input, while the main screen underneath stays inactive.
    -- When popups stack (match settings, then a confirmation on top), only
    -- the newest takes the arrow keys: it is the one the player has to answer.
    local popups,others,popupControls={},{},{}
    for _,name in ipairs(found.order) do
        local r=found.roots[name]
        if r.activatable and r.active and #r.controls>0 then r.popup=true end
        if r.popup then
            popups[#popups+1]=name
            if not popupOrder[name] then popupSeq=popupSeq+1;popupOrder[name]=popupSeq end
        else others[#others+1]=name end
    end
    table.sort(popups,function(a,b)return popupOrder[a]>popupOrder[b] end)
    -- A popup with nothing to press (the tutorial's hint box) is read out
    -- but cannot take the arrows from one that has controls.
    for _,n in ipairs(popups) do
        if #found.roots[n].controls>0 then popupControls=found.roots[n].controls;break end
    end
    if #popups>0 then
        found.order={}
        for _,n in ipairs(popups) do found.order[#found.order+1]=n end
        for _,n in ipairs(others) do found.order[#found.order+1]=n end
        found.controls=popupControls
    end
    return found
end
-- widgets.txt: every visible parentless user widget, for working out where a
-- menu's content lives when the walk does not reach it.
local function diagnose()
    local f=io.open(base.."widgets.txt","w")
    if not f then return end
    f:write(os.date("%H:%M:%S")," ",#roots," user widgets known\n")
    for _,w in ipairs(roots) do
        pcall(function()
            if not safe(w) then return end
            -- Name first and flush, so a crash in a later call names the widget.
            f:write(w:GetClass():GetFName():ToString()," ",w:GetFName():ToString());f:flush()
            if not w:IsVisible() then f:write(" hidden\n");return end
            local hasParent=valid(w:GetParent())
            local inViewport=w:IsInViewport()
            if hasParent and not inViewport then f:write(" child\n");return end
            local outer=w:GetOuter()
            local outerClass=valid(outer) and outer:GetClass():GetFName():ToString() or "none"
            f:write(string.format(" viewport=%s parent=%s outer=%s",tostring(inViewport),tostring(hasParent),outerClass));f:flush()
            local size=w:GetDesiredSize()
            f:write(string.format(" desired=%.0fx%.0f\n",size.X,size.Y))
        end)
    end
    pcall(function()
        for _,c in ipairs(FindAllOf("CommonActivatableWidgetContainerBase") or {}) do
            if valid(c) then
                local active=c:GetActiveWidget()
                f:write(string.format("CONTAINER %s visible=%s active=%s\n",c:GetFullName(),tostring(c:IsVisible()),valid(active) and active:GetClass():GetFName():ToString() or "none"))
            end
        end
    end)
    pcall(function()
        for _,c in ipairs(FindAllOf("WidgetComponent") or {}) do
            if valid(c) then
                local w=c.Widget
                f:write(string.format("COMPONENT %s widget=%s\n",c:GetFullName(),valid(w) and w:GetClass():GetFName():ToString() or "none"))
            end
        end
    end)
    f:close()
end
-- Spoken names for controls whose object names do not read well.
local labelFixes={
    ["ETB Chat Input"]="Chat message",
    ["Minimize Button"]="Minimize chat",
    ["Session Search Text Box"]="Search games",
    ["Player Profile Icon"]="Player profile",
    ["Pip Strip Button"]="News slides",
    ["Carousel Pip Button"]="News slide",
    ["Click Button"]="Open news item",
    ["GW Scrim Close"]="Close",
    ["x esc"]="Close",
    ["<"]="Previous",
    [">"]="Next",
    ["KEY Planet"]="Planet key",
    ["KEY Mastery"]="Mastery key",
    ["KEY Shops"]="Shops key",
    ["Faction Tile Image"]="Faction",
    ["Portrait Alliance Button"]="Alliance portrait",
    ["Compact Expand"]="Expand",
    ["Search Using Go Server"]="Search using Go server",
    ["esc — back"]="Back",
    ["Esc Close"]="Back",
    ["Advanced Toggle Button"]="Advanced settings",
    ["Category Dropdown"]="Category",
    ["Profiles"]="Hotkey profile",
    ["Close - Esc"]="Close",
    ["Search hotkeys..."]="Search hotkeys",
    ["Search settings..."]="Search settings",
    ["Title Edit"]="Change title",
    ["Portrait Edit Key"]="Change portrait",
    ["Followers Cell"]="Followers",
    ["Following Cell"]="Following",
}
-- Names for nameless buttons, by the panel that owns them and the widget's own name.
local widgetLabels={
    ["W_Lobby_MatchSettings_C/Button_135"]="Close",
    -- Game lobby
    ["W_AIFactionSelection_C/AICombo"]="Faction",
    ["W_AIMercSelection_C/AICombo"]="Mercenary",
    ["W_AIDifficulty_C/AICombo"]="Difficulty",
    ["W_ColorPicker_C/ColorComboBox"]="Color",
    ["W_Lobby_Mutators_C/AddMutatorButton"]="Add mutator",
    ["W_LobbyTeamPlayer_C/DisableSlotButton"]="Open or close this slot",
    ["W_LobbyTeamPlayer_C/MoveToSlotButton"]="Move here",
    ["W_LobbyTeamPlayer_C/PlayerProfileButton_NEW"]="Profile",
    ["W_LobbyTeamPlayer_C/W_CB_CheckboxButton"]="Ready",
    ["W_Menu_GameLobby_C/CarouselClickButton"]="Next map picture",
    ["W_Lobby_ChatBox_C/EditableText"]="Lobby chat message",
}
-- Controls the arrows skip because another control does the same job: the
-- lobby's ◀ ▶ buttons around a drop-down that Left and Right already change.
local redundant={
    Btn_AIFacPrev=true,Btn_AIFacNext=true,Btn_AIMercPrev=true,Btn_AIMercNext=true,Btn_AIDiffPrev=true,Btn_AIDiffNext=true,
}
-- Names that say nothing about the control.
local function generic(name)
    local n=name:lower():gsub("%s*%d+$","")
    return n=="" or n=="button" or n=="btn" or n=="image" or n=="icon" or n=="border" or n=="root" or n=="common button" or n=="box" or n=="widget"
end
-- Tidies text for speech: sort arrows, and ALL CAPS labels NVDA would spell out.
-- keepCase leaves the first letter alone: a label that starts with a
-- player's name ("seanslayer1187, Ready").
local function speakable(text,keepCase)
    text=clean(text):gsub("↑",", sorted ascending"):gsub("↓",", sorted descending"):gsub("%s*//%s*",", ")
    if #text>=4 and text==text:upper() and text:find("%a") then
        text=text:lower():gsub("^%l",string.upper)
        text=text:gsub("%f[%a]ai%f[%A]","AI"):gsub("%f[%a]zs%f[%A]","ZS")
    end
    if keepCase then return text end
    return (text:gsub("^%l",string.upper))
end
-- Column headers of the game's tables: pressing one sorts the list by it.
local sortHeaders={
    Button_MapName=true,Button_PlayerCount=true,Button_GameMode=true,
    Button_ReplayName=true,Button_Date=true,Button_Duration=true,
}
local baseLabel
local function labelOf(entry)
    local label=baseLabel(entry)
    entry.ownLabel=label -- without the row's name, which can change (Relaxed A.I. becomes Adaptive A.I.)
    local okn,fname=pcall(function()return entry.obj:GetFName():ToString()end)
    if okn and sortHeaders[fname] then label="Sort by "..label end
    -- A control in a list row is named with the row: "Sean, Invite".
    local row=entry.rowContext
    if row and row.texts[1] then
        local name=row.texts[1]
        if name~=label and not label:find(name,1,true) then label=name..", "..label end
        -- A lobby player's profile button also says what they picked.
        if okn and fname=="PlayerProfileButton_NEW" then
            for _,t in ipairs(row.texts) do
                if t:find(" | ",1,true) then label=label..", "..t:gsub("%s*|%s*"," with ") end
            end
        end
    end
    return label
end
-- Names for controls by their class, with any text inside them after the name.
local classLabels={
    CB_PlayerProfileIcon_C="Player profile",
}
baseLabel=function(entry)
    callTrace(entry,"label")
    if entry.kind=="Hotkey" then return entry.action or "Hotkey" end
    do
        local okc,cls=pcall(function()return entry.obj:GetClass():GetFName():ToString()end)
        local named=okc and classLabels[cls]
        if named then return entry.labels[1] and (named..", "..entry.labels[1]) or named end
    end
    if entry.role=="list item" then
        local okc,cls=pcall(function()return entry.obj:GetClass():GetFName():ToString()end)
        local format=okc and rowFormats[cls]
        local text=format and format(entry.labels)
        if text then return text end
    end
    if entry.kind then
        for _,prop in ipairs({"SettingDisplayName","DisplayText"}) do
            local ok,v=pcall(function()return clean(entry.obj[prop])end)
            if ok and v~="" then return v end
        end
    end
    local own=humanize(entry.obj:GetFName():ToString())
    do
        local fixed
        pcall(function()
            local owner=entry.obj:GetOuter()
            if valid(owner) and owner:GetClass():GetFName():ToString()=="WidgetTree" then owner=owner:GetOuter() end
            if valid(owner) then fixed=widgetLabels[owner:GetClass():GetFName():ToString().."/"..entry.obj:GetFName():ToString()] end
        end)
        if fixed then return fixed end
    end
    if #entry.labels>0 then
        -- Only the first few texts name a button; stray symbols ("+") are dropped.
        local parts={}
        for _,t in ipairs(entry.labels) do
            if t:find("%w") and #parts<3 and labelFixes[t]==nil then parts[#parts+1]=t end
            if labelFixes[t] and #parts==0 then parts[#parts+1]=labelFixes[t] end
        end
        if #parts>0 then return table.concat(parts,", ") end
    end
    if labelFixes[own] then return labelFixes[own] end
    if entry.role=="text field" then
        local ok,hint=pcall(function()return clean(entry.obj.HintText)end)
        if ok and hint~="" then return hint end
    end
    local ok,tip=pcall(function()return clean(entry.obj:GetToolTipText())end)
    if ok and tip~="" then return tip end
    if entry.role=="check box" then own=clean(own:gsub("Checkbox CB$",""):gsub("Check[Bb]ox$",""):gsub("CB$","")) end
    -- A text beside the button in the same panel names it ("Topic 1" next to "Overview").
    if entry.root and (generic(own) or own:match("^%a+ %d+$")) then
        for _,t in ipairs(entry.root.textEntries) do
            if t.parent==entry.parent and t.parent~=0 and not t.used then t.used=true;return t.text end
        end
    end
    if not generic(own) then return own end
    for _,image in ipairs(entry.images) do
        -- "T_UI_Icon_Refresh" and "Image_Refresh" both come out as "Refresh".
        local name=humanize(image:gsub("^T_",""):gsub("^UI_",""):gsub("^Tex_","")):gsub("^Image ",""):gsub("^Icon ",""):gsub("^Ico ","")
        if labelFixes[name] then return labelFixes[name] end
        if not generic(name) then return name end
    end
    local okc,cls=pcall(function()return humanize(entry.obj:GetClass():GetFName():ToString())end)
    if okc and not generic(cls) and cls~="Button" then return cls end
    return "unlabeled"
end
-- A hero of the hero picker, as its card (the tooltip shown on hover) reads:
-- what the hero does, its stats, then each ability.
local function heroCard(entry)
    if not entry.hero then return nil end
    local out
    pcall(function()
        local card=entry.obj.ToolTipWidget
        if not valid(card) then return end
        local function text(name)
            local ok,t=pcall(function()return clean(card[name]:GetText())end)
            return ok and t or ""
        end
        local function stop(t) if t~="" and not t:match("[%.%!%?]$") then t=t.."." end return t end
        local parts={}
        local desc=text("TB_Desc")
        if desc~="" then parts[#parts+1]=stop(desc) end
        local stats={}
        for _,s in ipairs({"Health","Shields","Damage","Armor","Speed"}) do
            local v=text("V_"..s)
            if v~="" then stats[#stats+1]=s.." "..v end
        end
        if #stats>0 then parts[#parts+1]=table.concat(stats,", ").."." end
        for i=1,6 do
            local okp=pcall(function()return card["TB_AbilName_"..i]end)
            if not okp then break end
            local name=text("TB_AbilName_"..i)
            if name~="" then
                local d=text("TB_AbilDesc_"..i)
                parts[#parts+1]=d~="" and (name..": "..stop(d)) or stop(name)
            end
        end
        if #parts>0 then out=table.concat(parts," ") end
    end)
    return out
end
local function tooltipOf(entry)
    local parts={}
    if entry.kind then
        for _,prop in ipairs({"SettingDisplayDescription","DescriptionText"}) do
            local ok,v=pcall(function()return clean(entry.obj[prop])end)
            if ok and v~="" and v~=entry.label then return v end
        end
    end
    local hero=heroCard(entry)
    if hero then return hero end
    if entry.perk then
        local d=entry.perkDesc or ""
        if entry.perkKey and entry.perkKey~="" then d=d..(d~="" and " " or "").."Hotkey "..entry.perkKey.."." end
        return d
    end
    pcall(function()
        local tip=clean(entry.obj:GetToolTipText())
        if tip~="" and tip~=entry.label then parts[#parts+1]=tip end
    end)
    return table.concat(parts,", ")
end
local lastFound=nil
local function dump(found,file)
    local f=io.open(base..(file or "menu.txt"),"w")
    if not f then return end
    f:write(os.date("%H:%M:%S"),"\n")
    for _,name in ipairs(found.order) do
        local r=found.roots[name]
        f:write("ROOT ",r.class," title='",r.title,"' ",r.floating and "(floating) " or "",r.popup and "(popup) " or "",r.noise and "(noise) " or "",r.activatable and ("activatable active="..tostring(r.active).." ") or "","\n")
        for i,t in ipairs(r.texts) do
            local e=r.textEntries and r.textEntries[i]
            f:write("  text: ",t,(e and e.widget) and ("  (in "..e.widget..")") or "","\n")
        end
        for _,c in ipairs(r.controls) do
            local okn,obj=pcall(function()return c.obj:GetFName():ToString()end)
            f:write("  ",c.role,": ",c.label," [",c.obj:GetClass():GetFName():ToString(),"/",okn and obj or "?","] ",state(c),"\n")
        end
    end
    f:close()
end

local browsing,cursor=false,0
local scanActive=false -- the scanner has a result: Home goes to it (told to the native side)
-- Browse mode comes on by itself on the main menu map. F6 overrides that
-- choice (either way) until the next map change.
local browseOverride=nil
local currentMap=""
local hinted={}
local editing=false
local lastFocus=""
local lastModeSent=""
-- While a hotkey is being rebound the keys go to the game, so the next key
-- pressed becomes the new binding. It ends when the binding changes, or after ten seconds.
local captureUntil,captureState=0,""
-- What Left and Right do on the current control: 0 go to the game (typing in
-- a text field), 1 move between controls, 2 change the control's value.
local function horizontalMode()
    local e=controls[cursor]
    local role=e and e.role
    if role=="text field" then return 0 end
    if role=="slider" or role=="spin box" or role=="selector" or role=="combo box" then return 2 end
    return 1
end
local function mode(force)
    local text=(browsing and "1" or "0").." "..(editing and "1" or "0").." "..(browsing and horizontalMode() or 0).." "..(scanActive and "1" or "0")
    if force or text~=lastModeSent then lastModeSent=text;packet("mode",text) end
end
local lastHeading=""
local function describe(entry,withScreen,queue)
    local s=state(entry)
    local text=speakable(entry.label,entry.rowContext~=nil)..", "..entry.role
    if entry.count and entry.count>1 then text=text..string.format(", %d of %d",entry.index,entry.count) end
    if s~="" then text=text..", "..s end
    -- Settings rows carry their section heading, lobby rows their team and
    -- faction tiles their group ("Mercenary"); it is said when it changes.
    local heading=(entry.kind and entry.heading) or entry.groupName or (entry.rowContext and entry.rowContext.group)
    if heading and heading~=lastHeading then text=speakable(heading)..". "..text end
    lastHeading=heading or ""
    if withScreen and entry.root and entry.root.title~="" then text=speakable(entry.root.title)..". "..text end
    local tip=tooltipOf(entry)
    say(text,queue)
    if tip~="" then say(tip,true) end
end
-- Joins pieces of text as sentences without doubling up full stops.
local function sentences(parts)
    local out={}
    for _,p in ipairs(parts) do
        p=clean(p)
        if p~="" then
            if not p:match("[%.%!%?:,;]$") then p=p.."." end
            out[#out+1]=p
        end
    end
    return table.concat(out," ")
end
local function speakRoot(r,queue)
    local parts={speakable(r.title)}
    -- A dialog's text is read in full; a big panel (Settings) just gets its
    -- name; a panel beside the menu (a faction's overview) is cut short, and
    -- F7 reads the rest. The dialog's own heading repeats its title and is skipped.
    local intro=screenIntros[r.class]
    if intro then
        local ok,extra=pcall(intro,r)
        if ok then for _,t in ipairs(extra) do parts[#parts+1]=t end end
    elseif #r.controls<=6 then
        local budget=r.popup and math.huge or 300
        for _,t in ipairs(r.texts) do
            if t:lower()~=r.title:lower() then
                if budget<=0 then break end
                if #t>budget then t=t:sub(1,utf8.offset(t,1,budget) or budget).."..." end
                parts[#parts+1]=speakable(t);budget=budget-#t
            end
        end
    end
    if r.popup and #r.controls>0 then parts[#parts+1]=#r.controls..((countWords[r.class] and " "..countWords[r.class]) or " controls") end
    say(sentences(parts),queue)
end
-- Whether browse mode belongs on: on the main menu map whenever there is
-- something to browse, and anywhere a menu layer has taken over the screen
-- (the game lobby, which loads the match's map behind it, or the hero picker).
local function menuLayerUp()
    local top=controls[1] and controls[1].root
    local menuLayer=top and top.popup and ((top.activatable and top.active) or matchScreens[top.class]~=nil)
    return #controls>0 and (currentMap=="MainMenu" or menuLayer==true)
end
local lastScan,scanCount,lastSlowLog=0,0,0
local emptyAtShow={} -- match screens seen before their controls were built
local failedScans=0 -- scans in a row that failed
local waitingFor=nil -- a rebuilt lobby control the cursor is waiting to see again
local returnStack={} -- controls that opened the popups now on screen
-- After moving to another lobby slot, the cursor follows your row there.
local followYou=nil
local listCounts={} -- list view address -> rows it showed at the last scan
local function scan(now)
    lastScan=now
    local started=os.clock()
    local found=traverse()
    local hidden={}
    local seenLists,listChanges={},{}
    for _,name in ipairs(found.order) do
        local list=found.roots[name].controls
        for _,c in ipairs(list) do c.label=labelOf(c) end
        -- A plain button carrying only the text next to a check box is that
        -- check box's label: pressing either toggles it, so it is one control.
        for i,c in ipairs(list) do
            if c.role=="button" and not is(c.obj,"CommonButtonBase") then
                local before,after=list[i-1],list[i+1]
                if (before and before.role=="check box" and before.label==c.label) or (after and after.role=="check box" and after.label==c.label) then hidden[c]=true end
            end
        end
        for _,c in ipairs(list) do
            local okn,fname=pcall(function()return c.obj:GetFName():ToString()end)
            if okn and redundant[fname] then hidden[c]=true end
        end
        -- A plain button with nothing in it (no text, no icon, no tooltip) is
        -- an invisible click area, like the one over the Host game list.
        for _,c in ipairs(list) do
            if c.role=="button" and c.label=="unlabeled" and #c.labels==0 and #c.images==0 and not is(c.obj,"CommonButtonBase") then
                local okc,n=pcall(function()return c.obj:GetChildrenCount()end)
                if okc and n==0 then hidden[c]=true end
            end
        end
        -- Two identical controls in one panel (the chat bar has two Settings
        -- buttons) are one stop for the arrows.
        local seenLabel={}
        for _,c in ipairs(list) do
            -- Rows of a list (friends, lobby slots) repeat their buttons on purpose.
            if not hidden[c] and c.role=="button" and not c.rowContext then
                local okc,cls=pcall(function()return c.obj:GetClass():GetFName():ToString()end)
                local key=c.label.."|"..(okc and cls or "")
                if seenLabel[key] then hidden[c]=true else seenLabel[key]=true end
            end
        end
        -- Tabs, options and list items are numbered within their row or list.
        local groups={}
        for _,c in ipairs(list) do
            if (c.role=="tab" or c.role=="option" or c.role=="list item") and not hidden[c] then
                local g=groups[c.parent];if not g then g={};groups[c.parent]=g end
                g[#g+1]=c;c.index=#g
            end
        end
        for _,g in pairs(groups) do for _,c in ipairs(g) do c.count=#g end end
        -- A list that grows or shrinks while it is on screen (the map list
        -- after typing a search) says how many rows it has now.
        for key,g in pairs(groups) do
            if g[1].role=="list item" then
                seenLists[key]=#g
                local before=listCounts[key]
                if before and before~=#g then listChanges[#listChanges+1]=#g==1 and "1 item in the list" or (#g.." items in the list") end
            end
        end
        -- Host Game starts a match at once on the selected map (there is no
        -- lobby in between), so the button says which map that is.
        for _,c in ipairs(list) do
            local okn,fname=pcall(function()return c.obj:GetFName():ToString()end)
            if okn and fname=="Btn_HostGame" then
                for _,m in ipairs(list) do
                    if m.role=="list item" and state(m):find("selected",1,true) then
                        local map=m.label:match("^([^,]+)") or m.label
                        c.label=c.label..", starts "..map
                        break
                    end
                end
            end
        end
        local kept={}
        for _,c in ipairs(list) do if not hidden[c] then kept[#kept+1]=c end end
        found.roots[name].controls=kept
    end
    local kept={}
    for _,c in ipairs(found.controls) do if not hidden[c] then kept[#kept+1]=c end end
    found.controls=kept
    listCounts=seenLists
    for _,change in ipairs(listChanges) do say(change,true) end
    local previousControls=controls
    controls=found.controls
    lastFound=found
    local previous=rootsVisible
    rootsVisible=found.roots;rootOrder=found.order
    scanCount=scanCount+1
    -- Newly shown roots: announce popups and panels with controls, one per class.
    local announcedClass={}
    local spoken=0
    for _,name in ipairs(rootOrder) do
        local r=rootsVisible[name]
        if not previous[name] and rootAnnouncements[r.class] and not announcedClass[r.class] then
            announcedClass[r.class]=true
            say(rootAnnouncements[r.class],spoken>0);spoken=spoken+1
            log("Root shown: "..r.class)
        end
        -- A match screen is built a moment after it shows (the hero picker's
        -- buttons): it is announced once it has something to press.
        local early=(matchScreens[r.class] and #r.controls==0) or (r.popup and #r.controls==0 and #r.texts==0)
        if early and not previous[name] then emptyAtShow[name]=true end
        if (not previous[name] or (emptyAtShow[name] and not early)) and not early and not r.noise and (r.popup or #r.controls>0) and not announcedClass[r.class] then
            emptyAtShow[name]=nil
            announcedClass[r.class]=true
            if not announcedRoots[name] or r.popup then
                announcedRoots[name]=true
                speakRoot(r,spoken>0);spoken=spoken+1
                log("Root shown: "..r.class.." controls="..#r.controls.." texts="..#r.texts)
                traceCalls=6 -- trace the engine calls on this new panel's widgets for a few scans
            end
        end
    end
    for name in pairs(previous) do
        if not rootsVisible[name] then
            announcedRoots[name]=nil
            popupOrder[name]=nil
            emptyAtShow[name]=nil
            log("Root hidden: "..previous[name].class)
            -- The lobby and the hero picker hand over to the match on the same
            -- map, so an F6 choice made on them ends with them: the arrows go
            -- back to the game.
            local cls=previous[name].class
            if (matchScreens[cls] or cls=="W_Menu_GameLobby_C") and browseOverride~=nil and failedScans<3 then
                browseOverride=nil
                log("Browse mode choice reset as "..cls.." closed")
            end
            if screen==name then screen="";lastFocus="" end
        end
    end
    -- Keep the browse cursor on the same control across rescans. When that
    -- control is gone (a popup closed, a panel changed) start from the first
    -- control of the new list and say where we are.
    if browsing and cursor>0 then
        local was=previousControls[cursor]
        local wanted=was and was.name
        local keep=0
        if not waitingFor then
            for i,c in ipairs(controls) do if c.name==wanted then keep=i;break end end
        end
        -- A row the game rebuilt (a lobby slot after its AI faction changed)
        -- has new widgets: the same control is the one with the same team,
        -- name and role. The game can rebuild it twice, with the row gone in
        -- between, so the cursor keeps looking for it for a few scans instead
        -- of jumping to the top.
        local key=waitingFor and waitingFor.key
        if keep==0 and not key and was and was.rowContext and was.rowContext.group then
            key=was.rowContext.group.."|"..tostring(was.ownLabel or was.label).."|"..tostring(was.role)
        end
        if keep==0 and key then
            for i,c in ipairs(controls) do
                if c.rowContext and c.rowContext.group and c.rowContext.group.."|"..tostring(c.ownLabel or c.label).."|"..c.role==key then keep=i;break end
            end
            if keep>0 then
                -- Its new value is then spoken on its own, as for any change of state.
                local c=controls[keep]
                local valued=c.role=="combo box" or c.role=="slider" or c.role=="selector" or c.role=="check box"
                if not waitingFor or waitingFor.key~=key or not waitingFor.spoken then
                    lastFocus=c.name.."|"..c.label.."|"..(valued and "(rebuilt)" or state(c))
                elseif c.name~=wanted then lastFocus=c.name.."|"..c.label.."|"..state(c) end
                cursor=keep
                -- Wait a little longer: a second rebuild must not lose it either.
                waitingFor={key=key,scans=4,index=keep,spoken=true}
            else
                if not waitingFor then waitingFor={key=key,scans=6,index=cursor} end
                waitingFor.scans=waitingFor.scans-1
                if waitingFor.scans>0 and #controls>0 then
                    keep=math.min(math.max(waitingFor.index,1),#controls)
                    cursor=keep;lastFocus=controls[keep].name.."|"..controls[keep].label.."|"..state(controls[keep])
                else waitingFor=nil end
            end
        elseif keep>0 then waitingFor=nil end
        if waitingFor and waitingFor.spoken then
            waitingFor.scans=waitingFor.scans-1
            if waitingFor.scans<=0 then waitingFor=nil end
        end
        if keep==0 and #controls>0 then
            local target=1
            local first=controls[1]
            if first.root and first.root.popup and was and was.root~=first.root then
                -- A popup opened: remember where we were, to come back on close.
                returnStack[#returnStack+1]=wanted
            else
                -- A popup closed: back to the control that opened it, if it is still there.
                while #returnStack>0 do
                    local name=table.remove(returnStack)
                    local found
                    for i,c in ipairs(controls) do if c.name==name then found=i;break end end
                    if found then target=found;break end
                end
            end
            cursor=target;lastFocus=""
            local entry=controls[target]
            local prevScreen=screen
            if entry.root then screen=entry.root.name end
            -- Queued behind a popup's announcement, so it is not cut off.
            -- Nothing is said when browse mode is about to go off (the hero
            -- picker closed and the match HUD is left).
            if browseOverride or menuLayerUp() then
                describe(entry,entry.root and entry.root.name~=prevScreen and not announcedRoots[screen],spoken>0)
            end
            lastFocus=entry.name.."|"..entry.label.."|"..state(entry)
        else
            cursor=math.min(math.max(keep,1),#controls)
        end
    end
    if followYou then
        followYou.scans=followYou.scans-1
        for i,c in ipairs(controls) do
            if c.rowContext and c.rowContext.you and c.rowContext.group==followYou.group then
                browsing=true;cursor=i;lastFocus=""
                describe(c,false)
                lastFocus=c.name.."|"..c.label.."|"..state(c)
                followYou=nil
                -- Your row may be rebuilt once more: stay on it, silently.
                waitingFor={key=c.rowContext.group.."|"..tostring(c.ownLabel or c.label).."|"..c.role,scans=4,index=i,spoken=true}
                break
            end
        end
        if followYou and followYou.scans<=0 then followYou=nil end
    end
    local ms=(os.clock()-started)*1000
    if ms>60 and os.clock()-lastSlowLog>10 then lastSlowLog=os.clock();log(string.format("Scan took %.0f ms for %d controls in %d roots",ms,#controls,#rootOrder)) end
    if traceCalls>0 then traceCalls=traceCalls-1 end
    if pendingDump or scanCount%40==0 then pendingDump=false;pcall(dump,found) end
end
local lastHovered=""
local editText=nil -- the text of the field being typed in, for echoing each letter
local function focusSpeech()
    local focused,hovered
    for _,entry in ipairs(controls) do
        if valid(entry.obj) then
            local ok,f=pcall(function()return entry.obj:HasKeyboardFocus() or entry.obj:HasAnyUserFocus() or entry.obj:HasFocusedDescendants()end)
            if ok and f and not focused then focused=entry end
            if not hovered then
                local ok2,h=pcall(function()return entry.obj:IsHovered()end)
                if ok2 and h then hovered=entry end
            end
            if focused and hovered then break end
        end
    end
    -- The mouse counts only when it arrives on a new control, so a control
    -- the pointer merely rests on is not repeated.
    local hoveredName=hovered and hovered.name or ""
    local newHover=hoveredName~="" and hoveredName~=lastHovered
    lastHovered=hoveredName
    local entry
    if browsing and controls[cursor] then
        -- In browse mode the cursor is the truth; the game's own focus (it
        -- parks focus on the selected tab) would only argue with it.
        entry=newHover and hovered or controls[cursor]
    else
        entry=focused or (newHover and hovered) or nil
        if not entry and hovered and lastFocus=="" then entry=hovered end
    end
    if not entry then return end
    if captureUntil>0 and (os.clock()>captureUntil or (entry.role=="key binding" and state(entry)~=captureState)) then captureUntil=0 end
    local nowEditing=(entry.role=="text field" and focused==entry) or captureUntil>0
    if nowEditing~=editing then
        editing=nowEditing;mode()
        if nowEditing and entry.role=="text field" then
            editText=textOf(entry.obj)
            say("Typing in "..speakable(entry.label)..". Tab finishes.")
        elseif not nowEditing and editText then
            editText=nil
        end
    end
    local s=state(entry)
    local signature=entry.name.."|"..entry.label.."|"..s
    -- While typing, each letter is echoed (the game's text boxes say nothing
    -- to NVDA): an added letter is said, a deleted one is said as deleted.
    if editing and entry.role=="text field" and editText then
        local now=textOf(entry.obj)
        if now~=editText then
            local function spell(t) return t==" " and "space" or t end
            if #now>#editText and now:sub(1,#editText)==editText then say(spell(now:sub(#editText+1)))
            elseif #now<#editText and editText:sub(1,#now)==now then say(spell(editText:sub(#now+1)).." deleted")
            else say(now~="" and now or "blank") end
            editText=now
        end
        lastFocus=signature
        return
    end
    if signature==lastFocus then return end
    -- The same control with only its state changed is announced by the state alone.
    local sameControl=lastFocus:sub(1,#entry.name+1)==entry.name.."|"
    local screenChanged=entry.root and entry.root.name~=screen
    if screenChanged then screen=entry.root.name;pendingDump=true end
    lastFocus=signature
    -- A hero only changes state when it is picked, which press has said.
    if sameControl and s~="" then if not entry.hero and not entry.perk then say(s) end else describe(entry,screenChanged and not announcedRoots[screen]) end
    if browsing then
        for i,c in ipairs(controls) do if c.name==entry.name then cursor=i;break end end
    end
end
local function readScreen()
    local r=rootsVisible[screen]
    if not r then
        for i=#rootOrder,1,-1 do local c=rootsVisible[rootOrder[i]];if c and not c.noise and (#c.controls>0 or #c.texts>0) then r=c;break end end
    end
    if not r then say("No menu on screen");return end
    local parts={r.title}
    -- Popups are read in full; a big screen's static text (the main menu
    -- carries the whole news feed) is cut after about 600 characters.
    local budget=r.popup and math.huge or 600
    for _,t in ipairs(r.texts) do
        if budget<=0 then parts[#parts+1]="and more text";break end
        if #t>budget then t=t:sub(1,utf8.offset(t,1,budget) or budget).."..." end
        parts[#parts+1]=t;budget=budget-#t
    end
    parts[#parts+1]=#r.controls.." controls"
    if #r.controls>0 then
        local names={}
        for i,c in ipairs(r.controls) do if i>12 then names[#names+1]="and more";break end;names[#names+1]=speakable(c.label) end
        parts[#parts+1]=table.concat(names,", ")
    end
    parts[1]=speakable(parts[1])
    say(sentences(parts))
end
local function move(step)
    waitingFor=nil -- your own move wins over waiting for a rebuilt control
    if #controls==0 then say("No controls");return end
    if cursor==0 then
        cursor=step>0 and 1 or #controls
    else
        cursor=cursor+step
        if cursor>#controls then cursor=1;say("wrapped to start",true) end
        if cursor<1 then cursor=#controls;say("wrapped to end",true) end
    end
    local entry=controls[cursor]
    -- A text field only takes focus on Enter: focusing it here would start
    -- typing, and the arrows would go into the field.
    if entry.role~="text field" then pcall(function()(entry.inner or entry.obj):SetFocus()end) end
    local prev=screen;if entry.root then screen=entry.root.name end
    describe(entry,entry.root and entry.root.name~=prev)
    -- The focus check would otherwise repeat this same control a moment later.
    lastFocus=entry.name.."|"..entry.label.."|"..state(entry)
end
-- Page Down and Page Up jump between the sections of a screen: a row of
-- tabs, a list, or the run of other controls between them.
local function groupKey(c)
    if c.role=="tab" or c.role=="option" then return "row"..tostring(c.parent) end
    if c.role=="list item" then return "list"..tostring(c.parent) end
    -- Lobby slots go by team, so Page Down steps from one team to the next.
    if c.rowContext and c.rowContext.group then return "team"..c.rowContext.group end
    if c.groupName then return "group"..c.groupName end
    if c.rowContext then return "rows"..tostring(c.root and c.root.name) end
    -- Settings rows go by their section ("Camera", "Galaxy map").
    if c.kind then return "section"..tostring(c.heading) end
    -- Other controls go by the panel that holds them, so the chat bar and
    -- the Settings, Discord and Quit buttons are a section of their own.
    local okw,key=pcall(function()
        local o=c.obj:GetOuter()
        if valid(o) and o:GetClass():GetFName():ToString()=="WidgetTree" then o=o:GetOuter() end
        return valid(o) and o:GetAddress() or 0
    end)
    return "panel"..tostring(okw and key or (c.root and c.root.name))
end
local function moveGroup(step)
    if #controls==0 then say("No controls");return end
    if cursor<1 or cursor>#controls then cursor=1 end
    local key=groupKey(controls[cursor])
    local target
    if step>0 then
        for i=cursor+1,#controls do if groupKey(controls[i])~=key then target=i;break end end
        if not target then target=1;say("wrapped to start",true) end
    else
        local start=cursor
        while start>1 and groupKey(controls[start-1])==key do start=start-1 end
        local prev=start-1
        if prev<1 then prev=#controls;say("wrapped to end",true) end
        local k=groupKey(controls[prev])
        target=prev
        while target>1 and groupKey(controls[target-1])==k do target=target-1 end
    end
    -- Land on the selected tab of a row, or the selected row of a list, when there is one.
    local k=groupKey(controls[target])
    if controls[target].role~="button" then
        for i=target,#controls do
            if groupKey(controls[i])~=k then break end
            if state(controls[i]):find("selected",1,true) then target=i;break end
        end
    end
    cursor=target-1;move(1)
end
-- Screen position of a widget's centre, from its Slate geometry. Slate's
-- absolute coordinates are desktop pixels for the game window.
local slate=nil
local function centre(obj)
    if not valid(slate) then
        slate=nil
        local ok,s=pcall(StaticFindObject,"/Script/UMG.Default__SlateBlueprintLibrary")
        if ok and valid(s) then slate=s else return end
    end
    local ok,x,y=pcall(function()
        local geometry=obj:GetCachedGeometry()
        local size=slate:GetLocalSize(geometry)
        if size.X<=1 or size.Y<=1 then return end
        local point=slate:LocalToAbsolute(geometry,{X=size.X/2,Y=size.Y/2})
        return point.X,point.Y
    end)
    if ok and x and y then return x,y end
    if not ok then log("Geometry lookup failed: "..tostring(x)) end
end
-- Presses a control. CommonUI buttons (nearly every button in this game)
-- expose the handler their inner button's click delegate calls, so pressing
-- is one call and needs no screen position. Other widgets fall back to a
-- mouse click at the widget's centre, when its geometry can be read.
local adjust,findFunction -- defined below; press, adjust and findFunction call each other
-- Buttons bound to native functions of their panel instead of a Blueprint event.
local nativePress={
    MinimizeButton={"ToggleChatMinimized"},
    NewsTabButton={"OnTabClicked",0},
    ChatTabButton={"OnTabClicked",1},
    -- The new campaign popup (NovaNewCampaignMenuWidget): difficulty and start.
    KEY_Casual={"HandleCasualClicked"},
    KEY_Normal={"HandleNormalClicked"},
    KEY_Hard={"HandleHardClicked"},
    KEY_Brutal={"HandleBrutalClicked"},
    KEY_Close={"HandleCloseClicked"},
    KEY_Start={"HandleStartClicked"},
    -- The campaign load screen (NovaLoadGameMenuWidget).
    KEY_Campaign={"HandleCampaignClicked"},
    KEY_Load={"HandleLoadClicked"},
    KEY_Settings={"HandleSettingsClicked"},
    TGL_Autosaves={"HandleToggleAutosavesClicked"},
    TGL_Manual={"HandleToggleManualClicked"},
    TGL_Campaign={"HandleToggleCampaignClicked"},
}
local handlerAlias={
    Button_MapName="Button_362", -- Host Game list, sort by map name
}
local function ownerWidget(obj)
    local owner=obj:GetOuter()
    if valid(owner) and owner:GetClass():GetFName():ToString()=="WidgetTree" then owner=owner:GetOuter() end
    return valid(owner) and owner or nil
end
-- The lobby's player controller and game mode, which own the slot functions.
local function lobbyController(lobby)
    local pc
    pcall(function()pc=lobby.LocalNovaController end)
    return valid(pc) and pc or nil
end
local function lobbyGameMode()
    for _,gm in ipairs(FindAllOf("GameModeBase") or {}) do
        local ok,fits=pcall(function()return safe(gm) and gm:GetClass():GetFName():ToString()~="GameModeBase" and findFunction(gm,"^ToggleSlotDisabledForLobby$")~=nil end)
        if ok and fits then return gm end
    end
end
-- The slot number inside a row's slot info, whatever the field is called.
local function slotNumber(info)
    for _,field in ipairs({"PlayerSlotID","SlotId","SlotID","Slot","PlayerSlot","PlayerSlotId","StartSlot","SlotIndex"}) do
        local ok,v=pcall(function()return info[field]end)
        if ok and type(v)=="number" then return v end
    end
end
local function press(entry)
    if entry.virtual=="move" then
        local pc=lobbyController(entry.root.obj)
        if not pc then return false end
        -- An open slot takes the game's own move; a slot someone holds is
        -- swapped with yours through the host's rearrange (on screen, a drag
        -- of your row onto theirs).
        local okc,can=pcall(function()return pc:CanMoveToLobbySlot(entry.obj.NativeSlotInfo,{})end)
        local ok,err,how
        if okc and can then
            how="move"
            ok,err=pcall(function()pc:Server_SwapPlayerSlotForLobby(entry.obj.NativeSlotInfo,false)end)
        else
            how="host swap"
            local mine
            for _,c in ipairs(controls) do
                if c.rowContext and c.rowContext.you and valid(c.obj) then
                    local okw,w=pcall(function()return ownerWidget(c.obj)end)
                    if okw and w and w:GetClass():GetFName():ToString():find("LobbyTeamPlayer") then mine=w;break end
                end
            end
            if not mine then say("Can't find your own slot");return true end
            ok,err=pcall(function()pc:Server_HostRearrangeLobbySlots(mine.NativeSlotInfo.PlayerSlotID,entry.obj.NativeSlotInfo.PlayerSlotID)end)
        end
        log("Move to slot ("..how.."): "..(ok and "requested" or tostring(err)))
        if ok then
            say("Moving to "..tostring(entry.rowContext.group))
            followYou={group=entry.rowContext.group,scans=20}
        end
        return ok
    end
    if valid(entry.obj) then
        local okn,fname=pcall(function()return entry.obj:GetFName():ToString()end)
        local row=entry.rowContext
        if okn and fname=="DisableSlotButton" and row then
            -- Open or close a slot: the game mode's own toggle, with the row's slot.
            local okr,rowWidget=pcall(function()return ownerWidget(entry.obj)end)
            local gm=lobbyGameMode()
            local info=okr and rowWidget and rowWidget.NativeSlotInfo
            local slot=info and slotNumber(info)
            if gm and slot then
                local ok,err=pcall(function()gm:ToggleSlotDisabledForLobby(slot)end)
                log("Toggle slot "..tostring(slot)..": "..(ok and "done" or tostring(err)))
                if ok then return true end
            else log("Toggle slot: game mode "..tostring(gm~=nil)..", slot "..tostring(slot)) end
        end
        if okn and fname=="W_CB_CheckboxButton" and row and row.you then
            -- Ready: the controller's own ready state, flipped.
            local pc=lobbyController(entry.root.obj)
            local okc,checked=pcall(function()return entry.obj:GetSelected()end)
            if pc and okc then
                local ok,err=pcall(function()pc:ServerSetLobbyReadyState(not checked)end)
                log("Ready "..tostring(not checked)..": "..(ok and "requested" or tostring(err)))
                if ok then return true end
            end
        end
    end
    if entry.perk then
        -- A talent: the click handler of the row of talents that holds it,
        -- which tells the talent window; the window's own handler if not.
        local item=listItemOf(entry)
        if not valid(item) then log("No talent data for "..entry.label);return false end
        local ok,err=false,"no talent row"
        local holder
        pcall(function()
            local tree=entry.listView:GetOuter()
            if valid(tree) then holder=tree:GetOuter() end
        end)
        if valid(holder) then
            ok,err=pcall(function()holder:BndEvt__W_CB_PerkLayerEntry_CLV_Perks_K2Node_ComponentBoundEvent_0_SimpleListItemEventDynamic__DelegateSignature(item)end)
        end
        if not ok and valid(entry.root and entry.root.obj) then
            log("Talent row click failed: "..tostring(err))
            ok,err=pcall(function()entry.root.obj:HandlePerkSelected(item)end)
        end
        log("Talent "..entry.label..(ok and " picked" or (" failed: "..tostring(err))))
        if ok then say(speakable(entry.label).." picked") end
        return ok
    end
    if entry.hero then
        -- A hero of the hero picker: the picker's own click handler, which
        -- spawns the hero and closes the picker.
        local picker=entry.root and entry.root.obj
        if not valid(picker) then return false end
        local ok,err=pcall(function()picker:HandleHeroButtonClicked(entry.obj)end)
        log("Hero "..entry.label..(ok and " picked through HandleHeroButtonClicked" or (" failed: "..tostring(err))))
        if ok then say(speakable(entry.label).." picked");return true end
        return pcall(function()entry.obj:HandleButtonClicked()end)
    end
    if entry.tile then
        -- A faction or mercenary tile: the lobby's own handler for picking one.
        local item=listItemOf(entry)
        local lobby=entry.root and entry.root.obj
        if not item or not valid(lobby) then return false end
        local isMerc=entry.groupName=="Mercenary"
        local ok,err=pcall(function()lobby:OnFactionOrHeroSelected(item,isMerc)end)
        log("Tile "..entry.label..(ok and " picked through OnFactionOrHeroSelected" or (" failed: "..tostring(err))))
        if ok then return true end
        return pcall(function()entry.listView:BP_SetSelectedItem(item)end)
    end
    if entry.role=="text field" then
        -- Enter gives the field the keyboard; typing then goes to the game
        -- (see focusSpeech), and Tab moves on.
        local ok=pcall(function()entry.obj:SetKeyboardFocus()end)
        if not ok then ok=pcall(function()entry.obj:SetFocus()end) end
        return ok
    end
    if entry.role=="list item" then
        local item=listItemOf(entry)
        if not item then log("No list item object for "..entry.label);return false end
        local ok,err=pcall(function()entry.listView:BP_SetSelectedItem(item)end)
        if ok then return true end
        log("BP_SetSelectedItem failed: "..tostring(err))
        ok=pcall(function()entry.listView:BP_SetItemSelection(item,true)end)
        return ok
    end
    if entry.role=="key binding" then
        if not valid(entry.button) then return false end
        local ok=press({obj=entry.button,role="button",label=entry.label,labels={},images={}})
        if ok then
            captureUntil=os.clock()+10;captureState=state(entry)
            say("Press the new key for "..entry.label..". Escape cancels.")
        end
        return ok
    end
    local obj=entry.toggle or entry.obj
    if entry.role=="selector" or entry.role=="combo box" then return adjust(entry,1) end
    if entry.role=="slider" or entry.role=="spin box" then say("Use Left and Right to change "..entry.label);return true end
    if entry.role=="check box" then
        local ok=pcall(function()obj:SetIsChecked(not obj:IsChecked())end)
        if ok then return true end
    end
    if is(obj,"CommonButtonBase") then
        -- A plain CommonUI button's click is handled by a Blueprint event on
        -- the panel that owns it (BndEvt__…_<Button>_…_CommonButtonBaseClicked).
        -- Calling that event is what a click ends in; HandleButtonClicked did
        -- not reach it for Host Game. Tabs, options and check boxes go through
        -- HandleButtonClicked, which also moves their selected state.
        if entry.role=="button" then
            local called=false
            pcall(function()
                local owner=ownerWidget(obj)
                if not owner then return end
                local fname=obj:GetFName():ToString():gsub("(%W)","%%%1")
                local handler=findFunction(owner,"_"..fname.."_K2Node_ComponentBoundEvent_%d+_CommonButtonBaseClicked")
                if handler then
                    owner[handler](owner,obj);called=true
                    log("Pressed "..entry.label.." through "..owner:GetClass():GetFName():ToString().."."..handler)
                end
            end)
            if called then return true end
        end
        local ok,err=pcall(function()obj:HandleButtonClicked()end)
        if ok then return true end
        log("HandleButtonClicked failed: "..tostring(err))
    end
    local button=is(obj,"Button") and obj or entry.inner
    if valid(button) then
        -- A plain Unreal button's click is handled by a Blueprint event on the
        -- widget that owns it, with a generated name that embeds the button's
        -- name: BndEvt__<Widget>_<Button>_K2Node_ComponentBoundEvent_<n>_OnButtonClickedEvent__DelegateSignature.
        -- Some buttons only react to being pressed or released, not clicked.
        local pressed=false
        pcall(function()
            local owner=ownerWidget(button)
            if not owner then return end
            local raw=button:GetFName():ToString()
            local special=nativePress[raw]
            if special then
                -- Walk out through the enclosing widgets to the one that has the function.
                local w=owner
                for _=1,6 do
                    if not w then break end
                    if findFunction(w,"^"..special[1].."$") then
                        local target=w
                        if special[2]~=nil then pcall(function()target[special[1]](target,special[2])end)
                        else pcall(function()target[special[1]](target)end) end
                        pressed=true;return
                    end
                    w=ownerWidget(w)
                end
            end
            -- A button renamed after its click event was made keeps the old name in the event.
            local fname=(handlerAlias[raw] or raw):gsub("(%W)","%%%1")
            for _,event in ipairs({"OnButtonClickedEvent","OnButtonPressedEvent","OnButtonReleasedEvent"}) do
                local handler=findFunction(owner,"_"..fname.."_K2Node_ComponentBoundEvent_%d+_"..event)
                if handler then pcall(function()owner[handler](owner)end);pressed=true;return end
            end
        end)
        if pressed then return true end
        log("No click handler found for "..entry.label)
    end
    local x,y=centre(entry.inner or entry.obj)
    if not x then x,y=centre(entry.obj) end
    if x then
        packet("click",string.format("%.0f %.0f",x,y))
        local f=io.open(base.."action.txt","r")
        local result=f and f:read("*a") or "";if f then f:close() end
        if result=="background" then say("Bring the game window to the front first");return true end
        return result=="sent"
    end
    return false
end
-- Finds a function of the object's class whose name contains a pattern:
-- Blueprint event handlers have long generated names.
local functionCache={}
findFunction=function(obj,pattern)
    local okc,cls=pcall(function()return obj:GetClass()end)
    if not okc or not valid(cls) then return end
    local key=tostring(cls:GetAddress()).."|"..pattern
    if functionCache[key]~=nil then return functionCache[key] or nil end
    local found=false
    pcall(function()
        local c=cls
        while valid(c) and not found do
            c:ForEachFunction(function(fn) local n=fn:GetFName():ToString();if not found and n:find(pattern) then found=n end end)
            c=c:GetSuperStruct()
        end
    end)
    functionCache[key]=found
    return found or nil
end
-- Changes a value control by one step: a slider by a twentieth of its range
-- (a whole unit at least when it shows whole numbers), a selector or combo box
-- to its next or previous option.
adjust=function(entry,step)
    local role=entry.role
    if role=="slider" then
        local slider=entry.slider or (is(entry.obj,"Slider") and entry.obj) or nil
        if not valid(slider) then return false end
        local ok,v=pcall(function()return slider:GetValue()end)
        if not ok or type(v)~="number" then return false end
        local lo,hi
        if entry.kind then pcall(function()lo,hi=entry.obj.ValueMin,entry.obj.ValueMax end) end
        if type(lo)~="number" or type(hi)~="number" or hi<=lo then pcall(function()lo,hi=slider.MinValue,slider.MaxValue end) end
        if type(lo)~="number" or type(hi)~="number" or hi<=lo then lo,hi=0,1 end
        -- Steps are worked out in the units the setting shows: a volume is
        -- stored 0 to 2 and shown 0 to 200 percent, so a whole-number step
        -- of 1 must mean 1 percent there, not 1 stored unit (which jumped
        -- Music Volume from 75 to 200 percent in one press).
        local mult=1
        if entry.kind then local okm,m=pcall(function()return entry.obj.ValueDisplayMultiplier end);if okm and type(m)=="number" and m>0 then mult=m end end
        local inc=(hi-lo)*mult/20
        local whole=false
        if entry.kind then local okd,digits=pcall(function()return entry.obj.DisplayRoundToDigits end);whole=okd and digits==0 end
        if whole and inc<1 then inc=1 end
        local shown=v*mult+step*inc
        if whole then shown=math.floor(shown+0.5) end
        v=math.max(lo,math.min(hi,shown/mult))
        pcall(function()slider:SetValue(v)end)
        if entry.kind then
            -- The row's own handlers for the slider's events apply the setting.
            local changed=findFunction(entry.obj,"OnFloatValueChangedEvent")
            if changed then pcall(function()entry.obj[changed](entry.obj,v)end) end
            local ended=findFunction(entry.obj,"OnMouseCaptureEndEvent")
            if ended then pcall(function()entry.obj[ended](entry.obj)end) end
        end
        return true
    elseif role=="selector" then
        local button=step>0 and entry.next or entry.prev
        if valid(button) then pcall(function()button:HandleButtonClicked()end);return true end
    elseif role=="combo box" then
        local combo=entry.combo or entry.obj
        -- A picker with its own step functions (the lobby's AI faction,
        -- mercenary and difficulty, what its ◀ ▶ buttons call) is stepped
        -- through them, so the game applies the choice to the slot.
        local stepped=false
        pcall(function()
            local owner=ownerWidget(combo)
            local fn=step>0 and "StepNext" or "StepPrev"
            if owner and findFunction(owner,"^"..fn.."$") then owner[fn](owner);stepped=true end
        end)
        if stepped then return true end
        local option
        local ok=pcall(function()
            local n=combo:GetOptionCount()
            if n>0 then
                local index=(combo:GetSelectedIndex()+step)%n
                combo:SetSelectedIndex(index)
                option=combo:GetOptionAtIndex(index)
            end
        end)
        -- A pick made in code is ignored by panels that only act on a mouse or
        -- key pick (the lobby's AI drop-downs), so the panel's own handler for
        -- the drop-down is called too, as a mouse pick.
        if ok and option then
            pcall(function()
                local owner=ownerWidget(combo)
                if not owner then return end
                local fname=combo:GetFName():ToString():gsub("(%W)","%%%1")
                local handler=findFunction(owner,"_"..fname.."_K2Node_ComponentBoundEvent_%d+_OnSelectionChangedEvent")
                -- Panels copied from another keep its event name: any one
                -- selection handler on the panel will do.
                    or findFunction(owner,"^BndEvt__.*_OnSelectionChangedEvent__DelegateSignature$")
                if handler then
                    owner[handler](owner,option,2)
                    log("Picked "..tostring(option).." through "..owner:GetClass():GetFName():ToString().."."..handler)
                end
            end)
        end
        return ok
    elseif role=="spin box" then
        return pcall(function()entry.obj:SetValue(entry.obj:GetValue()+step*(entry.obj.Delta>0 and entry.obj.Delta or 1))end)
    elseif role=="check box" then return press(entry)
    end
    return false
end
local function adjustCurrent(step)
    local entry=controls[cursor]
    if not entry then return end
    if not adjust(entry,step) then say("Can't change "..entry.label);return end
    lastScan=0 -- the new value is spoken as soon as the next scan reads it
end
-- After a press, text that appears on the same panel (a map's description,
-- a faction's overview) is read once the panel has updated.
local feedback=nil
local function activate()
    local entry=controls[cursor]
    if not entry or not valid(entry.obj) then say("Nothing to press");return end
    local s=state(entry)
    if s:find("unavailable",1,true) then say(entry.label.." is unavailable");return end
    log("Pressing "..entry.label.." ("..entry.role..")")
    local before={}
    local r=entry.root and rootsVisible[entry.root.name]
    if r then for _,t in ipairs(r.texts) do before[t]=true end end
    if not press(entry) then say("Can't press "..entry.label.." yet");return end
    if r then feedback={root=r.name,before=before,scans=3} end
    lastScan=0;lastFocus=""
    -- A picked hero has said so; the picker closes without reading it again.
    if entry.hero then lastFocus=entry.name.."|"..entry.label.."|selected";feedback=nil end
    if entry.perk then feedback=nil;lastFocus=entry.name.."|"..entry.label.."|"..state(entry) end
end
-- The hero picker's countdown: at the start of a match heroes cannot spawn
-- yet ("Hero will spawn in 12s"); when the wait is over the game asks
-- "Select the Hero to spawn!" and waits for a pick. Ten and five seconds
-- are said, then the game's call to pick, which cuts in.
local lastCountdown=nil
local function heroCountdown()
    local picker
    for _,r in pairs(rootsVisible) do if r.class=="HeroSelectWidget_C" then picker=r.obj;break end end
    if not valid(picker) then lastCountdown=nil;return end
    local ok,text=pcall(function()return clean(picker.CountdownText:GetText())end)
    if not ok or text=="" or text==lastCountdown then return end
    local was=lastCountdown
    lastCountdown=text
    if not was then return end -- the screen's announcement read it
    local n=tonumber(text:match("(%d+)%s*s"))
    local wasCounting=was:match("%d+%s*s")~=nil
    if n==10 or n==5 then say(seconds(text),true)
    elseif not n and wasCounting then say(seconds(text)) end
end
local function speakFeedback()
    if not feedback then return end
    feedback.scans=feedback.scans-1
    if feedback.scans>0 then return end
    local r=rootsVisible[feedback.root]
    local before=feedback.before
    feedback=nil
    -- A popup that opened or a screen that changed is announced on its own.
    if not r or (controls[1] and controls[1].root and controls[1].root.name~=r.name) then return end
    local fresh,size={},0
    for _,t in ipairs(r.texts) do
        if not before[t] and t:find("%a") and size<400 then fresh[#fresh+1]=t;size=size+#t end
    end
    -- A whole new page of text (another tab) is for F7, not for reading out unasked.
    if #fresh>0 and #fresh<=4 then say(sentences(fresh),true) end
end
-- The "/" key and the talent window. The game's own "Open talent tree"
-- hotkey (unbound by default; README says to bind it to "/") acts on it
-- first when bound; the mod looks half a second later and opens or closes
-- the window itself only if the game did nothing.
local talentKey=nil
local function talentsOpen()
    for _,r in pairs(rootsVisible) do if r.class=="W_Combat_PerkSelector_C" then return true end end
    return false
end
-- The talent panel of the match HUD on screen, if there is one.
local function talentPanel()
    for _,x in ipairs(FindAllOf("W_Combat_PerksMain_C") or {}) do
        if safe(x) then
            local ok,yes=pcall(function()
                if not x:IsVisible() then return false end
                local tree=x:GetOuter()
                local hud=valid(tree) and tree:GetOuter()
                return valid(hud) and hud:IsInViewport()
            end)
            if ok and yes then return x end
        end
    end
end
-- Whether a text field on screen has the keyboard (typing "/" in chat).
local function typingInField()
    for _,r in pairs(rootsVisible) do
        for _,c in ipairs(r.controls) do
            if c.role=="text field" and valid(c.obj) then
                local ok,f=pcall(function()return c.obj:HasKeyboardFocus() or c.obj:HasAnyUserFocus()end)
                if ok and f then return true end
            end
        end
    end
    return false
end
-- When the window last opened or closed, as seen by the scans: the game can
-- act on the key in the same frame, before the mod reads the key itself.
local talentState,talentChangedAt=false,0
local lastPointsSaid,lastPointsAt=-1,0
-- Talent points to spend, from the talent panel, or nil.
local function talentPoints(panel)
    local n
    pcall(function()
        local a,b,c,d={},{},{},{}
        panel:GetTotalSkillpointsData(a,b,c,d)
        n=tonumber(b["Total Skillpoints Available"])
    end)
    return n
end
-- The game opened the talent window by itself: it is shut again, and the
-- point is announced once ("1 talent point to spend. Slash opens talents.").
local function closeUnaskedTalents()
    talentAutoOpened=false
    local panel=talentPanel()
    if not panel then return end
    local ok,err=pcall(function()panel:SetTalentMenuVisibility(false,false,true)end)
    if not ok then log("Unasked talent window not closed: "..tostring(err));return end
    local n=talentPoints(panel) or 1
    if n~=lastPointsSaid or os.clock()-lastPointsAt>60 then
        lastPointsSaid,lastPointsAt=n,os.clock()
        say((n==1 and "1 talent point" or (math.floor(n).." talent points")).." to spend. Slash opens talents.",true)
        log("Talent window opened by the game: closed, "..n.." points to spend")
    end
end
local function checkTalentKey()
    if talentAutoOpened then closeUnaskedTalents() end
    local nowOpen=talentsOpen()
    if nowOpen~=talentState then talentState=nowOpen;talentChangedAt=os.clock() end
    if not talentKey or os.clock()-talentKey.at<0.5 then return end
    local k=talentKey;talentKey=nil
    local open=talentsOpen()
    if open~=k.wasOpen then
        log("Talent key: the game "..(open and "opened" or "closed").." the window")
        if not open then say("Talents closed") end
        return
    end
    local panel=talentPanel()
    if not panel then log("Talent key: no talent panel on screen");return end
    if not k.wasOpen then talentUserUntil=os.clock()+2 end
    local ok,err=pcall(function()panel:SetTalentMenuVisibility(not k.wasOpen,true,true)end)
    log("Talent key: mod "..(k.wasOpen and "closed" or "opened").." the window"..(ok and "" or (", failed: "..tostring(err))))
    if ok then
        if k.wasOpen then say("Talents closed") end
        lastScan=0
    end
end
-- The in-game scanner: Ctrl+Page Up/Down pick a category, Page Up/Down go
-- through what it finds, closest to your main base first. Everything is
-- looked up again on each key, so no actor is held between keys (or across
-- a garbage collection). On these maps north is the top of the screen (+X)
-- and east its right (+Y); distances are in meters (100 units).
local scanCategory,scanIndex=1,0
local compass={"north","north-east","east","south-east","south","south-west","west","north-west"}
local function me()
    local pc=FindFirstOf("RTSSamplePlayerController_C")
    if not valid(pc) then return nil end
    local ps=pc.PlayerState
    if not valid(ps) then return nil end
    local info={pc=pc,ps=ps}
    pcall(function()info.id=ps.NovaPlayerId end)
    pcall(function()info.team=ps.Team.TeamIndex end)
    pcall(function()
        local start=ps.NovaPlayerStart
        if valid(start) then local l=start:K2_GetActorLocation();info.base={x=l.X,y=l.Y} end
    end)
    return info
end
-- Player names by player id ("Angry Crab"), for saying who holds what.
local function playerNames()
    local names={}
    for _,ps in ipairs(FindAllOf("NovaPlayerState") or {}) do
        if safe(ps) then
            pcall(function()
                local name=clean(ps:GetPlayerName())
                if name~="" then names[ps.NovaPlayerId]=name end
            end)
        end
    end
    return names
end
-- Who holds a unit, as said: "yours", "allied", "neutral" or the holder's name.
local function holderOf(actor,self,names)
    local owner=actor.OwningComponent
    if not valid(owner) then return "" end
    local okt,team=pcall(function()return owner:GetTeamId()end)
    local okp,id=pcall(function()return owner.NovaPlayerId end)
    if okt and team==255 then return "neutral" end
    if okp and self.id and id==self.id then return "yours" end
    if okt and self.team and team==self.team then return "allied, "..(names[id] or "an ally") end
    return "enemy, "..((okp and names[id]) or "player "..tostring(id))
end
-- Direction as on screen: "north" is the top of the screen, whichever way
-- the camera is turned (yaw 0 looks along +X).
local function placeFrom(base,l,yaw)
    local dx,dy=l.X-base.x,l.Y-base.y
    local meters=math.floor(math.sqrt(dx*dx+dy*dy)/100+0.5)
    if meters<5 then return meters,"at your base" end
    local r=math.rad(yaw or 0)
    local up=dx*math.cos(r)+dy*math.sin(r)
    local right=-dx*math.sin(r)+dy*math.cos(r)
    local deg=math.deg(math.atan(right,up))%360
    return meters,meters.." meters "..compass[math.floor((deg+22.5)/45)%8+1]
end
local scanCategories={
    {
        name="XP towers",
        -- Hero capture points (Building_ControlPoint_HeroAType_C, "Remnant Pillar").
        find=function(self,names)
            local items={}
            for _,cap in ipairs(FindAllOf("NovaAreaCaptureComponent") or {}) do
                if safe(cap) then
                    pcall(function()
                        local a=cap:GetOwner()
                        if not valid(a) then return end
                        local cls=a:GetClass():GetFName():ToString()
                        if not cls:find("^Building_ControlPoint") then return end
                        local title="XP tower"
                        pcall(function()local t=clean(a.NovaPortrait.Title);if t~="" then title=t end end)
                        local l=a:K2_GetActorLocation()
                        local state=holderOf(a,self,names)
                        local okc,progress=pcall(function()return cap.CaptureProgress end)
                        local okst,cstate=pcall(function()return cap.CaptureState end)
                        -- A tower part way captured says how far.
                        if okc and type(progress)=="number" and progress>0.01 and progress<0.99 then
                            state=state..", being captured, "..math.floor(progress*100+0.5).." percent"
                        end
                        items[#items+1]={title=title,state=state,loc={X=l.X,Y=l.Y,Z=l.Z}}
                    end)
                end
            end
            return items
        end,
    },
    {
        name="Base expansion sites",
        -- Hexite Pits (BP_Hexite_Pit_C): a base building (Operating Tower,
        -- World Engine, Garrison Tower) is built on one. A pit with another
        -- building standing on it is taken, by that building's holder.
        find=function(self,names)
            local buildings={}
            for _,b in ipairs(FindAllOf("NovaBuilding") or {}) do
                if safe(b) then
                    pcall(function()
                        local cls=b:GetClass():GetFName():ToString()
                        if cls:find("Hexite_Pit") then return end
                        local l=b:K2_GetActorLocation()
                        buildings[#buildings+1]={actor=b,x=l.X,y=l.Y}
                    end)
                end
            end
            -- Sites an enemy has already built on are left out: only free ones,
            -- yours and your allies' are offered, each called "Expansion area".
            local items={}
            for _,p in ipairs(FindAllOf("BP_Hexite_Pit_C") or {}) do
                if safe(p) then
                    pcall(function()
                        local l=p:K2_GetActorLocation()
                        local state="free"
                        local enemy=false
                        for _,b in ipairs(buildings) do
                            local dx,dy=b.x-l.X,b.y-l.Y
                            if dx*dx+dy*dy<300*300 then
                                local holder=holderOf(b.actor,self,names)
                                if holder~="neutral" then
                                    enemy=holder:find("^enemy")~=nil
                                    local what=""
                                    pcall(function()what=clean(b.actor.NovaPortrait.Title)end)
                                    state=holder..(what~="" and (", "..what) or "")
                                    break
                                end
                            end
                        end
                        if enemy then return end
                        items[#items+1]={title="Expansion area",state=state,loc={X=l.X,Y=l.Y,Z=l.Z}}
                    end)
                end
            end
            return items
        end,
    },
}
local function scanItems()
    local self=me()
    if not self or not self.base then return nil end
    local names=playerNames()
    local cat=scanCategories[scanCategory]
    local items=cat.find(self,names)
    local yaw=0
    pcall(function()yaw=self.pc.PlayerCameraManager:GetCameraRotation().Yaw end)
    for _,it in ipairs(items) do it.meters,it.where=placeFrom(self.base,it.loc,yaw) end
    table.sort(items,function(a,b) if a.meters~=b.meters then return a.meters<b.meters end return a.where<b.where end)
    return items
end
local function scanSay(item,i,n)
    local parts={item.title}
    if item.state~="" then parts[#parts+1]=item.state end
    parts[#parts+1]=item.where
    say(table.concat(parts,", ")..", "..i.." of "..n)
    if not scanActive then scanActive=true;mode(true) end
end
-- Home on a scanner result: the camera jumps to it (the game's minimap jump),
-- and once it has arrived the mouse goes to the result's place on screen.
local pendingCursor=nil
local function scanFocus()
    if currentMap=="MainMenu" then return end
    if scanIndex<1 then say("Page Down picks a "..scanCategories[scanCategory].name:lower().." result first");return end
    local ok,items=pcall(scanItems)
    if not ok or not items or not items[scanIndex] then say("Nothing to go to");return end
    local item=items[scanIndex]
    local self=me()
    if not self then return end
    local okj,err=pcall(function()self.pc:RequestMinimapJumpTo({X=item.loc.X,Y=item.loc.Y,Z=item.loc.Z or 0})end)
    if not okj then log("Camera jump failed: "..tostring(err));say("Camera can't move there");return end
    pendingCursor={at=os.clock()+0.4,loc=item.loc,tries=0}
    say("Camera on "..item.title)
end
-- Puts the mouse on the result once the camera is there: the result's place
-- on screen, from the controller's projection, in viewport pixels.
local function placePendingCursor()
    if not pendingCursor or os.clock()<pendingCursor.at then return end
    local p=pendingCursor
    local self=me()
    if not self then pendingCursor=nil;return end
    local okp,x,y,w,h=pcall(function()
        local out={}
        local onScreen=self.pc:ProjectWorldLocationToScreen({X=p.loc.X,Y=p.loc.Y,Z=p.loc.Z or 0},out,false)
        -- A struct out parameter comes back as its fields in the table passed
        -- for it (out.X, out.Y), unlike plain values, which come back by name.
        local s=out.ScreenLocation or out
        local vx,vy={},{}
        self.pc:GetViewportSize(vx,vy)
        return tonumber(s.X),tonumber(s.Y),tonumber(vx.SizeX),tonumber(vy.SizeY),onScreen
    end)
    if okp and x and w and w>0 then
        pendingCursor=nil
        packet("cursor",string.format("%.1f %.1f %d %d",x,y,w,h))
        log(string.format("Mouse to %.0f,%.0f of %dx%d",x,y,w,h))
    else
        p.tries=p.tries+1;p.at=os.clock()+0.2
        if p.tries>5 then pendingCursor=nil;log("Mouse not moved: "..tostring(x)) end
    end
end
local function scanStep(step,category)
    if currentMap=="MainMenu" or currentMap=="" then return end
    if category then
        scanCategory=(scanCategory-1+step)%#scanCategories+1
        scanIndex=0
        local ok,items=pcall(scanItems)
        local n=(ok and items) and #items or 0
        say(scanCategories[scanCategory].name..", "..(n==1 and "1 item" or (n.." items")))
        return
    end
    local ok,items=pcall(scanItems)
    if not ok then log("Scanner failed: "..tostring(items));say("Scanner not ready");return end
    if not items then say("Scanner not ready");return end
    if #items==0 then say("No "..scanCategories[scanCategory].name);return end
    scanIndex=scanIndex+step
    if scanIndex<1 then scanIndex=#items elseif scanIndex>#items then scanIndex=1 end
    scanSay(items[scanIndex],scanIndex,#items)
end
local function handle(event)
    if event=="activate" then activate()
    elseif event=="scanfocus" then scanFocus()
    elseif event=="scannext" then scanStep(1)
    elseif event=="scanprevious" then scanStep(-1)
    elseif event=="scancategorynext" then scanStep(1,true)
    elseif event=="scancategoryprevious" then scanStep(-1,true)
    elseif event=="talents" then
        if currentMap~="MainMenu" and not typingInField() then
            local open=talentsOpen()
            if open~=talentState then talentState=open;talentChangedAt=os.clock() end
            if os.clock()-talentChangedAt<0.6 then
                -- The game's own binding has just opened or closed it.
                log("Talent key: the game "..(open and "opened" or "closed").." the window")
                if not open then say("Talents closed") end
            else talentKey={at=os.clock(),wasOpen=open} end
        end
    elseif event=="toggle" then
        browseOverride=not browsing
        browsing=browseOverride
        if browsing then
            say("Browse mode on. Tab and the arrows move, Enter presses, F7 reads the screen, F6 turns browse mode off.")
            if cursor>0 and controls[cursor] then lastFocus="";describe(controls[cursor],true) end
            if cursor==0 and #controls>0 then move(1) end
        else say("Browse mode off. The arrows go to the game.") end
        mode()
    elseif event=="read" then readScreen()
    elseif event=="repeat" then if lastSpoken~="" then packet("speak",lastSpoken) end
    elseif event=="next" then move(1)
    elseif event=="previous" then move(-1)
    elseif event=="nextgroup" then moveGroup(1)
    elseif event=="previousgroup" then moveGroup(-1)
    elseif event=="increase" then adjustCurrent(1)
    elseif event=="decrease" then adjustCurrent(-1)
    elseif event=="first" then cursor=0;move(1)
    elseif event=="last" then cursor=0;move(-1)
    elseif event=="escape" or event=="lostfocus" then
        -- Escape goes to the game as usual. After a lost window focus the
        -- native side forgot the mode, so it is sent again.
        mode(true)
        -- The talent window has no Escape of its own (the game ignores the
        -- key there): it is closed through the talent panel's own switch,
        -- as the player closing it, or the window's ClosePerks if not.
        if event=="escape" then
            for _,r in pairs(rootsVisible) do
                if r.class=="W_Combat_PerkSelector_C" and valid(r.obj) then
                    local ok,err=pcall(function()
                        local tree=r.obj:GetOuter()
                        local panel=valid(tree) and tree:GetOuter()
                        if not valid(panel) then error("no talent panel") end
                        panel:SetTalentMenuVisibility(false,false,true)
                    end)
                    if not ok then
                        log("Talent panel close failed: "..tostring(err))
                        ok,err=pcall(function()r.obj:ClosePerks()end)
                    end
                    log("Talents "..(ok and "closed" or ("not closed: "..tostring(err))))
                    if ok then say("Talents closed");lastScan=0 end
                    break
                end
            end
        end
    end
end

-- devcmd.txt in the log folder: developer commands for driving the menus from
-- a script. One per line: "press <label>", "dump <file>", "read", "next",
-- "previous", "activate". Results go to devresult.txt.
-- Finds a control by label: the same spelling first, then any case, then a
-- label that starts with it ("Host Game" for "Host Game, starts Canyon").
local function findLabel(list,arg)
    for i,c in ipairs(list) do if c.label==arg then return i,c end end
    for i,c in ipairs(list) do if c.label:sub(1,#arg+2)==arg..", " then return i,c end end
    for i,c in ipairs(list) do if c.label:lower()==arg:lower() then return i,c end end
end
local function devCommands()
    local f=io.open(base.."devcmd.txt","r")
    if not f then return end
    local text=f:read("*a");f:close();os.remove(base.."devcmd.txt")
    text=text:gsub("^\239\187\191","") -- a UTF-8 byte order mark from an editor
    local results={}
    for line in text:gmatch("[^\r\n]+") do
        local cmd,arg=line:match("^(%S+)%s*(.-)$")
        if cmd=="press" then
            local _,target=findLabel(controls,arg)
            if target then
                local ok,res=pcall(press,target)
                results[#results+1]=(ok and res and "pressed " or "failed ")..arg
                lastScan=0;lastFocus=""
            else results[#results+1]="not found "..arg end
        elseif cmd=="dump" then
            if lastFound then pcall(dump,lastFound,arg~="" and arg or nil);results[#results+1]="dumped "..arg end
        elseif cmd=="funcs" then
            -- Lists the Blueprint functions of a control's class and of the user
            -- widget that owns it: the row widgets expose handlers worth calling.
            local target
            for _,name in ipairs(rootOrder) do
                for _,c in ipairs(rootsVisible[name].controls) do if c.label:lower()==arg:lower() then target=c;break end end
                if target then break end
            end
            if not target then results[#results+1]="not found "..arg
            else
                local function listFunctions(obj)
                    local names={}
                    pcall(function()
                        local cls=obj:GetClass()
                        while valid(cls) do
                            local clsName=cls:GetFName():ToString()
                            if clsName=="UserWidget" or clsName=="Widget" or clsName=="Object" then break end
                            cls:ForEachFunction(function(fn)
                                local params={}
                                pcall(function() fn:ForEachProperty(function(prop) params[#params+1]=prop:GetClass():GetFName():ToString():gsub("Property","").." "..prop:GetFName():ToString() end) end)
                                names[#names+1]=clsName..":"..fn:GetFName():ToString().."("..table.concat(params,", ")..")"
                            end)
                            cls=cls:GetSuperStruct()
                        end
                    end)
                    return names
                end
                results[#results+1]="control "..target.obj:GetClass():GetFName():ToString()..": "..table.concat(listFunctions(target.obj),", ")
                pcall(function()
                    local outer=target.obj:GetOuter()
                    if valid(outer) and outer:GetClass():GetFName():ToString()=="WidgetTree" then outer=outer:GetOuter() end
                    if valid(outer) then results[#results+1]="owner "..outer:GetClass():GetFName():ToString().." ("..outer:GetFName():ToString().."): "..table.concat(listFunctions(outer),", ") end
                end)
            end
        elseif cmd=="props" then
            -- Lists the properties (with simple values) of the user widget that owns a control.
            local target
            for _,name in ipairs(rootOrder) do
                for _,c in ipairs(rootsVisible[name].controls) do if c.label:lower()==arg:lower() then target=c;break end end
                if target then break end
            end
            if not target then results[#results+1]="not found "..arg
            else
                pcall(function()
                    local outer=target.obj:GetOuter()
                    if valid(outer) and outer:GetClass():GetFName():ToString()=="WidgetTree" then outer=outer:GetOuter() end
                    if not valid(outer) then return end
                    local out={}
                    local cls=outer:GetClass()
                    while valid(cls) do
                        local clsName=cls:GetFName():ToString()
                        if clsName=="UserWidget" then break end
                        cls:ForEachProperty(function(prop)
                            local pname=prop:GetFName():ToString()
                            local ptype=prop:GetClass():GetFName():ToString():gsub("Property","")
                            local value=""
                            if ptype=="Int" or ptype=="Float" or ptype=="Bool" or ptype=="Str" or ptype=="Text" or ptype=="Name" or ptype=="Byte" or ptype=="Enum" or ptype=="Double" then
                                local ok,v=pcall(function()return outer[pname]end)
                                if ok then value="="..clean(v) end
                            elseif ptype=="Array" then
                                local ok,v=pcall(function()return outer[pname]:GetArrayNum()end)
                                if ok then value="[" ..tostring(v).."]" end
                            end
                            out[#out+1]=ptype.." "..pname..value
                        end)
                        cls=cls:GetSuperStruct()
                    end
                    results[#results+1]="owner "..outer:GetClass():GetFName():ToString()..": "..table.concat(out,", ")
                end)
            end
        elseif cmd=="read" then readScreen();results[#results+1]="read"
        elseif cmd=="next" then move(1)
        elseif cmd=="previous" then move(-1)
        elseif cmd=="activate" then activate()
        elseif cmd=="escape" then handle("escape");results[#results+1]="escape"
        elseif cmd=="talents" then handle("talents");results[#results+1]="talents"
        elseif cmd=="event" then handle(arg);results[#results+1]="event "..tostring(arg)
        elseif cmd=="nextgroup" then moveGroup(1);results[#results+1]=controls[cursor] and controls[cursor].label or "none"
        elseif cmd=="previousgroup" then moveGroup(-1);results[#results+1]=controls[cursor] and controls[cursor].label or "none"
        elseif cmd=="lists" then
            -- Every list view on screen: its items and the names their data objects carry.
            local lines={}
            for _,lv in ipairs(FindAllOf("ListViewBase") or {}) do
                pcall(function()
                    if not safe(lv) or not lv:IsVisible() then return end
                    local owner=ownerWidget(lv)
                    local n=-1;pcall(function()n=lv:GetNumItems()end)
                    local shown=0;pcall(function()lv:GetDisplayedEntryWidgets():ForEach(function()shown=shown+1 end)end)
                    lines[#lines+1]=lv:GetClass():GetFName():ToString().." "..lv:GetFName():ToString().." in "..(owner and owner:GetClass():GetFName():ToString() or "?").." items="..n.." shown="..shown
                    for i=0,math.min(n,14)-1 do
                        pcall(function()
                            local item=lv:GetItemAt(i)
                            local line="  "..i..": "..(valid(item) and (item:GetClass():GetFName():ToString().." "..item:GetFName():ToString()) or "nil")
                            for _,p in ipairs({"DisplayName","Name","FactionName","DeckName","Title","Text","Label","FactionDisplayName","MercenaryName"}) do
                                pcall(function()local v=clean(item[p]);if v~="" then line=line.." "..p.."='"..v.."'" end end)
                            end
                            lines[#lines+1]=line
                        end)
                    end
                    pcall(function()lv:GetDisplayedEntryWidgets():ForEach(function(_,e)local w=e:get();if valid(w) then lines[#lines+1]="  entry "..w:GetClass():GetFName():ToString().." "..w:GetFName():ToString() end end)end)
                end)
            end
            results[#results+1]=table.concat(lines,"\n")
        elseif cmd=="probe" then
            -- The whole tree of the first visible widget of a class, hidden parts included.
            local lines={}
            for _,w in ipairs(FindAllOf(arg) or {}) do
                if safe(w) and #lines<400 then
                    pcall(function()
                        if not w:IsVisible() then return end
                        local function walk(o,d)
                            if d>14 or #lines>400 or not valid(o) then return end
                            local line=string.rep(" ",d)..o:GetClass():GetFName():ToString().." "..o:GetFName():ToString()
                            pcall(function()line=line.." vis="..tostring(o:GetVisibility())end)
                            pcall(function()local t=clean(o:GetText());if t~="" then line=line.." text='"..t.."'" end end)
                            pcall(function()local t=clean(o:GetToolTipText());if t~="" then line=line.." tip='"..t.."'" end end)
                            lines[#lines+1]=line
                            pcall(function()local r=o.WidgetTree.RootWidget;if valid(r) then walk(r,d+1) end end)
                            pcall(function()for i=0,o:GetChildrenCount()-1 do walk(o:GetChildAt(i),d+1) end end)
                        end
                        lines[#lines+1]="== "..w:GetFullName()
                        walk(w,0)
                    end)
                    if #lines>0 and arg~="W_LobbyTeamPlayer_C" then break end
                end
            end
            results[#results+1]=table.concat(lines,"\n")
        elseif cmd=="map" then results[#results+1]="current map: "..tostring(currentMap)
        elseif cmd=="lua" then
            -- Developer experiments: runs one chunk with the mod's helpers at hand.
            local env=setmetatable({controls=controls,cursor=cursor,findLabel=findLabel,ownerWidget=ownerWidget,valid=valid,clean=clean,
                log=log,say=say,lobbyController=lobbyController,lobbyGameMode=lobbyGameMode,findFunction=findFunction,
                FindAllOf=FindAllOf,StaticFindObject=StaticFindObject,FindFirstOf=FindFirstOf},{__index=_G})
            local chunk,err=load(arg,"devlua","t",env)
            if not chunk then results[#results+1]="compile error: "..tostring(err)
            else
                local ok,res=pcall(chunk)
                results[#results+1]=(ok and "ok: " or "error: ")..tostring(res)
            end
        elseif cmd=="slotinfo" then
            -- The fields of each lobby row's slot info.
            local lines={}
            for _,w in ipairs(FindAllOf("W_LobbyTeamPlayer_C") or {}) do
                pcall(function()
                    if not safe(w) or not w:IsVisible() then return end
                    local prop
                    w:GetClass():ForEachProperty(function(p) if p:GetFName():ToString()=="NativeSlotInfo" then prop=p end end)
                    local cls=w:GetClass():GetSuperStruct()
                    while not prop and valid(cls) do
                        cls:ForEachProperty(function(p) if p:GetFName():ToString()=="NativeSlotInfo" then prop=p end end)
                        cls=cls:GetSuperStruct()
                    end
                    local line=w:GetFName():ToString()..":"
                    if prop then
                        local st=prop:GetStruct()
                        local info=w.NativeSlotInfo
                        st:ForEachProperty(function(f)
                            local n=f:GetFName():ToString()
                            local v="?";pcall(function()local x=info[n];v=(type(x)=="userdata" and valid(x)) and x:GetFName():ToString() or clean(x)end)
                            line=line.." "..n.."="..v
                        end)
                    else line=line.." no NativeSlotInfo property" end
                    lines[#lines+1]=line
                end)
            end
            results[#results+1]=table.concat(lines,"\n")
        elseif cmd=="where" then
            -- Where a control is on screen, from its Slate geometry.
            local _,target=findLabel(controls,arg)
            if not target then results[#results+1]="not found "..arg
            else
                local x,y=centre(target.obj)
                local info=""
                pcall(function()
                    local g=target.obj:GetCachedGeometry()
                    local lib=StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary")
                    local s=lib:GetLocalSize(g)
                    info=string.format(" local size %.1f x %.1f",s.X,s.Y)
                end)
                results[#results+1]=(x and string.format("centre %.0f, %.0f",x,y) or "no position")..info
            end
        elseif cmd=="objprops" then
            -- Properties and values of the first object of a class (data objects, not widgets).
            local lines={}
            for _,o in ipairs(FindAllOf(arg) or {}) do
                if safe(o) then
                    pcall(function()
                        local cls=o:GetClass()
                        lines[#lines+1]="== "..o:GetFullName()
                        while valid(cls) do
                            local cn=cls:GetFName():ToString()
                            if cn=="Object" then break end
                            cls:ForEachProperty(function(prop)
                                local pn=prop:GetFName():ToString()
                                local pt=prop:GetClass():GetFName():ToString():gsub("Property","")
                                local v=""
                                pcall(function()
                                    local x=o[pn]
                                    if pt=="Object" or pt=="Class" or pt=="SoftObject" then v=valid(x) and x:GetFullName() or "nil"
                                    else v=clean(x) end
                                end)
                                lines[#lines+1]="  "..cn.."."..pn.." ("..pt..") = "..v
                            end)
                            cls=cls:GetSuperStruct()
                        end
                    end)
                    break
                end
            end
            results[#results+1]=table.concat(lines,"\n")
        elseif cmd=="findfn" then
            -- "findfn Fn Class1,Class2": looks the function up on each /Script/RTS class.
            local fn,list=arg:match("^(%S+)%s+(.+)$")
            local lines={}
            for cls in (list or ""):gmatch("[^,]+") do
                pcall(function()
                    local f=StaticFindObject("/Script/RTS."..cls..":"..fn)
                    if valid(f) then
                        local params={}
                        f:ForEachProperty(function(p) params[#params+1]=p:GetClass():GetFName():ToString():gsub("Property","").." "..p:GetFName():ToString() end)
                        lines[#lines+1]=cls..":"..fn.."("..table.concat(params,", ")..")"
                    end
                end)
            end
            results[#results+1]=#lines>0 and table.concat(lines,"\n") or "none"
        elseif cmd=="classfuncs" then
            -- All functions a /Script/RTS class declares, with parameters.
            local lines={}
            pcall(function()
                local c=StaticFindObject("/Script/RTS."..arg)
                if not valid(c) then lines[1]="no class "..arg;return end
                c:ForEachFunction(function(f)
                    local params={}
                    pcall(function()f:ForEachProperty(function(p) params[#params+1]=p:GetClass():GetFName():ToString():gsub("Property","").." "..p:GetFName():ToString() end)end)
                    lines[#lines+1]=f:GetFName():ToString().."("..table.concat(params,", ")..")"
                end)
            end)
            results[#results+1]=table.concat(lines,"\n")
        elseif cmd=="findfunc" then
            -- Every function with this name, its class and parameters.
            local lines={}
            for _,fn in ipairs(FindAllOf("Function") or {}) do
                pcall(function()
                    if fn:GetFName():ToString()==arg then
                        local params={}
                        fn:ForEachProperty(function(p) params[#params+1]=p:GetClass():GetFName():ToString():gsub("Property","").." "..p:GetFName():ToString() end)
                        lines[#lines+1]=fn:GetFullName().."("..table.concat(params,", ")..")"
                    end
                end)
            end
            results[#results+1]=#lines>0 and table.concat(lines,"\n") or "none"
        elseif cmd=="order" then
            -- The browse order as the arrows go through it.
            local names={}
            for i,c in ipairs(controls) do
                local team=c.rowContext and c.rowContext.group
                names[#names+1]=i..". "..(team and (team..": ") or "")..c.label.." ("..c.role..")"..((c.rowContext and c.rowContext.you) and " [you]" or "")
            end
            results[#results+1]=table.concat(names,"\n")
        elseif cmd=="tree" then
            -- Everything inside a control: classes, names, texts and icon textures.
            local target
            for _,c in ipairs(controls) do if c.label:lower()==arg:lower() then target=c;break end end
            if not target then results[#results+1]="not found "..arg
            else
                local lines={}
                local function walk(o,d)
                    if d>8 or not valid(o) then return end
                    local line=string.rep("  ",d)..o:GetClass():GetFName():ToString().." "..o:GetFName():ToString()
                    pcall(function()line=line.." visible="..tostring(o:IsVisible())end)
                    pcall(function()local t=clean(o:GetText());if t~="" then line=line.." text='"..t.."'" end end)
                    pcall(function()local r=o.Brush.ResourceObject;if valid(r) then line=line.." brush="..r:GetFullName() end end)
                    pcall(function()local t=clean(o:GetToolTipText());if t~="" then line=line.." tooltip='"..t.."'" end end)
                    lines[#lines+1]=line
                    pcall(function()local r=o.WidgetTree.RootWidget;if valid(r) then walk(r,d+1) end end)
                    pcall(function()for i=0,o:GetChildrenCount()-1 do walk(o:GetChildAt(i),d+1) end end)
                end
                walk(target.obj,0)
                pcall(function()
                    local p=target.obj:GetParent()
                    for _=1,3 do if valid(p) then lines[#lines+1]="parent: "..p:GetClass():GetFName():ToString().." "..p:GetFName():ToString();p=p:GetParent() end end
                end)
                results[#results+1]=table.concat(lines,"\n")
            end
        elseif cmd=="increase" then adjustCurrent(1);results[#results+1]="increased"
        elseif cmd=="decrease" then adjustCurrent(-1);results[#results+1]="decreased"
        elseif cmd=="select" then
            -- Puts the browse cursor on a control by label.
            local index=findLabel(controls,arg)
            if index then
                waitingFor=nil
                browseOverride=true;browsing=true;cursor=index;mode()
                describe(controls[index],false)
                results[#results+1]="selected "..arg.." ("..controls[index].role..")"
            else results[#results+1]="not found "..arg end
        elseif cmd=="state" then
            local c=controls[cursor]
            results[#results+1]=c and (c.label..": "..state(c)) or "no cursor"
        else results[#results+1]="unknown "..tostring(cmd) end
    end
    local r=io.open(base.."devresult.txt","w")
    if r then r:write(table.concat(results,"\n"));r:close() end
end

local tick,errors,offThread=0,0,0
local gameThreadLoop=false
local nextRootRefresh=0
local function refreshRoots()
    local list=FindAllOf("UserWidget") or {}
    local fresh,count={},0
    for _,w in ipairs(list) do
        if safe(w) then
            -- Widgets inside a Blueprint class's template tree ("W_Foo_C:WidgetTree.Bar")
            -- are never on screen, and calling functions on them has crashed the game.
            local ok,name=pcall(function()return w:GetFullName()end)
            if ok and not name:find("_C:WidgetTree%.",1) then fresh[#fresh+1]=w;count=count+1 end
        end
    end
    roots=fresh
    return count
end
-- Nothing is scanned until a map has finished loading and two seconds have
-- passed: during loads the game builds widgets on other threads, and the
-- first scans here ran inside the engine's first frame.
local mapLoadedAt=nil
local startedAt=os.clock()
-- The engine's first frame lasts through the startup movie and the initial
-- load, and ticks from UE4SS arrive during it. Only the world's clock tells
-- real frames apart: it is read as plain properties (engine, viewport, world)
-- so nothing is called on the engine until it has ticked twenty times.
local worlds,worldNames,worldTimes,framesSeen,nextWorldLookup,clockLogged={},{},{},0,0,false
local statics=nil
local function worldReady()
    if not mapLoadedAt then
        if os.clock()-startedAt>20 then mapLoadedAt=os.clock() end -- no LoadMap hook seen: assume the map was up before the mod started
        return false
    end
    if os.clock()-mapLoadedAt<2 then return false end
    if os.clock()>=nextWorldLookup then
        nextWorldLookup=os.clock()+1
        local ok,list=pcall(FindAllOf,"World")
        worlds={};worldNames={}
        if ok and list then
            for _,w in ipairs(list) do
                if valid(w) then
                    worlds[#worlds+1]=w
                    local okn,n=pcall(function()return w:GetFName():ToString()end)
                    worldNames[#worlds]=okn and n or "?"
                end
            end
        end
    end
    -- UWorld's clocks are not reflected, so they are read through GameplayStatics.
    if not valid(statics) then
        statics=nil
        local ok,s=pcall(StaticFindObject,"/Script/Engine.Default__GameplayStatics")
        if ok and valid(s) then statics=s else return false end
    end
    local advanced=false
    local report={}
    for i,w in ipairs(worlds) do
        local ok,t=pcall(function()return statics:GetRealTimeSeconds(w) end)
        if ok and type(t)=="number" then
            -- The world whose clock moves is the map the player is in.
            if worldTimes[i]~=nil and worldTimes[i]~=t then advanced=true;currentMap=worldNames[i] or currentMap end
            worldTimes[i]=t
        end
        if not clockLogged then report[#report+1]=string.format("%s=%s",pcall(function()return w:GetFName():ToString()end) and w:GetFName():ToString() or "?",ok and tostring(t) or "error") end
    end
    if not clockLogged and #worlds>0 then clockLogged=true;log("World clocks: "..table.concat(report,", ")) end
    if advanced then framesSeen=framesSeen+1 end
    return framesSeen>=20
end
-- trace.txt: where the first ticks and the first scans got to, for finding a hang.
local function trace(step)
    if tick>5 and scanCount>=3 then return end
    local f=io.open(base.."trace.txt",tick==1 and step=="pump" and "w" or "a")
    if f then f:write(tick," ",step,"\n");f:close() end
end
-- Garbage collection on the mod's schedule. The engine frees destroyed
-- widgets at each collection (every 61 seconds by default), and a widget
-- the mod still held from its last scan was then freed memory: that crashed
-- the game twice, right after a tab switch. So the mod asks for a collection
-- itself every 45 seconds, which also resets the engine's own timer so it
-- never fires on its own, and lets go of every widget just before: the
-- collection runs at the end of that frame, and the next tick rebuilds
-- everything from fresh objects.
-- Real time. The engine's own timer is 61 seconds in the menus, but in a
-- match a collection came 41 seconds after the map load (twice, each time
-- followed by a crash), so the mod's comes well before either.
local GC_INTERVAL_MS=25000
local nextGC=nil
local gcLogged=0
local gcIntervalLoggedFor=""
local kismet=nil
local function forgetWidgets()
    roots={}
    -- Names only are kept: the next scan finds the cursor and the announced panels by name.
    local stripped={}
    for i,c in ipairs(controls) do stripped[i]={name=c.name,label=c.label,ownLabel=c.ownLabel,role=c.role,root=c.root,rowContext=c.rowContext} end
    controls=stripped
    lastFound=nil
    worlds={};nextWorldLookup=0
end
-- Garbage collections the mod does not start (a map load, the game's own
-- timer, a match script) are noticed with a marker: a plain object of the
-- mod's own that nothing holds, so any collection frees it. When it is gone
-- (or its memory now holds another object, with another name), every widget
-- is let go before anything touches one.
local sentinel,sentinelName,sentinelSeq,sentinelFailed=nil,nil,0,false
local function makeSentinel()
    sentinelSeq=sentinelSeq+1
    sentinelName="ZSA_GCMarker_"..sentinelSeq
    sentinel=nil
    local ok,s=pcall(function()
        return StaticConstructObject(StaticFindObject("/Script/CoreUObject.Object"),StaticFindObject("/Engine/Transient"),FName(sentinelName))
    end)
    if ok and valid(s) then sentinel=s
    elseif not sentinelFailed then sentinelFailed=true;log("Collection marker could not be made: "..tostring(s)) end
end
local function collectionHappened()
    if not sentinel then return false end
    local ok,alive=pcall(function()return sentinel:IsValid() and sentinel:GetFName():ToString()==sentinelName end)
    return not (ok and alive)
end
local function collectGarbage(now)
    if not valid(kismet) then
        kismet=nil
        local ok,k=pcall(StaticFindObject,"/Script/Engine.Default__KismetSystemLibrary")
        if ok and valid(k) then kismet=k end
    end
    if not kismet then return end
    forgetWidgets()
    local ok,err=pcall(function()kismet:CollectGarbage()end)
    if not ok then log("CollectGarbage failed: "..tostring(err)) elseif gcLogged<20 then gcLogged=gcLogged+1;log("Garbage collection requested") end
    nextRootRefresh=0;lastScan=-1000000 -- rebuild from fresh widgets on the next tick
end
local initialized=false
local function initialize()
    initialized=true
    resolveTypes()
    log("ZeroSpace Access "..VERSION.." started")
    print("[ZeroSpaceAccess] "..VERSION.." initialized\n")
    say("ZeroSpace Access "..VERSION)
end
local function update()
    local ok,err=pcall(function()
        tick=tick+1
        trace("pump")
        pump()
        trace("init")
        if tick==1 then log("Update loop running") end
        if tick%200==0 then log(string.format("Alive: tick %d (%d off-thread, game-thread loop=%s), %d scans, %d roots on screen, %d controls, map loaded=%s, frames seen=%d, browsing=%s",tick,offThread,tostring(gameThreadLoop),scanCount,#rootOrder,#controls,tostring(mapLoadedAt~=nil),framesSeen,tostring(browsing))) end
        local f=io.open(base.."events.txt","rb")
        local events=f and f:read("*a") or "";if f then f:close() end
        local status
        status,events=events:match("^([^\r\n]*)\r?\n?(.*)$")
        if status~="thread ok" then offThread=offThread+1;trace("off thread");return end
        -- Before any widget or world object is touched this tick.
        if sentinel and collectionHappened() then
            forgetWidgets();nextRootRefresh=0;lastScan=-1000000
            log("Garbage collection noticed; widgets let go")
            makeSentinel()
        end
        trace("ready?")
        if not worldReady() then trace("not ready");return end
        if initialized and not sentinel and not sentinelFailed then makeSentinel() end
        -- The engine's collection interval on this map, for the log.
        if initialized and gcIntervalLoggedFor~=currentMap and currentMap~="" then
            gcIntervalLoggedFor=currentMap
            pcall(function()
                local k=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
                log("Map "..currentMap..": engine collects every "..tostring(k:GetConsoleVariableFloatValue("gc.TimeBetweenPurgingPendingKillObjects")).." s")
            end)
        end
        -- Class lookups wait until the menu has been up for twenty frames: at
        -- the first frame the game is still building its menu widgets on a
        -- worker thread, and a launch crashed in the same tick as the lookups.
        if not initialized then initialize() end
        local now=tick*50
        if now>=nextRootRefresh then
            nextRootRefresh=now+2000
            trace("refreshRoots")
            local count=refreshRoots()
            if scanCount==0 then log(count.." user widgets loaded; map ready") end
        end
        trace("scan")
        -- A scan costs 30 to 50 ms of the game thread on a busy screen, so it
        -- runs every 300 ms of real time, and at once after a key press.
        local realNow=os.clock()*1000
        -- "/" asks for the talent window: an opening now is the player's, even
        -- when the game's own binding opens it before the mod reads the key.
        if events:find("talents",1,true) then talentUserUntil=os.clock()+2 end
        if realNow-lastScan>=300 or events~="" then
            -- A scan that fails leaves the rest of the tick running (keys,
            -- developer commands, garbage collection). If scans keep failing,
            -- browse mode goes off, so the keys are the game's again.
            local okScan,scanErr=pcall(scan,realNow)
            if okScan then
                -- Reading works again: browse mode goes back to deciding by itself.
                if failedScans>=3 then browseOverride=nil;log("Screen readable again") end
                failedScans=0
                speakFeedback();heroCountdown()
            else
                lastScan=realNow
                failedScans=failedScans+1
                errors=errors+1
                if errors<=10 or errors%100==0 then log("ERROR in scan: "..tostring(scanErr)) end
                if failedScans==3 and browsing then
                    browsing=false;browseOverride=false;mode(true)
                    log("Browse mode off: the screen could not be read")
                end
            end
        end
        trace("scanned")
        -- Automatic browse mode: on the main menu map whenever there is
        -- something to browse, and anywhere a menu layer has taken over the
        -- screen (the game lobby, which loads the match's map behind it),
        -- unless F6 said otherwise.
        local wanted=browseOverride
        if wanted==nil then wanted=menuLayerUp() end
        if wanted~=browsing then
            browsing=wanted
            -- A match screen (the hero picker) puts you on its first control
            -- straight away, after its announcement.
            local top=controls[1] and controls[1].root
            if browsing and top and matchScreens[top.class] then
                local sig=controls[1].name.."|"..controls[1].label.."|"..state(controls[1])
                -- Unless the scan already put you there and said it.
                if not (cursor==1 and lastFocus==sig) then
                    cursor=1;screen=top.name
                    describe(controls[1],false,true)
                    lastFocus=sig
                end
            end
            if browsing and not hinted.menu then
                hinted.menu=true
                say("Arrow keys move through the menu, Enter presses, F7 reads the screen, F6 turns this off.",true)
            end
        end
        mode(tick%40==0)
        -- The widget diagnostic touches every loaded widget, so it only runs on
        -- request: create diagnose.txt in the log folder.
        if scanCount>0 and tick%40==0 then
            local flag=io.open(base.."diagnose.txt","r")
            if flag then flag:close();os.remove(base.."diagnose.txt");pcall(diagnose);log("Widget diagnostic written") end
        end
        for event in events:gmatch("[^\r\n]+") do handle(event) end
        checkTalentKey()
        placePendingCursor()
        if scanCount>0 and tick%10==0 then devCommands() end
        focusSpeech()
        -- Last thing in the tick: nothing may touch a widget after letting go of them.
        local clock=os.clock()*1000
        if not nextGC then nextGC=clock+GC_INTERVAL_MS end
        if clock>=nextGC then nextGC=clock+GC_INTERVAL_MS;collectGarbage(now) end
    end)
    if not ok then
        errors=errors+1
        if errors<=10 or errors%100==0 then log("ERROR "..tostring(err));print("[ZeroSpaceAccess] "..tostring(err).."\n") end
    end
end

-- Everything below registers from the script's top level. This UE4SS build
-- frees callbacks that were registered from inside another callback (its
-- "callback garbage collector"), which silently killed loops started from
-- within ExecuteInGameThread.
-- No NotifyOnNewObject: it fires on whichever thread creates the widget, and
-- this game creates menu widgets off the game thread. Roots are refreshed
-- with FindAllOf every two seconds instead.
-- A map load collects garbage too, so every widget and world is let go here.
pcall(function() RegisterLoadMapPreHook(function() mapLoadedAt=nil;framesSeen=0;worldTimes={};worlds={};roots={};lastFound=nil;controls={};rootsVisible={};rootOrder={};lastFocus="";screen="";announcedRoots={};browseOverride=nil;currentMap="";browsing=false;cursor=0;nextGC=nil;returnStack={};popupOrder={};emptyAtShow={};scanIndex=0;scanActive=false;pendingCursor=nil;talentUserOpen=false;talentAutoOpened=false end) end)
pcall(function() RegisterLoadMapPostHook(function() mapLoadedAt=os.clock();framesSeen=0;worldTimes={};nextWorldLookup=0;nextRootRefresh=0;log("Map loaded") end) end)
-- The game-thread loop is preferred. If it has not fired within three
-- seconds (its engine-tick hook does not always resolve in this game), an
-- async loop hops onto the game thread every 50 ms instead.
if type(LoopInGameThreadWithDelay)=="function" then
    pcall(LoopInGameThreadWithDelay,50,function() gameThreadLoop=true;update() end)
end
local fallbackAfter=os.clock()+3
LoopAsync(50,function()
    if gameThreadLoop then return true end
    if os.clock()>=fallbackAfter then ExecuteInGameThread(update) end
    return false
end)
