# rsg-taxi documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
A taxi service with an AI driver and a taxi driver job for players. The passenger books from the Taxi app in rsg-phone, and a driver (a player on a shift, or an NPC) picks them up and drives them to the chosen destination. The server owns the money and the booking; the client only drives the vehicle.

## Requirements
rsg-core 2.11.3 or newer (job `taxi`), rsg-inventory (phone item check). Optional for the driver job: rsg-target (without it a marker and the E key are used), rsg-fuel, rsg-economy, rsg-anticheat, rsg-reputation. rsg-phone for the Taxi app and the mailed receipt (the receipt is skipped when rsg-phone is not running).

## Files
`client/main.lua` and `server/main.lua` hold the booking and the AI ride, `client/driver.lua` and `server/driver.lua` the driver job. The two server files share the table `Taxi`. The page has the booking screen (`html/app.js`) and the driver's meter (`html/meter.js`).

## How an AI ride works
1. **Choose a destination.** The booking screen offers the pause map (waypoint), the player's existing waypoint, or `Config.Destinations`. The spot is snapped to the nearest road (refused when none is within `MaxRoadGap`).
2. **Quote.** The server works out the fare from the player's real position: `(base + perKm * km) * class multiplier`, limited to `min..max`. `km` is the straight line distance times `routeFactor`.
3. **Request.** The server checks the phone item, that the player is alive and on foot, the distance (`MinDistance` to `MaxDistance`), that one account can pay the fare and the booking cooldown. Only one booking per player.
4. **Pickup.** A taxi spawns on a road `SpawnDistance` away and drives to the player (it follows if the player moves). It honks on arrival and waits `BoardTimeout` seconds. The doors are kept unlocked, and a help prompt lets the player press the pickup key (E) to be walked into a free seat. Nothing is charged until the player is in the taxi.
5. **Board.** When the player sits in the taxi the server takes the fare from the first account in `PayFrom` that can pay all of it.
6. **Trip.** The driver drives to the destination (route shown on the map). The trip ends within `ArriveStop` metres of it and the player is let out.
7. **Finish.** The driver leaves and the taxi is removed once it is out of sight. A completed ride mails a receipt.

## Car parks and covered places
`Config.CarPark`: `Enabled`, `RoofCheck` (metres above the player that count as covered, checked with a shape test, and any interior counts too), `MaxWalk` (furthest open-air road node the taxi will wait at), `NodeSearch` (road nodes tried nearest first), `ExtraBoardSeconds` and `Points` (`{ center, radius, pickup }`, checked before the automatic search). When the player is covered, the pickup becomes the nearest road node with open sky, a route blip is shown, the taxi counts as arrived once it has stopped within 10 m of that node, and the boarding time grows. A chosen destination or a spawn point that is covered is moved to or skipped for open-air road. If no open-air road is within `MaxWalk`, the normal pickup is used.

## Refunds
When a ride ends before the destination (player gets out, taxi breaks down or is stuck, player cancels, server limit) the server refunds `fare * remaining distance / total distance` to the account it came from. The remaining distance is measured from where the player actually is, so a client cannot claim a refund for a ride it has already had. A player within `ArriveRadius` of the destination gets no refund. Set `RefundUnused = false` to turn refunds off.

## Taxi driver job: a shift
| Stage | What happens |
|---|---|
| `wait` | Dispatch sends a customer `NextFareSeconds` after the last one, once the driver sits in the cab |
| `pickup` | The customer waits at one of `Config.Driver.Pickups`. The driver stops within `PickupRadius` and uses the horn |
| `trip` | The customer is on board. The driver stops within `DropRadius` of the destination |

A shift ends when the driver ends it, changes job, is knocked out, wrecks the cab or stays away from it for `IdleSeconds`. The cab is removed 6 seconds later (at once on logout).
A customer is lost, and the run of fares starts again, when they are killed, when the pickup takes longer than `PickupTimeout`, when the ride takes longer than `TripTimeout`, or when the driver is out of the seat for `LeaveSeconds` with the customer on board.

## Phone bookings for player drivers
`Config.PlayerDrivers` switches this, and `playerDriver = true` on a ride type in `Config.Classes` says which types are offered (Standard by default). Every driver at the wheel of their cab, within `Rides.MaxDistance` of the passenger and without a customer on board is asked. `/taxiaccept` (key `Rides.AcceptKey`) takes it, but not while a page such as the phone is open; a street customer who was still waiting is dropped without breaking the run of fares.
Stages: `ride_pickup` (the route follows the passenger) and `ride_trip`. The server sees by itself when the passenger sits in the cab (they pay then) and when the cab stands at the destination.
The AI taxi is sent, at the same fare, when nobody accepts within `OfferSeconds` or when the driver leaves the cab for `LeaveSeconds`, ends the shift or needs longer than `PickupTimeout` before pickup. Once the passenger has paid, an early end splits the fare by distance covered; within `DoneRadius` of the destination it counts as completed. Ledger reasons: `transfer:taxi` and `refund:taxi`. Phone bookings have no tip and do not count towards the run of fares. They use the same Discord entry and receipt as AI rides, with the driver's share added.
The passenger pays from the first account in `PayFrom` that can pay all of it. The unused share is always paid back on these rides, whatever `RefundUnused` says, and all of it when the driver logs out. `/canceltaxi` and the Cancel button work the whole time.

## Driver pay
- Fare: `base + perKm * km`, where `km` is the straight line from pickup to destination times `routeFactor`.
- Tip at the start of a ride: `Tip.base + Tip.perFare * fares in a row` (at most `Tip.maxStreak`).
- Tip losses are shares of that starting tip: `slowLoss` every `slowSeconds`, `damage` by the body damage taken within a second, `rollLoss` when the cab ends up on its side or roof. The shares are the game's own.
- rsg-economy's fare multiplier is applied to both. Ledger reason: `job:taxi`.
- With the default settings a ride pays roughly $30 to $60. The wage per payday is set in rsg-economy `Config.Payroll.Wages.taxi`.
- After `Trip.longAfter` fares in a row, longer rides (up to `Trip.longMax` metres) are offered too.

## Reputation
Needs rsg-reputation (optional: without it the job works the same and gives no reputation). The points go to its Citizen track and show in its history. Its daily limit of 250 points a track applies to all sources together.
- Dispatch customer brought to the destination: `fare` (2).
- Phone booking brought to the destination: `ride` (2). A ride that ends early gives none.
Points are only given after the pay went through. Change them in `Config.Driver.Reputation`, or set it to `false` for none.

## Configuration
`shared/config.lua`:
| Option | Purpose |
|---|---|
| `Command`, `CancelCommand` | Optional command that opens the booking screen; command that cancels the ride |
| `Item`, `RequireItem` | Phone item needed (checked on the server) |
| `SendReceipt` | Mail a receipt through rsg-phone |
| `Pricing` | `base`, `perKm`, `min`, `max`, `routeFactor` |
| `MinDistance`, `MaxDistance`, `MaxRoadGap` | Distance limits in metres |
| `PayFrom`, `RefundUnused`, `ArriveRadius` | Payment accounts (in order), refunds, completion radius |
| `RequestCooldown` | Milliseconds between bookings |
| `Classes` | Ride types: locale key `label`, vehicle `model`, `multiplier`, driver ped models |
| `SpawnDistance`, `DriveSpeed`, `DrivingStyle`, `IgnoreRedLights` | Where the taxi appears and how it drives; `IgnoreRedLights` clears the stop-at-lights flag (the driver still avoids vehicles and pedestrians) |
| `ArrivalDistance`, `ArriveStop` | Metres from the player / destination that count as arrived |
| `PickupTimeout`, `BoardTimeout`, `MaxRideSeconds`, `StuckSeconds` | Time limits in seconds |
| `Blip` | Taxi blip sprite and colour |
| `Destinations` | Quick destinations in the booking screen |

Driver job, `shared/driver.lua` (all under `Config.Driver`):
| Option | Purpose |
|---|---|
| `Enabled` | `false`: no depot and no job, only the AI taxi |
| `Job`, `Grade`, `OpenHiring` | Job name in rsg-core, grade for new drivers, and whether anyone may sign up at the depot |
| `Depot`, `DepotDistance`, `Bays` | Where players sign up and where cabs appear (a bay with a vehicle within 3 m is skipped) |
| `Cab`, `Blip`, `UseTarget`, `Command` | Cab model, plate letters and fuel; depot blip; rsg-target; shift command |
| `Fare`, `PayTo`, `Tip` | Pay (see above) |
| `Reputation` | Reputation points (see above) |
| `Pickup`, `Trip` | Distances of the customers and rides on offer |
| `PickupRadius`, `DropRadius` | How close the cab must stop |
| `NextFareSeconds`, `PickupTimeout`, `TripTimeout`, `LeaveSeconds`, `IdleSeconds`, `StartCooldown` | Timers in seconds |
| `MaxSpeed` | Fastest believable average speed in m/s |
| `Rides` | Phone bookings: distance, times, accept command and key |
| `Customers`, `Scenarios` | Ped models and what they do while waiting |
| `MeterPosition` | `right`, `left`, `top-left` or `top` |
| `LogHire`, `LogShift`, `LogFares` | Discord log switches |

`shared/locations.lua` holds `Config.Driver.Pickups` (position and heading) and `Config.Driver.Dropoffs`, taken from the game's own taxi work script.

## Client exports
`Open()`, `Close()`, `IsRiding()`, `IsOnShift()`. Event `rsg-taxi:client:open` also opens the booking screen.

## Server exports
`IsRiding(src)`: true while the player has a booking. `IsOnShift(src)`: true while the player drives a shift. `GetDrivers()`: server ids of everyone on a shift. The last two do not exist when `Config.Driver.Enabled` is false.

## Commands
`/canceltaxi` cancels the current ride. `Config.Command` (off by default) opens the booking screen.

`/taxishift` starts a shift at the depot and ends it anywhere (`Config.Driver.Command`). `/taxiaccept` (key G) accepts a phone booking (`Config.Driver.Rides`).

## Database
None. Nothing to import. A shift is not kept after a logout or restart.

## Security
The destination, ride type and money are checked on the server for every request: the phone item, state of the player, distance, funds, cooldown and one booking at a time. The pickup position is read on the server, the fare is taken on the server and refunds are worked out from the player's server-side position. The client chooses a preset by number, never a price. Callbacks are rate limited by rsg-core.

Driver job: position, job, cab, driver's seat and stage are checked on the server for every step. The client sends no positions, amounts or ids. A fare is closed before it is paid, so it cannot be paid twice. A ride that ends faster than `MaxSpeed` allows is not paid and is reported to rsg-anticheat (`taxi_fare`). Signing up and starting a shift need the player at the depot, and shifts have a cooldown.

## Notes
- The pause map must be reachable for "Choose on map"; the other two ways work without it.
- Vehicles and drivers are created by the player's game, so a taxi can only exist while that player is connected; it is removed on logout and when the resource stops.
- Check in game: the parking bays and the depot point, that customers can reach the cab at the pickup points, and that the meter does not cover other parts of your HUD.
- Languages: en, de, el, es, fr, ja, nl, pl, pt-br, ro.

## Discord log
Uses the shared webhook system of rsg-core, channel `taxi`. Set `set rsg_webhook_taxi "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Each paid ride when it ends: distance, fare, refund, account and how it ended. Turn it off with `Config.LogRides = false`.
Driver job events: `hire`, `shift`, `fare` (`Config.Driver.LogHire`, `LogShift`, `LogFares`).
Entries are embeds with the player, character, job, Discord mention, license and position. Use `/webhooktest taxi` to check it. See the rsg-core DOCS.md for every option.

## Changes in 1.2.1
- The screen keeps push-to-talk working while open.

## Colour blindness
Good and bad states use a teal and an orange (and a vermillion for solid buttons with white text) instead of green and red, so they stay apart for red-green colour blindness. State is also shown by a sign, symbol, label or position, not by colour alone. A low tip on the meter has an orange colour, a down arrow and a shorter bar.

## Notifications (1.3.0)
Messages to the player now use rsg-core's notification system (needs rsg-core 2.11.0 or newer): each one has a type (info, success, warning or error) and, where it helps, an icon, and players can review them with `/notifications` or silence the quiet ones with `/dnd`. No settings or behaviour changed.

## 1.3.1: fixes

- The close button has a label. New text key `close`.

## 1.4.1: limousine fix
The limousine could never be booked because its driver used a ped model that does not exist. It now uses `s_m_m_highsec_01` (a man in a suit). A wrong model name in `Config.Classes` is now printed in the F8 console.

## 1.5.0: taxi driver job included
The separate resource rsg-taxijob is now part of rsg-taxi. Remove `rsg-taxijob` from your resources folder and server.cfg: running both gives two depots. Its settings moved to `shared/driver.lua` (`Config.Driver`), its Discord entries to the channel `taxi`, and its exports `IsOnShift` and `GetDrivers` to rsg-taxi. Needs rsg-core 2.11.3 or newer.

## 1.5.1: cab engine
The company cab's engine now starts when the driver sits down, and when they accelerate with the engine off (not when the tank is empty or the cab is wrecked).

## 1.6.1: fixes

- A booking is no longer looked up at a cab that has been removed.
- Code cleaned up.

## 1.6.3: fixes

- The check on running rides no longer copies the whole character record.
- Code cleaned up.

## 1.7.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## 1.7.2: economy
The refund of a ride with a player as the driver uses `transfer:taxi_back`, because the fare was a transfer. The AI taxi still uses `refund:taxi`.

## 1.7.3: automatic balance
The price of the AI taxi does not follow the automatic balance of rsg-economy 1.4.0, which can change what taxi drivers earn from their customers.
