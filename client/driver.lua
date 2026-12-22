-- The taxi driver job: the depot, the customers, the route and the meter. The server decides everything.
local Cfg = Config.Driver
if not Cfg.Enabled then return end

local player = GetResourceState('rsg-core') == 'started' and exports['rsg-core']:GetPlayerData() or nil
local state          -- the shift as the server sees it, or nil
local run = 0        -- goes up whenever the running fare changes; old threads see it and stop
local customer, routeBlip, zone
local meterOn = false

AddEventHandler('rsg-core:client:dataChanged', function(data) player = data end)

local function notify(key, kind) exports['rsg-core']:Notify({ description = L(key), type = kind, icon = 'car' }) end

local function help(key)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandDisplayHelp(0, false, true, -1)
end

local function hired() return player ~= nil and type(player.jobs) == 'table' and player.jobs[Cfg.Job] ~= nil end
local function working() return player ~= nil and player.job ~= nil and player.job.name == Cfg.Job end

local function call(name)
    local res = Callback.await(name)
    if not res or not res.ok then notify(res and res.err or 'err_generic', 'error') return false end
    return true
end

---------------------------------------------------------------- meter
local function meter()
    local show = state ~= nil and not IsPauseMenuActive()
    if not show then
        if meterOn then SendNUIMessage({ action = 'meterHide' }) meterOn = false end
        return
    end
    meterOn = true
    SendNUIMessage({ action = 'meter', position = Cfg.MeterPosition, stage = state.stage, fare = state.fare, tip = state.tip,
        tipStart = state.tipStart, done = state.done, total = state.total,
        text = { title = L('meter_title'), fare = L('meter_fare'), tip = L('meter_tip'), done = L('meter_done'), total = L('meter_total'), status = L('stage_' .. state.stage) } })
end

---------------------------------------------------------------- helpers
local function cab()
    if state and NetworkDoesNetworkIdExist(state.cab) then
        local veh = NetworkGetEntityFromNetworkId(state.cab)
        if veh ~= 0 and DoesEntityExist(veh) then return veh end
    end
end

local function atWheel(veh) return veh ~= nil and GetPedInVehicleSeat(veh, -1) == PlayerPedId() end

local function setRoute(pos, key)
    if routeBlip and DoesBlipExist(routeBlip) then RemoveBlip(routeBlip) end
    routeBlip = nil
    if not pos then return end
    routeBlip = AddBlipForCoord(pos.x, pos.y, pos.z)
    SetBlipSprite(routeBlip, 1)
    SetBlipColour(routeBlip, 5)
    SetBlipRoute(routeBlip, true)
    SetBlipRouteColour(routeBlip, 5)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandSetBlipName(routeBlip)
end

-- The customer gets out if needed, walks away and is handed back to the game.
local function dismiss()
    local ped = customer
    customer = nil
    if not ped or not DoesEntityExist(ped) then return end
    CreateThread(function()
        local veh = GetVehiclePedIsIn(ped, false)
        if veh ~= 0 then
            TaskLeaveVehicle(ped, veh, 0)
            local limit = GetGameTimer() + 5000
            while DoesEntityExist(ped) and IsPedInAnyVehicle(ped, false) and GetGameTimer() < limit do Wait(100) end
        end
        if not DoesEntityExist(ped) then return end
        SetBlockingOfNonTemporaryEvents(ped, false)
        TaskWanderStandard(ped, 10.0, 10)
        SetEntityAsNoLongerNeeded(ped)
    end)
end

local function spawnCustomer(p)
    local model = joaat(Cfg.Customers[math.random(#Cfg.Customers)])
    if not IsModelInCdimage(model) then return end
    RequestModel(model)
    local limit = GetGameTimer() + 5000
    while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
    if not HasModelLoaded(model) then return end
    local ped = CreatePed(4, model, p.x, p.y, p.z, p.w, true, true)
    SetModelAsNoLongerNeeded(model)
    if not ped or ped == 0 then return end
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanBeDraggedOut(ped, false)
    TaskStartScenarioInPlace(ped, Cfg.Scenarios[math.random(#Cfg.Scenarios)], 0, true)
    return ped
end

local function freeSeat(veh, ped)
    -- The rear door on the customer's side first.
    local side = GetOffsetFromEntityGivenWorldCoords(veh, GetEntityCoords(ped)).x > 0.0
    for _, seat in ipairs(side and { 2, 1, 0 } or { 1, 2, 0 }) do
        if IsVehicleSeatFree(veh, seat) then return seat end
    end
end

---------------------------------------------------------------- picking up
-- Returns true once the customer sits in the cab.
local function board(id, veh, ped)
    local seat = freeSeat(veh, ped)
    if not seat then return false end
    ClearPedTasks(ped)
    TaskEnterVehicle(ped, veh, 20000, seat, 2.0, 1, 0)
    local limit = GetGameTimer() + 15000
    while run == id and DoesEntityExist(ped) and DoesEntityExist(veh) and not IsEntityDead(ped) do
        Wait(100)
        if IsPedInVehicle(ped, veh, false) then return true end
        local gap = #(GetEntityCoords(ped) - GetEntityCoords(veh))
        if gap > Cfg.PickupRadius + 15.0 then ClearPedTasks(ped) return false end -- the driver drove off
        if GetGameTimer() > limit then
            -- Stuck behind something: put them in, but only when the cab stands still.
            if GetEntitySpeed(veh) < 1.0 and IsVehicleSeatFree(veh, seat) then SetPedIntoVehicle(ped, veh, seat) end
            Wait(200)
            return IsPedInVehicle(ped, veh, false)
        end
    end
    return false
end

local function pickup(id, p)
    notify('new_fare', 'info')
    setRoute(p, 'blip_customer')
    local fails = 0
    while run == id do
        local wait, veh = 500, cab()
        local gap = #(GetEntityCoords(PlayerPedId()) - vector3(p.x, p.y, p.z))
        if not customer and gap < 120.0 then
            customer = spawnCustomer(p)
            if not customer then fails = fails + 1 end
            if run ~= id then dismiss() return end
            if fails >= 5 then Callback.await('lost') return end
        elseif customer and (not DoesEntityExist(customer) or IsEntityDead(customer)) then
            Callback.await('lost')
            return
        end
        if customer and atWheel(veh) and gap < Cfg.PickupRadius * 2 then
            wait = 0
            if #(GetEntityCoords(customer) - GetEntityCoords(veh)) < Cfg.PickupRadius and GetEntitySpeed(veh) < 1.0 then
                help('help_horn')
                if IsControlJustPressed(0, 86) then
                    if board(id, veh, customer) then
                        for _ = 1, 5 do -- the server may still see the cab a moment behind
                            if run ~= id then return end
                            local res = Callback.await('picked')
                            if res and res.ok then return end
                            Wait(500)
                        end
                        if run == id then Callback.await('lost') end
                        return
                    end
                end
            end
        end
        Wait(wait)
    end
end

---------------------------------------------------------------- driving
local function trip(id, d)
    setRoute(d, 'blip_drop')
    notify('drive_to', 'info')
    while run == id do
        local wait, veh = 500, cab()
        if not customer or not DoesEntityExist(customer) or IsEntityDead(customer) then Callback.await('lost') return end
        if atWheel(veh) then
            local pos = GetEntityCoords(veh)
            local gap = #(vector2(pos.x, pos.y) - vector2(d.x, d.y))
            if gap < 80.0 then
                wait = 0
                DrawMarker(1, d.x, d.y, d.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 6.0, 1.5, 245, 158, 11, 120, false, false, 2, false, nil, nil, false)
                if gap < Cfg.DropRadius then
                    if GetEntitySpeed(veh) < 0.5 then
                        local res = Callback.await('dropped')
                        if res and res.ok then return end
                        wait = 1000
                    else
                        help('help_stop')
                    end
                end
            end
        end
        Wait(wait)
    end
end

-- A phone booking: a real player waits (pickup) or is on board (trip). The server sees who sits in the cab and when it stands
-- at the destination, so this only draws the marker.
local function rideMarker(id)
    while run == id and state and state.target do
        local wait, veh, t = 500, cab(), state.target
        local gap = #(vector2(GetEntityCoords(PlayerPedId()).x, GetEntityCoords(PlayerPedId()).y) - vector2(t.x, t.y))
        if atWheel(veh) and gap < 80.0 and state.stage == 'ride_trip' then
            wait = 0
            DrawMarker(1, t.x, t.y, t.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 6.0, 1.5, 245, 158, 11, 120, false, false, 2, false, nil, nil, false)
            if gap < Cfg.DropRadius and GetEntitySpeed(veh) >= 0.5 then help('help_stop') end
        end
        Wait(wait)
    end
end

---------------------------------------------------------------- server messages
RegisterNetEvent('rsg-taxi:client:shift', function(new)
    local old = state
    state = new
    meter()
    if old and old.stage == new.stage and old.pickup == new.pickup then
        -- Only the numbers changed, or the passenger of a phone booking walked on.
        if new.stage == 'ride_pickup' then setRoute(new.target, 'blip_customer') end
        return
    end
    run = run + 1
    local id = run
    if new.stage == 'pickup' then
        dismiss()
        CreateThread(function() pickup(id, Cfg.Pickups[new.pickup]) end)
    elseif new.stage == 'trip' then
        CreateThread(function() trip(id, Cfg.Dropoffs[new.drop]) end)
    elseif new.target then
        dismiss()
        setRoute(new.target, new.stage == 'ride_pickup' and 'blip_customer' or 'blip_drop')
        notify(new.stage == 'ride_pickup' and 'ride_accepted' or 'ride_drive', 'info')
        CreateThread(function() rideMarker(id) end)
    else
        setRoute(nil)
        dismiss()
    end
end)

RegisterNetEvent('rsg-taxi:client:shiftEnded', function()
    local veh, ped = cab(), PlayerPedId()
    run, state = run + 1, nil
    setRoute(nil)
    dismiss()
    meter()
    if veh and IsPedInVehicle(ped, veh, false) then TaskLeaveVehicle(ped, veh, 0) end
end)

CreateThread(function() -- hides the meter behind the pause menu
    while true do
        Wait(500)
        if state and meterOn == IsPauseMenuActive() then meter() end
    end
end)

---------------------------------------------------------------- engine
-- The cab is made by the server and the game does not always start its engine by itself, so it is started here: when the
-- driver sits down, and when they accelerate with the engine off. An empty or wrecked cab stays off.
local function startEngine(veh)
    local fuel = tonumber(Entity(veh).state.fuel)
    if (fuel and fuel <= 0) or GetVehicleEngineHealth(veh) <= 0 then return end
    SetVehicleNeedsToBeHotwired(veh, false)
    SetVehicleUndriveable(veh, false)
    SetVehicleEngineOn(veh, true, false, false)
end

CreateThread(function()
    local tries = 0
    while true do
        local wait, veh = 500, cab()
        if atWheel(veh) then
            wait = 200
            if GetIsVehicleEngineRunning(veh) then
                tries = 15 -- started; from now on the driver may switch it off
            elseif tries < 15 or IsControlPressed(0, 71) then -- 71: accelerate
                tries = tries + 1
                startEngine(veh)
            end
        else
            tries = 0
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- depot
local function hire() call('hire') end
local function startShift() call('start') end
local function endShift() call('stop') end

local function action() -- what the E key does at the depot
    if state then endShift() elseif hired() then startShift() else hire() end
end

local function useTarget() return Cfg.UseTarget and GetResourceState('rsg-target') == 'started' end

local function registerTarget()
    if not useTarget() then return end
    if zone then exports['rsg-target']:removeZone(zone) end
    local dist = Cfg.DepotDistance
    zone = exports['rsg-target']:addSphereZone({ coords = Cfg.Depot, radius = 1.5, name = 'rsg-taxi:depot', options = {
        { name = 'taxi_hire', label = L('target_hire'), icon = 'fa-solid fa-briefcase', distance = dist, canInteract = function() return Cfg.OpenHiring and not hired() end, onSelect = hire },
        { name = 'taxi_start', label = L('target_start'), icon = 'fa-solid fa-taxi', distance = dist, canInteract = function() return hired() and not state end, onSelect = startShift },
        { name = 'taxi_stop', label = L('target_stop'), icon = 'fa-solid fa-flag-checkered', distance = dist, canInteract = function() return state ~= nil end, onSelect = endShift },
    } })
end
AddEventHandler('onClientResourceStart', function(res) if res == 'rsg-target' then registerTarget() end end)

CreateThread(function()
    if Cfg.Blip then
        local b = AddBlipForCoord(Cfg.Depot.x, Cfg.Depot.y, Cfg.Depot.z)
        SetBlipSprite(b, Cfg.Blip.sprite)
        SetBlipColour(b, Cfg.Blip.colour)
        SetBlipScale(b, Cfg.Blip.scale)
        SetBlipAsShortRange(b, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(L('blip_depot'))
        EndTextCommandSetBlipName(b)
    end
    local tries = 0
    while Cfg.UseTarget and GetResourceState('rsg-target') ~= 'started' and tries < 100 do Wait(100) tries = tries + 1 end
    registerTarget()
    while true do
        local wait, ped = 1000, PlayerPedId()
        if not useTarget() then
            local d = Cfg.Depot
            local gap = #(GetEntityCoords(ped) - d)
            if gap < 20.0 then
                wait = 0
                DrawMarker(1, d.x, d.y, d.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.2, 1.2, 0.6, 245, 158, 11, 140, false, false, 2, false, nil, nil, false)
                if gap < Cfg.DepotDistance and not IsPedInAnyVehicle(ped, false) then
                    help(state and 'prompt_stop' or working() and 'prompt_start' or hired() and 'err_switch' or 'prompt_hire')
                    if IsControlJustPressed(0, 38) then action() end
                end
            end
        end
        Wait(wait)
    end
end)

if Cfg.Command then
    RegisterCommand(Cfg.Command, function() if state then endShift() else startShift() end end, false)
end

if Config.PlayerDrivers then
    RegisterCommand(Cfg.Rides.AcceptCommand, function() if state and not IsNuiFocused() then call('accept') end end, false)
    RegisterKeyMapping(Cfg.Rides.AcceptCommand, L('key_accept'), 'keyboard', Cfg.Rides.AcceptKey)
end

exports('IsOnShift', function() return state ~= nil end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if customer and DoesEntityExist(customer) then DeleteEntity(customer) end
    if routeBlip and DoesBlipExist(routeBlip) then RemoveBlip(routeBlip) end
    if zone and GetResourceState('rsg-target') == 'started' then exports['rsg-target']:removeZone(zone) end
end)
