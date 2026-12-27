# Game improvement audit, version 1.3.0 to 1.4.0

Made by reading the project, running it and looking at pictures from real rides. "Tested" means tested on a computer: headless test runs, and pictures drawn by the phone renderer (Vulkan mobile and OpenGL compatibility) in software. **Nothing here has been run on a real phone.**

## What the project is

| Area | State found |
|---|---|
| Engine | Godot 4.7.2, GDScript. Forward Mobile (Vulkan), falls back to OpenGL Compatibility on old phones |
| Main scene | One scene wired by `scripts/game_manager.gd`; the world is built in code, section by section, on worker threads |
| Player | Seven riders: two anime riders (`tools/make_kids.py`) and five animals; poses blended in `rider_model.gd` |
| Physics | Own tube physics in `player_tube.gd`; builders write the same boxes that the physics reads |
| Water | `tools/shaders/flow.gdshader`, wake in `water_fx.gd`, falls in `fall.gdshader` |
| Camera | `follow_cam.gd`, third person |
| Places | Twelve, from flooded city to snow pass, sea and dunes, joined by dark pipes |
| Creatures | Five dragons on a shared 39-bone rig, colossi, worms, serpent, stalkers, whale, jelly |
| Sound | Own set of effects, music and one ambience per place, no licensed third-party music |
| Saving | On the device only (`save_system.gd`) |
| Ads and consent | Own plugin `addons/frost_ads` with Google's ads and consent SDKs; test units unless the owner enters IDs in `release.cfg` |
| Android | API 24 to 36, portrait; permissions: internet, network state, vibrate, plus the ones Google's ads SDK adds (advertising ID, wake lock, foreground service) |

## Problems found

| # | Problem | Where | Cause | Fix | Check |
|---|---|---|---|---|---|
| 1 | Screen filled by a brown surface at about 754 m | `player_tube.gd`, `planner.gd` | The camera was not at fault. A high jump carried the rider through the house front **above** its 3.6 m doorway; the camera stayed outside, facing the wall | A flight toward a house, passage, barn or hall is bent down through the opening. Sections now know the height of their doorway | Pictures at 726 to 772 m on two routes; rides of about 2 km in several places with no wall crossed and no filled picture |
| 2 | Low logs and pipes swing between camera and rider after ducking | `world_gen.gd` | They stayed in place behind the rider | They drop away as soon as they are passed | Test part `cam` |
| 3 | Missed ducks fill the lens | `world_gen.gd` | Removed only 3.2 m behind the rider | Removed at 1.3 m | Test part `cam` |
| 4 | Rider's head in tunnel ceilings; falls through gates and bridges after a dragon ride | `player_tube.gd` | Ceiling measured to the tube, not to the head; gates had no height | Head height respected; the flight passes over or under | Test part `cam` |
| 4b | Camera cuts through a pipe rack or a barn lintel for one frame after a jump | `follow_cam.gd` | It sank only at a limited speed, and rose again while still inside the doorway | Firm sloped limit under beams and doorways | 16 rides of about 2 km in and after Frost Valley and Rooftops: none left |
| 5 | White streaks dominate the water | `flow`, `wake`, `speed`, `lens` shaders | Four things at once: foam repeated in rows, two solid white wake bands, thick white speed lines over the water, strong blur on Ultra | Foam in uneven patches, thinner near the camera; V-shaped wake with clear water in the middle; fine lines at the sides only; 40 % less blur | Before and after pictures in several places |
| 6 | One side of the water solid white under a low sun | `flow.gdshader` | The sun's mirror image was one disc about 40 degrees wide | A narrow path of separate glints | Ironworks pictures at 100, 283, 726 and 741 m |
| 7 | Straight line where two kinds of water meet | `zones.gd` | Each section drew its own water up to a hard edge, waves did not match | The new water fades in with a ragged edge; depth and waves carry on across the join | Undercroft pictures at 81, 85 and 88 m |
| 8 | Great wave of Tide Isles nearly all white, tube sinks into it | `wild.gd`, `flow.gdshader` | The wave took the sea just below it for an obstacle and foamed all over; it also rippled on its own | Contact foam and ripple off for that wave | Pictures at 286, 335 and 371 m |
| 9 | White slab when flying over a waterfall | `fall.gdshader` | The curtain was solid right at the lens | See-through within 9 m of the camera | Undercroft pictures at 170 and 174 m |
| 10 | Wake ignored steering | `water_fx.gd` | Same shape at all times | The outer crest rears up in a turn | Pictures |
| 11 | HUD was loose text on the picture | `game_ui.gd` | No plates, the word "ducks", messages hard to read on clouds | Slanted plates, duck badge, bar toward the best distance, band behind messages | Four screen shapes from 9:20 to 16:10 |
| 12 | Few obstacles that move or change | `zones.gd` | Only falling rocks, turning arms, drifting platforms | Swinging gate and collapsing footbridge in seven places, checked by `guard.gd`; a way of at least 2.2 m stays open | Placement and route tests |
| 13 | Light still changing after leaving the pipe between two places | `planner.gd` | Change began 22 m before the exit | Begins 34 m before; the next place's snow or petals already blow into the pipe | Pictures at 775 to 817 m |

## Looked at and left alone

- Rider: riding, boosting, turning, rising, falling, landing, hit, ducking, cheering and waving poses exist, as do blinking, looking and swinging hair and scarf.
- Dragons and other creatures: skeleton, shadows, entrances, marked attacks, riding and leaving exist and have their own tests.
- Quality levels Low, Medium, High and Ultra, automatic choice and frame-rate control exist. The new water details that cost extra texture reads are left out on Low.
- Ads: never during a ride, frequency limits, consent before any request, age question. Nothing was changed. No new permissions, no tracking, no new data.

## Camera check tool

Start with `-- --qa --camdebug` to see on screen what blocks the view and which wall the rider passed. `tests/test.gd --part=cam --zone=N --seed=N` rides about 2 km with awkward jumps and fails on any crossed wall or filled picture; `--see=750,755 --pic=PATH` saves pictures at chosen places.

## Still missing

- A run on real phones: frame rate, heat, touch feel, display cut-outs.
- Real AdMob IDs, a published privacy policy address, the Data safety form and an upload key. Only the owner can supply these; see `google-play-release-checklist.md`.
- Ads and Google's consent form were not shown on a device.
- On Ultra the elder dragon blocks more of the route than the test allows for part of its fight. High and below pass.
