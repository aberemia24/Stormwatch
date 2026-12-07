<p align="center">
  <img src="media/logo-512.png" width="160" alt="Stormwatch logo">
</p>

<h1 align="center">Stormwatch</h1>

<p align="center">
  <b>Everything an Enhancement Shaman watches, in one place.</b><br>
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

| Feature | What you get |
|---|---|
| **Stack overlay** | A retail-style image above your character that fills in with every stack. |
| **5 stacks** | The overlay pulses, Lightning Bolt glows on your action bar, and a sound plays. Pick from four loud alert sounds or the game's own. |
| **Stormstrike ready** | In combat, Stormstrike glows on your action bar while it is off cooldown, with its own sound when it comes back. |
| **Tracker icons** | Flame Shock on your target, the Stormstrike debuff, your Lightning / Water Shield charges and Rage of the Farseer. Borders turn yellow, then orange, then red as they run out. |
| **Talent procs** | Flurry (with its charges) and Improved Stormstrike, shown only if you have the talent and only while an enemy is selected. |
| **Your layout** | Tracker icons in a row or a column, or move any icon (or all of them) on its own. |
| **Stays out of the way** | Tracker icons and the "shield missing" reminder hide while you are dead, on a flight path or flying. |
| **Clearcasting alert** | A clear alert when your next damage spell costs no mana. |
| **Settings with a preview** | Stormwatch has its own window. Each page shows a preview that changes as you change a setting. You can turn the overlay or all tracker icons off with one switch. |
| **Pre-pull reminders** | Out of combat: missing shield, missing or expiring weapon imbue. Choose the text's size, font, outline, colors and effect (pulse, bounce, blink and more). |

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
</table>

## Install

- **CurseForge app:** search for *Stormwatch*, pick World of Warcraft: Forever, click Install.
- **By hand:** download the latest zip from [Releases](../../releases) and extract the `Stormwatch`
  folder into `World of Warcraft\_forever_\Interface\AddOns\`.

## Use

Left-click the minimap button or type `/swatch` to open the settings window. There is also a button for it
in **Esc → Options → AddOns → Stormwatch**.

The window also opens in combat. Most changes you make there show on your screen when the fight ends.

| Command | What it does |
|---|---|
| `/swatch` | Open the settings |
| `/swatch test` | Show the 5-stack look for 5 seconds |
| `/swatch unlock` / `lock` | Drag the frames where you want them |
| `/swatch status` | Check that everything was built |
| `/swatch reset` | Back to default settings |

Click **Move frames** in settings to close the window and drag the frames. When you're done, type
`/swatch lock` or reopen settings and click **Lock frames**. You can also right-click the minimap
button to unlock or lock the frames.

## Feedback

Found a bug or have an idea? [Open an issue](../../issues). Please include what you saw and,
if you use BugSack, the error text.

## License

[MIT](LICENSE). Bundled libraries (LibStub, CallbackHandler, LibDataBroker, LibDBIcon) keep their own licenses.
