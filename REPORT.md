# Combat prototype verification

[Watch the live duel](evidence/duel.mp4) · [Opening position](evidence/arena.png) · [Test summary](evidence/graybox.log)

The scripted player deflected the cuts, stepped out of the thrust, broke
posture and landed the finisher at tick 420 with 100 HP. Godot recorded
530 frames at 60 fps. This is a fixed-step recording, not a performance
benchmark. See the [render log](evidence/live.log).

| Check | Result |
|---|---|
| [Animation](evidence/animation.log) | 10 checks across three 65-bone skeletons. The sampled state changes had zero instantaneous joint displacement. A foot moved 0.27 m in the moving guard sample. A temporary negative control expecting 66 bones returned exit code 1. |
| [Core](evidence/core-final.log) | 16 checks including the deflect boundary, no chip, hitbox timing, dash travel, posture recovery and dummy finish. |
| [Duel](evidence/duel.log) | Five scenarios. Deflecting and sidestepping won at tick 405. Blocking, poking and sidestepping won at 1,508. The recording includes 15 additional setup ticks. |
| [Controller](evidence/controller.log) and [lock](evidence/lock.log) | 11 simulated input checks and 14 targeting checks passed. [R3 lock](evidence/lock.png), [right flick](evidence/cycle.png) and [keyboard cycle](evidence/lock-keys.png) also worked on the hosted export. |
| [Linux](evidence/linux.log) | The x86-64 release [rendered the new arena](evidence/linux.png). Wayland warned that window icons are unsupported. |
| [Web](evidence/web.log) | Chromium ran single-threaded WebGL 2 on plain HTTP. [Keyboard attack](evidence/web-hit.png) finished the dummy. On private HTTPS the live pack matched the export byte for byte. [Guard](evidence/pad.png) and [pause](evidence/pad-pause.png) worked with the simulated Gamepad API. |

[Build sizes](evidence/sizes.log) include 582,704 bytes of game data per release. Linux and Web ZIPs are 30,913,278 and 10,225,897 bytes respectively.

The transition checks measure pose continuity at the switch. They do not
guarantee perfect foot placement, blade contact or velocity continuity.
The current build uses blended in-place strides and code-defined hitboxes.
Physical controllers and the Mac browser were not tested directly.
