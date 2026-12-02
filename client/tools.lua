-- Developer tools (coords, heading, entity info) and the names / blips overlays.
-- Positions of other players come from the server, and only while the server has names or blips on for you.

Tools = {}

local function round(n, d) local m = 10 ^ (d or 2) return math.floor(n * m + 0.5) / m end

local function copy(text)
    SendNUIMessage({ action = 'copy', text = text })
    return text
end

local function text2d(content, x, y, scale)
    SetTextFont(4)
    SetTextScale(scale or 0.4, scale or 0.4)
    SetTextColour(255, 255, 255, 255)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(content)
    EndTextCommandDisplayText(x, y)
end

--- What the camera is looking at, up to 50 m away.
local function aimed()
    local from = GetGameplayCamCoord()
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local dir = vector3(-math.sin(rz) * math.abs(math.cos(rx)), math.cos(rz) * math.abs(math.cos(rx)), math.sin(rx))
    local to = from + dir * 50.0
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, -1, PlayerPedId(), 0)
    local _, hit, _, _, entity = GetShapeTestResult(ray)
    if hit == 1 and entity and entity ~= 0 and DoesEntityExist(entity) then return entity end
end

local function entityInfo(entity)
    local c, r = GetEntityCoords(entity), GetEntityRotation(entity, 2)
    local model = GetEntityModel(entity)
    local name = GetEntityArchetypeName(entity)
    local net = NetworkGetEntityIsNetworked(entity) and NetworkGetNetworkIdFromEntity(entity) or 'local'
    return ('Model: %s (%s)\nNet ID: %s\nCoords: vector3(%s, %s, %s)\nHeading: %s\nRotation: vector3(%s, %s, %s)'):format(
        name ~= '' and name or 'unknown', model, net, round(c.x), round(c.y), round(c.z), round(GetEntityHeading(entity)),
        round(r.x), round(r.y), round(r.z))
end

-- ── On-screen coords and entity info ───────────────────────────────────────

local showCoords, showEntity = false, false

local function overlayLoop()
    CreateThread(function()
        while showCoords or showEntity do
            Wait(0)
            if showCoords then
                local ped = PlayerPedId()
                local c = GetEntityCoords(ped)
                text2d(('vector4(%s, %s, %s, %s)'):format(round(c.x), round(c.y), round(c.z), round(GetEntityHeading(ped))), 0.4, 0.015)
            end
            if showEntity then
                local entity = aimed()
                local y = 0.06
                for line in (entity and entityInfo(entity) or 'Look at something'):gmatch('[^\n]+') do
                    text2d(line, 0.4, y, 0.35)
                    y = y + 0.022
                end
            end
        end
    end)
end

--- Runs a developer tool. Returns the copied text (or the new on/off state for the displays).
function Tools.Dev(what)
    local ped = PlayerPedId()
    local c = GetEntityCoords(ped)
    if what == 'coords2' then return copy(('vector2(%s, %s)'):format(round(c.x), round(c.y)))
    elseif what == 'coords3' then return copy(('vector3(%s, %s, %s)'):format(round(c.x), round(c.y), round(c.z)))
    elseif what == 'coords4' then return copy(('vector4(%s, %s, %s, %s)'):format(round(c.x), round(c.y), round(c.z), round(GetEntityHeading(ped))))
    elseif what == 'heading' then return copy(tostring(round(GetEntityHeading(ped))))
    elseif what == 'entity' then
        local entity = aimed()
        if not entity then
            Admin.Notify(Lang:t('error.no_entity'), 'error')
            return nil
        end
        return copy(entityInfo(entity))
    elseif what == 'coords' or what == 'entityview' then
        local was = showCoords or showEntity
        if what == 'coords' then showCoords = not showCoords else showEntity = not showEntity end
        if not was then overlayLoop() end
        if what == 'coords' then return showCoords end
        return showEntity
    end
end

-- ── Names and blips ────────────────────────────────────────────────────────

local overlay = { names = false, blips = false }
local tags, blips = {}, {}
local running = false

local function clearTags()
    for id, tag in pairs(tags) do RemoveMpGamerTag(tag) tags[id] = nil end
end

local function clearBlips()
    for id, blip in pairs(blips) do RemoveBlip(blip) blips[id] = nil end
end

local function update(list)
    local me = GetPlayerServerId(PlayerId())
    local seen = {}
    for _, p in ipairs(list) do
        local id = tonumber(p.id)
        if id and id ~= me then
            seen[id] = true
            if overlay.names then
                local player = GetPlayerFromServerId(id)
                local ped = player ~= -1 and GetPlayerPed(player) or 0
                if ped ~= 0 then
                    if not tags[id] or not IsMpGamerTagActive(tags[id]) then
                        tags[id] = CreateFakeMpGamerTag(ped, ('[%d] %s'):format(id, tostring(p.name)), false, false, '', 0)
                    end
                    SetMpGamerTagVisibility(tags[id], 0, true)
                    SetMpGamerTagVisibility(tags[id], 2, true)
                    SetMpGamerTagVisibility(tags[id], 4, NetworkIsPlayerTalking(player))
                    SetMpGamerTagAlpha(tags[id], 2, 255)
                elseif tags[id] then
                    RemoveMpGamerTag(tags[id])
                    tags[id] = nil
                end
            end
            if overlay.blips and p.coords then
                local blip = blips[id]
                if not blip or not DoesBlipExist(blip) then
                    blip = AddBlipForCoord(p.coords.x, p.coords.y, p.coords.z)
                    SetBlipSprite(blip, 1)
                    SetBlipScale(blip, 0.85)
                    SetBlipCategory(blip, 7)
                    ShowHeadingIndicatorOnBlip(blip, true)
                    BeginTextCommandSetBlipName('STRING')
                    AddTextComponentSubstringPlayerName(('[%d] %s'):format(id, tostring(p.name)))
                    EndTextCommandSetBlipName(blip)
                    blips[id] = blip
                else
                    SetBlipCoords(blip, p.coords.x, p.coords.y, p.coords.z)
                end
                SetBlipRotation(blip, math.ceil(p.heading or 0))
            end
        end
    end
    for id, tag in pairs(tags) do if not seen[id] then RemoveMpGamerTag(tag) tags[id] = nil end end
    for id, blip in pairs(blips) do if not seen[id] then RemoveBlip(blip) blips[id] = nil end end
end

function Tools.Overlay(kind, on)
    overlay[kind] = on
    if not overlay.names then clearTags() end
    if not overlay.blips then clearBlips() end
    if running or not (overlay.names or overlay.blips) then return end
    running = true
    CreateThread(function()
        while overlay.names or overlay.blips do
            local list = Core.Functions.TriggerCallback('vanta-adminmenu:server:Positions')
            if type(list) == 'table' then update(list) end
            Wait(Config.OverlayInterval)
        end
        clearTags()
        clearBlips()
        running = false
    end)
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    clearTags()
    clearBlips()
end)
