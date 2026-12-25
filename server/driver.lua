-- The taxi driver job. The server owns all of it: it picks the customers, works out fare and tip from its own view of the cab, and pays.
-- The client only shows the customer and says when they are in or out of the cab.
local Cfg = Config.Driver
if not Cfg.Enabled then return end
local core = exports['rsg-core']
local shifts = {}   -- [src] = the shift
local offers = {}   -- [passenger] = a phone booking (rsg-taxi) waiting for a driver
local busy, startedAt = {}, {} -- cleared on logout: Enhanced reuses server IDs

local function fail(err) return { ok = false, err = err } end
local function notify(src, key, kind, icon, ...) core:Notify(src, { description = L(key, ...), type = kind, icon = icon or 'car' }) end
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function pedOf(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then return ped end
end

local function atDepot(src)
    local ped = pedOf(src)
    return ped ~= nil and #(GetEntityCoords(ped) - Cfg.Depot) <= Cfg.DepotDistance + 3.0
end

local function working(src)
    local job = core:GetJob(src)
    return type(job) == 'table' and job.name == Cfg.Job
end

-- True when the player sits at the wheel of their company cab.
local function driving(src, s)
    local ped = pedOf(src)
    return ped ~= nil and DoesEntityExist(s.cab) and GetPedInVehicleSeat(s.cab, -1) == ped
end

local function send(src, s)
    TriggerClientEvent('rsg-taxi:client:shift', src, {
        stage = s.stage, pickup = s.pickup, drop = s.drop, cab = s.net,
        fare = s.fare, tip = s.tip, tipStart = s.tipStart, done = s.done, total = s.total, streak = s.streak,
        target = s.ride and s.ride.target or nil,
    })
end

---------------------------------------------------------------- choosing fares
local function pick(list, accept)
    local ok = {}
    for i, p in ipairs(list) do if accept(p, i) then ok[#ok + 1] = i end end
    if #ok > 0 then return ok[math.random(#ok)] end
end

local function assign(src, s)
    local pos = GetEntityCoords(s.cab)
    local taken = {}
    for _, other in pairs(shifts) do if other.pickup then taken[other.pickup] = true end end
    local function free(i) return not taken[i] and i ~= s.lastPickup end
    local pickup = pick(Cfg.Pickups, function(p, i)
        local d = flat(pos, p)
        return free(i) and d >= Cfg.Pickup.min and d <= Cfg.Pickup.max
    end)
    if not pickup then
        local best
        for i, p in ipairs(Cfg.Pickups) do
            local d = flat(pos, p)
            if free(i) and d >= Cfg.Pickup.min and (not best or d < best) then pickup, best = i, d end
        end
    end
    if not pickup then return end
    local from, T = Cfg.Pickups[pickup], Cfg.Trip
    local max = s.streak >= T.longAfter and T.longMax or T.max
    local drop = pick(Cfg.Dropoffs, function(p) local d = flat(from, p) return d >= T.min and d <= max end)
    if not drop then -- nothing in range (far out of town): the nearest place that is far enough
        local best
        for i, p in ipairs(Cfg.Dropoffs) do
            local d = flat(from, p)
            if d >= T.min and (not best or d < best) then drop, best = i, d end
        end
    end
    if not drop then return end
    s.dist = flat(from, Cfg.Dropoffs[drop])
    local km = s.dist * Cfg.Fare.routeFactor / 1000.0
    local tip = Cfg.Tip.base + Cfg.Tip.perFare * math.min(s.streak, Cfg.Tip.maxStreak)
    s.fare = math.floor(Economy.Price('fare', math.ceil(Cfg.Fare.base + Cfg.Fare.perKm * km)))
    s.tipStart = math.floor(Economy.Price('fare', tip))
    s.tip, s.loss = s.tipStart, 0.0
    s.pickup, s.drop, s.stage, s.at = pickup, drop, 'pickup', os.time()
    send(src, s)
end

local function clearFare(s)
    s.lastPickup = s.pickup or s.lastPickup
    s.pickup, s.drop, s.fare, s.tip, s.tipStart = nil, nil, 0, 0, 0
    s.stage, s.nextAt = 'wait', os.time() + Cfg.NextFareSeconds
end

-- The customer is gone without paying: the run of fares starts again.
local function loseFare(src, s, key)
    clearFare(s)
    s.streak = 0
    notify(src, key, 'warn')
    send(src, s)
end

local function loseTip(src, s, share)
    s.loss = math.min(1.0, s.loss + share)
    local tip = math.max(0, math.floor(s.tipStart * (1.0 - s.loss) + 0.5))
    if tip ~= s.tip then s.tip = tip send(src, s) end
end

---------------------------------------------------------------- phone bookings of real players
-- Tells the booking side (server/main.lua) how it goes: accepted, near, boarded, none (nobody drives it: send the AI taxi)
-- or ended.
local function report(passenger, what, info) Taxi.Report(passenger, what, info or {}) end

-- Honest work: reputation through rsg-reputation when it runs. In its own thread, so the job never waits for it.
local function addReputation(src, points)
    Employment.Work(src, Cfg.Job, points) -- counts for the weekly job report of rsg-jobcentre
    local track = Cfg.Reputation and Cfg.Reputation.track
    if not track or (points or 0) <= 0 or GetResourceState('rsg-reputation') ~= 'started' then return end
    CreateThread(function()
        local ok, err = pcall(function() exports['rsg-reputation']:Add(src, track, points, 'job_taxi') end)
        if not ok then print(('^1[rsg-taxi] reputation failed: %s^0'):format(err)) end
    end)
end

local function closeOffer(passenger)
    local o = offers[passenger]
    offers[passenger] = nil
    if o then for src in pairs(o.drivers) do core:NotifyDismiss(src, 'taxi_offer_' .. passenger) end end
    return o
end

-- A driver can take a booking while waiting for dispatch or on the way to a street customer, not with one on board.
local function available(src)
    local s = shifts[src]
    return s ~= nil and not s.ride and (s.stage == 'wait' or s.stage == 'pickup') and driving(src, s)
end

-- Ends the booking a driver is working on. Before boarding nothing was paid. Afterwards the driver keeps the share of the
-- fare for the distance covered and the passenger gets the rest back.
local function closeRide(src, s, reason)
    local r = s.ride
    s.ride = nil -- before any money moves, so a booking is settled once
    clearFare(s)
    if not r.paid then
        -- The passenger gave up, or the driver did: only then the AI taxi takes over.
        if reason == 'driver' then report(r.passenger, 'none') else report(r.passenger, 'ended', { reason = reason, refund = 0 }) end
        return
    end
    local share = 0.0
    if reason ~= 'arrived' then
        local at = DoesEntityExist(s.cab) and GetEntityCoords(s.cab) or r.last
        local left = flat(at, r.target)
        if left > Cfg.Rides.DoneRadius then share = math.min(1.0, left / math.max(r.dist, 1.0)) end
    end
    local refund = math.floor(r.fare * share)
    local earned = r.fare - refund
    if earned > 0 and not core:AddMoney(src, Cfg.PayTo, earned, 'transfer:taxi') then earned, refund = 0, r.fare end -- the driver is gone
    if refund > 0 and not core:AddMoney(r.passenger, r.account, refund, 'transfer:taxi_back') then
        -- The passenger is gone: the driver gets the whole fare.
        if core:AddMoney(src, Cfg.PayTo, refund, 'transfer:taxi') then earned = earned + refund end
        refund = 0
    end
    if earned > 0 then
        s.done, s.total = s.done + 1, s.total + earned
        notify(src, 'ride_paid', 'success', 'money', earned)
        if share == 0.0 then addReputation(src, Cfg.Reputation and Cfg.Reputation.ride) end -- only when the passenger got there
    end
    report(r.passenger, 'ended', { reason = reason, refund = refund, completed = share == 0.0, driver = src, earned = earned })
end

-- Same, and puts the driver back in the queue for the next customer.
local function dropRide(src, s, reason, key)
    closeRide(src, s, reason)
    if key then notify(src, key, 'warn') end
    send(src, s)
end

-- data: { x, y, z, fare, dist, accounts }. Returns true when at least one driver was asked.
function Taxi.Offer(passenger, data)
    local R = Cfg.Rides
    if offers[passenger] or shifts[passenger] then return false end
    local ped = pedOf(passenger)
    if not ped then return false end
    local pos, drivers = GetEntityCoords(ped), {}
    for src, s in pairs(shifts) do
        if src ~= passenger and available(src) then
            local gap = flat(GetEntityCoords(s.cab), pos)
            if gap <= R.MaxDistance then drivers[src] = gap end
        end
    end
    if not next(drivers) then return false end
    offers[passenger] = { target = { x = data.x, y = data.y, z = data.z }, fare = data.fare, dist = data.dist, accounts = data.accounts,
        drivers = drivers, expires = os.time() + R.OfferSeconds }
    for src, gap in pairs(drivers) do
        core:Notify(src, { id = 'taxi_offer_' .. passenger, title = L('offer_title'), type = 'info', icon = 'phone', priority = true, duration = R.OfferSeconds * 1000,
            description = L('offer_text', ('%.1f'):format(gap / 1000), data.fare, R.AcceptKey, R.AcceptCommand) })
    end
    return true
end

-- The passenger cancels, dies or logs out. Works for a booking nobody has taken yet as well.
local function cancelRide(passenger, reason)
    reason = type(reason) == 'string' and reason or 'cancelled'
    if closeOffer(passenger) then report(passenger, 'ended', { reason = reason, refund = 0 }) return true end
    for src, s in pairs(shifts) do
        if s.ride and s.ride.passenger == passenger then dropRide(src, s, reason, 'ride_cancelled') return true end
    end
    return false
end
Taxi.Cancel = cancelRide

Callback.register('accept', function(src)
    if not available(src) or core:IsDead(src) then return fail('err_offer') end
    local passenger, best
    for p, o in pairs(offers) do -- the one that runs out first
        if o.drivers[src] and (not best or o.expires < best) then passenger, best = p, o.expires end
    end
    local ped = passenger and pedOf(passenger)
    if not ped then return fail('err_offer') end
    local o, s = closeOffer(passenger), shifts[src]
    local pos = GetEntityCoords(ped)
    clearFare(s)
    s.stage, s.at, s.fare = 'ride_pickup', os.time(), o.fare
    s.ride = { passenger = passenger, drop = o.target, target = { x = pos.x, y = pos.y, z = pos.z }, fare = o.fare, dist = o.dist, accounts = o.accounts, out = 0 }
    send(src, s)
    report(passenger, 'accepted', { driver = src })
    return { ok = true }
end)

local function rideTick(src, s, now, atWheel)
    local r = s.ride
    local ped = pedOf(r.passenger)
    if not ped or not core:GetJob(r.passenger) then return dropRide(src, s, 'logout', 'ride_cancelled') end
    if core:IsDead(r.passenger) then return dropRide(src, s, 'died', 'ride_cancelled') end
    if now - s.seen > Cfg.LeaveSeconds then return dropRide(src, s, 'driver', 'ride_lost') end
    local cab = GetEntityCoords(s.cab)
    local inside = GetVehiclePedIsIn(ped, false) == s.cab
    if s.stage == 'ride_pickup' then
        if now - s.at > Cfg.Rides.PickupTimeout then return dropRide(src, s, 'driver', 'ride_lost') end
        local pos = GetEntityCoords(ped)
        if inside and atWheel then
            local account
            for _, name in ipairs(r.accounts) do
                if (core:GetMoney(r.passenger, name) or 0) >= r.fare and core:RemoveMoney(r.passenger, name, r.fare, 'transfer:taxi') then account = name break end
            end
            if not account then return dropRide(src, s, 'funds', 'ride_no_money') end
            r.paid, r.account, r.target, r.last = true, account, r.drop, cab
            r.dist = math.max(flat(cab, r.drop), 1.0)
            s.stage, s.at = 'ride_trip', now
            send(src, s)
            return report(r.passenger, 'boarded', { driver = src })
        end
        if not r.near and flat(cab, pos) < 40.0 then r.near = true report(r.passenger, 'near') end
        if flat(pos, r.target) > 25.0 then -- the passenger walked on
            r.target = { x = pos.x, y = pos.y, z = pos.z }
            send(src, s)
        end
        return
    end
    r.last = cab
    if flat(cab, r.target) <= Cfg.DropRadius + 3.0 and GetEntitySpeed(s.cab) < 1.0 then return dropRide(src, s, 'arrived') end
    r.out = inside and 0 or r.out + 1
    if r.out >= 5 then return dropRide(src, s, 'exited') end
    if now - s.at > Cfg.TripTimeout then return dropRide(src, s, 'timeout') end
end

-- A booking nobody takes in time goes back to the booking side, which sends the AI taxi.
local function offerTick(now)
    local over = {}
    for passenger, o in pairs(offers) do
        local open = false
        for src in pairs(o.drivers) do if available(src) then open = true break end end
        if not open or now >= o.expires then over[#over + 1] = passenger end
    end
    for _, passenger in ipairs(over) do
        closeOffer(passenger)
        report(passenger, 'none')
    end
end

---------------------------------------------------------------- shifts
local function removeCab(cab) if cab and DoesEntityExist(cab) then DeleteEntity(cab) end end

-- now: the player is gone or the script stops, so nobody has to be let out of the cab first.
local function endShift(src, reason, now)
    local s = shifts[src]
    if not s then return false end
    if s.ride then closeRide(src, s, 'driver') end
    shifts[src] = nil
    TriggerClientEvent('rsg-taxi:client:shiftEnded', src) -- also at the character screen, where the player stays connected
    if now then
        removeCab(s.cab)
    else
        notify(src, reason, reason == 'shift_ended' and 'success' or 'warn')
        if s.done > 0 then notify(src, 'shift_summary', 'info', 'money', s.done, s.total) end
        SetTimeout(6000, function() removeCab(s.cab) end)
    end
    if Cfg.LogShift then
        core:Log('taxi', 'shift', { src = src, title = 'Taxi shift ended', level = 'info', fields = {
            { name = 'Fares', value = tostring(s.done) }, { name = 'Earned', value = '$' .. s.total },
            { name = 'Minutes', value = tostring((os.time() - s.started) // 60) }, { name = 'End', value = reason } } })
    end
    return true
end

local function freeBay()
    local vehicles = GetAllVehicles()
    for _, bay in ipairs(Cfg.Bays) do
        local clear = true
        for _, v in ipairs(vehicles) do
            if #(GetEntityCoords(v) - vector3(bay.x, bay.y, bay.z)) < 3.0 then clear = false break end
        end
        if clear then return bay end
    end
end

Callback.register('hire', function(src)
    if not core:GetPlayerData(src) then return fail('err_generic') end
    if not Cfg.OpenHiring then return fail('err_closed') end
    if core:IsDead(src) or not atDepot(src) then return fail('err_depot') end
    if core:HasJob(src, Cfg.Job) then return fail('err_switch') end
    if Employment.Apply(src, Cfg.Job) then return { ok = true } end -- rsg-jobcentre decides who gets the job
    if core:JobLimitReached(src, Cfg.Job) then return fail('err_limit') end
    if not core:SetJob(src, Cfg.Job, Cfg.Grade) then return fail('err_generic') end
    if Cfg.LogHire then core:Log('taxi', 'hire', { src = src, title = 'Hired as a taxi driver', level = 'info' }) end
    notify(src, 'hired', 'success', 'briefcase')
    return { ok = true }
end)

local function start(src)
    if shifts[src] then return fail('err_on_shift') end
    if not core:GetPlayerData(src) or core:IsDead(src) then return fail('err_generic') end
    if not working(src) then return fail(core:HasJob(src, Cfg.Job) and 'err_switch' or 'err_job') end
    if not atDepot(src) then return fail('err_depot') end
    if startedAt[src] and os.time() - startedAt[src] < Cfg.StartCooldown then return fail('err_shift_cooldown') end
    local bay = freeBay()
    if not bay then return fail('err_bays') end
    local cab = CreateVehicleServerSetter(joaat(Cfg.Cab.model), 'automobile', bay.x, bay.y, bay.z, bay.w)
    local tries = 0
    while (not cab or cab == 0 or not DoesEntityExist(cab)) and tries < 40 do Wait(50) tries = tries + 1 end
    if not cab or cab == 0 or not DoesEntityExist(cab) then return fail('err_generic') end
    -- The player may have left or changed job while the cab was being made.
    if not working(src) or not atDepot(src) then removeCab(cab) return fail('err_generic') end
    SetVehicleNumberPlateText(cab, ('%s%04d'):format(Cfg.Cab.plate:sub(1, 4), math.random(0, 9999)))
    SetVehicleDoorsLocked(cab, 1)
    if GetResourceState('rsg-fuel') == 'started' then exports['rsg-fuel']:SetFuel(cab, Cfg.Cab.fuel)
    else Entity(cab).state:set('fuel', Cfg.Cab.fuel, true) end
    local now = os.time()
    startedAt[src] = now
    local s = { cab = cab, net = NetworkGetNetworkIdFromEntity(cab), started = now, seen = now, streak = 0, done = 0, total = 0 }
    clearFare(s)
    shifts[src] = s
    send(src, s)
    notify(src, 'shift_started', 'success')
    return { ok = true }
end

Callback.register('start', function(src)
    if busy[src] then return fail('err_generic') end
    busy[src] = true
    local ok, res = pcall(start, src)
    busy[src] = nil
    if not ok then print(('^1[rsg-taxi] start failed: %s^0'):format(res)) return fail('err_generic') end
    return res
end)

Callback.register('stop', function(src)
    if not endShift(src, 'shift_ended') then return fail('err_no_shift') end
    return { ok = true }
end)

---------------------------------------------------------------- a fare
-- The customer sits in the cab.
Callback.register('picked', function(src)
    local s = shifts[src]
    if not s or s.stage ~= 'pickup' then return fail('err_generic') end
    if not driving(src, s) or flat(GetEntityCoords(s.cab), Cfg.Pickups[s.pickup]) > Cfg.PickupRadius + 25.0 then return fail('err_generic') end
    s.stage, s.at, s.slowAt = 'trip', os.time(), os.time() + Cfg.Tip.slowSeconds
    s.body, s.rolled = GetVehicleBodyHealth(s.cab), false
    send(src, s)
    return { ok = true }
end)

-- The cab stands at the destination.
Callback.register('dropped', function(src)
    local s = shifts[src]
    if not s or s.stage ~= 'trip' then return fail('err_generic') end
    if not driving(src, s) or core:IsDead(src) or flat(GetEntityCoords(s.cab), Cfg.Dropoffs[s.drop]) > Cfg.DropRadius + 10.0 then return fail('err_generic') end
    local took = os.time() - s.at
    if took + 1 < s.dist / Cfg.MaxSpeed then
        if GetResourceState('rsg-anticheat') == 'started' then
            exports['rsg-anticheat']:Flag(src, 'taxi_fare', ('%dm in %ds'):format(math.floor(s.dist), took), 4)
        end
        loseFare(src, s, 'fare_lost')
        return fail('err_generic')
    end
    local fare, tip = s.fare, s.tip
    clearFare(s) -- before paying, so one ride can never be paid twice
    if not core:AddMoney(src, Cfg.PayTo, fare + tip, 'job:taxi') then send(src, s) return fail('err_generic') end
    s.done, s.streak, s.total = s.done + 1, s.streak + 1, s.total + fare + tip
    if Cfg.LogFares then
        core:Log('taxi', 'fare', { src = src, title = 'Taxi fare', level = 'success', fields = {
            { name = 'Fare', value = '$' .. fare }, { name = 'Tip', value = '$' .. tip }, { name = 'In a row', value = tostring(s.streak) } } })
    end
    notify(src, 'fare_paid', 'success', 'money', fare, tip)
    addReputation(src, Cfg.Reputation and Cfg.Reputation.fare)
    send(src, s)
    return { ok = true }
end)

-- The customer died or could not be shown.
Callback.register('lost', function(src)
    local s = shifts[src]
    if not s or not s.pickup or s.ride then return fail('err_generic') end
    loseFare(src, s, 'fare_lost')
    return { ok = true }
end)

---------------------------------------------------------------- once a second
local function tick(src, s, now)
    if not working(src) then return endShift(src, 'end_job') end
    if core:IsDead(src) then return endShift(src, 'end_dead') end
    if not DoesEntityExist(s.cab) then return endShift(src, 'end_cab') end
    local atWheel = driving(src, s)
    if atWheel then s.seen, s.driven = now, true end
    -- Engine health is only trusted once somebody's game has reported it, so not before the first drive.
    if s.driven and GetVehicleEngineHealth(s.cab) <= 0 then return endShift(src, 'end_cab') end
    if now - s.seen > Cfg.IdleSeconds then return endShift(src, 'end_idle') end

    if s.ride then
        rideTick(src, s, now, atWheel)
    elseif s.stage == 'wait' then
        if atWheel and now >= s.nextAt then assign(src, s) end
    elseif s.stage == 'pickup' then
        if now - s.at > Cfg.PickupTimeout then loseFare(src, s, 'fare_timeout') end
    elseif s.stage == 'trip' then
        if now - s.seen > Cfg.LeaveSeconds or now - s.at > Cfg.TripTimeout then return loseFare(src, s, 'fare_left') end
        if now >= s.slowAt then
            s.slowAt = s.slowAt + Cfg.Tip.slowSeconds
            loseTip(src, s, Cfg.Tip.slowLoss)
        end
        local body = GetVehicleBodyHealth(s.cab)
        local hit = s.body - body
        s.body = body
        for _, step in ipairs(Cfg.Tip.damage) do
            if hit >= step[1] then loseTip(src, s, step[2]) break end
        end
        local rolled = math.abs(GetEntityRotation(s.cab).y) > 80.0
        if rolled and not s.rolled then loseTip(src, s, Cfg.Tip.rollLoss) end
        s.rolled = rolled
    end
end

CreateThread(function()
    while true do
        Wait(1000)
        local now, list = os.time(), {}
        for src in pairs(shifts) do list[#list + 1] = src end -- a shift can end inside tick
        for _, src in ipairs(list) do
            if shifts[src] then
                local ok, err = pcall(tick, src, shifts[src], now)
                if not ok then print(('^1[rsg-taxi] %s^0'):format(err)) end
            end
        end
        offerTick(now)
    end
end)

AddEventHandler('rsg-core:server:jobChanged', function(src, job)
    if shifts[src] and (not job or job.name ~= Cfg.Job) then endShift(src, 'end_job') end
end)

local function gone(src)
    cancelRide(src, 'logout') -- as a passenger
    endShift(src, 'logout', true)
    busy[src], startedAt[src] = nil, nil
end
AddEventHandler('rsg-core:server:playerUnloaded', gone)
AddEventHandler('playerDropped', function() gone(source) end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src, s in pairs(shifts) do
        if s.ride then closeRide(src, s, 'driver') end
        removeCab(s.cab)
    end
end)

exports('IsOnShift', function(src) return shifts[tonumber(src)] ~= nil end)
exports('GetDrivers', function()
    local out = {}
    for src in pairs(shifts) do out[#out + 1] = src end
    return out
end)
