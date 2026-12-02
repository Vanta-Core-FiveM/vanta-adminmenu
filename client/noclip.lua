-- Noclip (from qb-adminmenu, tidied). Turned on and off only by the server's 'vanta-adminmenu:client:Set'.
-- W/S/A/D move, Q/E up and down, mouse wheel changes speed, Shift / Alt faster, Ctrl slower.

local active = false
local ped, entity, cam = nil, nil, nil
local inVehicle = false
local speed = 1.0
local MAX_SPEED = 16.0
local FIRST_PERSON = true -- on foot: first person camera

local KEYS = {
    forward = 32, back = 33, left = 34, right = 35, up = 44, down = 46,
    slower = 14, faster = 15, reset = 348, slowMod = 36, fastMod = 21, fasterMod = 19,
}

local function pressed(group, control) return IsControlPressed(group, control) or IsDisabledControlPressed(group, control) end

local function setupCam()
    local rot = GetEntityRotation(entity)
    cam = CreateCameraWithParams('DEFAULT_SCRIPTED_CAMERA', GetEntityCoords(entity), vector3(0.0, 0.0, rot.z), 75.0)
    SetCamActive(cam, true)
    RenderScriptCams(true, true, 1000, false, false)
    if inVehicle then
        AttachCamToEntity(cam, entity, 0.0, -4.5, 2.0, true)
    else
        AttachCamToEntity(cam, entity, 0.0, FIRST_PERSON and 0.0 or -2.0, FIRST_PERSON and 1.0 or 0.5, true)
    end
end

local function destroyCam()
    SetGameplayCamRelativeHeading(0)
    RenderScriptCams(false, true, 1000, true, true)
    if cam then
        SetCamActive(cam, false)
        DestroyCam(cam, true)
    end
    cam = nil
end

local function groundBelow(c)
    local ray = StartShapeTestRay(c.x, c.y, c.z, c.x, c.y, -10000.0, 1, 0)
    local _, hit, at = GetShapeTestResult(ray)
    return (hit == 1 and at) or c
end

local function rotate()
    local rot = GetCamRot(cam, 2)
    local x = rot.x + GetControlNormal(0, 221) * -5.0
    local z = rot.z + GetControlNormal(0, 220) * -10.0
    if x > -89.0 and x < 89.0 then SetCamRot(cam, vector3(x, rot.y, z), 2) end
    SetEntityHeading(entity, math.max(0, z % 360))
end

local function move(x, y, z)
    SetEntityCoordsNoOffset(entity, GetOffsetFromEntityInWorldCoords(entity, x, y, z))
end

local function restore()
    if not entity then return end
    FreezeEntityPosition(entity, false)
    SetEntityCollision(entity, true, true)
    if not (Admin.state and Admin.state.invisible) then SetEntityVisible(entity, true, false) end
    ResetEntityAlpha(entity)
    ResetEntityAlpha(ped)
    SetEveryoneIgnorePlayer(PlayerId(), false)
    SetPoliceIgnorePlayer(PlayerId(), false)
    if not (Admin.state and Admin.state.godmode) then SetEntityInvincible(entity, false) end
end

local function run()
    CreateThread(function()
        while active do
            Wait(0)
            rotate()
            HudWeaponWheelIgnoreSelection()
            DisableAllControlActions(0)
            EnableControlAction(0, 220, true)
            EnableControlAction(0, 221, true)
            EnableControlAction(0, 245, true) -- chat

            if pressed(2, KEYS.slower) then speed = math.max(0.5, speed - 0.5)
            elseif pressed(2, KEYS.faster) then speed = math.min(MAX_SPEED, speed + 0.5)
            elseif IsDisabledControlJustReleased(0, KEYS.reset) then speed = 1.0 end

            local m = speed
            if pressed(0, KEYS.fastMod) then m = m * 2 elseif pressed(0, KEYS.fasterMod) then m = m * 4 elseif pressed(0, KEYS.slowMod) then m = m * 0.25 end

            local pitch = GetCamRot(cam, 2).x
            if pressed(0, KEYS.forward) then move(0.0, 0.5 * m, pitch * (m / 2) / 89)
            elseif pressed(0, KEYS.back) then move(0.0, -0.5 * m, -pitch * (m / 2) / 89) end
            if pressed(0, KEYS.left) then move(-0.5 * m, 0.0, 0.0)
            elseif pressed(0, KEYS.right) then move(0.5 * m, 0.0, 0.0) end
            if pressed(0, KEYS.up) then move(0.0, 0.0, 0.5 * m)
            elseif pressed(0, KEYS.down) then move(0.0, 0.0, -0.5 * m) end

            local c = GetEntityCoords(entity)
            RequestCollisionAtCoord(c.x, c.y, c.z)
            FreezeEntityPosition(entity, true)
            SetEntityCollision(entity, false, false)
            SetEntityVisible(entity, false, false)
            SetEntityInvincible(entity, true)
            SetLocalPlayerVisibleLocally(true)
            SetEntityAlpha(entity, 51, false)
            SetEveryoneIgnorePlayer(PlayerId(), true)
            SetPoliceIgnorePlayer(PlayerId(), true)
        end
    end)
end

function SetNoClip(on)
    on = on == true
    if on == active then return end
    active = on
    if on then
        ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)
        inVehicle = veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped
        entity = inVehicle and veh or ped
        if inVehicle then SetVehicleEngineOn(entity, false, true, true) end
        FreezeEntityPosition(entity, true)
        if not inVehicle then ClearPedTasksImmediately(ped) end
        setupCam()
        run()
    else
        local g = groundBelow(GetEntityCoords(entity))
        SetEntityCoords(entity, g.x, g.y, g.z, false, false, false, false)
        Wait(50)
        destroyCam()
        restore()
        if inVehicle then SetVehicleEngineOn(entity, true, true, false) end
    end
    SetUserRadioControlEnabled(not on)
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not active then return end
    active = false
    destroyCam()
    restore()
end)
