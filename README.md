<p align="center">
  <img src="media/logo-512.png" width="160" alt="Stormwatch logo">
</p>

<h1 align="center">Stormwatch</h1>

<p align="center">
  <b>Built for Enhancement Shamans, and only for them.</b><br>
  For <b>World of Warcraft: Forever</b>. Works in combat.
</p>

<p align="center">
  <img alt="WoW Forever" src="https://img.shields.io/badge/WoW-Forever%201.60-1f5bff">
  <img alt="Class" src="https://img.shields.io/badge/class-Shaman-0070DD">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-ffb800">
</p>

---

## What it does

Enhancement asks you to watch a lot at once: Maelstrom Weapon stacks, Stormstrike's cooldown,
Flame Shock on your target, your shield charges, Flurry. Stormwatch puts all of it where you look,
with alerts you can't miss.

It does one spec and does it properly: no totem bars, no raid buff assignments, no healer or caster tools.
Every feature is about what an Enhancement Shaman needs in a fight.

| Feature | What you get |
|---|---|
| **Stack overlay** | A retail-style image above your character that fills in with every stack. |
| **5 stacks** | The overlay pulses, Lightning Bolt glows on your action bar, and a sound plays. Pick from four loud alert sounds or the game's own. |
| **Stormstrike ready** | In combat, Stormstrike glows on your action bar and tracker when ready. Turn on **Ignore the global cooldown** with **Glow when ready** to light the button as soon as Stormstrike's own cooldown ends. The tracker and sound have separate settings. |
| **Shocks ready** | In combat, your Earth, Flame and Frost Shock buttons glow while their shared cooldown is ready. You can also turn on a sound for it. |
| **Tracker icons** | Flame Shock on your target, the Stormstrike debuff, your Lightning / Water Shield charges and Rage of the Farseer. Borders turn yellow, then orange, then red as they run out. |
| **Shield number** | Your Lightning or Water Shield charges as a big number you can place anywhere. It shows white at 3 or more, yellow at 2 and orange at 1 when colors are supported. Otherwise it stays white. The option is off by default and appears on the Tracker icons page when the client can format counts. It also works with tracker icons off. |
| **Talent procs** | Flurry (with its charges) and Improved Stormstrike, shown only if you have the talent and only while an enemy is selected. |
| **Your layout** | Tracker icons in a row or a column, or move any icon (or all of them) on its own. Every frame can be dragged or moved with the arrow keys, and snaps to the middle of the screen. |
| **Stays out of the way** | Tracker icons, the shield number and the "shield missing" reminder hide while you are dead, on a flight path or flying. |
| **Quick setup** | The first time you log in on a shaman, three short steps: what you want to see, the sounds, and where the frames go. |
| **Clearcasting alert** | A clear alert when your next damage spell costs no mana. |
| **Settings with a preview** | Stormwatch has its own window. Each page shows a preview that changes as you change a setting. You can turn the overlay or all tracker icons off with one switch. |
| **Share your setup** | Export your settings as text, frame positions included, and paste someone else's to use theirs. If you don't like the result, **Undo import** brings your old settings back. |
| **Shield and weapon reminders** | By default, warnings for a missing shield or a missing or expiring imbue appear out of combat. Turn on **Only show in combat** for combat warnings. Select **Keep shield reminder active during combat** to see a warning whenever your shield is missing, including after the last charge is used. You can also keep reminders on for 10 seconds after each fight. |

It works **in combat**, including the parts the game normally hides from addons:
Stormwatch hands the display to the game's own aura frames, so nothing has to be read or guessed.

The glow works on Blizzard's bars, **ElvUI**, Bartender4 and Dominos.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="media/five-stacks.png" width="300"><br><b>5 stacks</b><br>Full overlay, Lightning Bolt glows on the bar</td>
    <td align="center"><img src="media/building-stacks.png" width="300"><br><b>Building up</b><br>The overlay grows with each stack</td>
    <td align="center"><img src="media/reminders.png" width="300"><br><b>Pre-pull reminders</b><br>Missing shield or weapon imbue</td>
  </tr>
  <tr>
    <td align="center"><img src="media/settings-maelstrom.png" width="300"><br><b>Settings with a preview</b><br>Every change shows at once</td>
    <td align="center"><img src="media/settings-tracker.png" width="300"><br><b>Tracker icons</b><br>Pick the icons, their size and layout</td>
    <td align="center"><img src="media/settings-reminders.png" width="300"><br><b>Your reminder text</b><br>Size, font, outline, colors and effect</td>
  </tr>
  <tr>
    <td align="center"><img src="media/move-mode.png" width="300"><br><b>Move frames</b><br>A named box for every frame, with a center line</td>
  </tr>
</table>

## Install

- **CurseForge app:** search for *Stormwatch*, pick World of Warcraft: Forever, click Install.
- **By hand:** download the latest zip from [Releases](../../releases) and extract the `Stormwatch`
  folder into `World of Warcraft\_forever_\Interface\AddOns\`.

## Use

Left-click the minimap button or type `/swatch` to open the settings window. There is also a button for it
in **Esc → Options → AddOns → Stormwatch**.

The window also opens in combat. Most changes you make there show on your screen when the fight ends.

The first time you log in on a shaman after installing, a short setup opens: pick what you want to see,
the sounds, and where the frames go. Every choice is saved right away. To run it again, click **Open setup**
on the General page of the settings.

| Command | What it does |
|---|---|
| `/swatch` | Open the settings |
| `/swatch test` | Show the 5-stack look for 5 seconds |
| `/swatch unlock` / `lock` | Start or stop moving the frames |
| `/swatch status` | Check that everything was built |
| `/swatch reset` | Back to default settings |

To place the frames, click **Move frames** in the settings window or right-click the minimap button.
Every frame that is turned on gets a box with its name:

- Drag a box, or click it and use the arrow keys to move it by 1.
- A box you drop near the line in the middle of the screen snaps to it. **Snap** turns that off.
- **Center** puts the selected frame on the line. **Reset position** puts it back where it was by default.

Click **Done** or press Esc when you're finished. If a fight starts first, the boxes go away and the frames
stay where you put them.

### Sharing settings

On the General page, **Export** shows your settings as text. Press Ctrl+C to copy it. Click the text if
you need to select it again. To use someone else's settings, click **Import**, paste their text with
Ctrl+V and click **Import** again.

Import replaces your shareable settings, including frame positions. The settings window keeps its own
position. On a different screen size, frames are placed relative to the center and their anchors are
kept on screen.

Import reports how many values it skipped. It ignores unknown settings and uses defaults for shareable
settings without a usable value. **Undo import** restores the settings you had just before the last
import, even after a /reload. If you're in combat, wait for the fight to end before clicking Import or
Undo.

## Feedback

Found a bug or have an idea? [Open an issue](../../issues). Please include what you saw and,
if you use BugSack, the error text.

## License

[MIT](LICENSE). Bundled libraries (LibStub, CallbackHandler, LibDataBroker, LibDBIcon) keep their own licenses.
