local ADDON, S = ...

-- Options live in the game's own panel: Esc > Options > AddOns > Steward,
-- stat priority on the main page, "Guide", "Gear" and "Quests" sub-pages, all Blizzard's standard controls.

local function addCheckbox(category, key, label, tooltip, onChange)
    local variable = "Steward_" .. key
    local setting = Settings.RegisterAddOnSetting(category, variable, key, StewardDB, type(S.defaults[key]), label,
        S.defaults[key])
    local init = Settings.CreateCheckbox(category, setting, tooltip)
    if Settings.SetOnValueChangedCallback then
        Settings.SetOnValueChangedCallback(variable, onChange or function() S:SettingsChanged() end)
    end
    return setting, init
end

-- a slider for a number setting (sizes in percent, amounts to keep); label shows the value with fmt
local function addSlider(category, key, label, tooltip, lo, hi, step, fmt, onChange)
    if not (Settings.CreateSlider and Settings.CreateSliderOptions) then return end
    local variable = "Steward_" .. key
    local setting = Settings.RegisterAddOnSetting(category, variable, key, StewardDB, "number", label, S.defaults[key])
    local opts = Settings.CreateSliderOptions(lo, hi, step)
    if opts and opts.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
        opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return fmt(math.floor(v + 0.5)) end)
    end
    local init = Settings.CreateSlider(category, setting, opts, tooltip)
    if Settings.SetOnValueChangedCallback then
        Settings.SetOnValueChangedCallback(variable, onChange or function() S:SettingsChanged() end)
    end
    return setting, init
end
local function pct(v) return v .. "%" end
local function under(init, parentInit, fn)
    if init and init.SetParentInitializer and parentInit then init:SetParentInitializer(parentInit, fn) end
end

local function specOptions()
    local c = Settings.CreateControlTextContainer()
    c:Add("auto", "Auto-detect (" .. (S:DetectSpec()) .. ")")
    for _, name in ipairs(S:ClassSpecs()) do c:Add(name, name) end
    return c:GetData()
end

-- the leveling builds Wowhead's guide offers for your spec (most specs have one)
local function buildOptions()
    local c = Settings.CreateControlTextContainer()
    local choices = (S.BUILD_CHOICES[S:PlayerClass() or ""] or {})[S:CurrentSpec() or ""]
    if choices then
        for _, b in ipairs(choices) do c:Add(b.id, b.label) end
    else
        c:Add("default", "Wowhead's leveling build (the only one for " .. (S:CurrentSpec() or "your spec") .. ")")
    end
    return c:GetData()
end

function S:InitOptions()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then
        error("this client has no Settings panel API")
    end

    local main, mainLayout = Settings.RegisterVerticalLayoutCategory("Steward")
    if mainLayout and CreateSettingsListSectionHeaderInitializer then
        mainLayout:AddInitializer(CreateSettingsListSectionHeaderInitializer(
            "Your leveling companion (v" .. S.version .. ")"))
    end

    -- shared by every part of Steward: gear, quest rewards (and later the rotation helper)
    -- per character since 0.39.0; an account-wide pick from before moves to this character once
    if StewardCharDB.gearSpec == nil then
        local old = StewardDB.gearSpec
        StewardCharDB.gearSpec = (old and old ~= "auto") and old or "auto"
    end
    StewardDB.gearSpec = "auto"
    local specSetting = Settings.RegisterAddOnSetting(main, "Steward_gearSpec", "gearSpec", StewardCharDB, "string",
        "Spec", S.defaults.gearSpec)
    Settings.CreateDropdown(main, specSetting, specOptions,
        "Your spec decides which gear and quest rewards Steward picks, your talents, your rotation helper and your action bars. " ..
        "Before level 10 you use your class's starting spec. Auto-detect goes by your talents.")
    if Settings.SetOnValueChangedCallback then
        Settings.SetOnValueChangedCallback("Steward_gearSpec", function()
            S:SettingsChanged()
            if S.UpdateSpecButtons then S:UpdateSpecButtons() end
        end)
    end

    addCheckbox(main, "logTab", "Steward log tab in the chat window",
        "A Steward tab in your chat window that lists everything Steward does for you: gear, selling, buying, repairs, talents, training, quests, flights, loot rolls and action bars. Closed the tab by mistake? Turn this off and on again.")
    addCheckbox(main, "chatNotes", "Notes in chat",
        "Also put Steward's messages in your main chat. The Steward tab has them either way.")
    local rotSet, rotInit = addCheckbox(main, "rotationHelper", "Show what to press next in combat",
        "Icons above your bars show your next spells, and the button lights up. It never presses anything for you.")
    local function rotOn() return rotSet:GetValue() end
    local _, rsInit = addCheckbox(main, "rotationStrip", "The strip of icons above your bars",
        "The next button to press, big, and the two after it.")
    under(rsInit, rotInit, rotOn)
    local _, rgInit = addCheckbox(main, "rotationGlow", "Light up the button on your bars",
        "The button for your next spell glows.")
    under(rgInit, rotInit, rotOn)
    local _, rzInit = addSlider(main, "rotationSize", "Strip size", "How big the strip of icons is.", 50, 200, 10, pct)
    under(rzInit, rotInit, rotOn)
    addCheckbox(main, "buffReminders", "Remind me of missing buffs",
        "Out of combat, the button for a buff you're missing lights up gold.")
    addCheckbox(main, "dungeonNotes", "Dungeon notes",
        "When you enter a dungeon, a card shows which quests to bring and what to watch out for.")
    addCheckbox(main, "talentsAuto", "Spend talent points for me",
        "Spends each point as soon as you get it. Hold Shift when you level up to spend it yourself.")
    -- per character: which of the guide's leveling builds to follow (only shown when your class has a spec whose
    -- Wowhead page offers more than one; none does at the moment)
    if StewardCharDB.talentBuild == nil then StewardCharDB.talentBuild = "default" end
    if next(S.BUILD_CHOICES[S:PlayerClass() or ""] or {}) then
    local buildSetting = Settings.RegisterAddOnSetting(main, "Steward_talentBuild", "talentBuild", StewardCharDB, "string",
        "Talent build", "default")
    Settings.CreateDropdown(main, buildSetting, buildOptions,
        "The talent build Steward follows for your spec. Most specs have only one.")
    if Settings.SetOnValueChangedCallback then
        Settings.SetOnValueChangedCallback("Steward_talentBuild", function() S:SettingsChanged() end)
    end
    end

    addCheckbox(main, "reloadButton", "Show a Reload button",
        "A small Reload button at the top of your screen. Drag it to move it.")
    addCheckbox(main, "mapPin", "Put the game's map pin on the guide's spot",
        "Also put the game's map pin where Steward is sending you. It can cover the quest marker, so it's off to start with. Pins you place yourself always work.")
    addCheckbox(main, "mateLine", "Show where my party is going",
        "If a party member uses Steward, see where it's sending them: a line in your tracker and a blue line on your map. Click the tracker line to start the blue line at you or at them.")
    addCheckbox(main, "shareRoute", "Tell my party where my guide is taking me",
        "Party members who use Steward see where you're headed and why. Nothing else is shared.")
    addCheckbox(main, "reportsShare", "Send my Steward report to group members who collect them",
        "If someone in your group collects reports to fix Steward, yours is sent to them now and then, quietly. It has what Steward did, its errors and your routes. Never your chat.")
    addCheckbox(main, "reportsCollect", "Collect Steward reports from my group",
        "For whoever fixes Steward. Group members who agreed to share send you their reports by themselves.")
    if mainLayout and CreateSettingsButtonInitializer then
        mainLayout:AddInitializer(CreateSettingsButtonInitializer("First-time setup", "Run it again",
            function() if S.ShowSetup then S:ShowSetup() end end,
            "The setup a new player sees.", true))
        mainLayout:AddInitializer(CreateSettingsButtonInitializer("All settings", "Reset to defaults",
            function() if S.ConfirmReset then S:ConfirmReset() end end,
            "Puts every Steward setting back to how it started, then reloads. Your guide progress, arrow position and action bars stay.", true))
        mainLayout:AddInitializer(CreateSettingsButtonInitializer("Steward report", "Send my Steward report",
            function() if S.ShareStart then S:ShareStart() end end,
            "Send what Steward did and its errors to a friend who uses Steward, so they can fix problems. " ..
            "You pick who, and they're asked first.", true))
        local n, people = 0, 0
        if S.Share then n, people = S.Share.ReportCount() end
        mainLayout:AddInitializer(CreateSettingsButtonInitializer("Friends' reports", "Delete them",
            function() if S.ShareConfirmDelete then S:ShareConfirmDelete() end end,
            "Steward reports friends sent you, kept with your Steward settings: " .. n .. " from " .. people ..
            (people == 1 and " friend" or " friends") .. " when the game started. The newest 3 per friend are kept.", true))
    end

    -- Guide
    local guidePage, guideLayout = Settings.RegisterVerticalLayoutSubcategory(main, "Guide")
    local gShow, gInit = addCheckbox(guidePage, "guideShow", "Show leveling guide",
        "Shows your guide at the top of the quest tracker. Right-click a step to skip it.")
    local aShow, aInit = addCheckbox(guidePage, "guideArrow", "Show waypoint arrow",
        "An arrow on screen pointing to where the guide wants you to go. Drag it to move it.")
    if aInit and aInit.SetParentInitializer then
        aInit:SetParentInitializer(gInit, function() return gShow:GetValue() end)
    end
    local _, ljInit = addCheckbox(guidePage, "guideLevelJump", "Keep the guide at my level",
        "If the guide is on quests far below your level, it skips ahead to your level. Never backward.")
    under(ljInit, gInit, function() return gShow:GetValue() end)
    local _, saInit = addSlider(guidePage, "stepsAhead", "Steps shown ahead",
        "How many upcoming steps the tracker shows under the current one. Click one to jump to it.", 0, 10, 1, tostring)
    under(saInit, gInit, function() return gShow:GetValue() end)
    local _, ssInit = addCheckbox(guidePage, "mapStepSpots", "Mark the step's other spots on the map and minimap",
        "When a step has more than one spot, the others get a small gold dot on your map and minimap.")
    if ssInit and ssInit.SetParentInitializer then
        ssInit:SetParentInitializer(gInit, function() return gShow:GetValue() end)
    end
    addCheckbox(guidePage, "profGuide", "Profession guide (beta)",
        "Shows how to level your professions in the tracker: what to make, how many, and where to learn the next recipe. Click a step to go there. For Mining and Herbalism, it takes you around the best spots for your skill.")
    addCheckbox(guidePage, "rxpRoute", "Route to RestedXP's waypoint",
        "If you use RestedXP Guides, Steward plans the trip to where its arrow points, with flights, boats and your Hearthstone. Steward's own guide pauses meanwhile.")
    addCheckbox(guidePage, "guideDungeons", "Include dungeons",
        "Send me into dungeons and their quests, where the guide has them. Off: quests only.")
    local function arrowOn() return gShow:GetValue() and aShow:GetValue() end
    local _, asInit = addSlider(guidePage, "arrowSize", "Arrow size", "How big the arrow is (its words too).", 50, 200, 10, pct)
    under(asInit, aInit, arrowOn)
    local _, alInit = addCheckbox(guidePage, "arrowLocked", "Lock the arrow in place", "Stops the arrow moving when you drag it by mistake.")
    under(alInit, aInit, arrowOn)
    if guideLayout and CreateSettingsButtonInitializer then
        local bInit = CreateSettingsButtonInitializer("Arrow position", "Put it back",
            function() if S.ResetArrowPosition then S:ResetArrowPosition() end end, "Moves the arrow back above the middle of the screen.", true)
        guideLayout:AddInitializer(bInit)
        under(bInit, aInit, arrowOn)
    end
    -- how the guide is followed (per character); also on the quest log
    if StewardCharDB.guideMode ~= "strict" and StewardCharDB.guideMode ~= "free" then StewardCharDB.guideMode = "guide" end
    local modeSetting = Settings.RegisterAddOnSetting(guidePage, "Steward_guideMode", "guideMode", StewardCharDB, "string",
        "Guide mode", "guide")
    local modeInit = Settings.CreateDropdown(guidePage, modeSetting, function()
        local c = Settings.CreateControlTextContainer()
        c:Add("strict", S.GUIDE_MODE_LABEL.strict)
        c:Add("guide", S.GUIDE_MODE_LABEL.guide)
        c:Add("free", S.GUIDE_MODE_LABEL.free)
        return c:GetData()
    end, "Guide + my quests: follow the guide, with your own quests added in. Steward changes the order to save walking.\n\n" ..
        "Strict: the guide exactly as written, in order.\n\n" ..
        "Free: no guide. Take whatever quests you like and Steward plans the shortest way through them.\n\n" ..
        "You can also switch at the top of the world map.")
    S.modeSetting = modeSetting
    if Settings.SetOnValueChangedCallback then
        Settings.SetOnValueChangedCallback("Steward_guideMode", function() S:ApplyGuideMode() end)
    end
    local function smartOn() return modeSetting:GetValue() == "guide" end
    local _, dynInit = addCheckbox(guidePage, "guideDynamic", "Smart routing",
        "Do the guide's steps in whatever order means the least walking.")
    if dynInit and dynInit.SetParentInitializer then dynInit:SetParentInitializer(modeInit, smartOn) end
    addCheckbox(guidePage, "guideReplacesQuests", "Guide replaces the quest list",
        "Hide the game's quest list from the tracker while the guide is on. Your quest log isn't affected. Quest items you can use get a button by the guide.")
    local _, fillInit = addCheckbox(guidePage, "fillerQuests", "Extra quests instead of grinding",
        "If you're below the guide's level, Steward sends you to nearby quests the guide skips until you catch up.")
    if fillInit and fillInit.SetParentInitializer then fillInit:SetParentInitializer(modeInit, smartOn) end
    addCheckbox(guidePage, "objectiveHints", "Objective hints",
        "Shows which creature drops a quest item. Point at a quest in the list to see how far each objective is.")
    local _, tInit = addCheckbox(guidePage, "guideTravel", "Plan the fastest route to far-away steps",
        "Uses your flight paths, boats, zeppelins, the tram and your hearthstone.")
    if tInit and tInit.SetParentInitializer then
        tInit:SetParentInitializer(gInit, function() return gShow:GetValue() end)
    end
    -- what trips may use: the guide's, your map pin's and "Travel to" a group member's (Nick 11-22)
    local function replanTrips()
        S:SettingsChanged()
        if S.ReplanTravel then pcall(S.ReplanTravel) end
        local who = S.FollowName and S:FollowName()
        if who and S.FollowMember then pcall(S.FollowMember, S, who) end
    end
    addCheckbox(guidePage, "travelFly", "Trips may use flight paths",
        "Off: Steward never sends you to a flight master.", replanTrips)
    addCheckbox(guidePage, "travelHearth", "Trips may use your Hearthstone",
        "Off: no trip starts with \"Hearth to ...\", so your Hearthstone stays where you want it.", replanTrips)
    addCheckbox(guidePage, "travelTeleport", "Trips may use your teleport spells",
        "A mage's city teleports and a druid's Teleport: Moonglade.", replanTrips)
    addCheckbox(guidePage, "travelBoats", "Trips may use boats, zeppelins and skycutters",
        "Off: no boats or zeppelins. The tram and portals are still used.", replanTrips)
    -- the travel path is a drawing only: changing it touches nothing in the guide
    if S.Path then
        local pShow, pInit = addCheckbox(guidePage, "pathShow", "Draw the way on the map and minimap",
            "A line on your map and dots on your minimap showing the way, around cliffs and water and over bridges. A faint line means Steward is guessing.",
            function() S.Path.SettingChanged() end)
        if S.Path3D then
            addCheckbox(guidePage, "path3D", "Use the new 3D routes where they are mapped",
                "A more exact line: through buildings and caves and around trees and rocks.",
                function() S.Path.SettingChanged() end)
        end
        -- fastest or roads: also switched on the world map and beside the guide's header
        local routeSetting = Settings.RegisterAddOnSetting(guidePage, "Steward_pathRoute", "pathRoute", StewardDB, "string",
            "Route", S.defaults.pathRoute)
        local routeInit = Settings.CreateDropdown(guidePage, routeSetting, function()
            local c = Settings.CreateControlTextContainer()
            c:Add("fastest", "Fastest")
            c:Add("roads", "Stick to roads")
            return c:GetData()
        end, "Fastest: the shortest way. Stick to roads: longer, but safer where monsters are too strong. You can also switch on the world map.")
        if routeInit and routeInit.SetParentInitializer then
            routeInit:SetParentInitializer(pInit, function() return pShow:GetValue() end)
        end
        if Settings.SetOnValueChangedCallback then
            Settings.SetOnValueChangedCallback("Steward_pathRoute", function() S.Path.SettingChanged() end)
        end
        -- how that switch looks on the world map
        local styleSetting = Settings.RegisterAddOnSetting(guidePage, "Steward_pathMapSwitch", "pathMapSwitch", StewardDB,
            "string", "Switch on the map", S.defaults.pathMapSwitch)
        local styleInit = Settings.CreateDropdown(guidePage, styleSetting, function()
            local c = Settings.CreateControlTextContainer()
            c:Add("box", "A box with both words")
            c:Add("round", "A round button, like the map's pin")
            return c:GetData()
        end, "How the Fastest / Stick to roads switch looks on the world map.")
        if styleInit and styleInit.SetParentInitializer then
            styleInit:SetParentInitializer(pInit, function() return pShow:GetValue() end)
        end
        if Settings.SetOnValueChangedCallback then
            Settings.SetOnValueChangedCallback("Steward_pathMapSwitch", function() S.Path.RefreshSwitches() end)
        end
    end
    local _, flyInit = addCheckbox(guidePage, "guideAutoFly", "Take the guide's flights automatically",
        "When you open the flight map, Steward picks where to fly. Hold Shift to pick yourself.")
    if flyInit and flyInit.SetParentInitializer then
        flyInit:SetParentInitializer(gInit, function() return gShow:GetValue() end)
    end
    local _, homeInit = addCheckbox(guidePage, "guideAutoHome", "Set your hearthstone where the guide says",
        "When the guide says to set your Hearthstone, talking to the innkeeper does it. Hold Shift to skip.")
    if homeInit and homeInit.SetParentInitializer then
        homeInit:SetParentInitializer(gInit, function() return gShow:GetValue() end)
    end
    local _, trInit = addCheckbox(guidePage, "guideTraining", "Route me to my class trainer when it's a good time",
        "When you have new spells to learn, Steward fits in a trip to your trainer.")
    if trInit and trInit.SetParentInitializer then
        trInit:SetParentInitializer(gInit, function() return gShow:GetValue() and modeSetting:GetValue() == "guide" end)
    end
    local _, rInitG = addCheckbox(guidePage, "guideReplace", "Hide the quest list while the guide is shown",
        "When off, your normal quest list stays below the guide.")
    if rInitG and rInitG.SetParentInitializer then
        rInitG:SetParentInitializer(gInit, function() return gShow:GetValue() end)
    end

    -- Arrow: pick the arrow from pictures of all of them
    if not S:BuildArrowPage(main) then
        -- no picture page on this client: a plain list instead
        local styleSetting = Settings.RegisterAddOnSetting(guidePage, "Steward_arrowStyle", "arrowStyle", StewardDB,
            "string", "Arrow style", S.defaults.arrowStyle)
        Settings.CreateDropdown(guidePage, styleSetting, function()
            local c = Settings.CreateControlTextContainer()
            for _, st in ipairs(S:ArrowStyles()) do c:Add(st.key, st.label) end
            return c:GetData()
        end, "Pick which of the game's own arrows points the way.")
        if Settings.SetOnValueChangedCallback then
            Settings.SetOnValueChangedCallback("Steward_arrowStyle", function() S:SettingsChanged() end)
        end
    end

    -- Gear
    local gear = Settings.RegisterVerticalLayoutSubcategory(main, "Gear")
    local autoSetting, autoInit = addCheckbox(gear, "gearAuto", "Auto-equip upgrades",
        "Equips better gear from your bags automatically. Waits until combat ends.")
    local _, boeInit = addCheckbox(gear, "gearBoE", "Include bind-on-equip items",
        "When off, bind-on-equip upgrades stay in your bags.")
    if boeInit and boeInit.SetParentInitializer then
        boeInit:SetParentInitializer(autoInit, function() return autoSetting:GetValue() end)
    end
    addCheckbox(gear, "lootRolls", "Roll Need or Greed on gear for me",
        "In a group: Need on upgrades you can wear, Greed on other gear. Everything else is up to you. " ..
        "Hold Shift when the roll comes up to roll yourself.")
    addCheckbox(gear, "gearTest", "Test mode (don't equip anything)",
        "Steward still works out upgrades but never equips them.")


    -- Quests (accept, hand in, rewards)
    local quests = Settings.RegisterVerticalLayoutSubcategory(main, "Quests")
    local qAccept, qInit = addCheckbox(quests, "questAccept", "Accept quests automatically",
        "Takes quests when you talk to the quest giver. Hold Shift to choose yourself.")
    local whichSetting = Settings.RegisterAddOnSetting(quests, "Steward_questAcceptWhich", "questAcceptWhich",
        StewardDB, "string", "Which quests", S.defaults.questAcceptWhich)
    local whichInit = Settings.CreateDropdown(quests, whichSetting, function()
        local c = Settings.CreateControlTextContainer()
        c:Add("guide", "Quests in my guide")
        c:Add("all", "Every quest (not grey or repeatable)")
        return c:GetData()
    end, "\"Quests in my guide\" keeps your quest log to what your leveling route uses.")
    if whichInit and whichInit.SetParentInitializer then
        whichInit:SetParentInitializer(qInit, function() return qAccept:GetValue() end)
    end
    addCheckbox(quests, "questTurnin", "Turn in finished quests automatically",
        "Hands in finished quests when you talk to the quest giver.")
    local rAuto, rInit = addCheckbox(quests, "rewardsAuto", "Pick the best reward",
        "When a quest gives you a choice, takes the biggest upgrade for your spec.")
    local _, sellInit = addCheckbox(quests, "rewardsSell", "If nothing is an upgrade, take the highest vendor price",
        "Off: you choose when no reward is an upgrade.")
    if sellInit and sellInit.SetParentInitializer then
        sellInit:SetParentInitializer(rInit, function() return rAuto:GetValue() end)
    end

    -- Look: the LEVEL UP poster. (The console style's bag screen and bags-full prompt are parked until they're ready,
    -- Nick 11-21, so their Style and Button prompt choices are gone for now.)
    local look, lookLayout = Settings.RegisterVerticalLayoutSubcategory(main, "Look")
    local pSet, pInit = addCheckbox(look, "levelupPoster", "LEVEL UP poster",
        "A LEVEL UP poster for a few seconds when you level up, after combat. Esc closes it. Made so far: Human Paladin, Human Warrior, Orc Warrior, Gnome Priest.")
    local _, sInit = addCheckbox(look, "levelupSound", "Play the poster's sounds", "The game's own spell sounds, in time with the poster.")
    under(sInit, pInit, function() return pSet:GetValue() end)
    if lookLayout and CreateSettingsButtonInitializer then
        lookLayout:AddInitializer(CreateSettingsButtonInitializer("Level-up poster", "Preview",
            function() if S.LevelUp then S.LevelUp.Preview() end end,
            "Play your LEVEL UP poster now (Human Paladin's if yours isn't made yet). Click to replay, right-click for the next one, Esc to close.", true))
    end

    -- Vendor and trainer
    local vendor = Settings.RegisterVerticalLayoutSubcategory(main, "Vendor and trainer")
    addCheckbox(vendor, "vendorSell", "Sell grey items", "Sells grey items when you open a merchant. Hold Shift to skip.")
    addCheckbox(vendor, "vendorSellGear", "Sell gear you won't wear",
        "Sells white and green gear that's worse than yours or that you can't use. Never blues, tools, fishing poles, shirts or tabards.")
    addCheckbox(vendor, "vendorRepair", "Repair your gear", "Repairs at merchants who can, if you have the gold.")
    addCheckbox(vendor, "vendorSellFood", "Sell food and drink you've outgrown",
        "Sells food and drink once you carry something better. Never buff food or conjured food.")
    local fSet, fInit = addCheckbox(vendor, "vendorFood", "Buy food", "Buys the best food the merchant has that you can eat. Mages who can conjure as good don't buy any.")
    local _, fkInit = addSlider(vendor, "foodKeep", "How much food", "Buys up to this many.", 5, 60, 5, tostring)
    under(fkInit, fInit, function() return fSet:GetValue() end)
    local dSet, dInit = addCheckbox(vendor, "vendorDrink", "Buy drinks", "For classes that use mana. Mages who can conjure as good don't buy any.")
    local _, dkInit = addSlider(vendor, "drinkKeep", "How many drinks", "Buys up to this many.", 5, 60, 5, tostring)
    under(dkInit, dInit, function() return dSet:GetValue() end)
    addCheckbox(vendor, "vendorAmmo", "Buy arrows or bullets", "For the bow, crossbow or gun you have on.")
    local rSet, rnInit = addCheckbox(vendor, "vendorRunes", "Buy runes (mage)",
        "Buys the runes your Teleport and Portal spells need.")
    local _, rkInit = addSlider(vendor, "runeKeep", "How many of each rune", "Buys up to this many.", 5, 20, 5, tostring)
    under(rkInit, rnInit, function() return rSet:GetValue() end)
    addCheckbox(vendor, "profBuy", "Buy for your professions",
        "With the profession guide on, buys what your next profession step needs from the merchant. Never more than 60% of your gold at once.")
    addCheckbox(vendor, "bagsDeleteJunk", "Delete junk when your bags are full",
        "When your bags are full, Steward deletes your cheapest grey item, no asking, but only if it's worth it: when looting, only for a quest item or something that sells for more than that grey (then it loots it for you); when a quest hands you an item, always (then it takes the quest again). The game only lets an add-on delete during a key press or click, so it happens on your very next one (moving counts). A chat line says what went; each one is noted in your saved data.")
    addCheckbox(vendor, "vendorTrain", "Learn new spells at your class trainer",
        "Learns every spell you can afford as soon as you talk to your trainer.")
    addCheckbox(vendor, "trainProfessions", "Learn new recipes at your profession trainers",
        "Learns every recipe you can afford for professions you already have. Never learns a new profession. Hold Shift to skip.")
    addCheckbox(vendor, "demonBooks", "Buy your demons' spell books (warlock)",
        "Buys new spell books at the Demon Trainer. A button by your demon's portrait teaches each one.")

    -- Action bars
    local bars, barsLayout = Settings.RegisterVerticalLayoutSubcategory(main, "Action bars")
    addCheckbox(bars, "barsAuto", "Arrange my action bars",
        "Puts your spells and items on your bars, most important first, and works with however many bars you have on. " ..
        "New spells go in by themselves. Buttons you set yourself are left alone.")
    if barsLayout and CreateSettingsButtonInitializer then
        barsLayout:AddInitializer(CreateSettingsButtonInitializer("Lay out again", "Arrange everything",
            function() S:ResetBars() end, "Clears the bars Steward manages and lays them all out again.", true))
        barsLayout:AddInitializer(CreateSettingsButtonInitializer("Before Steward", "Put my old bars back",
            function() S:RestoreBars() end, "Puts back the buttons you had before Steward arranged them, and stops arranging.", true))
    end

    Settings.RegisterAddOnCategory(main)
    S.category = main
end

function S:OpenOptions()
    if not (self.category and Settings and Settings.OpenToCategory) then return false end
    local id = self.category.GetID and self.category:GetID() or self.category.ID
    Settings.OpenToCategory(id)
    return true
end
