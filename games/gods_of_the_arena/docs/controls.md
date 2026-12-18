# Human controls

Settings → Controls provides two bindings for each action. Click a binding,
then press a keyboard key or mouse button. Escape cancels capture, Backspace
clears the selected binding, and Reset bindings restores the defaults.
Assigning an occupied button clears its previous assignment. Settings are
saved locally with Save and Back.

| Action | Default bindings |
| --- | --- |
| Select / left click | Left mouse, Z |
| Drag camera / middle click | Middle mouse, X |
| Order / right click | Right mouse, C |
| Attack move | A |
| Stop movement and queued actions | S |
| Abilities | Q, W, E, R |
| Item slots beside abilities | F, G |
| Open shop | B |
| Action camera (watch / replay only) | V |
| Follow own hero while held; release for free camera | Space |
| Pause watch / replay playback | Space |
| Cancel targeting / game menu | Escape |
| Debug menu | F2 |
| Fullscreen | F11 |
| Pan camera | Arrow keys |
| Zoom | Mouse wheel, = and - |
| Upgrade ability / add to selection | Left or right Shift |
| Select-all modifier | Left or right Control, with Attack move |
| Toggle shading | T |
| Show occluded characters | O |
| Performance trace | F1 |

F2 groups Graphics, Networking, Post-processing, and Water controls in one
debug window. Post-processing adjusts ambient occlusion radius, intensity,
bias, edge sharpness, character shading, and shadow tint for the current
match. Reset tuning restores the arena defaults. Graphics includes the
character shading and occluded-character silhouette switches.

Settings → Display has an Ambient occlusion switch, enabled by default.
Its saved value also controls the Enabled switch under Post-processing.
The old default F1/F2 debug shortcuts migrate automatically; custom
bindings remain unchanged.

Z, X, and C perform mouse actions at the pointer's current position. Hold X
and move the pointer to drag the camera. Hold A for repeated attack moves;
releasing it leaves one attack move armed. Double-tap an item binding to
self-use a potion or return home with a portal scroll.

In human play, ordinary left-click only inspects a unit; it never attacks.
Right-click moves your own hero or attacks a hostile target without changing
that inspection. A followed by a ground click issues attack-move; an armed
click on an enemy attacks it. Holding Space follows your own hero, regardless
of the inspected unit; releasing Space immediately restores free camera.
Space does not pause human matches or drafts. Clicking your own portrait
recenters once rather than latching follow.

B opens the shop; holding or pressing it again leaves the shop open. Click
the shop's Close button to dismiss it. Escape can cancel a shop drag or sell
popup, but keeps the shop open. Outside the shop, Escape cancels armed
targeting before opening the menu. Cooldown
abilities cannot enter targeting mode or queue a cast; ready aimed and self
abilities retain their normal behavior. Chat, shop, draft and match menus
own input before gameplay orders or camera gestures.

Stop cancels movement, chasing, queued casts, and portal channeling. It does
not disable automatic basic attacks. In multiplayer it follows the same
server-ordered command path as movement. Live multiplayer pause uses the
shared game-menu pause control instead of the offline playback shortcut.

Native display settings offer Windowed and Fullscreen. Windowed mode supports
common drawable resolutions from 1280 x 720 through 3840 x 2160, limited to
sizes that fit the current display. Fullscreen uses the desktop resolution
through Windy's single fullscreen API: an OS fullscreen Space on macOS and
a monitor-sized borderless window on Windows. It does not expose a separate
exclusive display mode. Browser builds only expose the fullscreen control,
since the browser manages window size and display resolution.

Display also provides Auto or Custom UI scaling. Auto follows the window
size. Custom keeps a fixed scale from 25% to 400%, including after resizing
or entering fullscreen. The minus and plus buttons adjust by 10 percentage
points, and clicking the percentage resets to 100%. The slider appears in
Custom mode and applies on release. It snaps to tenths (such as 1.1x and
1.2x), with quarter and three-quarter stops such as 1.25x and 1.75x.

Use Command on Mac or Ctrl elsewhere with `+` or `-` to resize the UI,
or `0` to reset to 100%. These shortcuts work in menus and matches, switch
to Custom, and save the choice locally. Choose Auto to resume automatic
scaling. The shortcuts can also shrink the UI if a custom scale is too large
for the window.

## Rime Huntress ability modes

Q or a left-click on Rime Arrows selects a target for a manually enchanted
attack. Use the configured right-click action over its HUD button to toggle
autocast. Enchanted arrows use normal attack timing and spend mana when fired.
E toggles Sureflight Chorus support for nearby ranged creeps; its global ranged
hero aura remains active. The HUD shows On/Off for both modes. Solitary Aim is
a passive ultimate and requires no activation command.
