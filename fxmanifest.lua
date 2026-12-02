fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-adminmenu'
author 'Vanta Core (based on qb-adminmenu by Kakarot)'
description 'Admin panel for Vanta Core: players, server, vehicles and developer tools, every action checked by the server against the staff rank'
version '2.0.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-adminmenu'

-- Resources and old clients that use qb-adminmenu's names keep working (through the same checks).
provide 'qb-adminmenu'

shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'locales/*.lua',
    'config.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
    'server/commands.lua',
}

client_scripts {
    'client/main.lua',
    'client/noclip.lua',
    'client/tools.lua',
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/vanta.css',
    'html/admin.css',
    'html/app.js',
}

dependencies {
    'vanta-core',
    'oxmysql',
}
