-- Chat commands. Each one goes through the same checks as the panel (AdminMenu.Can / AdminMenu.Run), so the
-- rank in Config.Actions applies whether a staff member types the command or clicks the button.

local Admin = AdminMenu
local reportsOff = {} -- [src] = true: this staff member turned reports off
local lastReport = {} -- [src] = ms

local function notify(src, key, kind, subs)
    if src == 0 then return print('[vanta-adminmenu] ' .. Lang:t(key, subs)) end
    Core.Functions.Notify(src, Lang:t(key, subs), kind or 'primary')
end

local function answer(src, result)
    if result and result.error then notify(src, 'error.' .. result.error, 'error') end
end

local function chat(target, title, msg)
    TriggerClientEvent('chat:addMessage', target, { color = { 255, 0, 0 }, multiline = true, args = { title, msg } })
end

local function add(name, action, help, args, argsRequired, fn)
    Core.Commands.Add(name, help, args or {}, argsRequired or false, fn, Config.Actions[action] or action)
end

local function rest(args, from)
    return table.concat(args, ' ', from or 1)
end

-- ── Panel and toggles ──────────────────────────────────────────────────────

add('admin', 'open', Lang:t('commands.open_admin'), nil, false, function(source)
    if source == 0 then return end
    Admin.Open(source)
end)

for _, kind in ipairs({ 'noclip', 'names', 'blips' }) do
    add(kind, kind, Lang:t('commands.' .. kind), nil, false, function(source)
        if source == 0 then return end
        answer(source, Admin.Run(source, kind, {}))
    end)
end

add('maxmods', 'maxmods', Lang:t('commands.maxmods'), nil, false, function(source)
    if source == 0 then return end
    answer(source, Admin.Run(source, 'maxmods', {}))
end)

-- /admincar: the client sends the vehicle's look, the server reads the model and plate itself.
add('admincar', 'ownvehicle', Lang:t('commands.admincar'), nil, false, function(source)
    if source == 0 then return end
    local ok, err = Admin.Can(source, 'ownvehicle')
    if not ok then return answer(source, { error = err }) end
    TriggerClientEvent('vanta-adminmenu:client:SaveCar', source)
end)

-- ── Developer tools ────────────────────────────────────────────────────────

local dev = { coords = 'coords', vector2 = 'coords2', vector3 = 'coords3', vector4 = 'coords4', heading = 'heading' }
for name, what in pairs(dev) do
    add(name, 'devtools', Lang:t('commands.' .. name), nil, false, function(source)
        if source == 0 then return end
        local ok, err = Admin.Can(source, 'devtools')
        if not ok then return answer(source, { error = err }) end
        TriggerClientEvent('vanta-adminmenu:client:Dev', source, what)
    end)
end

add('setspeed', 'setspeed', Lang:t('commands.setspeed'), { { name = 'speed', help = 'fast / normal' } }, false, function(source, args)
    if source == 0 then return end
    local ok, err = Admin.Can(source, 'setspeed')
    if not ok then return answer(source, { error = err }) end
    TriggerClientEvent('vanta-adminmenu:client:SetSpeed', source, args[1] == 'fast')
end)

add('setammo', 'setammo', Lang:t('commands.setammo'), { { name = 'amount', help = '0 - 999' } }, true, function(source, args)
    if source == 0 then return end
    local ok, err = Admin.Can(source, 'setammo')
    if not ok then return answer(source, { error = err }) end
    local amount = tonumber(args[1])
    if not amount or amount < 0 or amount > 999 then return notify(source, 'error.bad_amount', 'error') end
    local ped = GetPlayerPed(source)
    local weapon = GetSelectedPedWeapon(ped)
    if not weapon or weapon == 0 or weapon == `WEAPON_UNARMED` then return notify(source, 'error.no_weapon', 'error') end
    SetPedAmmo(ped, weapon, math.floor(amount))
    Admin.Log(source, 'setammo', nil, tostring(math.floor(amount)))
end)

-- ── Players ────────────────────────────────────────────────────────────────

add('setmodel', 'setmodel', Lang:t('commands.setmodel'), { { name = 'model', help = 'Ped model' }, { name = 'id', help = 'Player id (empty for yourself)' } }, false, function(source, args)
    local target = tonumber(args[2]) or source
    if target == 0 then return end
    answer(source, Admin.Run(source, 'setmodel', { target = target, model = args[1] }))
end)

-- Only ever takes the mouse focus away (qb's version could also force a player's focus on).
add('givenuifocus', 'givenuifocus', Lang:t('commands.givenuifocus'), { { name = 'id', help = 'Player id' } }, true, function(source, args)
    local target = tonumber(args[1])
    local ok, err = Admin.Can(source, 'givenuifocus', target)
    if not ok then return answer(source, { error = err }) end
    TriggerClientEvent('vanta-adminmenu:client:ReleaseFocus', target)
    Admin.Log(source, 'givenuifocus', target)
end)

add('warn', 'warn', Lang:t('commands.warn'), { { name = 'id', help = 'Player id' }, { name = 'reason', help = 'Reason' } }, true, function(source, args)
    local result = Admin.Run(source, 'warn', { target = tonumber(args[1]), reason = rest(args, 2) })
    if result.ok then notify(source, 'success.warned', 'success') else answer(source, result) end
end)

add('checkwarns', 'details', Lang:t('commands.checkwarns'), { { name = 'id', help = 'Player id' } }, true, function(source, args)
    local target = tonumber(args[1])
    local ok, err = Admin.Can(source, 'details', target)
    if not ok then return answer(source, { error = err }) end
    local Target = Core.Functions.GetPlayer(target)
    if not Target then return notify(source, 'error.not_online', 'error') end
    local rows = MySQL.query.await('SELECT reason FROM player_warns WHERE targetIdentifier = ? ORDER BY id', { Target.PlayerData.license }) or {}
    if source == 0 then return print(('[vanta-adminmenu] %s has %d warnings'):format(GetPlayerName(target), #rows)) end
    chat(source, 'SYSTEM', Lang:t('info.warn_count', { name = GetPlayerName(target), count = #rows }))
    for i, row in ipairs(rows) do chat(source, '#' .. i, row.reason) end
end)

add('delwarn', 'warn', Lang:t('commands.delwarn'), { { name = 'id', help = 'Player id' }, { name = 'number', help = 'Warning number (from /checkwarns)' } }, true, function(source, args)
    local target = tonumber(args[1])
    local ok, err = Admin.Can(source, 'warn', target)
    if not ok then return answer(source, { error = err }) end
    local Target = Core.Functions.GetPlayer(target)
    local n = tonumber(args[2])
    if not Target or not n then return notify(source, 'error.not_online', 'error') end
    local rows = MySQL.query.await('SELECT id, reason FROM player_warns WHERE targetIdentifier = ? ORDER BY id', { Target.PlayerData.license }) or {}
    local row = rows[n]
    if not row then return notify(source, 'error.no_warning', 'error') end
    MySQL.query('DELETE FROM player_warns WHERE id = ?', { row.id })
    notify(source, 'success.warning_deleted', 'success')
    Admin.Log(source, 'delwarn', target, row.reason)
end)

-- ── Server ─────────────────────────────────────────────────────────────────

add('announce', 'announce', Lang:t('commands.announce'), { { name = 'message', help = 'Message' } }, true, function(source, args)
    answer(source, Admin.Run(source, 'announce', { message = rest(args) }))
end)

-- Kicks everyone below your rank (the console kicks everyone).
add('kickall', 'kickall', Lang:t('commands.kickall'), { { name = 'reason', help = 'Reason' } }, false, function(source, args)
    local ok, err = Admin.Can(source, 'kickall')
    if not ok then return answer(source, { error = err }) end
    local reason = rest(args)
    if reason == '' then
        if source ~= 0 then return notify(source, 'error.need_reason', 'error') end
        reason = Lang:t('info.server_restart')
    end
    local mine = Admin.Level(source)
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if id ~= source and Admin.Level(id) < mine then Core.Functions.Kick(id, reason, nil, nil) end
    end
    Admin.Log(source, 'kickall', nil, reason)
end)

-- ── Reports and staff chat ─────────────────────────────────────────────────
-- Reports go to staff only (qb-adminmenu sent every report to every player's client and let the client decide).

local function staff(action)
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if Admin.Level(id) >= Admin.RankLevel(Config.Actions[action]) then list[#list + 1] = id end
    end
    return list
end

Core.Commands.Add('report', Lang:t('commands.report'), { { name = 'message', help = 'Message' } }, true, function(source, args)
    if source == 0 then return end
    local msg = rest(args):sub(1, 500)
    if msg == '' then return end
    local t = GetGameTimer()
    if lastReport[source] and t - lastReport[source] < 30000 then return notify(source, 'error.too_fast', 'error') end
    lastReport[source] = t
    for _, id in ipairs(staff('reports')) do
        if not reportsOff[id] then chat(id, Lang:t('info.report_from', { name = GetPlayerName(source), id = source }), msg) end
    end
    notify(source, 'success.report_sent', 'success')
    local Player = Core.Functions.GetPlayer(source)
    TriggerEvent(Core.Config.Integrations.LogEvent, 'report', 'Report', 'green',
        ('**%s** (CitizenID: %s | ID: %s) **Report:** %s'):format(GetPlayerName(source), Player and Player.PlayerData.citizenid or '-', source, msg), false)
end, 'user')

add('reportr', 'reports', Lang:t('commands.reportr'), { { name = 'id', help = 'Player id' }, { name = 'message', help = 'Answer' } }, true, function(source, args)
    local target = tonumber(args[1])
    local ok, err = Admin.Can(source, 'reports', target)
    if not ok then return answer(source, { error = err }) end
    local msg = rest(args, 2)
    if msg == '' then return end
    chat(target, Lang:t('info.admin_response'), msg)
    if source ~= 0 then chat(source, Lang:t('info.report_response', { id = target }), msg) end
    Admin.Log(source, 'reportr', target, msg)
end)

add('reporttoggle', 'reports', Lang:t('commands.reporttoggle'), nil, false, function(source)
    if source == 0 then return end
    local ok, err = Admin.Can(source, 'reports')
    if not ok then return answer(source, { error = err }) end
    reportsOff[source] = not reportsOff[source] or nil
    notify(source, reportsOff[source] and 'error.reports_off' or 'success.reports_on', reportsOff[source] and 'error' or 'success')
end)

add('staffchat', 'staffchat', Lang:t('commands.staffchat'), { { name = 'message', help = 'Message' } }, true, function(source, args)
    local ok, err = Admin.Can(source, 'staffchat')
    if not ok then return answer(source, { error = err }) end
    local msg = rest(args)
    if msg == '' then return end
    local from = source == 0 and 'Console' or GetPlayerName(source)
    for _, id in ipairs(staff('staffchat')) do chat(id, Lang:t('info.staffchat', { name = from }), msg) end
    Admin.Log(source, 'staffchat', nil, msg)
end)

AddEventHandler('playerDropped', function()
    reportsOff[source], lastReport[source] = nil, nil
end)

AdminMenu.ReportsOff = reportsOff
