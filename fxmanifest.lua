fx_version 'cerulean'
game 'gta5'
name 'rsg-taxi'
author 'RexShack'
version '1.1.0'
repository 'https://github.com/Rexshack-FiveM/rsg-taxi'
description 'RSG taxi for FiveM for GTA V Enhanced: book an AI taxi from the phone and ride to a destination chosen on the map'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua' }
client_script 'client/main.lua'
server_scripts { '@rsg-core/shared/economy.lua', 'server/main.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core', 'rsg-inventory' }
