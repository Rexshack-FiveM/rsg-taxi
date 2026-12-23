local labels = LocaleTable()
local player = GetResourceState('rsg-core') == 'started' and exports['rsg-core']:GetPlayerData() or nil
local isOpen = false
local dest = nil -- { x, y, z, label }: the road spot the taxi drives to
local ride = nil -- the ride this client is running
local open, close

-- Keeps push-to-talk working while the screen has the mouse: the game ignores every other control meanwhile.
local function holdControls()
    CreateThread(function()
        while isOpen do
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true) -- push to talk
            Wait(0)
        end
    end)
end
-- Bit 128 of a driving style makes the driver stop at red lights.
local drivingStyle = Config.IgnoreRedLights and (Config.DrivingStyle & ~128) or Config.DrivingStyle

AddEventHandler('rsg-core:client:dataChanged', function(data) player = data end)

local function notify(msg, kind, icon) exports['rsg-core']:Notify({ description = msg, type = kind, icon = icon }) end

-- Why a ride ended -> the message shown.
local reasonText = {
    arrived = 'trip_arrived', cancelled = 'trip_cancelled', exited = 'trip_cancelled', timeout = 'taxi_timeout',
    noshow = 'taxi_left', hijack = 'taxi_hijack', wrecked = 'trip_stuck', stuck = 'trip_stuck', failed = 'err_spawn',
    driver = 'trip_cancelled', funds = 'err_funds',
}

local function endNotice(reason, refund, completed)
    if completed then notify(L('trip_arrived'), 'success', 'car')
    elseif reasonText[reason] then
        local bad = reason == 'failed' or reason == 'funds' or reason == 'hijack' or reason == 'wrecked' or reason == 'stuck'
        notify(L(reasonText[reason]), bad and 'error' or 'warn', 'car')
    end
    if (refund or 0) > 0 then notify(L('trip_refund', refund), 'success', 'money') end
end

---------------------------------------------------------------- helpers
local function loadModel(name)
    local model = joaat(name)
    if not IsModelInCdimage(model) then
        print(('[rsg-taxi] model "%s" does not exist in the game: check Config.Classes'):format(name))
        return nil
    end
    RequestModel(model)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(model) and GetGameTimer() < timeout do Wait(0) end
    return HasModelLoaded(model) and model or nil
end

local function placeName(x, y, z)
    local street = GetStreetNameFromHashKey((GetStreetNameAtCoord(x, y, z)))
    local zone = GetLabelText(GetNameOfZone(x, y, z))
    if street == '' or street == 'NULL' then street = nil end
    if zone == '' or zone == 'NULL' then zone = nil end
    if street and zone then return street .. ', ' .. zone end
    return street or zone or ('%.0f, %.0f'):format(x, y)
end

---------------------------------------------------------------- car parks and covered places
-- True when something solid is above the position (a car park deck, a roof, a tunnel) or the ped is inside an interior.
local function covered(pos, ped)
    if ped and GetInteriorFromEntity(ped) ~= 0 then return true end
    local roof = Config.CarPark.RoofCheck
    local handle = StartShapeTestLosProbe(pos.x, pos.y, pos.z + 1.0, pos.x, pos.y, pos.z + roof, 1, 0, 4)
    local status, hit = 1, 0
    for _ = 1, 15 do
        status, hit = GetShapeTestResult(handle)
        if status ~= 1 then break end
        Wait(0)
    end
    return status == 2 and hit == 1
end

-- The nearest road node with open sky above it, within maxDist metres (flat distance).
local function openRoad(pos, maxDist)
    for n = 1, Config.CarPark.NodeSearch do
        local found, node = GetNthClosestVehicleNode(pos.x, pos.y, pos.z, n, 1, 3.0, 0)
        if not found then break end
        if #(vector2(node.x, node.y) - vector2(pos.x, pos.y)) > maxDist then break end
        if not covered(node) then return node end
    end
end

-- Where the taxi should wait for a player standing at pos. The second value is true when the player has to walk to it.
local function pickupFor(pos, ped)
    local cfg = Config.CarPark
    if not cfg.Enabled then return nil, false end
    for _, p in ipairs(cfg.Points) do
        if #(pos - p.center) <= p.radius then return p.pickup, true end
    end
    if covered(pos, ped) then
        local node = openRoad(pos, cfg.MaxWalk)
        if node then return node, true end
    end
    return nil, false
end

local function roadNear(x, y, z)
    local found, pos = GetClosestVehicleNode(x, y, z, 1, 3.0, 0)
    if found then return pos end
end

-- The map gives no height, so the nearest road is tried at several heights and the closest one wins.
local function snapToRoad(x, y)
    local best, bestGap
    for _, z in ipairs({ 0.0, 40.0, 100.0, 250.0, 500.0, 800.0 }) do
        local pos = roadNear(x, y, z)
        if pos then
            local gap = #(vector2(pos.x, pos.y) - vector2(x, y))
            if not bestGap or gap < bestGap then best, bestGap = pos, gap end
        end
    end
    return best, bestGap
end

local function setDest(x, y, label)
    local node, gap = snapToRoad(x, y)
    if not node then notify(L('err_no_road'), 'error') return false end
    if gap > Config.MaxRoadGap then notify(L('err_no_road'), 'error') return false end
    -- A spot inside a car park: the taxi drops the player at the nearest open-air road.
    if Config.CarPark.Enabled and covered(node) then
        local outside = openRoad(node, Config.MaxRoadGap)
        if outside then
            node = outside
            notify(L('carpark_dropoff'), 'info', 'car')
        end
    end
    dest = { x = node.x, y = node.y, z = node.z, label = label or placeName(node.x, node.y, node.z) }
    return true
end

local function findSpawn(origin)
    local range = Config.SpawnDistance
    for _ = 1, 15 do
        local angle, dist = math.random() * 2 * math.pi, range.min + math.random() * (range.max - range.min)
        local found, pos, heading = GetClosestVehicleNodeWithHeading(origin.x + math.cos(angle) * dist, origin.y + math.sin(angle) * dist, origin.z, 1, 3.0, 0)
        if found then
            local gap = #(pos - origin)
            if gap > range.min * 0.6 and gap < range.max * 1.6 and not (Config.CarPark.Enabled and covered(pos)) then return pos, heading end
        end
    end
end

-- Spawning the driver can lock the doors again, so this is called after it and while the taxi waits.
local function unlock(veh)
    SetVehicleDoorsLocked(veh, 1)
    SetVehicleDoorsLockedForAllPlayers(veh, false)
    SetVehicleDoorsLockedForPlayer(veh, PlayerId(), false)
    SetVehicleNeedsToBeHotwired(veh, false)
end

local function removeEntity(entity)
    if entity and DoesEntityExist(entity) then
        SetEntityAsMissionEntity(entity, true, true)
        DeleteEntity(entity)
    end
end

---------------------------------------------------------------- the ride
local function runRide(classIndex, fare, target)
    local class = Config.Classes[classIndex]
    local me = { state = 'pickup', fare = fare, label = target.label, cancel = false }
    ride = me
    local veh, driver, blip, routeBlip

    -- Sends the driver away (once the player is out) and removes the blips.
    local function cleanup()
        if blip and DoesBlipExist(blip) then RemoveBlip(blip) end
        if routeBlip and DoesBlipExist(routeBlip) then RemoveBlip(routeBlip) end
        local v, dr = veh, driver
        if ride == me then ride = nil end
        if not v or not DoesEntityExist(v) then return removeEntity(dr) end
        if IsPedInVehicle(PlayerPedId(), v, false) then TaskLeaveVehicle(PlayerPedId(), v, 0) end
        CreateThread(function()
            local wait = GetGameTimer() + 8000
            while DoesEntityExist(v) and IsPedInVehicle(PlayerPedId(), v, false) and GetGameTimer() < wait do Wait(250) end
            if DoesEntityExist(v) then
                SetVehicleHandbrake(v, false)
                SetTaxiLights(v, false)
                if dr and DoesEntityExist(dr) then
                    ClearPedTasks(dr)
                    TaskVehicleDriveWander(dr, v, 15.0, drivingStyle)
                end
            end
            local limit = GetGameTimer() + 90000
            while DoesEntityExist(v) and GetGameTimer() < limit
                and (#(GetEntityCoords(v) - GetEntityCoords(PlayerPedId())) < 150.0 or GetVehicleNumberOfPassengers(v) > 0) do Wait(1000) end
            removeEntity(dr)
            removeEntity(v)
        end)
    end

    -- Asks the server to settle the ride, tells the player how it ended, then cleans up.
    local function finish(reason)
        local res
        if not me.serverEnded then res = Callback.await('finish', reason) end
        if res and res.ok then endNotice(reason, res.refund, res.completed) end
        cleanup()
    end

    -- Returns true when the ride must stop; the reason has already been dealt with.
    local function mustStop()
        if me.serverEnded then cleanup() return true end
        if me.cancel then finish('cancelled') return true end
        if IsEntityDead(PlayerPedId()) then finish('died') return true end
        if not DoesEntityExist(veh) or not IsVehicleDriveable(veh, false) or IsEntityDead(driver) then finish('wrecked') return true end
        return false
    end

    -- Spawn the taxi on a road nearby.
    local origin = GetEntityCoords(PlayerPedId())
    local spawn, heading = findSpawn(origin)
    local vehModel = spawn and loadModel(class.model)
    local pedModel = vehModel and loadModel(class.drivers[math.random(#class.drivers)])
    if not vehModel or not pedModel then return finish('failed') end
    veh = CreateVehicle(vehModel, spawn.x, spawn.y, spawn.z, heading, true, true)
    if not veh or veh == 0 then return finish('failed') end
    SetEntityAsMissionEntity(veh, true, true)
    SetVehicleOnGroundProperly(veh)
    SetVehicleEngineOn(veh, true, true, false)
    SetTaxiLights(veh, true)
    driver = CreatePedInsideVehicle(veh, 26, pedModel, -1, true, true)
    SetEntityAsMissionEntity(driver, true, true)
    SetBlockingOfNonTemporaryEvents(driver, true)
    SetPedFleeAttributes(driver, 0, false)
    SetPedCanBeDraggedOut(driver, false)
    SetDriverAbility(driver, 1.0)
    SetDriverAggressiveness(driver, 0.0)
    SetPedKeepTask(driver, true)
    unlock(veh)
    SetModelAsNoLongerNeeded(vehModel)
    SetModelAsNoLongerNeeded(pedModel)
    me.veh = veh
    me.driver = driver

    blip = AddBlipForEntity(veh)
    SetBlipSprite(blip, Config.Blip.sprite)
    SetBlipColour(blip, Config.Blip.color)
    SetBlipAsShortRange(blip, false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L('blip_taxi'))
    EndTextCommandSetBlipName(blip)
    notify(L('taxi_requested'), 'info', 'car')

    -- Drive to the player.
    local pickup, carPark = pickupFor(origin, PlayerPedId())
    if carPark then
        local walk = #(vector2(pickup.x, pickup.y) - vector2(origin.x, origin.y))
        notify(L('carpark_pickup', math.floor(walk)), 'info', 'car')
        routeBlip = AddBlipForCoord(pickup.x, pickup.y, pickup.z)
        SetBlipSprite(routeBlip, 1)
        SetBlipColour(routeBlip, Config.Blip.color)
        SetBlipRoute(routeBlip, true)
    else
        pickup = roadNear(origin.x, origin.y, origin.z) or origin
    end
    local function toPickup()
        ClearPedTasks(driver)
        TaskVehicleDriveToCoordLongrange(driver, veh, pickup.x, pickup.y, pickup.z, Config.DriveSpeed, drivingStyle, 5.0)
    end
    toPickup()
    local deadline = GetGameTimer() + Config.PickupTimeout * 1000
    local stuck, tries = 0, 0
    while true do
        Wait(500)
        if mustStop() then return end
        if GetGameTimer() > deadline then return finish('timeout') end
        local pp, vc = GetEntityCoords(PlayerPedId()), GetEntityCoords(veh)
        local gap = #(vc - pp)
        if carPark then
            -- The player walks to the taxi, so it counts as arrived when it has stopped at the pickup point.
            if #(vc - pickup) < 10.0 and GetEntitySpeed(veh) < 1.0 then break end
        elseif gap < Config.ArrivalDistance or (#(vc - pickup) < 8.0 and GetEntitySpeed(veh) < 1.0 and gap < 45.0) then
            break
        end
        if not carPark and #(pp - pickup) > 50.0 then
            pickup = roadNear(pp.x, pp.y, pp.z) or pp
            toPickup()
        end
        if GetEntitySpeed(veh) < 0.6 then stuck = stuck + 0.5 else stuck = 0 end
        if stuck > Config.StuckSeconds then
            stuck, tries = 0, tries + 1
            if tries > 3 then return finish('timeout') end
            toPickup()
        end
    end

    -- Wait for the player to get in.
    me.state = 'waiting'
    TaskVehicleTempAction(driver, veh, 27, 30000)
    local halt = GetGameTimer() + 4000
    while GetEntitySpeed(veh) > 1.5 and GetGameTimer() < halt do Wait(100) end
    SetVehicleHandbrake(veh, true)
    StartVehicleHorn(veh, 800, joaat('HELDDOWN'), false)
    notify(L('taxi_arrived'), 'success', 'car')
    local boardBy = GetGameTimer() + (Config.BoardTimeout + (carPark and Config.CarPark.ExtraBoardSeconds or 0)) * 1000
    unlock(veh)
    while true do
        Wait(0)
        if mustStop() then return end
        local me_ped = PlayerPedId()
        if not IsPedInVehicle(me_ped, veh, false) then
            if #(GetEntityCoords(me_ped) - GetEntityCoords(veh)) < 8.0 then
                BeginTextCommandDisplayHelp('STRING')
                AddTextComponentSubstringPlayerName(L('press_to_enter'))
                EndTextCommandDisplayHelp(0, false, false, -1)
                if IsControlJustPressed(0, 38) then
                    unlock(veh)
                    for _, seat in ipairs({ 2, 1, 0 }) do
                        if IsVehicleSeatFree(veh, seat) then
                            TaskEnterVehicle(me_ped, veh, 10000, seat, 1.0, 1, 0)
                            break
                        end
                    end
                end
            end
        end
        if IsPedInVehicle(PlayerPedId(), veh, false) then
            if GetPedInVehicleSeat(veh, -1) ~= driver then return finish('hijack') end
            local res = Callback.await('board')
            if not res or not res.ok then
                if res and res.err == 'err_funds' then me.serverEnded = true end
                notify(L((res and res.err) or 'err_generic'), 'error')
                return finish('exited')
            end
            break
        elseif GetGameTimer() > boardBy then
            return finish('noshow')
        end
    end

    -- Drive to the destination.
    me.state = 'trip'
    SetVehicleHandbrake(veh, false)
    notify(L('trip_started', fare), 'info', 'car')
    if routeBlip and DoesBlipExist(routeBlip) then RemoveBlip(routeBlip) end -- the walk-to-the-taxi route
    routeBlip = AddBlipForCoord(target.x, target.y, target.z)
    SetBlipSprite(routeBlip, 1)
    SetBlipColour(routeBlip, Config.Blip.color)
    SetBlipRoute(routeBlip, true)
    local function toDestination()
        ClearPedTasks(driver)
        TaskVehicleDriveToCoordLongrange(driver, veh, target.x, target.y, target.z, Config.DriveSpeed, drivingStyle, 10.0)
    end
    toDestination()
    local out
    stuck, tries, out = 0, 0, 0
    while true do
        Wait(500)
        if mustStop() then return end
        if IsPedInVehicle(PlayerPedId(), veh, false) then out = 0 else out = out + 1 end
        if out > 6 then return finish('exited') end
        local vc = GetEntityCoords(veh)
        if #(vector2(vc.x, vc.y) - vector2(target.x, target.y)) < Config.ArriveStop then break end
        if GetEntitySpeed(veh) < 0.6 then stuck = stuck + 0.5 else stuck = 0 end
        if stuck > Config.StuckSeconds then
            stuck, tries = 0, tries + 1
            if tries > 2 then return finish('stuck') end
            toDestination()
        end
    end

    -- Arrived: stop, let the player out, settle.
    TaskVehicleTempAction(driver, veh, 27, 5000)
    halt = GetGameTimer() + 5000
    while GetEntitySpeed(veh) > 1.0 and GetGameTimer() < halt do Wait(100) end
    if routeBlip and DoesBlipExist(routeBlip) then RemoveBlip(routeBlip) routeBlip = nil end
    TaskLeaveVehicle(PlayerPedId(), veh, 0)
    Wait(1500)
    finish('arrived')
end

-- The server ended the ride by itself (death, time limit, logout).
RegisterNetEvent('rsg-taxi:client:ended', function(reason, refund, completed)
    if not ride then return end
    ride.serverEnded = true
    endNotice(reason, refund, completed)
end)

---------------------------------------------------------------- a ride with a player as the driver
-- The server runs it; this only keeps the state for the booking screen and starts the AI taxi when no driver takes it.
RegisterNetEvent('rsg-taxi:client:dispatch', function(what, info)
    local r = ride
    if not r or not r.dispatch then return end
    if what == 'accepted' then
        r.state = 'driver'
        notify(L('driver_accepted'), 'success', 'car')
    elseif what == 'near' then
        r.state = 'driver_here'
        notify(L('driver_here'), 'success', 'car')
    elseif what == 'boarded' then
        r.state = 'trip'
        notify(L('trip_started', r.fare), 'info', 'car')
    elseif what == 'none' then
        ride = nil
        notify(L('driver_none'), 'info', 'car')
        CreateThread(function() runRide(r.class, r.fare, r.target) end)
    elseif what == 'ended' then
        ride = nil
        endNotice(info.reason, info.refund, info.completed)
    end
end)

local function cancelRide()
    if not ride then return end
    if ride.dispatch then CreateThread(function() Callback.await('finish', 'cancelled') end) else ride.cancel = true end
end

---------------------------------------------------------------- booking screen
local function destInfo() return dest and { label = dest.label } or nil end

local function readWaypoint()
    local blip = GetFirstBlipInfoId(8) -- 8 is the map waypoint
    if not DoesBlipExist(blip) then return false end
    local c = GetBlipInfoIdCoord(blip)
    return setDest(c.x, c.y)
end

-- Opens the pause map so the player can place a waypoint, then comes back to the booking screen.
local function pickOnMap()
    close()
    Wait(100)
    ActivateFrontendMenu(joaat('FE_MENU_VERSION_MP_PAUSE'), false, -1)
    Wait(200)
    PauseMenuceptionGoDeeper(0)
    notify(L('map_hint'), 'info')
    local limit = GetGameTimer() + 3000
    while not IsPauseMenuActive() and GetGameTimer() < limit do Wait(50) end
    while IsPauseMenuActive() do Wait(100) end
    Wait(200)
    readWaypoint()
    open()
end

open = function()
    if isOpen or not player then return end
    if player.metadata.dead or IsPauseMenuActive() or not IsScreenFadedIn() then return end
    local status = Callback.await('status')
    if not status or not status.ok then return notify(L((status and status.err) or 'err_generic'), 'error') end
    -- The server still holds a ride this client no longer runs (script restarted): clear it.
    if status.ride and not ride then Callback.await('finish', 'cancelled') end
    isOpen = true
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    holdControls()
    local c = GetEntityCoords(PlayerPedId())
    local classes = {}
    for i, class in ipairs(Config.Classes) do classes[i] = { label = L(class.label), multiplier = class.multiplier } end
    local destinations = {}
    for i, d in ipairs(Config.Destinations) do destinations[i] = d.label end
    SendNUIMessage({
        action = 'open', labels = labels, classes = classes, destinations = destinations,
        pickup = placeName(c.x, c.y, c.z), dest = destInfo(),
        ride = ride and { state = ride.state, label = ride.label, fare = ride.fare } or nil,
    })
end

close = function()
    if not isOpen then return end
    isOpen = false
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'hide' })
end

exports('Open', open)
exports('Close', close)
exports('IsRiding', function() return ride ~= nil end)
RegisterNetEvent('rsg-taxi:client:open', open)

if Config.Command then RegisterCommand(Config.Command, function() if isOpen then close() else open() end end, false) end
if Config.CancelCommand then
    RegisterCommand(Config.CancelCommand, function()
        if ride then cancelRide() else notify(L('err_no_ride'), 'error') end
    end, false)
end

RegisterNUICallback('close', function(_, cb)
    close()
    cb({})
end)

RegisterNUICallback('preset', function(data, cb)
    local preset = Config.Destinations[math.tointeger(data and data.index) or 0]
    if not preset then return cb({ ok = false }) end
    cb({ ok = setDest(preset.coords.x, preset.coords.y, preset.label), dest = destInfo() })
end)

RegisterNUICallback('waypoint', function(_, cb)
    if not DoesBlipExist(GetFirstBlipInfoId(8)) then
        notify(L('no_waypoint'), 'warn')
        return cb({ ok = false })
    end
    cb({ ok = readWaypoint(), dest = destInfo() })
end)

RegisterNUICallback('pickMap', function(_, cb)
    cb({})
    CreateThread(pickOnMap)
end)

RegisterNUICallback('quote', function(data, cb)
    if not dest then return cb({ ok = false, err = 'err_invalid' }) end
    cb(Callback.await('quote', dest.x, dest.y, data and data.class) or { ok = false, err = 'err_generic' })
end)

RegisterNUICallback('request', function(data, cb)
    local classIndex = math.tointeger(data and data.class)
    if ride then return cb({ ok = false, err = 'err_active' }) end
    if not dest or not classIndex then return cb({ ok = false, err = 'err_invalid' }) end
    local target = { x = dest.x, y = dest.y, z = dest.z, label = dest.label }
    local res = Callback.await('request', target.x, target.y, classIndex, target.z)
    if not res or not res.ok then return cb(res or { ok = false, err = 'err_generic' }) end
    if res.offered then ride = { dispatch = true, state = 'offer', fare = res.fare, label = target.label, target = target, class = classIndex } end
    cb({ ok = true })
    close()
    if res.offered then return notify(L('driver_search'), 'info', 'phone') end
    CreateThread(function() runRide(classIndex, res.fare, target) end)
end)

RegisterNUICallback('cancel', function(_, cb)
    cancelRide()
    close()
    cb({})
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if isOpen then SetNuiFocusKeepInput(false) SetNuiFocus(false, false) end
    if ride then
        removeEntity(ride.driver)
        removeEntity(ride.veh)
    end
end)
