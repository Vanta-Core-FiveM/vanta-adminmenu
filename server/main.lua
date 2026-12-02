-- vanta-adminmenu server. Every admin action is decided here: the client panel only asks.
-- Each request is checked against the caller's staff rank (Config.Actions), staff of a higher rank are
-- protected from lower ranks, every value the client sends is validated, and every action is logged.

Core = exports['vanta-core']:GetCoreObject()
RegisterNetEvent('Vanta:Server:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

local Admin = {}
AdminMenu = Admin -- for the tests and server/commands.lua

local toggles = {}  -- [src] = { noclip = bool, invisible = bool, godmode = bool, names = bool, blips = bool }
local frozen = {}   -- [target] = true
local watching = {} -- [src] = target being spectated
local requests = {} -- [src] = { at = ms, count = n } for the rate limit
local refusedAt = {} -- [src] = ms of the last refusal log

local function now() return GetGameTimer() end

-- ── Ranks ──────────────────────────────────────────────────────────────────

--- A rank's level: Core.Config.Server.Permissions is highest first, so with { 'god', 'admin', 'mod' }
--- god = 3, admin = 2, mod = 1 and anything else (a normal player) = 0.
function Admin.RankLevel(rank)
    local perms = Core.Config.Server.Permissions
    for i, name in ipairs(perms) do
        if name == rank then return #perms - i + 1 end
    end
    return 0
end

--- The caller's level: their highest rank. The server console is above everyone.
function Admin.Level(src)
    src = tonumber(src)
    if src == 0 then return math.huge end
    if not src then return 0 end
    local perms = Core.Config.Server.Permissions
    for i, name in ipairs(perms) do
        if Core.Functions.HasPermission(src, name) then return #perms - i + 1 end
    end
    return 0
end

function Admin.RankName(level)
    local perms = Core.Config.Server.Permissions
    return perms[#perms - level + 1] or 'user'
end

local function online(id)
    id = tonumber(id)
    return id and id > 0 and GetPlayerName(id) ~= nil and id or nil
end

local function playerName(id)
    if id == 0 then return 'Console' end
    local Player = Core.Functions.GetPlayer(id)
    local char = Player and Player.PlayerData.charinfo
    local name = GetPlayerName(id) or ('#' .. tostring(id))
    if char and char.firstname then return ('%s %s (%s)'):format(char.firstname, char.lastname or '', name) end
    return name
end

-- ── Logging ────────────────────────────────────────────────────────────────

function Admin.Log(src, action, target, detail)
    local msg = ('**%s** (ID %s) used **%s**'):format(playerName(src), tostring(src), action)
    if target then msg = msg .. (' on **%s** (ID %s)'):format(playerName(target), tostring(target)) end
    if detail and detail ~= '' then msg = msg .. ': ' .. detail end
    TriggerEvent(Core.Config.Integrations.LogEvent, 'adminmenu', 'Admin Menu', 'orange', msg, false)
end

local function logRefusal(src, action, why)
    local t = now()
    if refusedAt[src] and t - refusedAt[src] < 5000 then return end -- a spamming client can't flood the log
    refusedAt[src] = t
    TriggerEvent(Core.Config.Integrations.LogEvent, 'anticheat', 'Admin Menu', 'red',
        ('**%s** (ID %s) was refused admin action **%s** (%s)'):format(playerName(src), tostring(src), tostring(action), why), false)
end

-- ── The check every action goes through ────────────────────────────────────

--- May src do `action` (to `target`, if given)? Returns true, or false and an error key.
function Admin.Can(src, action, target)
    local need = Config.Actions[action]
    if not need then return false, 'unknown' end
    local level = Admin.Level(src)
    if level < Admin.RankLevel(need) then
        logRefusal(src, action, 'no permission')
        if Config.BanOnExploit and level == 0 and src ~= 0 then
            pcall(function() exports['vanta-core']:ExploitBan(src, 'vanta-adminmenu: ' .. tostring(action)) end)
        end
        return false, 'no_permission'
    end
    if src ~= 0 then -- rate limit (the console is never limited)
        local r = requests[src]
        local t = now()
        if not r or t - r.at > Config.RateWindow then r = { at = t, count = 0 } requests[src] = r end
        r.count = r.count + 1
        if r.count > Config.RateLimit then return false, 'too_fast' end
    end
    if target ~= nil then
        if not online(target) then return false, 'not_online' end
        target = tonumber(target)
        if target ~= src and not Config.HarmlessOnStaff[action] then
            local theirs = Admin.Level(target)
            if theirs > 0 and (theirs > level or (Config.ProtectEqualRank and theirs == level)) then
                logRefusal(src, action, 'target is staff of rank ' .. Admin.RankName(theirs))
                return false, 'protected'
            end
        end
    end
    return true
end

-- ── Helpers for checking what the client sent ──────────────────────────────

local function text(value, max)
    if type(value) ~= 'string' then return nil end
    value = value:gsub('[%c]', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    if value == '' then return nil end
    return value:sub(1, max or Config.MaxReasonLength)
end

local function int(value, min, max)
    value = tonumber(value)
    if not value or value ~= value or value % 1 ~= 0 or value < min or value > max then return nil end
    return value
end

local function started(resource) return GetResourceState(resource) == 'started' end
local function inventory() return Core.Config.Integrations.Inventory or 'vanta-inventory' end

local function notify(src, key, kind, subs)
    if src == 0 then return print('[vanta-adminmenu] ' .. Lang:t(key, subs)) end
    Core.Functions.Notify(src, Lang:t(key, subs), kind or 'primary')
end

local function pedOf(id)
    local ped = GetPlayerPed(id)
    return ped ~= 0 and ped or nil
end

local function unsigned(hash) return hash < 0 and hash + 4294967296 or hash end

--- The shared vehicle for a model hash (GetEntityModel can be signed or unsigned).
local function vehicleByHash(hash)
    hash = unsigned(hash)
    for model, v in pairs(Core.Shared.Vehicles) do
        if unsigned(v.hash or joaat(model)) == hash then return model, v end
    end
end

--- The vehicle src is in, or the closest one within Config.VehicleRange.
local function nearVehicle(src)
    local ped = pedOf(src)
    if not ped then return nil end
    local veh = GetVehiclePedIsIn(ped, false)
    if veh and veh ~= 0 then return veh end
    local closest, dist = Core.Functions.GetClosestVehicle(src)
    if closest and closest ~= -1 and dist and dist >= 0 and dist <= Config.VehicleRange then return closest end
end

-- ── Actions ────────────────────────────────────────────────────────────────
-- Each action: target = true when it acts on another player (data.target), and run(src, target, data),
-- which returns a result table for the panel ({ ok = true } or { error = key }) and a log detail.

local A = {}

-- Players: health and position

A.revive = { target = true, run = function(_, target)
    if started('vanta-ambulancejob') then
        exports['vanta-ambulancejob']:Revive(target)
    else
        TriggerClientEvent('hospital:client:Revive', target)
    end
    return { ok = true }
end }

A.heal = { target = true, run = function(_, target)
    if started('vanta-ambulancejob') and exports['vanta-ambulancejob']:IsDown(target) then
        exports['vanta-ambulancejob']:Revive(target)
    end
    local Player = Core.Functions.GetPlayer(target)
    if Player then
        Player.Functions.SetMetaData('hunger', 100)
        Player.Functions.SetMetaData('thirst', 100)
        TriggerClientEvent('hud:client:UpdateNeeds', target, 100, 100)
    end
    TriggerClientEvent('hospital:client:adminHeal', target)
    TriggerClientEvent('hospital:client:HealInjuries', target, 'full')
    return { ok = true }
end }

A.kill = { target = true, run = function(_, target)
    TriggerClientEvent('hospital:client:KillPlayer', target)
    return { ok = true }
end }

-- One frozen flag per player (qb-adminmenu shared one flag for everybody, so freezing a second player
-- unfroze nobody and froze nobody).
A.freeze = { target = true, run = function(_, target)
    local ped = pedOf(target)
    if not ped then return { error = 'not_online' } end
    local state = not frozen[target]
    frozen[target] = state or nil
    FreezeEntityPosition(ped, state)
    return { ok = true, state = state }, state and 'frozen' or 'unfrozen'
end }

A.bring = { target = true, run = function(src, target)
    local mine, theirs = pedOf(src), pedOf(target)
    if not mine or not theirs then return { error = 'not_online' } end
    local c = GetEntityCoords(mine)
    SetEntityCoords(theirs, c.x, c.y, c.z, false, false, false, false)
    return { ok = true }
end }

A['goto'] = { target = true, run = function(src, target)
    local mine, theirs = pedOf(src), pedOf(target)
    if not mine or not theirs then return { error = 'not_online' } end
    local c = GetEntityCoords(theirs)
    SetEntityCoords(mine, c.x, c.y, c.z, false, false, false, false)
    return { ok = true }
end }

A.intovehicle = { target = true, run = function(src, target)
    local mine, theirs = pedOf(src), pedOf(target)
    if not mine or not theirs then return { error = 'not_online' } end
    local veh = GetVehiclePedIsIn(theirs, false)
    if not veh or veh == 0 then return { error = 'not_in_vehicle' } end
    for seat = 0, 8 do
        if GetPedInVehicleSeat(veh, seat) == 0 then
            SetPedIntoVehicle(mine, veh, seat)
            return { ok = true }
        end
    end
    return { error = 'no_free_seats' }
end }

-- Spectating: the server says who to watch (and where they are, so their ped can stream in); asking again stops.
A.spectate = { target = true, run = function(src, target)
    if target == src then return { error = 'not_yourself' } end
    if watching[src] then
        watching[src] = nil
        TriggerClientEvent('vanta-adminmenu:client:Spectate', src, nil)
        return { ok = true, state = false }, 'stopped'
    end
    local theirs = pedOf(target)
    if not theirs then return { error = 'not_online' } end
    watching[src] = target
    TriggerClientEvent('vanta-adminmenu:client:Spectate', src, target, GetEntityCoords(theirs))
    return { ok = true, state = true, close = true }
end }

-- Players: discipline

A.kick = { target = true, run = function(_, target, data)
    local reason = text(data.reason) or Lang:t('info.no_reason')
    Core.Functions.Kick(target, Lang:t('info.kicked', { reason = reason }), nil, nil)
    return { ok = true }, reason
end }

--- Writes a ban into vanta-core's bans table (the one vanta-core checks when a player connects) and drops them.
function Admin.Ban(src, target, seconds, reason)
    local expire = seconds == 0 and 2147483647 or math.min(os.time() + seconds, 2147483647)
    MySQL.insert('INSERT INTO bans (name, license, discord, ip, reason, expire, bannedby) VALUES (?, ?, ?, ?, ?, ?, ?)', {
        GetPlayerName(target),
        Core.Functions.GetIdentifier(target, 'license'),
        Core.Functions.GetIdentifier(target, 'discord'),
        Core.Functions.GetIdentifier(target, 'ip'),
        reason,
        expire,
        src == 0 and 'Console' or GetPlayerName(src),
    })
    local expires = expire >= 2147483647 and Lang:t('info.permanent') or os.date('%d/%m/%Y %H:%M', expire)
    Core.Functions.Kick(target, Lang:t('info.banned', { reason = reason, expires = expires }), nil, nil)
    return expire
end

A.ban = { target = true, run = function(src, target, data)
    local length = Config.BanLengths[int(data.length, 1, #Config.BanLengths) or 0]
    if not length then return { error = 'bad_length' } end
    local reason = text(data.reason)
    if not reason then return { error = 'need_reason' } end
    if length.seconds == 0 and not Admin.Can(src, 'permaban') then return { error = 'no_permission' } end
    Admin.Ban(src, target, length.seconds, reason)
    return { ok = true }, ('%s, %s'):format(length.label, reason)
end }

A.warn = { target = true, run = function(src, target, data)
    local reason = text(data.reason)
    if not reason then return { error = 'need_reason' } end
    local Target = Core.Functions.GetPlayer(target)
    if not Target then return { error = 'not_online' } end
    local sender = src == 0 and 'console' or Core.Functions.GetIdentifier(src, 'license')
    MySQL.insert('INSERT INTO player_warns (senderIdentifier, targetIdentifier, reason, warnId) VALUES (?, ?, ?, ?)', {
        sender, Target.PlayerData.license, reason, 'WARN-' .. math.random(100000, 999999),
    })
    TriggerClientEvent('chat:addMessage', target, { color = { 255, 80, 80 }, multiline = true,
        args = { 'SYSTEM', Lang:t('info.warned', { reason = reason }) } })
    notify(target, 'info.warned', 'error', { reason = reason })
    return { ok = true }, reason
end }

-- Players: things and jobs

A.giveitem = { target = true, run = function(_, target, data)
    if not started(inventory()) then return { error = 'no_inventory' } end
    local name = type(data.item) == 'string' and data.item:lower() or nil
    local item = name and Core.Shared.Items[name]
    if not item then return { error = 'bad_item' } end
    local amount = int(data.amount, 1, Config.MaxGiveItem)
    if not amount then return { error = 'bad_amount' } end
    if item.unique or item.type == 'weapon' then amount = math.min(amount, 10) end
    local ok = exports[inventory()]:AddItem(target, name, amount, false, false, 'vanta-adminmenu')
    if not ok then return { error = 'inventory_full' } end
    TriggerClientEvent('vanta-inventory:client:ItemBox', target, item, 'add', amount)
    return { ok = true }, ('%dx %s'):format(amount, name)
end }

A.givemoney = { target = true, run = function(_, target, data)
    local Player = Core.Functions.GetPlayer(target)
    if not Player then return { error = 'not_online' } end
    local kind
    for _, t in ipairs(Config.MoneyTypes) do if t == data.kind then kind = t end end
    if not kind then return { error = 'bad_money_type' } end
    local amount = int(data.amount, 1, Config.MaxGiveMoney)
    if not amount then return { error = 'bad_amount' } end
    Player.Functions.AddMoney(kind, amount, 'vanta-adminmenu')
    return { ok = true }, ('$%d %s'):format(amount, kind)
end }

local function setGroup(kind)
    local shared = kind == 'job' and Core.Shared.Jobs or Core.Shared.Gangs
    return { target = true, run = function(_, target, data)
        local Player = Core.Functions.GetPlayer(target)
        if not Player then return { error = 'not_online' } end
        local name = type(data.name) == 'string' and data.name:lower() or nil
        local group = name and shared[name]
        if not group then return { error = 'bad_' .. kind } end
        local grade = int(data.grade, 0, 1000)
        if not grade or not (group.grades and group.grades[tostring(grade)]) then return { error = 'bad_grade' } end
        if kind == 'job' then Player.Functions.SetJob(name, grade) else Player.Functions.SetGang(name, grade) end
        return { ok = true }, ('%s %d'):format(name, grade)
    end }
end
A.setjob = setGroup('job')
A.setgang = setGroup('gang')

A.inventory = { target = true, run = function(src, target)
    if not started(inventory()) then return { error = 'no_inventory' } end
    if target == src then return { error = 'not_yourself' } end
    exports[inventory()]:OpenInventoryById(src, target)
    return { ok = true, close = true }
end }

A.clothing = { target = true, run = function(_, target)
    local event = started('vanta-clothing') and 'vanta-clothing:client:openMenu' or 'qb-clothing:client:openMenu'
    TriggerClientEvent(event, target)
    return { ok = true }
end }

-- Staff ranks: only ranks up to your own can be given, and 'user' takes every rank away.
A.permissions = { target = true, run = function(src, target, data)
    local rank = data.rank
    if rank ~= 'user' and Admin.RankLevel(rank) == 0 then return { error = 'bad_rank' } end
    if Admin.RankLevel(rank) > Admin.Level(src) then return { error = 'no_permission' } end
    Core.Functions.RemovePermission(target)
    if rank ~= 'user' then Core.Functions.AddPermission(target, rank) end
    notify(target, 'info.rank_set', 'primary', { rank = rank })
    return { ok = true }, rank
end }

A.setmodel = { target = true, run = function(_, target, data)
    local model = type(data.model) == 'string' and data.model:match('^[%w_]+$')
    if not model or #model > 40 then return { error = 'bad_model' } end
    TriggerClientEvent('vanta-adminmenu:client:SetModel', target, model)
    return { ok = true }, model
end }

-- Yourself: toggles. The client only turns these on when the server says so.

local function toggle(kind)
    return { run = function(src, _, data)
        toggles[src] = toggles[src] or {}
        local state
        if type(data.state) == 'boolean' then state = data.state else state = not toggles[src][kind] end
        toggles[src][kind] = state or nil
        TriggerClientEvent('vanta-adminmenu:client:Set', src, kind, state)
        return { ok = true, state = state }, state and 'on' or 'off'
    end }
end
A.noclip = toggle('noclip')
A.invisible = toggle('invisible')
A.godmode = toggle('godmode')
A.names = toggle('names')
A.blips = toggle('blips')

-- Server

A.weather = { run = function(_, _, data)
    if not started('vanta-weathersync') then return { error = 'no_weathersync' } end
    local weather
    for _, w in ipairs(Config.Weathers) do if w == data.weather then weather = w end end
    if not weather then return { error = 'bad_weather' } end
    exports['vanta-weathersync']:setWeather(weather)
    return { ok = true }, weather
end }

A.time = { run = function(_, _, data)
    if not started('vanta-weathersync') then return { error = 'no_weathersync' } end
    local hour, minute = int(data.hour, 0, 23), int(data.minute or 0, 0, 59)
    if not hour or not minute then return { error = 'bad_time' } end
    if exports['vanta-weathersync']:setTime(hour, minute) == false then return { error = 'time_locked' } end
    return { ok = true }, ('%02d:%02d'):format(hour, minute)
end }

A.stash = { run = function(src, _, data)
    if not started(inventory()) then return { error = 'no_inventory' } end
    local id = type(data.stash) == 'string' and data.stash:match('^[%w_%-%.:]+$')
    if not id or #id > 64 then return { error = 'bad_stash' } end
    exports[inventory()]:OpenInventory(src, id)
    return { ok = true, close = true }, id
end }

A.announce = { run = function(_, _, data)
    local msg = text(data.message, 300)
    if not msg then return { error = 'need_message' } end
    TriggerClientEvent('chat:addMessage', -1, { color = { 255, 0, 0 }, multiline = true, args = { Lang:t('info.announcement'), msg } })
    return { ok = true }, msg
end }

-- Vehicles

A.spawnvehicle = { run = function(src, _, data)
    local model = type(data.model) == 'string' and data.model:lower() or nil
    if not model or not model:match('^[%w_]+$') then return { error = 'bad_model' } end
    if not Config.AnyVehicleModel and not Core.Shared.Vehicles[model] then return { error = 'bad_model' } end
    local ped = pedOf(src)
    if not ped then return { error = 'error' } end
    local current = GetVehiclePedIsIn(ped, false)
    if Config.ReplaceVehicle and current and current ~= 0 and GetPedInVehicleSeat(current, -1) == ped then
        DeleteEntity(current)
    end
    local c = GetEntityCoords(ped)
    local veh = Core.Functions.SpawnVehicle(src, model, vector4(c.x, c.y, c.z, GetEntityHeading(ped)), true)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return { error = 'spawn_failed' } end
    local plate = GetVehicleNumberPlateText(veh)
    if started('vanta-vehiclekeys') then exports['vanta-vehiclekeys']:GiveKeys(src, plate) end
    return { ok = true, close = true }, ('%s (%s)'):format(model, plate)
end }

A.deletevehicle = { run = function(src)
    local veh = nearVehicle(src)
    if not veh then return { error = 'no_vehicle' } end
    DeleteEntity(veh)
    return { ok = true }
end }

-- Repairs and upgrades are client natives: the server picks the vehicle and tells the client that owns it.
local function onVehicle(event)
    return { run = function(src)
        local veh = nearVehicle(src)
        if not veh then return { error = 'no_vehicle' } end
        local owner = NetworkGetEntityOwner(veh)
        if not owner or owner <= 0 then owner = src end
        TriggerClientEvent(event, owner, NetworkGetNetworkIdFromEntity(veh))
        return { ok = true }
    end }
end
A.fixvehicle = onVehicle('vanta-adminmenu:client:FixVehicle')
A.maxmods = onVehicle('vanta-adminmenu:client:MaxMods')

-- Saves the vehicle you're in to player_vehicles for you or another player. The model and plate are read by
-- the server (qb-adminmenu took the model, hash and plate from the client).
A.ownvehicle = { run = function(src, _, data)
    local owner = src
    if data.target ~= nil and data.target ~= '' then
        owner = online(data.target)
        if not owner then return { error = 'not_online' } end
    end
    local Owner = Core.Functions.GetPlayer(owner)
    if not Owner then return { error = 'not_online' } end
    local ped = pedOf(src)
    local veh = ped and GetVehiclePedIsIn(ped, false)
    if not veh or veh == 0 then return { error = 'no_vehicle' } end
    local model, shared = vehicleByHash(GetEntityModel(veh))
    if not model then return { error = 'not_listed' } end
    local plate = GetVehicleNumberPlateText(veh):gsub('^%s+', ''):gsub('%s+$', '')
    if plate == '' then return { error = 'no_vehicle' } end
    if MySQL.scalar.await('SELECT 1 FROM player_vehicles WHERE plate = ? LIMIT 1', { plate }) then
        return { error = 'already_owned' }
    end
    -- the look (colours, mods) comes from the client: keep it only if it's a sane table, and never its model/plate
    local mods = type(data.props) == 'table' and data.props or {}
    mods.model, mods.plate = shared.hash, plate
    local encoded = json.encode(mods)
    if #encoded > 20000 then encoded = json.encode({ model = shared.hash, plate = plate }) end
    MySQL.insert.await('INSERT INTO player_vehicles (license, citizenid, vehicle, hash, mods, plate, garage, state) VALUES (?, ?, ?, ?, ?, ?, ?, ?)', {
        Owner.PlayerData.license, Owner.PlayerData.citizenid, model, tostring(shared.hash), encoded, plate, Config.OwnedGarage, 0,
    })
    if started('vanta-vehiclekeys') then exports['vanta-vehiclekeys']:GiveKeys(owner, plate) end
    return { ok = true }, ('%s %s for %s'):format(model, plate, Owner.PlayerData.citizenid)
end }

-- Developer tools run on the client (they only read your own position and what you aim at); the server
-- just says whether you may use them.
A.devtools = { run = function() return { ok = true } end, quiet = true }

Admin.Actions = A

--- Runs one action for src. data.target is the other player, for actions that have one.
function Admin.Run(src, action, data)
    if type(action) ~= 'string' or not A[action] then return { error = 'unknown' } end
    data = type(data) == 'table' and data or {}
    local def = A[action]
    local target = nil
    if def.target then
        target = tonumber(data.target)
        if not target then return { error = 'not_online' } end
    end
    local ok, err = Admin.Can(src, action, target)
    if not ok then return { error = err } end
    local result, detail = def.run(src, target, data)
    result = result or { ok = true }
    if result.ok and not def.quiet then Admin.Log(src, action, target, detail) end
    return result
end

-- ── The panel ──────────────────────────────────────────────────────────────

local function sortedList(map, fn)
    local list = {}
    for k, v in pairs(map or {}) do list[#list + 1] = fn(k, v) end
    table.sort(list, function(a, b) return tostring(a.label) < tostring(b.label) end)
    return list
end

local function grades(group)
    local list = {}
    for g, info in pairs(group.grades or {}) do list[#list + 1] = { grade = tonumber(g), name = info.name } end
    table.sort(list, function(a, b) return (a.grade or 0) < (b.grade or 0) end)
    return list
end

--- The online players for the list (no coordinates: those are only sent while blips are on).
function Admin.Players()
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local Player = Core.Functions.GetPlayer(id)
        local char = Player and Player.PlayerData.charinfo or {}
        list[#list + 1] = {
            id = id,
            name = GetPlayerName(id),
            character = Player and ((char.firstname or '') .. ' ' .. (char.lastname or '')) or nil,
            citizenid = Player and Player.PlayerData.citizenid or nil,
            job = Player and Player.PlayerData.job and Player.PlayerData.job.label or nil,
            rank = Admin.Level(id) > 0 and Admin.RankName(Admin.Level(id)) or nil,
        }
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

--- What the panel needs when it opens. Only what this staff member's rank allows is marked allowed.
function Admin.Payload(src)
    local level = Admin.Level(src)
    local allowed = {}
    for action, rank in pairs(Config.Actions) do allowed[action] = level >= Admin.RankLevel(rank) end
    local banLengths = {}
    for i, l in ipairs(Config.BanLengths) do
        banLengths[i] = { label = l.label, permanent = l.seconds == 0 }
    end
    local ranks = { 'user' }
    for i = #Core.Config.Server.Permissions, 1, -1 do
        local rank = Core.Config.Server.Permissions[i]
        if Admin.RankLevel(rank) <= level then ranks[#ranks + 1] = rank end
    end
    return {
        me = { id = src, rank = Admin.RankName(level) },
        allowed = allowed,
        toggles = toggles[src] or {},
        players = Admin.Players(),
        banLengths = banLengths,
        ranks = ranks,
        moneyTypes = Config.MoneyTypes,
        weathers = Config.Weathers,
        jobs = sortedList(Core.Shared.Jobs, function(k, v) return { name = k, label = v.label or k, grades = grades(v) } end),
        gangs = sortedList(Core.Shared.Gangs, function(k, v) return { name = k, label = v.label or k, grades = grades(v) } end),
        items = sortedList(Core.Shared.Items, function(k, v) return { name = k, label = v.label or k } end),
        vehicles = sortedList(Core.Shared.Vehicles, function(k, v) return { model = k, label = v.name or k, brand = v.brand, category = v.category } end),
    }
end

function Admin.Open(src)
    local ok, err = Admin.Can(src, 'open')
    if not ok then
        if err ~= 'too_fast' then notify(src, 'error.no_permission', 'error') end
        return false
    end
    TriggerClientEvent('vanta-adminmenu:client:Open', src, Admin.Payload(src))
    return true
end

--- A player's details for the side panel.
function Admin.Details(src, target)
    target = tonumber(target)
    local ok, err = Admin.Can(src, 'details', target)
    if not ok then return { error = err } end
    local Player = Core.Functions.GetPlayer(target)
    local out = { id = target, name = GetPlayerName(target), rank = Admin.RankName(Admin.Level(target)), frozen = frozen[target] == true }
    if Player then
        local pd = Player.PlayerData
        out.character = ((pd.charinfo or {}).firstname or '') .. ' ' .. ((pd.charinfo or {}).lastname or '')
        out.citizenid = pd.citizenid
        out.money = pd.money
        out.job = pd.job and { label = pd.job.label, grade = pd.job.grade and pd.job.grade.name, onduty = pd.job.onduty }
        out.gang = pd.gang and { label = pd.gang.label, grade = pd.gang.grade and pd.gang.grade.name }
        local okW, count = pcall(MySQL.scalar.await, 'SELECT COUNT(*) FROM player_warns WHERE targetIdentifier = ?', { pd.license })
        out.warnings = okW and count or 0
    end
    return out
end

--- Names and blips: positions of every player, only while this staff member has one of them on.
function Admin.Positions(src)
    local t = toggles[src]
    if not t or not (t.names or t.blips) then return nil end
    if not Admin.Can(src, t.blips and 'blips' or 'names') then
        toggles[src] = nil -- lost the rank: turn the overlays off
        TriggerClientEvent('vanta-adminmenu:client:Set', src, 'names', false)
        TriggerClientEvent('vanta-adminmenu:client:Set', src, 'blips', false)
        return nil
    end
    requests[src].count = requests[src].count - 1 -- the refresh loop doesn't count towards the rate limit
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local entry = { id = id, name = GetPlayerName(id) }
        if t.blips then
            local ped = pedOf(id)
            if ped then
                local c = GetEntityCoords(ped)
                entry.coords = { x = c.x, y = c.y, z = c.z }
                entry.heading = GetEntityHeading(ped)
            end
        end
        list[#list + 1] = entry
    end
    return list
end

Core.Functions.CreateCallback('vanta-adminmenu:server:Action', function(source, cb, action, data)
    cb(Admin.Run(source, action, data))
end)

Core.Functions.CreateCallback('vanta-adminmenu:server:Players', function(source, cb)
    if not Admin.Can(source, 'open') then return cb({ error = 'no_permission' }) end
    cb({ players = Admin.Players() })
end)

Core.Functions.CreateCallback('vanta-adminmenu:server:Details', function(source, cb, target)
    cb(Admin.Details(source, target))
end)

Core.Functions.CreateCallback('vanta-adminmenu:server:Positions', function(source, cb)
    cb(Admin.Positions(source))
end)

-- The spectating client tells the server when it stopped on its own (target left, Backspace).
RegisterNetEvent('vanta-adminmenu:server:StopSpectate', function()
    watching[source] = nil
end)

-- ── Old qb-adminmenu names ─────────────────────────────────────────────────
-- Other resources and old clients may still use these. They go through exactly the same checks.

local function qbTarget(player) return type(player) == 'table' and player.id or player end
local oldEvents = {
    ['qb-admin:server:kill'] = 'kill', ['qb-admin:server:revive'] = 'revive', ['qb-admin:server:freeze'] = 'freeze',
    ['qb-admin:server:spectate'] = 'spectate', ['qb-admin:server:goto'] = 'goto', ['qb-admin:server:bring'] = 'bring',
    ['qb-admin:server:intovehicle'] = 'intovehicle', ['qb-admin:server:inventory'] = 'inventory', ['qb-admin:server:cloth'] = 'clothing',
}
for event, action in pairs(oldEvents) do
    RegisterNetEvent(event, function(player)
        Admin.Run(source, action, { target = qbTarget(player) })
    end)
end
RegisterNetEvent('qb-admin:server:kick', function(player, reason)
    Admin.Run(source, 'kick', { target = qbTarget(player), reason = reason })
end)
-- qb's ban took any number of seconds; only the configured lengths are accepted now (the closest one up)
RegisterNetEvent('qb-admin:server:ban', function(player, time, reason)
    local seconds, pick = tonumber(time) or 0, nil
    for i, l in ipairs(Config.BanLengths) do
        if l.seconds >= seconds and l.seconds > 0 and (not pick or l.seconds < Config.BanLengths[pick].seconds) then pick = i end
    end
    if not pick then for i, l in ipairs(Config.BanLengths) do if l.seconds == 0 then pick = i end end end
    Admin.Run(source, 'ban', { target = qbTarget(player), length = pick, reason = reason })
end)
RegisterNetEvent('qb-admin:server:setPermissions', function(target, group)
    local rank = type(group) == 'table' and group[1] and group[1].rank or group
    Admin.Run(source, 'permissions', { target = target, rank = rank })
end)
RegisterNetEvent('qb-admin:giveWeapon', function(weapon)
    Admin.Run(source, 'giveitem', { target = source, item = weapon, amount = 1 })
end)
RegisterNetEvent('qb-admin:server:SaveCar', function(mods)
    Admin.Run(source, 'ownvehicle', { props = mods }) -- the model, hash and plate the client sent are ignored
end)
-- Blips used to go to anyone who asked; now only to staff who turned blips on.
RegisterNetEvent('qb-admin:server:GetPlayersForBlips', function()
    local src = source
    local list = Admin.Positions(src)
    if list then TriggerClientEvent('qb-admin:client:Show', src, list) end
end)
Core.Functions.CreateCallback('qb-admin:isAdmin', function(source, cb) cb(Admin.Level(source) >= Admin.RankLevel(Config.Actions.open)) end)
Core.Functions.CreateCallback('qb-admin:server:getrank', function(source, cb) cb(Admin.Level(source) >= Admin.RankLevel(Config.Actions.permissions)) end)
Core.Functions.CreateCallback('test:getplayers', function(source, cb)
    if not Admin.Can(source, 'open') then return cb({}) end
    cb(Admin.Players())
end)

-- ── Cleanup ────────────────────────────────────────────────────────────────

AddEventHandler('playerDropped', function()
    local src = source
    toggles[src], frozen[src], watching[src], requests[src], refusedAt[src] = nil, nil, nil, nil, nil
    for watcher, target in pairs(watching) do
        if target == src then
            watching[watcher] = nil
            TriggerClientEvent('vanta-adminmenu:client:Spectate', watcher, nil)
        end
    end
end)

-- player_warns (for warnings) is created on start if it doesn't exist.
CreateThread(function()
    local ok, err = exports['vanta-core']:ExecuteSqlFile(GetCurrentResourceName(), 'schema.sql')
    if not ok then print('[vanta-adminmenu] could not create player_warns: ' .. tostring(err)) end
end)

function Admin.Toggles(src) return toggles[src] end
function Admin.Frozen(id) return frozen[id] end
function Admin.Watching(src) return watching[src] end
