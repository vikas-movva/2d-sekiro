# Ember Court verification

| Pass | Observed result | Evidence |
|---|---|---|
| 1 | Godot 4.8 stable booted headless for 60 frames with four walls and four lantern footprints. | [Boot](evidence/01.log) |
| 2 | The first render exposed an inverted camera. After correcting the camera and sun, the player was visible and right input moved x from −2.0 to −1.13 in the run state. | [Capture](evidence/02.png) · [Run](evidence/02.log) |
| 3 | All 16 final core checks passed. Tick 12 added 30 attacker posture and zero player posture. Tick 13 added 18 player posture with 100 HP intact. The dummy broke at 100 posture and died to the lunge. | [Core checks](evidence/core-final.log) · [Sound peaks](evidence/foley.log) |
| 4 | Five strategies passed. Ignoring the fight after engagement was lethal. Both held and timed guard took 28 thrust damage. Blocking, poking and sidestepping won on tick 1508. Deflecting and sidestepping broke the Warden on 385 and finished on 405 at 100 HP. The rendered test starts later to capture the idle scene and finished on tick 420. | [Simulation](evidence/04.log) · [Live](evidence/live.log) · [Thrust](evidence/peril.png) · [Opening](evidence/opening.png) |
| 5 | Linux x86-64 launched on OpenGL 3.3 Compatibility. Chromium loaded WebGL 2 single-threaded with HTTP 200 and cross-origin isolation off. J felled the post and Escape paused. No browser errors. | [Desktop](evidence/linux.log) · [Desktop capture](evidence/linux.png) · [Browser](evidence/web.log) · [Strike](evidence/web-hit.png) · [Pause](evidence/web-pause.png) |

| Release | Unpacked bytes | ZIP bytes |
|---|---:|---:|
| Linux executable and PCK | 79,561,104 | 34,066,300 |
| Web static files | 36,083,124 | 13,378,923 |

[File sizes](evidence/sizes.log) exclude Godot editor import sidecars. The Pages copy matched the Web export byte for byte. Tested locally on plain HTTP. No external deployment.

## Scope and limitations

The arena is an original 2304-square vector placeholder. The 1024-square atlas uses scripted pigment, shadow and ink panels saved through Blender texture paint mode. Both use code-assisted art in place of freehand brush painting. Blender exports 2,168 triangles for Heron and 2,132 for the Warden. The seven-bone rigs use rigid limb sections. The two combo cuts reuse one authored attack clip. Facing eases with yaw and bank. The posture and damage checks use code-defined arcs and a thrust capsule.

Wayland reported missing window-icon support. It did not prevent rendering or input. Automated verification covers keyboard controls and audio sample peaks. Gamepad hardware and subjective audio balance were not verified. The browser test used software WebGL and establishes functionality, not a frame-rate guarantee.

## Controller follow-up

All [11 simulated controller checks](evidence/controller.log) passed. The Linux release [booted](evidence/controller-linux.log). The private HTTPS server returned HTTP 200 for WebAssembly and the live PCK matched the release byte for byte. Chromium ran the [hosted game](evidence/pad-web.log) with simulated Gamepad API input. Captures show [LB guard](evidence/pad.png) and [Start pause after X finished the dummy](evidence/pad-pause.png). Physical hardware and the Mac browser remain untested. Updated Web and Linux ZIPs are 13,380,342 and 34,067,726 bytes respectively.

## Lock-on playtest

[14 lock checks](evidence/lock.log) passed alongside movement, controller,
combat and duel regressions. In the [hosted browser test](evidence/lock-web.log),
simulated [R3 selected the post](evidence/lock.png), a [right flick selected
the Warden](evidence/cycle.png), and [Z cycled back](evidence/lock-keys.png).
Current web and Linux ZIPs are 13,382,499 and 34,069,882 bytes respectively.
