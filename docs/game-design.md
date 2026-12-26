# Technical slice

## Test scene and movement

Use goose-moves’ `scenes/primitive_test_level.tscn` as the layout for the multiplayer map. Keep useful movement fixtures and add spawn points, a test launch impulse, and room to exercise combat. Use neutral geometry and placeholder actors. For the proposed MIT release, recreate the fixtures and behavioral tests unless compatible reuse rights are established. [goose-moves test scene](https://github.com/IzalithSky/goose-moves/blob/main/scenes/primitive_test_level.tscn) · [Source decisions](source-decisions.md#mit-release-plan)

- Cover Q3 (`VQ3`) and CPM-style (`WARSOW_CLASSIC`) movement. The flight, mixed-flight, and N64-style platformer controllers are outside the slice.
- Use the goose-moves Q3 math, controller behavior, and engine assumptions suites as regression references. Carry forward the relevant CPM cases for features enabled in the test map. [goose-moves test suites](https://github.com/IzalithSky/goose-moves/tree/main/tests)
- Cap horizontal speed gained from air strafing and bunnyhopping, including across landing and takeoff. At or above the cap, input can steer or brake. External impulses can raise speed above the cap, with normal friction and collisions still applying. Apply the same cap and impulse order during server simulation and client replay.
- Held crouch lowers the camera and the collision hull while keeping the feet at the same height. Grounded crouch movement uses a quarter of normal wish speed. Standing requires clearance above the player.
- VQ3 requires a release between jumps. A fresh press held before landing can jump on the first grounded tick. CPM allows continuous held jumps. Both profiles run along walkable slopes at surface speed and slide down steep faces under gravity.

## Combat fixtures

- Provide semi-auto hitscan, semi-auto projectile, and melee attacks. Fire one shot per press for each semi-auto attack. Aim through the crosshair and resolve the attack from the weapon muzzle below the eye line. The first-person weapon and projectile presentation share that muzzle offset. When the crosshair hits something closer than the barrel tip, resolve the attack from the grip so the shot can reach it. Cover in the firing path blocks the attack.
- Run one melee AI that approaches and attacks in reach, and one ranged AI that attacks from a distance. Both run on the server.
- Every valid hit deals its full configured damage, regardless of whether the attacker or target is a player or AI. Keep the fixture free of teams and mode rules.

Magazine and reload systems are deferred. The later ammo design tracks each detachable magazine by ID, compatibility type, capacity, and rounds remaining. A partially used magazine retains its rounds when swapped. The [Unity roster](prototype-roster.md) records weapon and enemy archetypes for later work.

## Menus

| Entry | Behavior |
| --- | --- |
| Main menu | Singleplayer, Host, Join, Key Bindings, Settings, and Exit Game |
| Host and Join | Host starts an authoritative session and enters it. Join connects to a server by address and remembers the last address locally. Both load the test map. |
| Singleplayer | Runs the same authoritative simulation locally with one player and no remote peers. |
| Game menu | Resume, Key Bindings, Settings, Leave Session, and Exit Game. Opening a menu during multiplayer leaves the server simulation running. |
| Key Bindings | Save two inputs per action locally. Both slots accept keys, mouse buttons, and mouse scroll. Space and wheel down jump by default. |
| Settings | Save the default and held zoom horizontal FOV locally. Right mouse zooms while held by default. |
| Escape | Open or close the game menu, back out of a submenu, cancel a connection, or exit from the main menu. |
