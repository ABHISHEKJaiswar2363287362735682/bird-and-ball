# Automatic graphics: what was tested (version 1.5.0)

No real phone was available. Frame times below come from a computer without a graphics card, so only compare the levels with each other; they say nothing about the speed on a phone.

## The four levels, 1080×1920, same ride

| Level | Time per picture (middle value) | Share of full resolution | Draw calls | Triangles | Graphics memory |
|---|---|---|---|---|---|
| Low | 94 to 108 ms | 59% | 188 to 201 | 0.14 to 0.26 million | 117 to 120 MB |
| Medium | 155 to 185 ms | 71% | 278 to 322 | 0.30 to 0.41 million | 141 to 146 MB |
| High | 624 to 778 ms | 96% | 369 to 407 | 0.59 to 0.94 million | 252 to 256 MB |
| Ultra | 722 to 953 ms | 100% | 376 to 403 | 0.96 to 1.63 million | 263 to 271 MB |

Rooftops and Spring Melt, two pictures each.

## On Android 15 (emulator, 3 GB, no graphics card)

The real `quality.gd` and save script ran in a small test app; the full game is too heavy for this emulator. The app was told that it draws 60 pictures a second and may use High, to see every step.

| Step | Result |
|---|---|
| Fresh install | Auto, saved as Auto |
| Real speed (about 13 fps) | resolution lowered from 77% to 55% |
| 25 s of full speed, then a new ride | Medium to High |
| Android reports "severe" heat | High to Medium, 25 s later to Low |
| Heat gone for 45 s, then a new ride | back to High |
| App closed and started again | starts with the saved level |
| Memory | 2977 MB read correctly; limit for this device is Low |

Found there and fixed: the engine reports no memory size on Android, so up to 1.4.0 the memory limit for the levels did nothing.

## Automatic checks

`tests/run.sh`, part `speed`: 25 graphics chips and memory sizes, slow and fast phones, heat, memory, manual levels, the warning, the way back to Auto.

## Still to do on real phones

One low-end, one mid-range and one high-end phone: play two rides on Auto, open Settings, note the level and fps shown under Graphics.
