-- The taxi driver job. Everything about booking a taxi as a passenger is in shared/config.lua.
Config.Driver = {}
Config.Driver.Enabled = true -- false: no depot and no driver job, only the AI taxi

Config.Driver.Job = 'taxi'       -- job name in rsg-core Config.Jobs
Config.Driver.Grade = 0          -- grade a new driver gets
Config.Driver.OpenHiring = true  -- anyone may sign up at the depot; false: only staff or a boss can give the job

-- The depot (Downtown Cab Co.) and the bays a company cab appears in. Check the bays in game.
Config.Driver.Depot = vector3(895.44, -179.39, 74.70)
Config.Driver.DepotDistance = 3.0 -- metres
Config.Driver.Bays = {
    vector4(899.08, -180.44, 73.41, 238.8),
    vector4(897.13, -183.39, 73.35, 238.9),
    vector4(903.49, -191.72, 73.39, 60.5),
    vector4(904.92, -188.75, 73.42, 60.5),
    vector4(906.91, -186.05, 73.61, 60.2),
    vector4(908.75, -183.22, 73.75, 57.0),
}
Config.Driver.Cab = { model = 'taxi', plate = 'CAB', fuel = 100 } -- plate: up to 4 letters, a number is added
Config.Driver.Blip = { sprite = 198, colour = 5, scale = 0.8 }    -- depot blip (false for none)
Config.Driver.UseTarget = true   -- rsg-target at the depot; without it a marker and the E key are used
Config.Driver.Command = 'taxishift' -- starts a shift at the depot, ends it anywhere (false for none)

-- Pay. Fare = base + perKm * km, where km is the straight line from pickup to drop-off times routeFactor.
-- rsg-economy's fare multiplier is applied on top of both the fare and the tip.
Config.Driver.Fare = { base = 10, perKm = 8, routeFactor = 1.35 }
Config.Driver.PayTo = 'cash'     -- 'cash' or 'bank'

-- Reputation for honest work (needs rsg-reputation; its daily limits apply). false for none; 0 switches one part off.
Config.Driver.Reputation = {
    track = 'citizen',
    fare = 2,  -- a dispatch customer brought to the destination
    ride = 2,  -- a phone booking brought to the destination
}

-- The tip starts at base and grows by perFare for every fare completed in a row, up to maxStreak fares.
-- It then shrinks during the ride. Every loss is a share of the starting tip (0.03 = 3%), as in the game.
Config.Driver.Tip = {
    base = 10, perFare = 1, maxStreak = 9,
    slowSeconds = 30, slowLoss = 0.03, -- lost every slowSeconds of the ride
    rollLoss = 0.10,                   -- the cab ends up on its side or roof
    -- Body damage taken within one second (of 1000): the first line it reaches counts.
    damage = { { 60, 0.10 }, { 30, 0.05 }, { 5, 0.02 } },
}

-- Which customers are offered, in metres (straight line).
Config.Driver.Pickup = { min = 250.0, max = 2500.0 }          -- from the cab; the nearest one is used when none is in range
Config.Driver.Trip = { min = 1000.0, max = 2500.0, longAfter = 10, longMax = 4000.0 } -- longer rides after longAfter fares in a row

Config.Driver.PickupRadius = 15.0   -- how close the cab must stop to call the customer with the horn
Config.Driver.DropRadius = 12.0     -- how close to the destination the cab must stop
Config.Driver.NextFareSeconds = 6   -- pause between two fares
Config.Driver.PickupTimeout = 600   -- seconds to reach a customer before they give up
Config.Driver.TripTimeout = 1500    -- seconds for one ride
Config.Driver.LeaveSeconds = 60     -- out of the driver's seat this long with a customer on board: the customer leaves
Config.Driver.IdleSeconds = 300     -- away from the cab this long: the shift ends
Config.Driver.StartCooldown = 60    -- seconds between the start of two shifts
Config.Driver.MaxSpeed = 75.0       -- m/s; a ride finished faster than this allows is refused and reported to rsg-anticheat

-- Phone bookings: a taxi booked in the rsg-phone Taxi app goes to drivers on a shift first. The first one to accept gets it
-- and is paid the passenger's fare. The AI taxi comes when nobody is available or nobody accepts.
-- Config.PlayerDrivers (shared/config.lua) turns this on or off.
Config.Driver.Rides = {
    MaxDistance = 5000.0,  -- metres: only drivers this close to the passenger are asked
    OfferSeconds = 30,     -- how long drivers have to accept
    PickupTimeout = 600,   -- seconds to reach the passenger before the AI taxi is sent instead
    DoneRadius = 40.0,     -- a passenger who gets out this close to the destination pays the full fare
    AcceptCommand = 'taxiaccept',
    AcceptKey = 'G',       -- default key, players can rebind it
}

Config.Driver.Customers = { 'a_f_m_ktown_02', 'a_f_y_indian_01', 'a_f_y_runner_01', 'a_f_y_tourist_02', 'a_f_y_vinewood_04',
    'a_m_m_mexlabor_01', 'a_m_m_soucent_04', 'a_m_y_runner_02', 'a_m_y_soucent_03', 'a_m_y_vinewood_01' }
Config.Driver.Scenarios = { 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_TOURIST_MAP', 'WORLD_HUMAN_TOURIST_MOBILE', 'WORLD_HUMAN_DRINKING' }

Config.Driver.MeterPosition = 'right' -- the on-screen meter: 'right', 'left', 'top-left' or 'top'

-- Discord log (rsg-core webhook channel "taxi").
Config.Driver.LogHire = true
Config.Driver.LogShift = true   -- one entry when a shift ends: fares and earnings
Config.Driver.LogFares = false  -- one entry for every fare
