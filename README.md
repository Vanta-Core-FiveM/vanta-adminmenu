# vanta-adminmenu

Admin panel for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core). Forked from qb-adminmenu.

`/admin` opens a Vanta UI panel (no MenuV):

- **Players:** a searchable list. Pick a player to see their money, job, gang and warnings, and to: go to, bring,
  sit in their vehicle, spectate, revive, heal, freeze, kill, open their inventory or the clothing menu, give items
  or money, set their job or gang, warn, kick, ban (with a length and a reason) and set their staff rank.
- **Yourself:** noclip, invisible, god mode, names over heads and player blips.
- **Server:** weather and time (vanta-weathersync), announcements, open any stash by name.
- **Vehicles:** spawn any vehicle from vanta-core's list (with keys), fix, max upgrades, delete, and save the
  vehicle you're in as owned (vanta-garages' `player_vehicles`) for you or another player.
- **Developer:** copy vector3 / vector4 / heading, copy the info of the entity you look at, and show your
  coordinates or entity info on screen.

Every button only shows if your rank may use it, and the server checks it again on every click.

Commands: `/admin`, `/noclip`, `/names`, `/blips`, `/maxmods`, `/admincar`, `/coords`, `/vector2`, `/vector3`,
`/vector4`, `/heading`, `/setspeed`, `/setammo`, `/setmodel`, `/givenuifocus`, `/warn`, `/checkwarns`, `/delwarn`,
`/announce`, `/kickall`, `/report`, `/reportr`, `/reporttoggle`, `/staffchat`. (`/car`, `/dv`, `/tp`,
`/givemoney`, `/setjob`... are vanta-core's own commands.)

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core) and [oxmysql](https://github.com/overextended/oxmysql)
- Optional, used when started: vanta-inventory (items, inventories, stashes), vanta-ambulancejob (revive, heal),
  vanta-weathersync (weather, time), vanta-vehiclekeys (keys for spawned vehicles), vanta-clothing,
  vanta-garages (the `player_vehicles` table)

## Installation

Put this folder in your `resources` directory and add, after `vanta-core`:

```cfg
ensure vanta-adminmenu
```

It also answers to the `qb-adminmenu` name. The `player_warns` table is created on start.

Staff ranks are vanta-core's (`Core.Config.Server.Permissions`, highest first: god > admin > mod), given in
server.cfg:

```cfg
add_principal identifier.license:xxxxxxxx vanta.admin
```

The minimum rank for every action is in `Config.Actions` (`config.lua`), along with ban lengths, limits on
giving items and money, the weather list and the rate limit.

### For other resources

The old qb-adminmenu server events (`qb-admin:server:kick`, `:ban`, `:revive`, `:freeze`, ...) and callbacks
(`qb-admin:isAdmin`, `test:getplayers`) still work, but go through the same checks as the panel.

## Security

The client only asks. For every request the server:

- checks the caller's rank against the action's minimum rank in `Config.Actions`;
- refuses actions on staff of a higher rank (and, with `Config.ProtectEqualRank`, of the same rank): a mod can't
  kick, ban, freeze or spectate an admin. Reviving, healing and going to someone are always allowed;
- validates every value: items must exist in vanta-core's shared items and amounts are limited, money is cash or
  bank up to `Config.MaxGiveMoney`, jobs, gangs and grades must exist, ban lengths come from the config (a
  permanent ban needs `permaban`), weather from the list, hours 0-23, stash names only letters, digits and `_-.:`;
- reads the vehicle, its model and its plate itself when spawning, deleting, fixing or saving a vehicle;
- rate limits each staff member (`Config.RateLimit` requests per `Config.RateWindow`);
- logs every action through vanta-core's log event (`Core.Config.Integrations.LogEvent`, category `adminmenu`),
  and every refusal (category `anticheat`).

Noclip, invisible, god mode, names and blips run on the client, but only turn on when the server answers. Other
players' positions are only sent to staff who have names or blips switched on, and are re-checked every second.

### Changes from qb-adminmenu

Security problems in qb-adminmenu, and what changed:

- **Anyone could get every player's position:** `qb-admin:server:GetPlayersForBlips` sent every player's name and
  coordinates to any client that asked, and the `test:getplayers` callback returned names, citizen IDs and
  coordinates with no check. Both now need staff rank, and coordinates are only sent while blips are on.
- **Staff could act on staff above them:** a mod (or any admin) could kick, ban, freeze or spectate a god.
  Higher ranks are now protected.
- **One permission level for everything:** every action needed `admin` (or any player with the `command` ace);
  now each action has its own minimum rank, and the `command` ace alone no longer counts.
- **The vehicle saved as owned came from the client:** `qb-admin:server:SaveCar` stored the model, hash and plate the
  client sent, so an admin client could write any plate and model into `player_vehicles`. The server now reads them
  from the vehicle the staff member is in.
- **Reports went to every player:** `/report` sent each report to every client, which forwarded it back to the
  server to decide whether to show it. Reports now go from the server to staff only.
- **Weather, time and vehicle spawning went through other resources' events from the client**
  (`qb-weathersync:server:*`, `QBCore:CallCommand 'car'`) with whatever values the client sent; they now call
  the exports on the server with checked values, and vehicles are spawned on the server with keys.
- **Bans took any length from the client** (negative numbers too) and had no reason check; lengths now come from
  the config and a reason is required. The reason was also put unescaped into a chat HTML template shown to
  everyone; that announcement is gone.
- **`/givenuifocus` could force a player's mouse focus on** (locking their screen). It can now only take it away,
  and not from higher staff.
- **`qb-admin:giveWeapon` gave any item name** with no list check; items now must exist and amounts are limited.
- No rate limit: a stolen panel could spam actions. There's one now.

Other fixes:

- Freezing used one flag shared by everybody, so freezing a second player unfroze nobody and froze nobody. It is
  per player now.
- `/reportr` never worked (`IsPlayerAceAllowed(...) ~= 1` is always true), `/checkwarns` sent malformed chat
  messages and looked up the warning's sender by license with the wrong function, `/kick` errored with no reason,
  noclip's vehicle camera never applied (it compared a boolean with 1) and stopping noclip left the police ignoring
  you. All fixed.
- The ban insert now uses vanta-core's `bans` table and format, so vanta-core's join check enforces it.
- Replaced: MenuV (and its dependency) with the Vanta UI panel; the 54,000-line entity hash list with the
  `GetEntityArchetypeName` native. The drug dealer list was dropped (vanta-drugs has `/dealergoto` and
  `/deletedealer`). Translations other than English were dropped because the texts were rewritten.

## Testing

```sh
lua tools/test_server.lua
node --check html/app.js
```

Runs the server code against fake natives (237 checks: the old position leak, per-action ranks, staff
protection, bans and their lengths, warnings, every player action, giving items and money, jobs and gangs,
inventories and stashes, ranks, weather and time, vehicles and saving them as owned, reports, commands, the old
qb events, the rate limit, every text key, and that the client files load).

Open `html/index.html` in a browser to see the panel with sample data (`?player`, `?vehicles`, `?server`, `?self`,
`?dev` open those pages).

## Credits

Based on qb-adminmenu by Kakarot and the QBCore Framework team; their history is kept in this repository's git log.

## License

GPL-3.0, like qb-adminmenu (see LICENSE).
