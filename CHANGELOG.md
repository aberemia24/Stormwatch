# Changelog

## 1.8.0

- New ready alert for your shocks: in combat, your Earth, Flame and Frost Shock buttons glow while their
  shared cooldown is ready. The glow is on at first; you can turn it off on the Ready alerts page.
- You can also turn on a sound for when your shocks come off cooldown, and pick which one. It is off at first.
- The shocks have their own Ignore the global cooldown setting, like Stormstrike.
- The Stormstrike page is now called Ready alerts and has a section for Stormstrike and one for the shocks.
  Your Stormstrike settings stay as they were.
- The setup window has the shock glow and sound too, and /swatch status lists both alerts.

## 1.7.2

- Fixed "Keep shield reminder active during combat": it stopped with an error when a fight started. The
  message is now meant to stay up until you cast a shield, and come back when the shield runs out.
- The imbue timer now uses the longest enchant on your weapon, so a second, shorter one should no longer
  make it look like your imbue is running out.
- If you open a fight with Stormstrike, the ready sound now plays when its cooldown ends.
- /swatch status lists the enchants on your weapons.

## 1.7.1

- New setting under Reminders: Keep shield reminder active during combat. It warns you whenever your shield
  is missing, including after its last charge is used, with the text effect you chose. It is off at first
  and needs Only show in combat.

## 1.7.0

- New setting on the Stormstrike page: Ignore the global cooldown. Your Stormstrike buttons glow as soon as
  its own cooldown ends, even during the global cooldown. It is off at first, needs Glow when ready and
  only affects action buttons.
- Reminders can now show in combat instead of before a pull: turn on Only show in combat. The game hides
  some buff information in combat, which can limit these checks.
- With that on, Also show for 10 seconds after combat keeps the reminders up a little longer after each fight.

## 1.6.0

- New setting on the Stormstrike page: Glow the tracker icon. The Stormstrike icon in the tracker glows
  like your action buttons while Stormstrike is ready in combat, so you can watch the tracker instead of
  your bars. It needs the tracker's Stormstrike icon on and an enemy selected.
- It works on its own: you can keep the glow on the tracker and turn it off on the bars.
- If you had turned the Stormstrike glow off, the tracker glow starts off too.

## 1.5.0

- Share your setup: the General page has Export, Import and Undo import. Export gives your settings and frame
  positions as one line of text to copy and send; Import puts someone else's in place.
- On a screen of another size, frames keep the same distance from the middle and stay within reach.
- A text that is cut off, changed or not from Stormwatch changes nothing, and the window says why.
- Undo import brings back your settings from just before the last import, also after /reload.
- Import and Undo are off during a fight.

## 1.4.0

- Stormwatch has its own settings window. Each page shows a preview that changes as you change a setting,
  and a diamond next to each page shows whether anything on it is turned on. Open it with the minimap button
  or /swatch; it also opens in combat.
- You can turn the overlay or all tracker icons off with one switch.
- Moving frames is easier: every frame that is turned on gets a box with its name. Drag it, or click it and use
  the arrow keys. A box dropped near the middle of the screen snaps to the center line. Center and
  Reset position work on the selected frame. If a fight starts, the boxes go away and the frames keep their place.
- New: a big shield number. Your Lightning or Water Shield charges as a large number you can place anywhere:
  white at 3 or more, yellow at 2, orange at 1. It is off at first; turn it on in the Tracker icons page.
  It hides while you are dead, on a flight path or flying, like the tracker icons.
- New players get a short setup the first time they log in on a shaman: what to show, the sounds, and where
  the frames go. Run it again any time with Open setup on the General page.
- Your settings and frame positions from 1.3 are kept.

## 1.3.0

- The pre-pull reminder text ("Lightning Shield missing" and so on) is now bigger, outlined and pulses, so
  it is harder to overlook. This also applies to existing setups; set the effect to "None" for still text.
- New settings for that text under Reminders: size, font, outline, effect (two kinds of pulse, bounce, blink,
  color flash) and effect speed, and separate colors for "missing" and "running out".
- Fonts from ElvUI and other addons that share theirs are in the font list too.
- Changing one of these settings shows a sample of the text for 5 seconds.

## 1.2.1

- A tracker icon you move off the bar now starts right after the bar instead of on top of other icons,
  and wraps to the next row or column at the edge of the screen.
- The tracker bar keeps its place more reliably after you drag it and /reload.
- If you change your action bars during a fight, the Stormstrike glow stays hidden on the old button
  until the bars are scanned again, instead of glowing on the wrong spell.
- If unlocking fails for one of the frames, the chat message now says which one, instead of
  "unlocked".

## 1.2.0

- Stormstrike ready alert: in combat, your Stormstrike buttons glow while it is off cooldown, in the same
  style as the Lightning Bolt glow, and a sound plays when it comes back. Both can be turned off.
- Four new alert sounds, louder and longer than the game's. The 5-stack alert and the Stormstrike alert
  each have their own sound. Your current 5-stack sound is kept; pick a new one under Sound.
- Tracker layout: a row, a column, or every icon on its own. Any single icon can also be moved apart
  from the bar ("Move ... separately"). Unlock the frames to drag them.
- Changing settings many times in one session no longer leaves old animations running in the background.

## 1.1.0

- New tracker icons for Flurry (with its charges) and Improved Stormstrike. They show only if you have
  the talent, and only while an enemy is selected, like Flame Shock and Stormstrike.
- Tracker icons and the "shield missing" reminder now hide while you are dead or a ghost, on a flight
  path or flying.
- Removed the red flash that was meant to mark a tracker icon falling off. The game does not let addons
  see that, so it never worked.
- Fixed an error that BugSack reported on every login and /reload.

## 1.0.1

- Errors now show up in BugSack with the full error text, so bug reports are easier to act on.
- Less work outside combat. The reminder check used to run on every flag change of every unit around
  you; now it runs only for you and your target, and spell lookups are remembered until your spellbook changes.
- The reminder says "Water Shield missing" for Restoration shamans, in your client's language.
- Learning a new rank of a tracked spell updates the tracker icons without a /reload.
- Changing a setting while you have 5 stacks no longer plays the 5-stack sound.
- Opacity, sound and reminder settings apply right away instead of rebuilding every frame.
- ElvUI: action buttons that hold something other than a spell slot are read correctly.
- On other classes Stormwatch now stays fully off: no settings page, minimap button or timers.

## 1.0.0

First public release.

- Maelstrom Weapon overlay that builds with every stack, driven by the game's aura frames (works in combat).
- At 5 stacks: pulse, Lightning Bolt glow (Blizzard bars, ElvUI, Bartender4, Dominos) and a sound.
- Tracker icons: Flame Shock, Stormstrike, Lightning / Water Shield charges, Rage of the Farseer.
- Clearcasting alert.
- Pre-pull reminders for shield and weapon imbues, quiet in battlegrounds, arenas and boss fights.
- Settings panel, minimap button, movable frames.
