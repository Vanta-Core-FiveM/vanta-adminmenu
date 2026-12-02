-- vanta-adminmenu client: shows the panel and passes its requests to the server, which checks the staff rank
-- for every one of them. Toggles (noclip, invisible, god mode, names, blips) only turn on when the server says so.

Core = exports['vanta-core']:GetCoreObject()
RegisterNetEvent('Vanta:Client:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

Admin = { allowed = {}, state = {} } -- shared with client/noclip.lua and client/tools.lua
local isOpen = false

function Admin.Notify(text, kind) Core.Functions.Notify(text, kind) end

--- Server answers carry an error key; the page gets a readable message.
local function translate(result)
    if type(result) ~= 'table' then return { error = 'error', message = Lang:t('error.error') } end
    if result.error then result.message = Lang:t('error.' .. result.error) end
    return result
end

local function close()
    if not isOpen then return end
    isOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end
Admin.Close = close

RegisterNetEvent('vanta-adminmenu:client:Open', function(payload)
    if type(payload) ~= 'table' then return end
    Admin.allowed = payload.allowed or {}
    payload.toggles = Admin.state
    isOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'open', data = payload })
end)

if Config.OpenKey ~= '' then
    RegisterKeyMapping('admin', 'Open the admin panel', 'keyboard', Config.OpenKey)
end

-- ── Page → server ──────────────────────────────────────────────────────────

-- These open another screen (inventory, spectating, a new vehicle), so the panel closes first.
local CLOSE_FIRST = { inventory = true, stash = true, spectate = true }

RegisterNUICallback('action', function(data, cb)
    if type(data) ~= 'table' or type(data.action) ~= 'string' then return cb(translate(nil)) end
    local args = type(data.data) == 'table' and data.data or {}
    if data.action == 'ownvehicle' then
        local veh = GetVehiclePedIsIn(PlayerPedId(), false)
        if veh ~= 0 then args.props = Core.Functions.GetVehicleProperties(veh) end
    end
    local onMe = tonumber(args.target) == GetPlayerServerId(PlayerId())
    if CLOSE_FIRST[data.action] or (data.action == 'clothing' and onMe) then close() end
    local result = translate(Core.Functions.TriggerCallback('vanta-adminmenu:server:Action', data.action, args))
    if result.close then close() end
    cb(result)
end)

RegisterNUICallback('players', function(_, cb)
    cb(translate(Core.Functions.TriggerCallback('vanta-adminmenu:server:Players')))
end)

RegisterNUICallback('details', function(data, cb)
    cb(translate(Core.Functions.TriggerCallback('vanta-adminmenu:server:Details', type(data) == 'table' and data.id or nil)))
end)

-- Developer tools only read your own position and what you're looking at.
RegisterNUICallback('dev', function(data, cb)
    if not Admin.allowed.devtools then return cb({ error = 'no_permission', message = Lang:t('error.no_permission') }) end
    local what = type(data) == 'table' and data.what or nil
    local value = Tools.Dev(what)
    cb({ ok = value ~= nil, value = value })
end)

RegisterNUICallback('close', function(_, cb)
    close()
    cb('ok')
end)

RegisterNUICallback('vantaAccent', function(_, cb)
    cb({ accent = exports['vanta-core']:GetUIAccent() })
end)

-- ── Server → client ────────────────────────────────────────────────────────

local function setInvisible(on)
    local ped = PlayerPedId()
    SetEntityVisible(ped, not on, false)
    if not on then ResetEntityAlpha(ped) end
end

local function setGodmode(on)
    Admin.state.godmode = on
    if not on then return SetPlayerInvincible(PlayerId(), false) end
    CreateThread(function()
        while Admin.state.godmode do
            SetPlayerInvincible(PlayerId(), true) -- re-applied: other scripts (revive, respawn) reset it
            Wait(500)
        end
        SetPlayerInvincible(PlayerId(), false)
    end)
end

-- Sent only by the server, after it checked the rank.
RegisterNetEvent('vanta-adminmenu:client:Set', function(kind, on)
    on = on == true
    if kind == 'noclip' then
        Admin.state.noclip = on
        SetNoClip(on)
    elseif kind == 'invisible' then
        Admin.state.invisible = on
        setInvisible(on)
    elseif kind == 'godmode' then
        setGodmode(on)
    elseif kind == 'names' or kind == 'blips' then
        Admin.state[kind] = on
        Tools.Overlay(kind, on)
    else
        return
    end
    Admin.Notify(Lang:t((on and 'success.' or 'error.') .. kind .. (on and '_on' or '_off')), on and 'success' or 'error')
end)

-- Spectating: the server sent who and where. Going under the target makes their ped stream in.
local spectate = nil -- { target, back = coords }
local function stopSpectate(tellServer)
    if not spectate then return end
    exports['vanta-core']:HideText()
    local ped = PlayerPedId()
    NetworkSetInSpectatorMode(false, ped)
    SetEntityCoords(ped, spectate.back.x, spectate.back.y, spectate.back.z, false, false, false, false)
    FreezeEntityPosition(ped, false)
    SetEntityCollision(ped, true, true)
    if not Admin.state.invisible then SetEntityVisible(ped, true, false) end
    if not Admin.state.godmode then SetEntityInvincible(ped, false) end
    spectate = nil
    if tellServer then TriggerServerEvent('vanta-adminmenu:server:StopSpectate') end
end

RegisterNetEvent('vanta-adminmenu:client:Spectate', function(target, coords)
    if not target then return stopSpectate(false) end
    if spectate then stopSpectate(false) end
    local ped = PlayerPedId()
    spectate = { target = target, back = GetEntityCoords(ped) }
    SetEntityVisible(ped, false, false)
    SetEntityInvincible(ped, true)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    if coords then SetEntityCoords(ped, coords.x, coords.y, coords.z - 15.0, false, false, false, false) end
    CreateThread(function()
        local timeout = GetGameTimer() + 3000
        local player = GetPlayerFromServerId(target)
        while (player == -1 or not DoesEntityExist(GetPlayerPed(player))) and GetGameTimer() < timeout do
            Wait(100)
            player = GetPlayerFromServerId(target)
        end
        if player == -1 or not spectate then return stopSpectate(true) end
        NetworkSetInSpectatorMode(true, GetPlayerPed(player))
        exports['vanta-core']:DrawText(Lang:t('info.spectate_stop'), 'left')
        local nextMove = 0
        while spectate do
            Wait(0)
            if GetGameTimer() > nextMove then -- stay under them so they stay streamed in
                nextMove = GetGameTimer() + 250
                local theirs = GetPlayerPed(GetPlayerFromServerId(target))
                if theirs ~= 0 then
                    local c = GetEntityCoords(theirs)
                    SetEntityCoords(PlayerPedId(), c.x, c.y, c.z - 15.0, false, false, false, false)
                end
            end
            if IsControlJustPressed(0, 177) or GetPlayerFromServerId(target) == -1 then -- Backspace, or they left
                stopSpectate(true)
            end
        end
        exports['vanta-core']:HideText()
    end)
end)

local function vehicleFromNet(netId)
    if type(netId) ~= 'number' or not NetworkDoesNetworkIdExist(netId) then return nil end
    local veh = NetworkGetEntityFromNetworkId(netId)
    return veh ~= 0 and DoesEntityExist(veh) and veh or nil
end

RegisterNetEvent('vanta-adminmenu:client:FixVehicle', function(netId)
    local veh = vehicleFromNet(netId)
    if not veh then return end
    SetVehicleFixed(veh)
    SetVehicleDeformationFixed(veh)
    SetVehicleEngineHealth(veh, 1000.0)
    SetVehicleBodyHealth(veh, 1000.0)
    SetVehiclePetrolTankHealth(veh, 1000.0)
    SetVehicleDirtLevel(veh, 0.0)
end)

RegisterNetEvent('vanta-adminmenu:client:MaxMods', function(netId)
    local veh = vehicleFromNet(netId)
    if not veh then return end
    SetVehicleModKit(veh, 0)
    for _, modType in ipairs({ 11, 12, 13, 15, 16 }) do -- engine, brakes, transmission, suspension, armour
        SetVehicleMod(veh, modType, GetNumVehicleMods(veh, modType) - 1, false)
    end
    ToggleVehicleMod(veh, 18, true) -- turbo
    SetVehicleFixed(veh)
end)

-- /admincar: send the vehicle's look; the server reads the model and plate itself.
RegisterNetEvent('vanta-adminmenu:client:SaveCar', function()
    local veh = GetVehiclePedIsIn(PlayerPedId(), false)
    if veh == 0 then return Admin.Notify(Lang:t('error.no_vehicle'), 'error') end
    local result = translate(Core.Functions.TriggerCallback('vanta-adminmenu:server:Action', 'ownvehicle', { props = Core.Functions.GetVehicleProperties(veh) }))
    if result.error then return Admin.Notify(result.message, 'error') end
    Admin.Notify(Lang:t('success.vehicle_owned'), 'success')
end)

RegisterNetEvent('vanta-adminmenu:client:SetModel', function(model)
    if type(model) ~= 'string' then return end
    local hash = joaat(model)
    if not IsModelInCdimage(hash) or not IsModelAPed(hash) then return end
    RequestModel(hash)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(hash) and GetGameTimer() < timeout do Wait(10) end
    if not HasModelLoaded(hash) then return end
    SetPlayerModel(PlayerId(), hash)
    SetPedDefaultComponentVariation(PlayerPedId())
    SetModelAsNoLongerNeeded(hash)
end)

RegisterNetEvent('vanta-adminmenu:client:SetSpeed', function(fast)
    local mult = fast and 1.49 or 1.0
    SetRunSprintMultiplierForPlayer(PlayerId(), mult)
    SetSwimMultiplierForPlayer(PlayerId(), mult)
end)

-- /givenuifocus: frees a player stuck with the mouse on screen. It can only ever take the focus away.
RegisterNetEvent('vanta-adminmenu:client:ReleaseFocus', function()
    SetNuiFocus(false, false)
end)

RegisterNetEvent('vanta-adminmenu:client:Dev', function(what)
    Admin.allowed.devtools = true -- the server only sends this after checking the rank
    local value = Tools.Dev(what)
    if value and what ~= 'coords' then Admin.Notify(Lang:t('success.copied'), 'success') end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    if isOpen then SetNuiFocus(false, false) end
    stopSpectate(false)
    if Admin.state.invisible then setInvisible(false) end
    if Admin.state.godmode then SetPlayerInvincible(PlayerId(), false) end
end)
