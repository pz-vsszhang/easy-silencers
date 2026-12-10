if isClient() or isServer() then return end

require "TimedActions/ISUpgradeWeapon"
require "TimedActions/ISRemoveWeaponUpgrade"
require "TimedActions/ISReloadWeaponAction"
require "ISUI/ISToolTipInv"
require "ISUI/ISInventoryPaneContextMenu"

local muzzleSlot = "Canon"
local sound = "ESCommonPistol"
local maxShots = 500
local shotsKey = "EasySilencersRemainingShots"
local soundKey = "EasySilencersOriginalSound"
local supportedWeapons = {
    ["Base.Pistol"] = true,
    ["Base.AssaultRifle"] = true,
}
local variants = {
    ["EasySilencers.CanDiet"] = "ContextMenu_ES_CanDiet",
    ["EasySilencers.CanOriginal"] = "ContextMenu_ES_CanOriginal",
    ["EasySilencers.CanMint"] = "ContextMenu_ES_CanMint",
    ["EasySilencers.CanBeer"] = "ContextMenu_ES_CanBeer",
}

for weaponType in pairs(supportedWeapons) do
    local scriptItem = getScriptManager():getItem(weaponType)
    for itemType in pairs(variants) do
        scriptItem:DoParam("ModelWeaponPart = " .. itemType .. " " .. itemType .. " muzzle muzzle")
    end
end

local function isSuppressor(item)
    return item and variants[item:getFullType()]
end

local function attached(weapon)
    if weapon and instanceof(weapon, "HandWeapon") then
        local part = weapon:getWeaponPart(muzzleSlot)
        if isSuppressor(part) then return part end
    end
end

local function repairLegacyName(weapon)
    local name = weapon:getDisplayName()
    local suffix = " (" .. getText("IGUI_ClothingName_Bloody") .. ")"
    local start = name:find(suffix .. suffix, 1, true)
    if not start then return end

    -- Old versions could truncate the final suffix at the name length limit.
    local tail = name:sub(start)
    local repeated = string.rep(suffix, math.ceil(#tail / #suffix))
    if tail == repeated:sub(1, #tail) then
        weapon:setName(name:sub(1, start - 1))
    end
end

local function remainingShots(part)
    return part:getModData()[shotsKey] or maxShots
end

local function updateSound(weapon)
    local data = weapon:getModData()
    local original = data[soundKey]

    if attached(weapon) then
        if not original then
            original = { radius = weapon:getSoundRadius(), sound = weapon:getSwingSound() }
            data[soundKey] = original
        end
        weapon:setSoundRadius(math.floor(original.radius * 0.35))
        weapon:setSwingSound(sound)
    elseif original then
        weapon:setSoundRadius(original.radius)
        weapon:setSwingSound(original.sound)
        data[soundKey] = nil
    end
end

local function removeSpentSuppressor(player, weapon)
    local part = attached(weapon)
    if part and remainingShots(part) == 0 then
        weapon:detachWeaponPart(player, part)
        updateSound(weapon)
        player:resetEquippedHandsModels()
    end
end

local function refreshEquipped(player, weapon)
    local weaponType = weapon and weapon:getFullType()
    if not supportedWeapons[weaponType] then return end

    if weaponType == "Base.Pistol" then repairLegacyName(weapon) end
    removeSpentSuppressor(player, weapon)
    updateSound(weapon)
end

local upgradeComplete = ISUpgradeWeapon.complete
function ISUpgradeWeapon:complete()
    local result = upgradeComplete(self)
    if result and attached(self.weapon) then
        updateSound(self.weapon)
        if self.character:getPrimaryHandItem() == self.weapon then
            self.character:resetEquippedHandsModels()
        end
    end
    return result
end

local removeComplete = ISRemoveWeaponUpgrade.complete
function ISRemoveWeaponUpgrade:complete()
    local wasEquipped = self.partType == muzzleSlot and attached(self.weapon)
    local result = removeComplete(self)
    if result and wasEquipped then
        updateSound(self.weapon)
        if self.character:getPrimaryHandItem() == self.weapon then
            self.character:resetEquippedHandsModels()
        end
    end
    return result
end

-- Check the chamber before the vanilla shot callback advances the ammunition.
-- Defer removal until attack completion so the last shot uses the attached range.
local vanillaShoot = ISReloadWeaponAction.onShoot
Events.OnWeaponSwingHitPoint.Remove(vanillaShoot)
Events.OnWeaponSwingHitPoint.Add(function(player, weapon)
    local part = attached(weapon)
    local fired = part and not player:isDoShove() and ISReloadWeaponAction.canShoot(player, weapon)
    vanillaShoot(player, weapon)
    if fired then
        part:getModData()[shotsKey] = math.max(0, remainingShots(part) - 1)
    end
end)
Events.OnPlayerAttackFinished.Add(removeSpentSuppressor)
Events.OnEquipPrimary.Add(refreshEquipped)
Events.OnGameStart.Add(function()
    local player = getPlayer()
    if not player then return end

    -- Only the M9 was supported by the versions that could corrupt its name.
    local pistols = player:getInventory():getAllEvalRecurse(function(item)
        return item:getFullType() == "Base.Pistol"
    end, ArrayList.new())
    for index = 0, pistols:size() - 1 do
        repairLegacyName(pistols:get(index))
    end
    refreshEquipped(player, player:getPrimaryHandItem())
end)

local function upgradeLabel(part)
    return getText("Tooltip_ES_UpgradeChoice", getText(variants[part:getFullType()]),
        tostring(remainingShots(part)), tostring(maxShots))
end

Events.OnFillInventoryObjectContextMenu.Add(function(playerIndex, context, items)
    local weapon = ISInventoryPane.getActualItems(items)[1]
    if not weapon or not supportedWeapons[weapon:getFullType()] or weapon:getWeaponPart(muzzleSlot) then return end

    local upgrade = context:getOptionFromName(getText("ContextMenu_Add_Weapon_Upgrade"))
    local menu = upgrade and context:getSubMenu(upgrade.subOption)
    if not menu then return end

    local listed, hasListedVariant = {}, false
    for _, option in ipairs(menu.options) do
        if option.onSelect == ISInventoryPaneContextMenu.onUpgradeWeapon and isSuppressor(option.param1) then
            listed[option.param1] = true
            hasListedVariant = true
            option.name = upgradeLabel(option.param1)
        end
    end
    if not hasListedVariant then return end

    -- The vanilla menu merges attachments with an identical inventory name.
    local player = getSpecificPlayer(playerIndex)
    local parts = player:getInventory():getItemsFromCategory("WeaponPart")
    for index = 0, parts:size() - 1 do
        local part = parts:get(index)
        if isSuppressor(part) and not listed[part] and not part:isBroken() and part:canAttach(player, weapon) then
            menu:addOption(upgradeLabel(part), weapon, ISInventoryPaneContextMenu.onUpgradeWeapon, part, player)
        end
    end
    menu:setWidth(menu:calcWidth())
end)

local renderTooltip = ISToolTipInv.render
function ISToolTipInv:render()
    renderTooltip(self)
    if ISContextMenu.instance and ISContextMenu.instance.visibleCheck then return end

    local item = self.item
    local part = isSuppressor(item) and item or attached(item)
    if not part then return end

    local text = getText("Tooltip_ES_RemainingShots", tostring(remainingShots(part)), tostring(maxShots))
    local font, padding = UIFont.Small, 5
    local textManager = getTextManager()
    local width = math.max(self:getWidth(), textManager:MeasureStringX(font, text) + 2 * padding)
    local height = textManager:getFontHeight(font) + 2 * padding
    local x = math.min(0, getCore():getScreenWidth() - self:getAbsoluteX() - width)
    local y = self:getHeight()
    if self:getAbsoluteY() + y + height > getCore():getScreenHeight() then y = -height end

    local background, border = self.backgroundColor, self.borderColor
    self:drawRect(x, y, width, height, background.a, background.r, background.g, background.b)
    self:drawRectBorder(x, y, width, height, border.a, border.r, border.g, border.b)
    self:drawText(text, x + padding, y + padding, 1, 1, 1, 1, font)
end
