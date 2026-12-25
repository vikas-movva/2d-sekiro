# Combat prototype verification

[Watch the live duel](evidence/duel.mp4) · [Opening position](evidence/arena.png) · [Test summary](evidence/graybox.log)

[Watch the white brush trails at full and one-third speed](evidence/trails.mp4).
The close-up shows the three player cuts. The duel recording shows the
enemy swings, thrust and finishing lunge at the normal camera distance.

[Compare sword sizes](evidence/sword-size.mp4) at normal and half speed.
Both fighters now carry a 1.13 m weapon with a 90 cm blade. The [opening
cut](evidence/first-cut.png) reaches the repositioned dummy on the first
active frame. The held combo still hits on frames 30–33, 52–55 and 74–77.
Peak tip travel with the shorter sword was 0.676 m per tick. The damage
arcs still extend beyond the visible blade at maximum range.

[Earlier animation comparison with the original sword](evidence/swings.mp4).
Both recordings use the same held attack, with the player outside target
range to isolate the motion. The active frames remained 30–33, 52–55 and
74–77. The [blade tip trace](evidence/blade-travel.csv) compares the old
and new rigs in local space at 60 Hz, rounded to centimeters. Peak travel
in the continuous chain dropped from 1.38 m to 0.905 m per tick.

The scripted player deflected the cuts, stepped out of the thrust, broke
posture and landed the finisher at tick 420 with 100 HP. Godot recorded
530 frames at 60 fps. This is a fixed-step recording, not a performance
benchmark. See the [render log](evidence/live.log).

| Check | Result |
|---|---|
| [Trails](evidence/trail.log) | 32 checks and a [hosted browser capture](evidence/web-trail.png). Tests across eight attacks cover timing, tip tracking, fade, interruptions, hitstop and pause. The dummy and non-attack actions do not create strokes. |
| [Swings](evidence/swing.log) | 32 checks. Both swords measured 1.13 m on 1.83 m actors. The three player cuts hit on tick 6. Enemy cuts hit on ticks 18, 18 and 28. Planted foot samples moved at most 1.7 mm in rig space. Attacks entered from idle, running, guarding and deflecting stayed below 1 m of tip travel per tick in the sampled startups. |
| [Animation](evidence/animation.log) | 10 checks across three 65-bone skeletons. The sampled state changes had zero instantaneous joint displacement. A foot moved 0.33 m in the moving guard sample. A temporary negative control expecting 66 bones returned exit code 1. |
| [Core](evidence/core-final.log) | 16 checks including the deflect boundary, no chip, hitbox timing, dash travel, posture recovery and dummy finish. |
| [Duel](evidence/duel.log) | Five scenarios. Deflecting and sidestepping won at tick 405. Blocking, poking and sidestepping won at 1,508. The recording includes 15 additional setup ticks. |
| [Controller](evidence/controller.log) and [lock](evidence/lock.log) | 11 simulated input checks and 14 targeting checks passed. [R3 lock](evidence/lock.png), [right flick](evidence/cycle.png) and [keyboard cycle](evidence/lock-keys.png) also worked on the hosted export. |
| [Linux](evidence/linux.log) | The x86-64 release [rendered the new arena](evidence/linux.png). Wayland warned that window icons are unsupported. |
| [Web](evidence/web.log) | Chromium ran single-threaded WebGL 2 on plain HTTP. [Keyboard attack](evidence/web-hit.png) finished the dummy. On private HTTPS the live pack matched the export byte for byte. [Guard](evidence/pad.png) and [pause](evidence/pad-pause.png) worked with the simulated Gamepad API. |

[Build sizes](evidence/sizes.log) include 594,568 bytes of game data per release. Linux and Web ZIPs are 30,924,085 and 10,236,704 bytes respectively.

The transition checks measure pose continuity at the switch. They do not
guarantee perfect foot placement, blade contact or velocity continuity.
The current build uses blended in-place strides and code-defined hitboxes.
Physical controllers and the Mac browser were not tested directly.
