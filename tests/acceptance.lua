require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/ISReloadWeaponAction"
require "TimedActions/ISGrabItemAction"

local variants = {
    {"Base.PopEmpty", "EasySilencers.CanDiet", "PopCanDietWorld"},
    {"Base.Pop2Empty", "EasySilencers.CanOriginal", "PopCanRedWorld"},
    {"Base.Pop3Empty", "EasySilencers.CanMint", "PopCanFizzWorld"},
    {"Base.BeerCanEmpty", "EasySilencers.CanBeer", "BeerCanEmptyWorld"},
}
local shotKey = "EasySilencersRemainingShots"
local repairedName = "ES regression M9"
local marker = "ESAcceptanceWorld.txt"
local runner, resumeAttempted

local function log(message)
    print("[ES-TEST] " .. message)
end

local function waitUntil(predicate, reason, frames)
    for _ = 1, frames or 480 do
        if predicate() then return end
        coroutine.yield()
    end
    error(reason)
end

local function waitFrames(frames)
    for _ = 1, frames do coroutine.yield() end
end

local function getItem(inventory, kind)
    local items = inventory:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item:getFullType() == kind then return item end
    end
end

local function savedWorld()
    local file = getFileReader(marker, false)
    if not file then return end
    local name = file:readLine()
    file:close()
    return name
end

local function checkWeapon(player, weapon, expectedRadius, expectedRange, expectedSound)
    assert(weapon:getSoundRadius() == expectedRadius, "radius " .. tostring(weapon:getSoundRadius()))
    assert(weapon:getMaxRange() == expectedRange, "range " .. tostring(weapon:getMaxRange()))
    assert(weapon:getSwingSound() == expectedSound, "sound " .. tostring(weapon:getSwingSound()))
end

local function mount(player, weapon, part)
    local action = ISUpgradeWeapon:new(player, weapon, part)
    assert(action:isValid(), "native attach rejected " .. part:getFullType())
    ISTimedActionQueue.add(action)
    waitUntil(function() return weapon:getWeaponPart("Canon") == part end, "native attach timed out")
    waitFrames(5)
end

local function unmount(player, weapon, part)
    local action = ISRemoveWeaponUpgrade:new(player, weapon, "Canon")
    assert(action:isValid(), "native detach rejected")
    ISTimedActionQueue.add(action)
    waitUntil(function() return weapon:getWeaponPart("Canon") == nil end, "native detach timed out")
    assert(player:getInventory():contains(part), "detached part missing")
    waitFrames(5)
end

local function testNew(player)
    player:setTimedActionInstantCheat(true)
    local inv = player:getInventory()
    log("BEGIN new game")
    assert(not getItem(inv, "Base.Screwdriver"))
    local recipe = assert(getScriptManager():getCraftRecipe("ESCraftCanSuppressor")
        or getScriptManager():getCraftRecipe("EasySilencers.ESCraftCanSuppressor"), "recipe not found")
    local weapon = inv:AddItem("Base.Pistol")
    local otherWeapon = inv:AddItem("Base.Pistol2")
    local parts = {}
    local originalSound = weapon:getSwingSound()
    player:setPrimaryHandItem(weapon)
    for _ = 1, 6 do getCore():doZoomScroll(0, -1) end
    checkWeapon(player, weapon, 100, 15, originalSound)
    assert(getScriptManager():getGameSound("ESCommonPistol"), "sound missing")
    assert(getTexture("media/textures/Item_ES_CanSuppressor.png"), "icon missing")
    log("RECIPE_SOUND_ICON_FOUND")

    for i, variant in ipairs(variants) do
        local emptyCan = assert(inv:AddItem(variant[1]))
        local pipe = assert(inv:AddItem("Base.MetalPipe"))
        ISInventoryPaneContextMenu.OnNewCraft(emptyCan, recipe, 0, false)
        local part
        waitUntil(function() part = getItem(inv, variant[2]); return part ~= nil end, "craft failed " .. variant[1])
        waitFrames(3)
        assert(not inv:contains(emptyCan) and not inv:contains(pipe), "ingredients not consumed")
        assert(part:getWorldStaticModel() == "Base." .. variant[3], tostring(part:getWorldStaticModel()))
        assert(part:getName() == getItemNameFromFullType(variant[2]) and (part:getName() == parts.name or i == 1), "unexpected name " .. tostring(part:getName()))
        parts.name = part:getName()
        parts[i] = part
        assert(not part:canAttach(player, otherWeapon), "wrong gun accepted")
        mount(player, weapon, part)
        checkWeapon(player, weapon, 35, 13, "ESCommonPistol")
        waitFrames(12)
        getCore():TakeFullScreenshot("ES-mounted-" .. i .. ".png")
        unmount(player, weapon, part)
        checkWeapon(player, weapon, 100, 15, originalSound)
        log("VARIANT " .. variant[1] .. " -> " .. part:getFullType() .. " -> " .. part:getWorldStaticModel())
    end
    local context = ISInventoryPaneContextMenu.createMenu(0, true, {weapon}, 800, 350)
    local upgrade = assert(context:getOptionFromName(getText("ContextMenu_Add_Weapon_Upgrade")), "no install menu")
    local sub = assert(context:getSubMenu(upgrade.subOption), "no variants submenu")
    local choices = {}
    for _, option in ipairs(sub.options) do
        if option.onSelect == ISInventoryPaneContextMenu.onUpgradeWeapon then
            choices[option.param1:getFullType()] = option
        end
    end
    for _, variant in ipairs(variants) do
        assert(choices[variant[2]], "menu is missing " .. variant[2])
    end
    context:hideAndChildren()
    log("A01_A02_LOGIC_AND_MENU_PASS")

    local part = parts[1]
    log("BEGIN firing")
    mount(player, weapon, part)
    player:setPrimaryHandItem(weapon)
    player:setAuthorizeMeleeAction(true)
    weapon:setJamGunChance(0)
    weapon:setRoundChambered(true)
    weapon:setCurrentAmmoCount(2)
    weapon:setContainsClip(true)
    waitFrames(10)
    ISReloadWeaponAction.attackHook(player, 0, weapon)
    waitUntil(function() return part:getModData()[shotKey] == 499 end, "loaded shot did not decrement")
    waitFrames(70)

    weapon:setRoundChambered(false)
    weapon:setCurrentAmmoCount(0)
    ISReloadWeaponAction.attackHook(player, 0, weapon)
    waitFrames(70)
    assert(part:getModData()[shotKey] == 499, "dry fire changed durability")
    part:getModData()[shotKey] = 1
    weapon:setRoundChambered(true)
    weapon:setCurrentAmmoCount(1)
    checkWeapon(player, weapon, 35, 13, "ESCommonPistol")
    ISReloadWeaponAction.attackHook(player, 0, weapon)
    waitUntil(function() return weapon:getWeaponPart("Canon") == nil end, "last shot did not break")
    assert(part:getModData()[shotKey] == 0 and not inv:contains(part), "spent part survived")
    checkWeapon(player, weapon, 100, 15, originalSound)
    log("A03_PASS")

    local a, b = parts[2], parts[3]
    a:getModData()[shotKey], b:getModData()[shotKey] = 475, 421
    mount(player, weapon, a)
    unmount(player, weapon, a)
    assert(a:getModData()[shotKey] == 475)
    local secondM9 = inv:AddItem("Base.Pistol")
    mount(player, secondM9, a)
    assert(a:getModData()[shotKey] == 475)
    player:setPrimaryHandItem(secondM9)
    waitFrames(5)
    secondM9:setBloodLevel(1)
    secondM9:setName(repairedName .. string.rep(" (" .. getText("IGUI_ClothingName_Bloody") .. ")", 100))
    assert(secondM9:getDisplayName() ~= repairedName, "legacy name was not seeded")
    local state = ModData.getOrCreate("ESAcceptance")
    state.attachedGun = secondM9:getID()
    state.unattachedPart = b:getID()
    save(true)
    local file = getFileWriter(marker, true, false)
    file:write(getWorld():getWorld() .. "\n")
    file:close()
    log("SAVED world=" .. getWorld():getWorld())
end

local function testReload(player)
    local state = ModData.getOrCreate("ESAcceptance")
    local inv = player:getInventory()
    local weapon = assert(inv:getItemWithID(state.attachedGun), "no saved weapon")
    local part = assert(inv:getItemWithID(state.unattachedPart), "no saved unmounted part")
    local attached = assert(weapon:getWeaponPart("Canon"), "no saved attachment")
    assert(attached:getFullType() == variants[2][2] and attached:getModData()[shotKey] == 475, "mounted variant/wear lost")
    assert(part:getFullType() == variants[3][2] and part:getModData()[shotKey] == 421, "loose variant/wear lost")
    assert(weapon:getDisplayName() == repairedName, "legacy name was not repaired on load")
    assert(weapon:isBloody(), "repair removed actual blood")
    player:setPrimaryHandItem(weapon)
    waitFrames(5)
    checkWeapon(player, weapon, 35, 13, "ESCommonPistol")
    log("A04_RELOAD_PASS")

    local recipe = assert(getScriptManager():getCraftRecipe("ESCraftCanSuppressor")
        or getScriptManager():getCraftRecipe("EasySilencers.ESCraftCanSuppressor"))
    local pipe = inv:AddItem("Base.MetalPipe")
    local tin = inv:AddItem("Base.TinCanEmpty")
    local nonempty = inv:AddItem("Base.PopEmpty")
    nonempty:getFluidContainer():addFluid("Water", 0.1)
    assert(not nonempty:getFluidContainer():isEmpty(), "test container stayed empty")
    for _, invalid in ipairs({tin, nonempty}) do
        local logic = HandcraftLogic.new(player, nil, nil)
        local containers = ArrayList.new()
        containers:add(inv)
        logic:setContainers(containers)
        logic:setRecipeFromContextClick(recipe, invalid)
        assert(not logic:canPerformCurrentRecipe(), "recipe accepted invalid input " .. invalid:getFullType())
    end
    inv:Remove(pipe)
    inv:Remove(tin)
    inv:Remove(nonempty)
    log("A01_NEGATIVE_INPUTS_PASS")

    player:setTimedActionInstantCheat(true)
    unmount(player, weapon, attached)
    local square = player:getCurrentSquare()
    local dropped = {}
    for i, variant in ipairs(variants) do
        local can = i == 3 and part or i == 2 and attached or inv:AddItem(variant[2])
        inv:Remove(can)
        square:AddWorldInventoryItem(can, 0.18 + (i % 2) * 0.56, 0.18 + math.floor((i - 1) / 2) * 0.56, 0)
        assert(can:getWorldItem(), "drop failed " .. variant[2])
        dropped[i] = can
    end
    waitFrames(30)
    getCore():TakeFullScreenshot("ES-ground.png")
    waitFrames(8)
    for i, can in ipairs(dropped) do
        ISTimedActionQueue.add(ISGrabItemAction:new(player, can:getWorldItem(), 1))
        waitUntil(function() return inv:contains(can) end, "pickup failed " .. can:getFullType())
    end
    assert(part:getModData()[shotKey] == 421 and attached:getModData()[shotKey] == 475)
    log("A04_DROP_PICKUP_PASS")

    local modelParts = weapon:getModelWeaponPart()
    assert(modelParts and modelParts:size() >= 4, "muzzle model registrations missing")
    for i, can in ipairs(dropped) do
        mount(player, weapon, can)
        player:faceLocation(player:getX() - 3, player:getY())
        waitFrames(20)
        getCore():TakeFullScreenshot("ES-mounted-verified-" .. i .. ".png")
        unmount(player, weapon, can)
    end
    local tooltip = ISToolTipInv:new(part)
    tooltip:initialise()
    tooltip.followMouse = false
    tooltip:setX(480)
    tooltip:setY(240)
    tooltip:addToUIManager()
    tooltip:setVisible(true)
    waitFrames(15)
    getCore():TakeFullScreenshot("ES-tooltip.png")
    waitFrames(5)
    tooltip:removeFromUIManager()
    mount(player, weapon, attached)
    local mountedTooltip = ISToolTipInv:new(weapon)
    mountedTooltip:initialise()
    mountedTooltip.followMouse = false
    mountedTooltip:setX(480)
    mountedTooltip:setY(240)
    local drawsRemainingShots
    local drawText = mountedTooltip.drawText
    function mountedTooltip:drawText(text, ...)
        if text == getText("Tooltip_ES_RemainingShots", "475", "500") then drawsRemainingShots = true end
        return drawText(self, text, ...)
    end
    mountedTooltip:addToUIManager()
    mountedTooltip:setVisible(true)
    waitFrames(15)
    assert(drawsRemainingShots, "mounted tooltip omitted remaining shots")
    assert(weapon:getDisplayName() == repairedName, "tooltip changed the bloody weapon's name")
    assert(attached:getModData()[shotKey] == 475, "tooltip changed durability")
    getCore():TakeFullScreenshot("ES-tooltip-mounted.png")
    waitFrames(5)

    -- Simulate a future mount without changing the released compatibility list.
    local otherPistol = instanceItem("Base.Pistol2")
    local otherPart = instanceItem(attached:getFullType())
    otherPart:getModData()[shotKey] = 475
    otherPistol:setWeaponPart(otherPart)
    assert(otherPistol:getWeaponPart("Canon") == otherPart, "test attachment was not set")
    otherPistol:setBloodLevel(1)
    local otherName = otherPistol:getDisplayName()
    drawsRemainingShots = nil
    mountedTooltip:setItem(otherPistol)
    waitFrames(15)
    assert(drawsRemainingShots and otherPistol:getDisplayName() == otherName, "another weapon did not get a read-only tooltip")
    mountedTooltip:removeFromUIManager()
    log("BLOODY_NAME_AND_DURABILITY_TOOLTIP_PASS")
    log("MODEL_AND_TOOLTIP_SCREENSHOTS")
end

Events.OnFETick.Add(function()
    local screen = MainScreen.instance
    if resumeAttempted or not screen or screen.inGame or not screen.loadScreen then return end
    resumeAttempted = true
    local name = savedWorld()
    if not name then return end
    local load = screen.loadScreen
    load:setSaveGamesList()
    load:setVisible(true)
    for i, entry in ipairs(load.listbox.items) do
        if entry.item.saveName == name then
            load.listbox.selected = i
            load:clickPlay()
            return
        end
    end
    log("FAIL Cannot find " .. name)
end)

Events.OnGameStart.Add(function()
    if SurvivalGuide.instance and SurvivalGuide.instance:isVisible() then SurvivalGuide.instance:onClose() end
    getCore():setOptionPauseOnFocusloss(false)
    setGameSpeed(1)
    runner = coroutine.create(function()
        waitFrames(10)
        local player = assert(getSpecificPlayer(0))
        if savedWorld() then testReload(player) else testNew(player) end
    end)
end)

Events.OnTick.Add(function()
    if not runner then return end
    local ok, reason = coroutine.resume(runner)
    if not ok or coroutine.status(runner) == "dead" then
        if not ok then log("FAIL " .. tostring(reason)) end
        runner = nil
        getCore():quitToDesktop()
    end
end)

debugScenarios = debugScenarios or {}
debugScenarios.ESAcceptance = {
    name = "Easy Silencers acceptance",
    forceLaunch = not savedWorld(),
    startLoc = { x = 10656, y = 10635, z = 0 },
    setSandbox = function()
        getWorld():setGameMode(GameMode.SANDBOX)
        ActiveMods.getById("currentGame"):copyFrom(ActiveMods.getById("default"))
        SandboxVars.Zombies = 6
    end,
}
