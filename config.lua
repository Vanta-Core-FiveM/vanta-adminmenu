Config = {}

-- Staff ranks come from vanta-core: Core.Config.Server.Permissions, highest first ({ 'god', 'admin', 'mod' }),
-- given in server.cfg with `add_principal identifier.license:xxx vanta.admin` (and so on).
-- Every action below needs at least this rank. The server checks it on every request.
Config.Actions = {
    open         = 'mod',   -- open the panel and see the player list
    details      = 'mod',   -- a player's money, job, gang and warnings

    -- players
    kick         = 'mod',
    warn         = 'mod',
    ban          = 'admin',
    permaban     = 'god',   -- a ban with no end
    revive       = 'mod',
    heal         = 'mod',
    kill         = 'admin',
    freeze       = 'mod',
    spectate     = 'mod',
    bring        = 'mod',
    ['goto']     = 'mod',
    intovehicle  = 'mod',   -- sit in the player's vehicle
    giveitem     = 'admin',
    givemoney    = 'god',
    setjob       = 'admin',
    setgang      = 'admin',
    inventory    = 'admin', -- open a player's inventory
    clothing     = 'admin', -- open the clothing menu for a player
    permissions  = 'god',   -- give or take a staff rank
    setmodel     = 'admin', -- /setmodel
    givenuifocus = 'mod',   -- /givenuifocus: frees a player stuck with the mouse on screen

    -- yourself
    noclip       = 'mod',
    invisible    = 'admin',
    godmode      = 'admin',
    names        = 'mod',   -- names over heads
    blips        = 'mod',   -- every player on the map (their coords are only sent while this is on)
    setspeed     = 'admin', -- /setspeed
    setammo      = 'admin', -- /setammo

    -- server
    weather      = 'admin',
    time         = 'admin',
    stash        = 'admin', -- open any stash by its name
    announce     = 'admin',
    kickall      = 'god',
    staffchat    = 'mod',
    reports      = 'mod',   -- receive /report messages and answer them

    -- vehicles
    spawnvehicle = 'admin',
    deletevehicle = 'mod',
    fixvehicle   = 'admin',
    maxmods      = 'admin',
    ownvehicle   = 'god',   -- save a vehicle to player_vehicles (vanta-garages)

    -- developer tools (coords, heading, entity info)
    devtools     = 'admin',
}

-- Staff can't act on staff of a higher rank. With this on, they can't act on staff of the same rank either
-- (a mod can't kick another mod). Actions listed in Config.HarmlessOnStaff are always allowed.
Config.ProtectEqualRank = true
Config.HarmlessOnStaff = { revive = true, heal = true, ['goto'] = true, details = true }

-- A player who sends an admin request without the rank is logged. With this on they are also banned
-- (vanta-core's ExploitBan). Off by default: a player who was just demoted can still have the panel open.
Config.BanOnExploit = false

-- At most this many admin requests per player in RateWindow ms (stops a stolen panel being used to spam).
Config.RateLimit = 25
Config.RateWindow = 10000

-- Bans: the panel offers these lengths (seconds; 0 = permanent, which needs Config.Actions.permaban).
Config.BanLengths = {
    { label = '1 hour', seconds = 3600 },
    { label = '6 hours', seconds = 21600 },
    { label = '1 day', seconds = 86400 },
    { label = '3 days', seconds = 259200 },
    { label = '1 week', seconds = 604800 },
    { label = '2 weeks', seconds = 1209600 },
    { label = '1 month', seconds = 2678400 },
    { label = 'Permanent', seconds = 0 },
}
Config.MaxReasonLength = 200

-- Giving things
Config.MaxGiveItem = 250         -- most of one item at once
Config.MaxGiveMoney = 1000000    -- most money at once
Config.MoneyTypes = { 'cash', 'bank' }

-- Weather the panel can set (vanta-weathersync)
Config.Weathers = { 'EXTRASUNNY', 'CLEAR', 'NEUTRAL', 'SMOG', 'FOGGY', 'OVERCAST', 'CLOUDS', 'CLEARING', 'RAIN', 'THUNDER', 'SNOW', 'BLIZZARD', 'SNOWLIGHT', 'XMAS', 'HALLOWEEN' }

-- Vehicles
Config.AnyVehicleModel = false   -- false: only models in vanta-core's shared vehicles can be spawned
Config.ReplaceVehicle = true     -- spawning while driving deletes the vehicle you were in
Config.VehicleRange = 6.0        -- delete / fix the closest vehicle within this range when you're on foot
Config.OwnedGarage = 'pillboxgarage' -- garage written for vehicles saved as owned (vanta-garages)

-- Names and blips refresh this often (ms)
Config.OverlayInterval = 1000

-- Panel key (empty: no default key; players can bind it in Settings > Key Bindings > FiveM)
Config.OpenKey = ''
