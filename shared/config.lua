Config = {}

-- The booking screen is opened from the Taxi app in rsg-phone. Set Command to a name (for example 'taxi')
-- to also open it with a command. The phone item is still checked on the server.
Config.Command = false
Config.CancelCommand = 'canceltaxi' -- cancels the current ride (false to disable)

Config.Item = 'phone' -- inventory item that must be carried (keep in line with rsg-phone)
Config.RequireItem = true -- false: no phone item needed
Config.SendReceipt = true -- mail a receipt through rsg-phone when a ride is completed

-- Fare = (base + perKm * km) * class multiplier, limited to min..max. The km is the straight line
-- distance multiplied by routeFactor (roads are not straight).
Config.Pricing = { base = 25, perKm = 18, min = 40, max = 2500, routeFactor = 1.35 }
Config.MinDistance = 300.0 -- metres: closer destinations are refused (just walk)
Config.MaxDistance = 12000.0 -- metres
Config.MaxRoadGap = 250.0 -- a chosen spot further than this from any road is refused

-- The fare is taken when the player gets in the taxi, from the first account that can pay all of it.
Config.PayFrom = { 'cash', 'bank' }
-- When a ride ends early (player gets out, taxi breaks down) the unused share of the fare is paid back.
Config.RefundUnused = true
Config.ArriveRadius = 40.0 -- metres: a ride counts as completed when the player is this close to the destination

Config.RequestCooldown = 10000 -- ms between bookings

-- A booking goes to taxi drivers on a shift first (see shared/driver.lua). The AI taxi comes when no driver is available or
-- nobody accepts. Only ride types with playerDriver = true are offered to them (they drive a normal cab).
-- How far away drivers may be and how long they have to accept is set in Config.Driver.Rides.
Config.PlayerDrivers = true

-- Ride types. label is a locale key. model must exist in the game; drivers are ped models.
Config.Classes = {
    { label = 'class_standard', model = 'taxi', multiplier = 1.0, playerDriver = true, drivers = { 'a_m_m_business_01', 'a_m_y_business_02', 'a_m_m_eastsa_01' } },
    { label = 'class_limo', model = 'stretch', multiplier = 2.5, drivers = { 's_m_m_highsec_01' } },
}

Config.SpawnDistance = { min = 140.0, max = 260.0 } -- the taxi appears on a road this far from the player
-- Multi-storey car parks and anything with a roof have no road for the taxi to reach. When the player is under cover,
-- the taxi waits at the nearest open-air road instead (and a route is shown), and a covered destination is moved to the
-- nearest open-air road. Cover is found with a ray cast upwards.
Config.CarPark = {
    Enabled = true,
    RoofCheck = 30.0, -- metres above the player that count as covered
    MaxWalk = 150.0, -- furthest open-air road the taxi will wait at (otherwise the normal pickup is used)
    NodeSearch = 24, -- how many road nodes are tried, nearest first
    ExtraBoardSeconds = 60, -- more time to walk to the taxi
    -- Fixed pickup points beat the automatic search. Use them for car parks where the automatic one picks a bad street:
    -- { center = vector3(x, y, z), radius = 45.0, pickup = vector3(x, y, z) }  (pickup is a point on the street)
    Points = {},
}

Config.DriveSpeed = 22.0 -- m/s the driver aims for (about 80 km/h)
Config.DrivingStyle = 786603 -- normal driving, obeys traffic rules
Config.IgnoreRedLights = true -- the driver does not stop at traffic lights (still avoids vehicles and pedestrians)
Config.ArrivalDistance = 15.0 -- metres from the player at which the taxi counts as arrived
Config.ArriveStop = 30.0 -- metres from the destination at which the trip ends

Config.PickupTimeout = 240 -- seconds before an unreached booking is cancelled (nothing is charged)
Config.BoardTimeout = 90 -- seconds the taxi waits for the player to get in
Config.MaxRideSeconds = 1800 -- hard limit for one booking
Config.StuckSeconds = 25 -- seconds without moving before the driver is told to try again

Config.Blip = { sprite = 198, color = 5 }

-- Quick destinations in the booking screen (road snapped automatically). Edit freely.
Config.Destinations = {
    { label = 'Los Santos International Airport', coords = vector3(-1037.0, -2737.0, 20.2) },
    { label = 'Legion Square', coords = vector3(195.0, -934.0, 30.7) },
    { label = 'Pillbox Hill Medical Center', coords = vector3(298.5, -584.5, 43.3) },
    { label = 'Mission Row Police Station', coords = vector3(441.0, -982.0, 30.7) },
    { label = 'Del Perro Pier', coords = vector3(-1850.0, -1230.0, 13.0) },
    { label = 'Sandy Shores', coords = vector3(1961.0, 3740.0, 32.3) },
    { label = 'Paleto Bay', coords = vector3(-278.0, 6230.0, 31.5) },
}

-- Discord log (rsg-core webhook channel "taxi"): one entry for each paid ride, when it ends. The driver job has its own switches.
Config.LogRides = true
