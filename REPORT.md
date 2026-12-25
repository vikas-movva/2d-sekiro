# Combat prototype verification

[Watch the live duel](evidence/duel.mp4) · [Opening position](evidence/arena.png) · [Test summary](evidence/graybox.log)

[Watch the dash, guard and cuts at full and half speed](evidence/footwork.mp4).
The two-handed sword measures 1.13 m, with 87 cm of blade. The
[opening strike](evidence/first-cut.png) reaches the practice dummy. The
largest tip displacement in the held chain was 0.609 m per tick.

The scripted player deflected the cuts, stepped out of the thrust, broke
posture and finished at tick 378 with 100 HP. The [render log](evidence/live.log)
reports one displayed frame on the inactive host. The harness forced
offscreen draws. [FFprobe](evidence/duel-video.log) counted 488 encoded frames at 60 fps in the
8.13 s duel. This fixed-step capture does not measure real-time performance.

| Check | Result |
|---|---|
| [Handling](evidence/handling.log) | 28 checks. Each direction travelled 2.55 m. Movement per tick rose from 0.046 m to 0.176 m and settled to 0.028 m. The largest sampled rear grip error was 1 mm. |
| [Exchanges](evidence/exchanges.log) | 14 checks. [Opening](evidence/punish.png) and [stagger](evidence/stagger.png) captures show the health bar shrinking. The first hit took 8 HP and interrupted recovery. |
| [Trails](evidence/trail.log) | 35 checks and a [hosted browser capture](evidence/web-trail.png). Tests across nine attack clips cover timing, tip tracking, fade, interruptions, hitstop and pause. The dummy and non-attack actions do not create strokes. |
| [Swings](evidence/swing.log) | 32 checks. Both swords measured 1.13 m on 1.83 m actors. The three player cuts hit on tick 6. Enemy cuts hit on ticks 18, 18 and 28. Planted foot samples moved at most 4 mm in rig space. Attacks entered from idle, running, guarding and deflecting stayed below 1 m of tip travel per tick in the sampled startups. |
| [Animation](evidence/animation.log) | 10 checks across three 65-bone skeletons. The sampled state changes had zero instantaneous joint displacement. A foot moved 0.36 m in the moving guard sample. A temporary negative control expecting 66 bones returned exit code 1. |
| [Core](evidence/core-final.log) | 17 checks including the deflect boundary, no chip, hitbox timing, dash travel, posture recovery and dummy finish. |
| [Duel](evidence/duel.log) | Five scenarios. Deflecting and sidestepping won at tick 363. Blocking, poking and sidestepping won at 938. The recording includes 15 additional setup ticks. |
| [Controller](evidence/controller.log) and [lock](evidence/lock.log) | 11 simulated input checks and 14 targeting checks passed. [R3 lock](evidence/lock.png), [right flick](evidence/cycle.png) and [keyboard cycle](evidence/lock-keys.png) also worked on the hosted export. |
| [Linux](evidence/linux.log) | The x86-64 release [rendered the new arena](evidence/linux.png). Wayland warned that window icons are unsupported. |
| [Web](evidence/web.log) | Chromium ran single-threaded WebGL 2 on plain HTTP. [Keyboard attack](evidence/web-hit.png) finished the dummy. On private HTTPS the live pack matched the export byte for byte. [Guard](evidence/pad.png) and [pause](evidence/pad-pause.png) worked with the simulated Gamepad API. |

[Build sizes](evidence/sizes.log) include 584,424 bytes of game data per release. Linux and Web ZIPs are 30,913,430 and 10,226,046 bytes respectively.

The transition checks measure pose continuity at the switch. They do not
guarantee perfect foot placement, blade contact or velocity continuity.
The current build uses blended in-place strides and code-defined hitboxes.
Physical controllers and the Mac browser were not tested directly.
