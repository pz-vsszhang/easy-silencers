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
local variants = {
    ["EasySilencers.CanDiet"] = "ContextMenu_ES_CanDiet",
    ["EasySilencers.CanOriginal"] = "ContextMenu_ES_CanOriginal",
    ["EasySilencers.CanMint"] = "ContextMenu_ES_CanMint",
    ["EasySilencers.CanBeer"] = "ContextMenu_ES_CanBeer",
}

local pistol = getScriptManager():getItem("Base.Pistol")
for itemType in pairs(variants) do
    pistol:DoParam("ModelWeaponPart = " .. itemType .. " " .. itemType .. " muzzle muzzle")
end

local function isSuppressor(item)
    return item and variants[item:getFullType()]
end

local function attached(weapon)
    if weapon and weapon:getFullType() == "Base.Pistol" then
        local part = weapon:getWeaponPart(muzzleSlot)
        if isSuppressor(part) then return part end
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
    if weapon and weapon:getFullType() == "Base.Pistol" then
        removeSpentSuppressor(player, weapon)
        updateSound(weapon)
    end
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
    if player then refreshEquipped(player, player:getPrimaryHandItem()) end
end)

local function upgradeLabel(part)
    return getText("Tooltip_ES_UpgradeChoice", getText(variants[part:getFullType()]),
        tostring(remainingShots(part)), tostring(maxShots))
end

Events.OnFillInventoryObjectContextMenu.Add(function(playerIndex, context, items)
    local weapon = ISInventoryPane.getActualItems(items)[1]
    if not weapon or weapon:getFullType() ~= "Base.Pistol" or weapon:getWeaponPart(muzzleSlot) then return end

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
    local item = self.item
    local part = isSuppressor(item) and item or attached(item)
    if not part then return renderTooltip(self) end

    local name = item:getName()
    item:setName(getText("Tooltip_ES_RemainingShots", name, tostring(remainingShots(part)), tostring(maxShots)))
    local ok, reason = pcall(renderTooltip, self)
    item:setName(name)
    if not ok then error(reason) end
end
