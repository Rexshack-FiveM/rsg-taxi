fx_version 'cerulean'
game 'gta5'
name 'rsg-taxi'
author 'RexShack'
version '1.7.1'
repository 'https://github.com/Rexshack-FiveM/rsg-taxi'
description 'RSG taxi for FiveM for GTA V Enhanced: book a taxi from the phone (a player driver or the AI) and work as a taxi driver'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua', 'shared/driver.lua', 'shared/locations.lua' }
client_scripts { 'client/main.lua', 'client/driver.lua' }
server_scripts { '@rsg-core/shared/economy.lua', '@rsg-core/shared/employment.lua', 'server/main.lua', 'server/driver.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core', 'rsg-inventory' }
