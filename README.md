# rsg-taxi

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

Book a taxi from the phone and ride to a destination you choose on the map, or work as a taxi driver yourself. Standard bookings go to player drivers on a shift first; the AI taxi comes when none takes it.

- Open the **Taxi** app in rsg-phone (the app only shows while rsg-taxi is running).
- Choose the destination: **Choose on map** opens the pause map (place a waypoint, close the map), **Use my map waypoint** takes the waypoint you already have, or pick one of the **popular destinations**.
- Pick a ride type (Standard or Limousine), check the fare, press **Request taxi**.
- A taxi with a driver spawns on a road nearby and drives to you. Get in (walk up and use your enter key, or press **E** when the prompt shows), and the fare is paid (cash first, then bank). The driver takes you to the destination and stops there.
- If you get out early or the taxi breaks down, the unused share of the fare is refunded. A receipt is mailed to your phone when the ride is completed.

## Install
1. Requires rsg-core 2.11.3 or newer (it adds the `taxi` job) and rsg-inventory. rsg-phone is needed for the Taxi app and the receipt. rsg-target, rsg-fuel, rsg-economy and rsg-anticheat are used when they run. Add `ensure rsg-taxi` to server.cfg after them.
2. No database tables and nothing to import.
3. If you keep your own rsg-core config, add this to `Config.Jobs`: `taxi = { label = 'Taxi Driver', grades = { [0] = 'Driver' } },`
4. rsg-phone in this framework already has the Taxi app. If you use another copy of rsg-phone, its `client/main.lua`, `html/app.js` and locales need the same small change.

## Car parks
In a multi-storey car park (or under any roof) the taxi cannot reach you. It waits on the nearest open-air street instead, a route to it is shown on your map, and you get extra time to walk there. A destination inside a car park is moved to the nearest open-air street. Cover is found by a ray cast upwards; `Config.CarPark.Points` can fix the pickup street for a specific car park.

## Use
- Phone > **Taxi**. Cancel from the same screen, or with `/canceltaxi`.
- Optional: set `Config.Command = 'taxi'` to open the booking screen with a command too (the phone item is still needed).

Settings: `shared/config.lua` (prices, ride types, destinations, AI driver), `shared/driver.lua` (driver job: pay, tips, bays, timers) and `shared/locations.lua` (customers and destinations of the job). Language: `setr rsg_locale "en"`.

See DOCS.md for details.

## Taxi driver job
Players sign up at Downtown Cab Co., get a company cab and drive customers around for fares and tips. It follows the game's own taxi work: the same 105 pickup points and 100 destinations, the horn to call the customer, and a tip that depends on how well you drive.

1. Go to the **Downtown Cab Co.** depot (taxi icon on the map) and sign up. This makes taxi driver your working job; switch between jobs with `/jobs`.
2. Choose **Start shift** at the depot. A cab with a full tank appears in a bay outside.
3. Sit in the cab. After a few seconds dispatch sends a customer and the route shows on your map.
4. Stop next to the customer and press the **horn**. They get in.
5. Drive to the destination and stop in the marker. You are paid the fare and the tip.
6. End the shift at the depot, or anywhere with `/taxishift`.

The tip grows with every fare in a row (up to 9). It shrinks for every 30 seconds of the ride, for damage and for rolling the cab.

### Phone bookings
While you wait for dispatch or drive to a street customer, a notification shows bookings from real players: how far away they are and the fare. Press **G** (rebindable) or type `/taxiaccept` within 30 seconds; the first driver gets it. Pick the passenger up, drive to the marker and stop. The fare is paid by the passenger, without a tip. If they get out early you keep the share for the distance covered.

If no driver is near or free, or nobody accepts, the AI taxi comes at the same fare. Limousine bookings always use the AI. Turn phone bookings for drivers off with `Config.PlayerDrivers = false`, or the whole job with `Config.Driver.Enabled = false`.

## Discord log
Uses the shared webhook system of rsg-core, channel `taxi`. Set `set rsg_webhook_taxi "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Each paid ride when it ends: distance, fare, refund, account and how it ended. Turn it off with `Config.LogRides = false`.
From the driver job: new drivers (`Config.Driver.LogHire`), the end of every shift with fares and earnings (`Config.Driver.LogShift`) and, off by default, every fare (`Config.Driver.LogFares`).

## 1.3.1: fixes

- The close button has a label. New text key `close`.

## Reputation (1.6.0)
Every finished fare or phone booking gives a driver 2 points. This is honest work, so it raises the Citizen reputation when rsg-reputation is running. Change it with `Config.Driver.Reputation`.

## 1.6.1: fixes

- A booking is no longer looked up at a cab that has been removed.
- Code cleaned up.

## 1.6.3: fixes

- The check on running rides no longer copies the whole character record.
- Code cleaned up.

## 1.7.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## Notifications (1.3.0)
Messages to the player now use rsg-core's notification system (needs rsg-core 2.11.0 or newer): each one has a type (info, success, warning or error) and, where it helps, an icon, and players can review them with `/notifications` or silence the quiet ones with `/dnd`. No settings or behaviour changed.

## 1.4.1: limousine fix
The limousine could never be booked because its driver used a ped model that does not exist. It now uses `s_m_m_highsec_01` (a man in a suit). A wrong model name in `Config.Classes` is now printed in the F8 console.

## 1.5.0: taxi driver job included
The separate resource rsg-taxijob is now part of rsg-taxi. Remove `rsg-taxijob` from your resources folder and server.cfg: running both gives two depots. Its settings moved to `shared/driver.lua` (`Config.Driver`), its Discord entries to the channel `taxi`, and its exports `IsOnShift` and `GetDrivers` to rsg-taxi. Needs rsg-core 2.11.3 or newer.

## 1.5.1: cab engine
The company cab's engine now starts when the driver sits down, and when they accelerate with the engine off (not when the tank is empty or the cab is wrecked).
