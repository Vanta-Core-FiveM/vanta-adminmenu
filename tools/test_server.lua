-- Tests for vanta-adminmenu's server, run with stock Lua 5.4 against fake natives and a fake Vanta Core.
-- Usage (from the repo root): lua tools/test_server.lua
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function source(path)
    local f = assert(io.open(path, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    f:close()
    return src
end
local function loadFile(path) assert(load(source(path), '@' .. path, 't', _G))() end

-- ── natives ──
local V = {}
V.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, V) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function vector4(x, y, z, w) return setmetatable({ x = x, y = y, z = z, w = w }, V) end
function joaat(s) local h = 0 for i = 1, #s do h = (h * 31 + s:lower():byte(i)) % 4294967296 end return h end
local now = 100000
function GetGameTimer() return now end
function CreateThread(fn) fn() end
function GetConvar(_, d) return d end
function GetCurrentResourceName() return 'vanta-adminmenu' end
json = { encode = function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return ('{"n":%d}'):format(n) end }

local ents, online = {}, {}
function GetPlayers() local l = {} for id in pairs(online) do l[#l + 1] = tostring(id) end table.sort(l) return l end
function GetPlayerName(id) id = tonumber(id) return online[id] and online[id].name or nil end
function GetPlayerPed(id) id = tonumber(id) return online[id] and (1000 + id) or 0 end
function GetEntityCoords(e) return ents[e].coords end
function GetEntityHeading(e) return ents[e].heading or 90.0 end
function SetEntityCoords(e, x, y, z) ents[e].coords = vector3(x, y, z) end
function FreezeEntityPosition(e, state) ents[e].frozen = state end
function DoesEntityExist(e) return ents[e] ~= nil end
function DeleteEntity(e) ents[e] = nil end
function GetEntityModel(e) return ents[e].model end
function GetVehicleNumberPlateText(e) return ents[e].plate end
function GetVehiclePedIsIn(ped) for id, e in pairs(ents) do if e.seats then for _, p in pairs(e.seats) do if p == ped then return id end end end end return 0 end
function GetPedInVehicleSeat(e, seat) return ents[e].seats[seat] or 0 end
function SetPedIntoVehicle(ped, veh, seat) ents[veh].seats[seat] = ped end
function NetworkGetEntityOwner(e) return ents[e].owner or -1 end
function NetworkGetNetworkIdFromEntity(e) return e end
function GetSelectedPedWeapon(ped) return ents[ped].weapon or joaat('WEAPON_UNARMED') end
function SetPedAmmo(ped, _, amount) ents[ped].ammo = amount end

local sent, logs = {}, {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
function TriggerEvent(name, ...) if name == 'qb-log:server:CreateLog' then logs[#logs + 1] = { ... } end end
local net = {}
function RegisterNetEvent(name, fn) net[name] = fn end
function AddEventHandler(name, fn) if name == 'playerDropped' then net['playerDropped:' .. tostring(fn)] = fn end end
local resources = { ['vanta-inventory'] = 'started', ['vanta-ambulancejob'] = 'started', ['vanta-weathersync'] = 'started', ['vanta-vehiclekeys'] = 'started', ['vanta-clothing'] = 'started' }
function GetResourceState(name) return resources[name] or 'missing' end

-- ── fake database ──
local db = { bans = {}, warns = {}, vehicles = {} }
MySQL = {
    insert = setmetatable({ await = function(q, p) if q:find('player_vehicles') then db.vehicles[#db.vehicles + 1] = p end return 1 end }, {
        __call = function(_, q, p)
            if q:find('INTO bans') then db.bans[#db.bans + 1] = p end
            if q:find('player_warns') then db.warns[#db.warns + 1] = { id = #db.warns + 1, sender = p[1], target = p[2], reason = p[3] } end
        end,
    }),
    scalar = { await = function(q, p)
        if q:find('player_vehicles') then for _, v in ipairs(db.vehicles) do if v[6] == p[1] then return 1 end end return nil end
        if q:find('COUNT') then local n = 0 for _, w in ipairs(db.warns) do if w.target == p[1] then n = n + 1 end end return n end
    end },
    query = setmetatable({ await = function(_, p)
        local rows = {}
        for _, w in ipairs(db.warns) do if w.target == p[1] then rows[#rows + 1] = { id = w.id, reason = w.reason } end end
        return rows
    end }, { __call = function(_, q, p) if q:find('DELETE') then for i, w in ipairs(db.warns) do if w.id == p[1] then table.remove(db.warns, i) end end end end }),
}

-- ── fake core and other resources ──
local players, callbacks, commands, notes, kicked = {}, {}, {}, {}, {}
local aces = {}
local Core = {
    Functions = {}, Commands = {},
    Config = { Server = { Permissions = { 'god', 'admin', 'mod' } }, Integrations = { LogEvent = 'qb-log:server:CreateLog', Inventory = 'vanta-inventory' } },
    Shared = {
        Items = { water_bottle = { name = 'water_bottle', label = 'Water' }, weapon_pistol = { name = 'weapon_pistol', type = 'weapon', unique = true } },
        Jobs = { police = { label = 'Police', grades = { ['0'] = { name = 'Recruit' }, ['1'] = { name = 'Officer' } } }, unemployed = { label = 'Civ', grades = { ['0'] = { name = 'Free' } } } },
        Gangs = { none = { label = 'None', grades = { ['0'] = { name = 'Unaffiliated' } } }, ballas = { label = 'Ballas', grades = { ['0'] = { name = 'Recruit' } } } },
        Vehicles = { sultan = { name = 'Sultan', hash = joaat('sultan'), category = 'sports' } },
    },
}
function Core.Functions.GetPlayer(id) return players[tonumber(id)] end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) callbacks[name] = fn end
-- ranks include the ones below (server.cfg: vanta.god includes vanta.admin includes vanta.mod)
function Core.Functions.HasPermission(id, perm)
    local rank = aces[tonumber(id)]
    local level = ({ god = 3, admin = 2, mod = 1 })[rank or ''] or 0
    for _, p in ipairs(type(perm) == 'table' and perm or { perm }) do
        if (({ god = 3, admin = 2, mod = 1 })[p] or 99) <= level then return true end
    end
    return false
end
function Core.Functions.GetIdentifier(id, kind) return kind .. ':' .. tostring(id) end
function Core.Functions.Kick(id, reason) kicked[#kicked + 1] = { id = id, reason = reason } end
function Core.Functions.AddPermission(id, rank) aces[id] = rank end
function Core.Functions.RemovePermission(id) aces[id] = nil end
local nextVeh = 5000
function Core.Functions.SpawnVehicle(src, model, coords)
    nextVeh = nextVeh + 1
    ents[nextVeh] = { model = joaat(model), plate = 'ADM' .. nextVeh, coords = coords, seats = { [-1] = GetPlayerPed(src) } }
    return nextVeh
end
function Core.Functions.GetClosestVehicle(src)
    local here, best, bestD = GetEntityCoords(GetPlayerPed(src)), -1, -1
    for id, e in pairs(ents) do
        if e.seats then local d = #(e.coords - here) if bestD == -1 or d < bestD then best, bestD = id, d end end
    end
    return best, bestD
end
function Core.Commands.Add(name, _, _, _, fn, perm) commands[name] = { fn = fn, perm = perm } end

local given, revived, opened, keys, weather, clock, exploitBans = {}, {}, {}, {}, nil, nil, {}
local exportsTable = {
    ['vanta-core'] = { GetCoreObject = function() return Core end, ExecuteSqlFile = function() return true end, ExploitBan = function(_, id) exploitBans[#exploitBans + 1] = id end },
    ['vanta-inventory'] = {
        AddItem = function(_, id, item, amount) given[#given + 1] = { id = id, item = item, amount = amount } return true end,
        OpenInventoryById = function(_, src, target) opened[#opened + 1] = { src = src, target = target } end,
        OpenInventory = function(_, src, name) opened[#opened + 1] = { src = src, stash = name } end,
    },
    ['vanta-ambulancejob'] = { Revive = function(_, id) revived[#revived + 1] = id end, IsDown = function() return false end },
    ['vanta-weathersync'] = { setWeather = function(_, w) weather = w return true end, setTime = function(_, h, m) clock = { h, m } return true end },
    ['vanta-vehiclekeys'] = { GiveKeys = function(_, id, plate) keys[#keys + 1] = { id = id, plate = plate } return true end },
}
exports = setmetatable({}, { __index = function(_, name) return exportsTable[name] end })

local function join(id, rank, pos)
    online[id] = { name = 'Player' .. id }
    aces[id] = rank
    ents[1000 + id] = { coords = pos or vector3(id * 10, 0, 0) }
    local p = { PlayerData = { source = id, citizenid = 'CID' .. id, license = 'license:' .. id, charinfo = { firstname = 'First' .. id, lastname = 'Last' },
        money = { cash = 100, bank = 1000 }, metadata = {}, job = { name = 'unemployed', label = 'Civ', grade = { name = 'Free' } }, gang = { name = 'none', label = 'None', grade = { name = 'Unaffiliated' } } }, Functions = {} }
    function p.Functions.AddMoney(kind, amount) p.PlayerData.money[kind] = (p.PlayerData.money[kind] or 0) + amount return true end
    function p.Functions.SetJob(name, grade) p.PlayerData.job = { name = name, grade = { level = grade } } return true end
    function p.Functions.SetGang(name, grade) p.PlayerData.gang = { name = name, grade = { level = grade } } return true end
    function p.Functions.SetMetaData(k, v) p.PlayerData.metadata[k] = v end
    players[id] = p
    return p
end

local function cb(name, src, ...)
    local r
    callbacks[name](src, function(v) r = v end, ...)
    return r
end
local function run(src, action, data) now = now + 1 return cb('vanta-adminmenu:server:Action', src, action, data or {}) end
local function from(src, name, ...) _G.source = src net[name](...) _G.source = nil end
local function sentTo(name, target)
    for i = #sent, 1, -1 do if sent[i].name == name and (target == nil or sent[i].target == target) then return sent[i] end end
end
local function clearSent() sent = {} end
local function rest() now = now + 20000 end -- past the rate-limit window

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config.lua')
loadFile('server/main.lua')
loadFile('server/commands.lua')
local Admin = AdminMenu

local GOD, ADMIN, MOD, MOD2, USER, USER2 = 1, 2, 3, 4, 5, 6
join(GOD, 'god'); join(ADMIN, 'admin'); join(MOD, 'mod'); join(MOD2, 'mod'); join(USER, nil); join(USER2, nil)

-- ── ranks ──
check('ranks come from vanta-core (god > admin > mod > player)', Admin.Level(GOD) == 3 and Admin.Level(ADMIN) == 2 and Admin.Level(MOD) == 1 and Admin.Level(USER) == 0)
check('the console is above everyone', Admin.Level(0) > Admin.Level(GOD))

-- ── the old holes: player positions to anyone ──
clearSent()
from(USER, 'qb-admin:server:GetPlayersForBlips')
check('a normal player no longer gets every player\'s position (qb sent them to anyone who asked)', sentTo('qb-admin:client:Show') == nil)
check('test:getplayers is empty for a normal player (qb returned names and coords of everyone)', #cb('test:getplayers', USER) == 0)
check('the positions callback is refused to a normal player', cb('vanta-adminmenu:server:Positions', USER) == nil)
check('and to staff without names or blips on', cb('vanta-adminmenu:server:Positions', MOD) == nil)
local list = cb('vanta-adminmenu:server:Players', MOD).players
check('the player list has no coordinates', list[1] and list[1].coords == nil and list[1].citizenid ~= nil)
check('a normal player gets no player list', cb('vanta-adminmenu:server:Players', USER).error == 'no_permission')

-- ── toggles: only on when the server says so ──
clearSent()
check('a normal player can\'t turn noclip on', run(USER, 'noclip').error == 'no_permission' and sentTo('vanta-adminmenu:client:Set') == nil)
local r = run(MOD, 'noclip')
local set = sentTo('vanta-adminmenu:client:Set', MOD)
check('a mod turns noclip on: the server sends the switch', r.ok and r.state == true and set and set.args[1] == 'noclip' and set.args[2] == true)
check('god mode needs admin', run(MOD, 'godmode').error == 'no_permission' and run(ADMIN, 'godmode').state == true)
r = run(MOD, 'blips')
local pos = cb('vanta-adminmenu:server:Positions', MOD)
check('with blips on, staff get positions', r.ok and pos and pos[1].coords ~= nil)
run(MOD, 'blips')
run(MOD, 'names')
pos = cb('vanta-adminmenu:server:Positions', MOD)
check('names only: ids and names but no coordinates', pos and pos[1].name ~= nil and pos[1].coords == nil)
aces[MOD] = nil
pos = cb('vanta-adminmenu:server:Positions', MOD)
check('losing the rank turns the overlays off', pos == nil and Admin.Toggles(MOD) == nil)
aces[MOD] = 'mod'
rest()

-- ── per-action rank ──
check('a mod can\'t ban (admin action)', run(MOD, 'ban', { target = USER, length = 1, reason = 'x' }).error == 'no_permission' and #db.bans == 0)
check('a normal player can\'t kick', run(USER, 'kick', { target = USER2 }).error == 'no_permission' and #kicked == 0)
check('refusals are logged', logs[#logs][1] == 'anticheat')
local payload = Admin.Payload(MOD)
check('the panel only marks what the rank allows', payload.allowed.kick and not payload.allowed.ban and not payload.allowed.givemoney)
check('a mod is only offered ranks up to mod', #payload.ranks == 2 and payload.ranks[2] == 'mod')

-- ── protecting staff ──
check('a mod can\'t kick an admin', run(MOD, 'kick', { target = ADMIN, reason = 'x' }).error == 'protected')
check('an admin can\'t ban a god', run(ADMIN, 'ban', { target = GOD, length = 1, reason = 'x' }).error == 'protected')
check('a mod can\'t kick another mod (equal rank)', run(MOD, 'kick', { target = MOD2, reason = 'x' }).error == 'protected')
check('a mod can\'t freeze or spectate an admin', run(MOD, 'freeze', { target = ADMIN }).error == 'protected' and run(MOD, 'spectate', { target = ADMIN }).error == 'protected')
check('but can still revive or go to one', run(MOD, 'revive', { target = ADMIN }).ok and run(MOD, 'goto', { target = ADMIN }).ok)
check('kicking a normal player works', run(MOD, 'kick', { target = USER2, reason = 'rdm' }).ok and kicked[#kicked].id == USER2 and kicked[#kicked].reason:find('rdm'))
check('a player who is not online', run(MOD, 'kick', { target = 99 }).error == 'not_online')
rest()

-- ── logging ──
local before = #logs
run(MOD, 'heal', { target = USER })
check('every action is logged through vanta-core\'s log event', #logs == before + 1 and logs[#logs][1] == 'adminmenu' and logs[#logs][4]:find('heal'))

-- ── bans ──
local t0 = os.time()
r = run(ADMIN, 'ban', { target = USER, length = 3, reason = 'cheating' })
local ban = db.bans[#db.bans]
check('a ban is written to vanta-core\'s bans table', r.ok and ban and ban[2] == 'license:' .. USER and ban[5] == 'cheating' and ban[7] == 'Player' .. ADMIN)
check('with the length from the config', ban[6] >= t0 + 86400 and ban[6] <= t0 + 86400 + 5)
check('and the player is dropped', kicked[#kicked].id == USER and kicked[#kicked].reason:find('cheating'))
check('a ban needs a reason', run(ADMIN, 'ban', { target = USER, length = 1 }).error == 'need_reason')
check('only the configured lengths', run(ADMIN, 'ban', { target = USER, length = 99, reason = 'x' }).error == 'bad_length')
check('a permanent ban needs god', run(ADMIN, 'ban', { target = USER, length = #Config.BanLengths, reason = 'x' }).error == 'no_permission')
r = run(GOD, 'ban', { target = USER, length = #Config.BanLengths, reason = 'x' })
check('a god can ban for good', r.ok and db.bans[#db.bans][6] == 2147483647)
local nBans = #db.bans
from(USER2, 'qb-admin:server:ban', { id = USER }, -1, 'x')
check('the old ban event is refused to a normal player', #db.bans == nBans)
from(ADMIN, 'qb-admin:server:ban', { id = USER }, 7200, 'old event')
check('and for staff it is rounded up to a configured length', #db.bans == nBans + 1 and db.bans[#db.bans][6] >= os.time() + 21600 - 5)
rest()

-- ── warnings ──
r = run(MOD, 'warn', { target = USER, reason = 'be nice' })
check('a warning is saved and shown', r.ok and db.warns[1] and db.warns[1].target == 'license:' .. USER and sentTo('chat:addMessage', USER))
check('the details show it', Admin.Details(MOD, USER).warnings == 1)
commands.delwarn.fn(MOD, { tostring(USER), '1' })
check('/delwarn removes it', #db.warns == 0)

-- ── health and position ──
r = run(MOD, 'revive', { target = USER })
check('revive goes through vanta-ambulancejob', r.ok and revived[#revived] == USER)
check('kill needs admin', run(MOD, 'kill', { target = USER }).error == 'no_permission')
clearSent()
check('an admin kills', run(ADMIN, 'kill', { target = USER }).ok and sentTo('hospital:client:KillPlayer', USER))
run(MOD, 'freeze', { target = USER })
run(MOD, 'freeze', { target = USER2 })
check('freezing one player doesn\'t unfreeze another (qb shared one flag for everybody)', ents[1000 + USER].frozen == true and ents[1000 + USER2].frozen == true)
run(MOD, 'freeze', { target = USER })
check('and unfreezing is per player', ents[1000 + USER].frozen == false and ents[1000 + USER2].frozen == true)
ents[1000 + USER].coords = vector3(500, 0, 0)
run(MOD, 'bring', { target = USER })
check('bring moves them to you', ents[1000 + USER].coords.x == ents[1000 + MOD].coords.x)
run(MOD, 'goto', { target = USER2 })
check('go to moves you to them', ents[1000 + MOD].coords.x == ents[1000 + USER2].coords.x)
ents[7000] = { model = joaat('sultan'), plate = 'CAR1', coords = vector3(0, 0, 0), seats = { [-1] = 1000 + USER2 } }
check('sit in their vehicle', run(MOD, 'intovehicle', { target = USER2 }).ok and ents[7000].seats[0] == 1000 + MOD)
ents[7000] = nil
clearSent()
r = run(MOD, 'spectate', { target = USER })
local spec = sentTo('vanta-adminmenu:client:Spectate', MOD)
check('spectate sends who and where', r.ok and spec and spec.args[1] == USER and spec.args[2] ~= nil)
r = run(MOD, 'spectate', { target = USER })
check('asking again stops', r.ok and r.state == false and Admin.Watching(MOD) == nil)
rest()

-- ── giving things ──
check('a mod can\'t give items', run(MOD, 'giveitem', { target = USER, item = 'water_bottle', amount = 1 }).error == 'no_permission')
check('an unknown item is refused', run(ADMIN, 'giveitem', { target = USER, item = 'money_printer', amount = 1 }).error == 'bad_item')
check('too many is refused', run(ADMIN, 'giveitem', { target = USER, item = 'water_bottle', amount = Config.MaxGiveItem + 1 }).error == 'bad_amount')
check('a negative or broken amount is refused', run(ADMIN, 'giveitem', { target = USER, item = 'water_bottle', amount = -5 }).error == 'bad_amount'
    and run(ADMIN, 'giveitem', { target = USER, item = 'water_bottle', amount = 1.5 }).error == 'bad_amount')
r = run(ADMIN, 'giveitem', { target = USER, item = 'WATER_BOTTLE', amount = 3 })
check('an admin gives an item through vanta-inventory', r.ok and given[#given].id == USER and given[#given].item == 'water_bottle' and given[#given].amount == 3)
local nGiven = #given
from(USER, 'qb-admin:giveWeapon', 'weapon_pistol')
check('the old giveWeapon event is refused to a normal player', #given == nGiven)
check('money needs god', run(ADMIN, 'givemoney', { target = USER, kind = 'cash', amount = 10 }).error == 'no_permission')
check('only cash or bank', run(GOD, 'givemoney', { target = USER, kind = 'crypto', amount = 10 }).error == 'bad_money_type')
check('no negative money', run(GOD, 'givemoney', { target = USER, kind = 'cash', amount = -1000 }).error == 'bad_amount')
check('a god gives money', run(GOD, 'givemoney', { target = USER, kind = 'bank', amount = 500 }).ok and players[USER].PlayerData.money.bank == 1500)
check('set job checks the job', run(ADMIN, 'setjob', { target = USER, name = 'mafia', grade = 0 }).error == 'bad_job')
check('and the grade', run(ADMIN, 'setjob', { target = USER, name = 'police', grade = 9 }).error == 'bad_grade')
check('set job', run(ADMIN, 'setjob', { target = USER, name = 'police', grade = 1 }).ok and players[USER].PlayerData.job.name == 'police')
check('set gang', run(ADMIN, 'setgang', { target = USER, name = 'ballas', grade = 0 }).ok and players[USER].PlayerData.gang.name == 'ballas')
rest()

-- ── inventory, stash, clothing ──
check('open a player\'s inventory', run(ADMIN, 'inventory', { target = USER }).ok and opened[#opened].target == USER and opened[#opened].src == ADMIN)
check('a mod can\'t open inventories', run(MOD, 'inventory', { target = USER }).error == 'no_permission')
check('a stash name with odd characters is refused', run(ADMIN, 'stash', { stash = '../../x' }).error == 'bad_stash')
check('open a stash', run(ADMIN, 'stash', { stash = 'policestash_1' }).ok and opened[#opened].stash == 'policestash_1')
clearSent()
check('clothing menu', run(ADMIN, 'clothing', { target = USER }).ok and sentTo('vanta-clothing:client:openMenu', USER))

-- ── ranks ──
check('an admin can\'t give ranks', run(ADMIN, 'permissions', { target = USER, rank = 'admin' }).error == 'no_permission')
check('an unknown rank is refused', run(GOD, 'permissions', { target = USER, rank = 'owner' }).error == 'bad_rank')
check('a god makes someone a mod', run(GOD, 'permissions', { target = USER, rank = 'mod' }).ok and Admin.Level(USER) == 1)
check('and takes it away', run(GOD, 'permissions', { target = USER, rank = 'user' }).ok and Admin.Level(USER) == 0)
from(MOD, 'qb-admin:server:setPermissions', USER, { { rank = 'god' } })
check('the old setPermissions event is refused to a mod', Admin.Level(USER) == 0)
rest()

-- ── server ──
check('weather from the list only', run(ADMIN, 'weather', { weather = 'NUKE' }).error == 'bad_weather')
check('set weather', run(ADMIN, 'weather', { weather = 'RAIN' }).ok and weather == 'RAIN')
check('a bad time is refused', run(ADMIN, 'time', { hour = 25, minute = 0 }).error == 'bad_time')
check('set time', run(ADMIN, 'time', { hour = 22, minute = 30 }).ok and clock[1] == 22 and clock[2] == 30)
check('a mod can\'t change the weather', run(MOD, 'weather', { weather = 'RAIN' }).error == 'no_permission')

-- ── vehicles ──
check('only listed models', run(ADMIN, 'spawnvehicle', { model = 'hydra' }).error == 'bad_model')
check('a mod can\'t spawn vehicles', run(MOD, 'spawnvehicle', { model = 'sultan' }).error == 'no_permission')
r = run(ADMIN, 'spawnvehicle', { model = 'sultan' })
local spawned = nextVeh
check('spawned on the server, with keys for its plate', r.ok and ents[spawned] and keys[#keys].id == ADMIN and keys[#keys].plate == 'ADM' .. spawned)
r = run(ADMIN, 'spawnvehicle', { model = 'sultan' })
check('spawning again replaces the vehicle you drive', r.ok and ents[spawned] == nil and ents[nextVeh] ~= nil)
ents[nextVeh].owner = USER
clearSent()
check('fix goes to the client that owns the vehicle', run(ADMIN, 'fixvehicle').ok and sentTo('vanta-adminmenu:client:FixVehicle', USER).args[1] == nextVeh)
r = run(GOD, 'ownvehicle', { props = { color1 = 5 } })
check('only the god can save a vehicle as owned', run(ADMIN, 'ownvehicle', {}).error == 'no_permission')
check('saving needs you to be in a vehicle', r.error == 'no_vehicle')
ents[1000 + GOD].coords = ents[nextVeh].coords
ents[nextVeh].seats[0] = 1000 + GOD
from(GOD, 'qb-admin:server:SaveCar', { color1 = 1 }, { model = 'adder', hash = 1 }, 0, 'FAKEPLT')
local row = db.vehicles[#db.vehicles]
check('the saved vehicle\'s model and plate come from the server, not the client', row and row[3] == 'sultan' and row[6] == 'ADM' .. nextVeh and row[2] == 'CID' .. GOD)
check('it goes to the configured garage, out', row[7] == Config.OwnedGarage and row[8] == 0)
check('a plate already owned is refused', run(GOD, 'ownvehicle', {}).error == 'already_owned')
ents[nextVeh].plate = 'NEW1'
check('saving it for another player', run(GOD, 'ownvehicle', { target = USER }).ok and db.vehicles[#db.vehicles][2] == 'CID' .. USER and keys[#keys].id == USER)
ents[nextVeh].seats[0] = nil
check('delete the vehicle', run(ADMIN, 'deletevehicle').ok and ents[nextVeh] == nil)
rest()

-- ── commands ──
clearSent()
commands.report.fn(USER, { 'help', 'me' })
local toStaff, toPlayers = 0, 0
for _, s in ipairs(sent) do
    if s.name == 'chat:addMessage' then
        if s.target == -1 or s.target == USER2 then toPlayers = toPlayers + 1 elseif Admin.Level(s.target) > 0 then toStaff = toStaff + 1 end
    end
end
check('reports go to staff only (qb sent every report to every player)', toStaff == 4 and toPlayers == 0)
commands.reporttoggle.fn(MOD, {})
clearSent()
now = now + 40000
commands.report.fn(USER, { 'again' })
check('staff can turn reports off', sentTo('chat:addMessage', MOD) == nil and sentTo('chat:addMessage', ADMIN) ~= nil)
check('/reporttoggle is refused to a normal player', (function() commands.reporttoggle.fn(USER2, {}) return AdminMenu.ReportsOff[USER2] == nil end)())
clearSent()
commands.givenuifocus.fn(MOD, { tostring(USER) })
check('/givenuifocus can only take the focus away', sentTo('vanta-adminmenu:client:ReleaseFocus', USER) ~= nil and sentTo('qb-admin:client:GiveNuiFocus') == nil)
clearSent()
commands.givenuifocus.fn(MOD, { tostring(ADMIN) })
check('and not on higher staff', sentTo('vanta-adminmenu:client:ReleaseFocus', ADMIN) == nil)
kicked = {}
commands.kickall.fn(ADMIN, {})
check('/kickall needs god', #kicked == 0)
commands.kickall.fn(GOD, { 'restart' })
local kickedStaff = false
for _, k in ipairs(kicked) do if k.id == GOD then kickedStaff = true end end
check('/kickall kicks everyone below you, not yourself', #kicked == 5 and not kickedStaff)
kicked = {}
commands.kickall.fn(0, {})
check('the console kicks everyone', #kicked == 6)
clearSent()
commands.announce.fn(MOD, { 'hi' })
check('/announce needs admin', sentTo('chat:addMessage', -1) == nil)
commands.announce.fn(ADMIN, { 'hi' })
check('/announce', sentTo('chat:addMessage', -1) ~= nil)
clearSent()
commands.vector3.fn(MOD, {})
check('dev tools need admin', sentTo('vanta-adminmenu:client:Dev') == nil)
commands.vector3.fn(ADMIN, {})
check('/vector3 for an admin', sentTo('vanta-adminmenu:client:Dev', ADMIN).args[1] == 'coords3')
clearSent()
commands.admin.fn(USER, {})
check('a normal player can\'t open the panel', sentTo('vanta-adminmenu:client:Open') == nil)
commands.admin.fn(MOD, {})
check('a mod opens the panel', sentTo('vanta-adminmenu:client:Open', MOD) ~= nil)
check('commands are registered with their rank', commands.ban == nil and commands.admin.perm == 'mod' and commands.kickall.perm == 'god' and commands.report.perm == 'user')
ents[1000 + ADMIN].weapon = joaat('weapon_pistol')
commands.setammo.fn(ADMIN, { '50' })
check('/setammo', ents[1000 + ADMIN].ammo == 50)
commands.setammo.fn(ADMIN, { '100000' })
check('/setammo has a limit', ents[1000 + ADMIN].ammo == 50)
rest()

-- ── old qb-adminmenu events go through the same checks ──
clearSent()
from(USER, 'qb-admin:server:kill', { id = USER2 })
from(USER, 'qb-admin:server:bring', { id = USER2 })
check('old events from a normal player do nothing', sentTo('hospital:client:KillPlayer') == nil)
from(MOD, 'qb-admin:server:kick', { id = ADMIN }, 'x')
check('old kick event protects higher staff', #kicked == 6)
from(ADMIN, 'qb-admin:server:revive', { id = USER })
check('old revive event works for staff', revived[#revived] == USER)
check('qb-admin:isAdmin answers by rank', cb('qb-admin:isAdmin', MOD) == true and cb('qb-admin:isAdmin', USER) == false)

-- ── rate limit and exploit ban ──
rest()
local refusedFast = false
for _ = 1, Config.RateLimit + 1 do
    local res = run(MOD, 'heal', { target = USER })
    if res.error == 'too_fast' then refusedFast = true end
end
check('too many requests in a short time are refused', refusedFast)
Config.BanOnExploit = true
run(USER, 'givemoney', { target = USER, kind = 'cash', amount = 1 })
check('with BanOnExploit, a player using admin actions is banned', exploitBans[1] == USER)
Config.BanOnExploit = false

-- ── every text key exists ──
for _, file in ipairs({ 'server/main.lua', 'server/commands.lua', 'client/main.lua', 'client/tools.lua' }) do
    local src = source(file)
    for key in src:gmatch("Lang:t%('([%w_%.]+)'") do
        if key:sub(-1) ~= '.' then check('English has ' .. key, Lang:t(key) ~= key) end
    end
    for key in src:gmatch("error = '([%w_]*%w)'") do check('English has error.' .. key, Lang:t('error.' .. key) ~= 'error.' .. key) end
end
for _, kind in ipairs({ 'noclip', 'invisible', 'godmode', 'names', 'blips' }) do
    check('English has the ' .. kind .. ' on/off texts', Lang:t('success.' .. kind .. '_on') ~= 'success.' .. kind .. '_on' and Lang:t('error.' .. kind .. '_off') ~= 'error.' .. kind .. '_off')
end
for _, kind in ipairs({ 'job', 'gang' }) do check('English has error.bad_' .. kind, Lang:t('error.bad_' .. kind) ~= 'error.bad_' .. kind) end
for name in pairs(commands) do
    if name ~= 'report' then check('/' .. name .. ' has a rank in Config.Actions', Config.Actions[commands[name].perm] == nil and (commands[name].perm == 'mod' or commands[name].perm == 'admin' or commands[name].perm == 'god')) end
end

-- ── client files and the page load ──
local function stubEnv()
    local env = setmetatable({}, { __index = function(t, k)
        if _G[k] ~= nil and k ~= 'Admin' and k ~= 'Tools' then return _G[k] end
        return function() return 0 end
    end })
    env.Config, env.Lang, env.json = Config, Lang, json
    env.exports = setmetatable({}, { __index = function() return setmetatable({}, { __index = function() return function() return {} end end }) end })
    env.RegisterNetEvent = function() end
    env.RegisterNUICallback = function() end
    env.AddEventHandler = function() end
    env.CreateThread = function() end
    return env
end
local env = stubEnv()
for _, file in ipairs({ 'client/main.lua', 'client/noclip.lua', 'client/tools.lua' }) do
    local chunk, err = load(source(file), '@' .. file, 't', env)
    check(file .. ' compiles', chunk ~= nil, err)
    if chunk then
        local ok, runErr = pcall(chunk)
        check(file .. ' loads', ok, runErr)
    end
end
check('client SetNoClip and Tools are defined', type(env.SetNoClip) == 'function' and type(env.Tools) == 'table' and type(env.Tools.Dev) == 'function')

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
