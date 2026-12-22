# rsg-taxi documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
An AI taxi service. The player books from the Taxi app in rsg-phone, a driver NPC in a taxi drives to them, picks them up and drives them to the chosen destination. The server owns the money and the booking; the client only drives the vehicle.

## Requirements
rsg-core, rsg-inventory (phone item check). rsg-phone for the Taxi app and the mailed receipt (the receipt is skipped when rsg-phone is not running).

## How a ride works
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

## Client exports
`Open()`, `Close()`, `IsRiding()`. Event `rsg-taxi:client:open` also opens the booking screen.

## Server exports
`IsRiding(src)`: true while the player has a booking.

## Commands
`/canceltaxi` cancels the current ride. `Config.Command` (off by default) opens the booking screen.

## Database
None. Nothing to import.

## Security
The destination, ride type and money are checked on the server for every request: the phone item, state of the player, distance, funds, cooldown and one booking at a time. The pickup position is read on the server, the fare is taken on the server and refunds are worked out from the player's server-side position. The client chooses a preset by number, never a price. Callbacks are rate limited by rsg-core.

## Notes
- The pause map must be reachable for "Choose on map"; the other two ways work without it.
- Vehicles and drivers are created by the player's game, so a taxi can only exist while that player is connected; it is removed on logout and when the resource stops.
- Languages: en, de, el, es, fr, ja, nl, pl, pt-br, ro.

## Discord log
Uses the shared webhook system of rsg-core, channel `taxi`. Set `set rsg_webhook_taxi "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Each paid ride when it ends: distance, fare, refund, account and how it ended. Turn it off with `Config.LogRides = false`.
Entries are embeds with the player, character, job, Discord mention, license and position. Use `/webhooktest taxi` to check it. See the rsg-core DOCS.md for every option.

## Changes in 1.2.1
- The screen keeps push-to-talk working while open.

## Colour blindness
Good and bad states use a teal and an orange (and a vermillion for solid buttons with white text) instead of green and red, so they stay apart for red-green colour blindness. State is also shown by a sign, symbol, label or position, not by colour alone.

## Notifications (1.3.0)
Messages to the player now use rsg-core's notification system (needs rsg-core 2.11.0 or newer): each one has a type (info, success, warning or error) and, where it helps, an icon, and players can review them with `/notifications` or silence the quiet ones with `/dnd`. No settings or behaviour changed.

## 1.3.1: fixes

- The close button has a label. New text key `close`.
