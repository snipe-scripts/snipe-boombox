
-----------------For support, scripts, and more----------------
--------------- https://discord.gg/AeCVP2F8h7  -------------
---------------------------------------------------------------

local sounds = {}

local BoomboxTable = {}

Citizen.CreateThread(function()
    Citizen.Wait(100)
    local LoadJson = json.decode(LoadResourceFile(GetCurrentResourceName(), 'boombox.json'))
    for k,v in ipairs(LoadJson) do
        v.coords = vector3(v.coords['x'], v.coords['y'], v.coords['z'])
    end
    BoomboxTable = LoadJson
end)

lib.callback.register('snipe-boombox:server:getTables', function(source)
    return BoomboxTable
end)

lib.callback.register('snipe-boombox:server:checkCitizenId', function(source, citizenid)
    local identifier = GetPlayerFrameworkIdentifier(source)
    if identifier then
        if identifier == citizenid then
            return true
        else
            return false
        end
    else
        return false
    end
end)

local random = math.random
local function getuuid()
    local template ='xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'
    return string.gsub(template, '[xy]', function (c)
        local v = (c == 'x') and random(0, 0xf) or random(8, 0xb)
        return string.format('%x', v)
    end)
end

local MAX_INTERACT_DISTANCE = 10.0
local MAX_URL_LENGTH = 500

-- Player positions are only known to the server when OneSync is on
local oneSyncEnabled = GetConvar("onesync", "off") ~= "off"

-- Boomboxes that are being picked up right now, so that two pickups at once can't both pay out
local pickupsInProgress = {}

local function IsNearCoords(source, coords)
    if not oneSyncEnabled then
        return true
    end

    return #(GetEntityCoords(GetPlayerPed(source)) - coords) <= MAX_INTERACT_DISTANCE
end

local function IsValidCoords(coords)
    if type(coords) ~= "vector3" then
        return false
    end

    -- NaN is the only value that is not equal to itself
    return coords.x == coords.x and coords.y == coords.y and coords.z == coords.z
end

local function GetBoombox(uuid)
    if type(uuid) ~= "string" then
        return nil
    end

    for index, boombox in ipairs(BoomboxTable) do
        if boombox.uuid == uuid then
            return boombox, index
        end
    end

    return nil
end

-- Returns the boombox only when this player owns it or is listed in Config.Identifiers
local function GetControllableBoombox(source, uuid)
    local boombox = GetBoombox(uuid)

    if not boombox then
        return nil
    end

    local identifier = GetPlayerFrameworkIdentifier(source)

    if not identifier then
        return nil
    end

    if boombox.citizenid == identifier or HasPerms(source) then
        return boombox
    end

    return nil
end

-- The client only says which item it places and where. The prop and the distance come from the config.
RegisterServerEvent('snipe-boombox:server:addNewBoombox', function(loc, itemName, heading)
    local source = source
    local itemConfig = itemName and ItemTable[itemName]

    if not itemConfig or not IsValidCoords(loc) then
        return
    end

    if not IsNearCoords(source, loc) then
        ShowNotification(source, "Too far", "error")
        return
    end

    if type(heading) ~= "number" or not (heading >= 0.0 and heading <= 360.0) then
        heading = 0.0
    end

    local identifier = GetPlayerFrameworkIdentifier(source)

    if not identifier then
        return
    end

    if RemoveItem(source, itemName, 1) then
        local tableInfo = {}
        tableInfo.coords = loc
        tableInfo.model = itemConfig.prop
        tableInfo.heading = heading
        tableInfo.uuid = getuuid()
        tableInfo.citizenid = identifier
        tableInfo.item = itemName
        tableInfo.distance = itemConfig.distance
        table.insert(BoomboxTable, tableInfo)
        StoreBoomboxTable()
        TriggerClientEvent('snipe-boombox:client:addNewBoombox', -1, tableInfo)
    end
end)

-- The client only says which boombox it picks up. The item it gets back is the one saved when it was placed.
RegisterServerEvent('snipe-boombox:server:pickup', function(uuid)
    local source = source
    local boombox = GetControllableBoombox(source, uuid)

    if not boombox or pickupsInProgress[uuid] then
        return
    end

    if not IsNearCoords(source, boombox.coords) then
        ShowNotification(source, "Too far", "error")
        return
    end

    pickupsInProgress[uuid] = true
    local added = AddItem(source, boombox.item, 1)
    pickupsInProgress[uuid] = nil

    if not added then
        ShowNotification(source, "Inventory Full", "error")
        return
    end

    if sounds[uuid] then
        exports.xsound:Destroy(-1, uuid)
        sounds[uuid] = nil
    end

    local _, index = GetBoombox(uuid)
    table.remove(BoomboxTable, index)
    StoreBoomboxTable()
    TriggerClientEvent('snipe-boombox:client:deleteBoombox', -1, index)
end)

function StoreBoomboxTable()
    SaveResourceFile(GetCurrentResourceName(), "boombox.json", json.encode(BoomboxTable), -1)
end

function ShowNotification(source, msg, type)
    TriggerClientEvent("ox_lib:notify", source, {description=msg, type=type})
end

RegisterServerEvent("snipe-boombox:server:playSounds", function(uuid, url)
    local source = source
    local boombox = GetControllableBoombox(source, uuid)

    if not boombox then
        return
    end

    if type(url) ~= "string" or #url > MAX_URL_LENGTH or not url:find("^https?://") then
        ShowNotification(source, "Invalid link", "error")
        return
    end

    exports.xsound:Destroy(-1, boombox.uuid)
    exports.xsound:PlayUrlPos(
        -1,
        boombox.uuid, -- uniqueId
        url, -- sound URL/file name
        0.3, -- volume
        boombox.coords, -- position
        false -- looped
    )
    exports.xsound:Distance(-1, boombox.uuid, boombox.distance)
    sounds[boombox.uuid] = url
end)

RegisterServerEvent("snipe-boombox:server:musicAction", function(uuid, action)
    if not GetControllableBoombox(source, uuid) then
        return
    end

    if action == "pause" then
        exports.xsound:Pause(-1, uuid)
    elseif action == "resume" then
        exports.xsound:Resume(-1, uuid)
    elseif action == "stop" then
        exports.xsound:Destroy(-1, uuid)
        sounds[uuid] = nil
    end
end)

RegisterServerEvent("snipe-boombox:server:modifyVolume", function(uuid, volume)
    if not GetControllableBoombox(source, uuid) then
        return
    end

    if type(volume) ~= "number" or not (volume >= 0.0 and volume <= 1.0) then
        return
    end

    exports.xsound:setVolume(-1, uuid, volume)
end)

AddEventHandler("onResourceStop", function(name)
    if name == GetCurrentResourceName() then
        for k,v in pairs(sounds) do
            exports.xsound:Destroy(-1, k)
        end
    end
end)

lib.callback.register("snipe-boombox:server:isAdmin", function(source)
    return HasPerms(source)
end)

function HasPerms(source)
    for _, identifier in pairs(GetPlayerIdentifiers(source)) do
        if Config.Identifiers[identifier] then
            return true
        end
    end

    local frameworkIdentifier = GetPlayerFrameworkIdentifier(source)

    if frameworkIdentifier and Config.Identifiers[frameworkIdentifier] then
        return true
    end

    return false
end
