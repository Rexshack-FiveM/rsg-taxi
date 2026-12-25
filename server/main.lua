local core = exports['rsg-core']
Taxi = {} -- shared with server/driver.lua: Offer and Cancel (set there), Report (set here)
local rides, stamps = {}, {} -- src -> ride; src -> last booking time (cleared on logout: Enhanced reuses server IDs)

local function fail(err) return { ok = false, err = err } end
local function player(src) return core:GetPlayerData(src) end

local function hasPhone(src)
    if not Config.RequireItem then return true end
    local ok, count = pcall(function() return exports['rsg-inventory']:GetItemCount(src, Config.Item) end)
    return ok and (count or 0) > 0
end

-- Returns the player data, or nil and an error key.
local function ctx(src)
    local d = player(src)
    if not d then return nil, 'err_invalid' end
    if d.metadata.dead then return nil, 'err_dead' end
    if not hasPhone(src) then return nil, 'no_phone' end
    return d
end

local function validPoint(x, y)
    return type(x) == 'number' and type(y) == 'number' and x == x and y == y and math.abs(x) < 10000 and math.abs(y) < 10000
end

local function ready(src, ms)
    local now = GetGameTimer()
    if stamps[src] and now - stamps[src] < ms then return false end
    stamps[src] = now
    return true
end

-- Works out the distance and fare for a ride from where the player stands. Returns a table, or nil and an error key.
local function plan(src, x, y, classIndex)
    local d, err = ctx(src)
    if not d then return nil, err end
    if not validPoint(x, y) then return nil, 'err_invalid' end
    local class = Config.Classes[math.tointeger(classIndex) or 0]
    if not class then return nil, 'err_invalid' end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil, 'err_invalid' end
    local c = GetEntityCoords(ped)
    local dist = #(vector2(c.x, c.y) - vector2(x, y))
    if dist < Config.MinDistance then return nil, 'err_too_close' end
    if dist > Config.MaxDistance then return nil, 'err_too_far' end
    local p = Config.Pricing
    local km = dist * p.routeFactor / 1000.0
    local fare = math.ceil((p.base + p.perKm * km) * class.multiplier)
    fare = Economy.Price('fare', math.max(p.min, math.min(p.max, fare)), 'cost')
    return { data = d, dist = dist, km = km, fare = fare }
end

local function affordable(d, fare)
    for _, account in ipairs(Config.PayFrom) do
        if (d.money[account] or 0) >= fare then return true end
    end
    return false
end

-- Takes the fare from the first account that can pay all of it. Returns the account, or nil.
local function charge(src, d, fare)
    for _, account in ipairs(Config.PayFrom) do
        if (d.money[account] or 0) >= fare and core:RemoveMoney(src, account, fare, 'fare:taxi') then return account end
    end
end

-- Ends a ride. The unused share of a paid fare goes back to the account it came from, worked out from
-- where the player really is, so a client cannot claim a refund for a ride it has already had.
local function settle(src, reason)
    local r = rides[src]
    if not r then return fail('err_no_ride') end
    if r.dispatch then
        -- A player drives this one: server/driver.lua settles the money and reports back below, which also tells the client.
        if not Taxi.Cancel(src, reason) then
            rides[src] = nil
            TriggerClientEvent('rsg-taxi:client:dispatch', src, 'ended', { reason = reason, refund = 0 })
        end
        return { ok = true, refund = 0, completed = false, reason = reason }
    end
    rides[src] = nil
    local refund, completed = 0, false
    if r.state == 'trip' and r.paid > 0 then
        local ped = GetPlayerPed(src)
        if ped and ped ~= 0 then
            local c = GetEntityCoords(ped)
            local remaining = #(vector2(c.x, c.y) - vector2(r.x, r.y))
            if remaining <= Config.ArriveRadius then
                completed = true
            elseif Config.RefundUnused then
                local share = math.min(1.0, remaining / math.max(r.total, 1.0))
                refund = math.floor(r.paid * share)
                if refund > 0 and not core:AddMoney(src, r.account, refund, 'refund:taxi') then refund = 0 end
            end
        end
    end
    if Config.LogRides and r.state == 'trip' and r.paid > 0 then
        core:Log('taxi', 'ride', { src = src, title = completed and 'Taxi ride completed' or 'Taxi ride ended early', level = completed and 'success' or 'info', fields = {
            { name = 'Distance', value = ('%.1f km'):format(r.km) }, { name = 'Fare paid', value = '$' .. r.paid }, { name = 'Refund', value = '$' .. refund },
            { name = 'Paid from', value = tostring(r.account) }, { name = 'End', value = tostring(reason) } } })
    end
    if completed and Config.SendReceipt then
        pcall(function()
            exports['rsg-phone']:SendMail(src, L('receipt_sender'), L('receipt_subject'), L('receipt_body', ('%.1f'):format(r.km), r.paid))
        end)
    end
    return { ok = true, refund = refund, completed = completed, reason = reason }
end

-- Used when the server ends a ride by itself: the client is told so it can clean up.
local function ended(src, reason)
    local res = settle(src, reason)
    if res.ok then TriggerClientEvent('rsg-taxi:client:ended', src, reason, res.refund, res.completed) end
end

---------------------------------------------------------------- callbacks
Callback.register('status', function(src)
    local d, err = ctx(src)
    if not d then return fail(err) end
    local r = rides[src]
    return { ok = true, ride = r and r.state or nil }
end)

Callback.register('quote', function(src, x, y, classIndex)
    local p, err = plan(src, x, y, classIndex)
    if not p then return fail(err) end
    return { ok = true, fare = p.fare, km = p.km }
end)

-- Offers a booking to the taxi drivers on a shift. Returns true when at least one was asked.
local function offer(src, r, x, y, z)
    if not Config.PlayerDrivers or not Taxi.Offer then return false end
    z = type(z) == 'number' and z == z and math.max(-200.0, math.min(2000.0, z)) or 0.0 -- only for the driver's marker
    return Taxi.Offer(src, { x = x, y = y, z = z, fare = r.fare, dist = r.total, accounts = Config.PayFrom })
end

Callback.register('request', function(src, x, y, classIndex, z)
    if rides[src] then return fail('err_active') end
    local p, err = plan(src, x, y, classIndex)
    if not p then return fail(err) end
    local vehicle = GetVehiclePedIsIn(GetPlayerPed(src), false)
    if vehicle and vehicle ~= 0 then return fail('err_in_vehicle') end
    if not affordable(p.data, p.fare) then return fail('err_funds') end
    if not ready(src, Config.RequestCooldown) then return fail('err_cooldown') end
    rides[src] = { state = 'pickup', x = x, y = y, total = p.dist, km = p.km, fare = p.fare, paid = 0, created = os.time() }
    if Config.Classes[math.tointeger(classIndex)].playerDriver and offer(src, rides[src], x, y, z) then
        rides[src].state, rides[src].dispatch = 'offer', true
        return { ok = true, fare = p.fare, offered = true }
    end
    return { ok = true, fare = p.fare }
end)

-- What server/driver.lua reports about a booking a player drives.
function Taxi.Report(src, what, info)
    local r = rides[src]
    if not r or not r.dispatch then return end
    if what == 'accepted' then
        r.state = 'driver'
    elseif what == 'boarded' then
        r.state = 'driver_trip'
    elseif what == 'none' then -- nobody takes it: from here on it is a normal AI ride
        r.state, r.dispatch, r.created = 'pickup', nil, os.time()
    elseif what == 'ended' then
        local wasTrip = r.state == 'driver_trip'
        rides[src] = nil
        if wasTrip and Config.LogRides then
            core:Log('taxi', 'ride', { src = src, target = info.driver, title = info.completed and 'Taxi ride completed (player driver)' or 'Taxi ride ended early (player driver)',
                level = info.completed and 'success' or 'info', fields = {
                { name = 'Fare paid', value = '$' .. r.fare }, { name = 'Refund', value = '$' .. (info.refund or 0) },
                { name = 'Driver got', value = '$' .. (info.earned or 0) }, { name = 'End', value = tostring(info.reason) } } })
        end
        if wasTrip and info.completed and Config.SendReceipt then
            pcall(function()
                exports['rsg-phone']:SendMail(src, L('receipt_sender'), L('receipt_subject'), L('receipt_body', ('%.1f'):format(r.km), r.fare))
            end)
        end
    end
    TriggerClientEvent('rsg-taxi:client:dispatch', src, what, { reason = info.reason, refund = info.refund, completed = info.completed })
end

-- The client calls this when the player is sitting in the taxi. The fare is taken here.
Callback.register('board', function(src)
    local r = rides[src]
    if not r or r.state ~= 'pickup' then return fail('err_no_ride') end
    local d = player(src)
    if not d then rides[src] = nil return fail('err_invalid') end
    local account = charge(src, d, r.fare)
    if not account then
        rides[src] = nil
        return fail('err_funds')
    end
    r.state, r.paid, r.account = 'trip', r.fare, account
    return { ok = true, fare = r.fare }
end)

Callback.register('finish', function(src, reason)
    if type(reason) ~= 'string' then reason = 'cancelled' end
    return settle(src, reason:sub(1, 20))
end)

---------------------------------------------------------------- housekeeping
CreateThread(function()
    while true do
        Wait(5000)
        local now = os.time()
        for src, r in pairs(rides) do
            local dead = core:IsDead(src) -- nil without a character
            if dead == nil then
                rides[src] = nil
            elseif dead then
                ended(src, 'died')
            -- server/driver.lua keeps its own time limits for a dispatched ride
            elseif not r.dispatch and (now - r.created > Config.MaxRideSeconds or (r.state == 'pickup' and now - r.created > Config.PickupTimeout + 30)) then
                ended(src, 'timeout')
            end
        end
    end
end)

AddEventHandler('rsg-core:server:playerUnloaded', function(src)
    ended(src, 'logout') -- the player stays connected, so their game has to hear it
    stamps[src] = nil
end)

AddEventHandler('playerDropped', function()
    rides[source], stamps[source] = nil, nil
end)

exports('IsRiding', function(src) return rides[src] ~= nil end)
