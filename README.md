# TankStats (WoW Forever)

A lightweight, customizable tank statistics HUD addon built specifically for **World of Warcraft: Forever** (`Interface: 16001`).

TankStats tracks live tank survivability and threat stats in a clean, movable, resizable bar or grid with near-zero raid CPU/memory overhead.

---

## Features

- **Core Tank Stats**: Displays **Hit (`HIT`)**, **Armor (`ARM`)**, **Avoidance (`AVO`)**, **Expertise (`EXP`)**, **Crit Reduction (`CRITR`)**, and **Effective Health (`EHP`)** by default, plus optional **Defense (`DEF`)**, **Block Chance (`BLK`)**, **Block Value (`BLKV`)**, and **Max Health (`HP`)**.
- **Detailed Hover Tooltip**: Shows full breakdowns of Hit/Expertise caps, physical Armor DR%, Defense skill (`base + bonus`), Boss Crit chance, Avoidance components (Enemy Miss, Dodge, Parry, Block, distance to 102.4% uncrushable), and active EHP damage-reduction sources.
- **Themes & Visual Styles**:
  - **Themes**: *Forever Gold*, *Class Colored*, *Role Split*, *Classic Cyan*, and *Custom* (with native WoW color pickers for Label, Value, Background + opacity, and Border).
  - **Styles**: *Bar*, *Stacked Tiles*, and *Minimal Inline*.
  - **Frame Borders**: Built-in vector borders (*None*, *Thin Line*, *Corner Brackets*, *Ornate Corners*), Blizzard borders (*Tooltip*, *Dialog*, *Dialog Gold*, *Wood*), plus automatic `LibSharedMedia-3.0` border imports and a **Border Size** slider.
  - **Smart Cap Warnings**: Highlights `CRITR` / `DEF` amber or red if you drop below the raid-boss crit-immunity cap, and optional **Color-code All Caps** to turn `HIT`, `EXP`, `ARM`, and `AVO` green once capped.
- **Interactive Grid Resize**: When unlocked, drag the bottom-right corner handle to dynamically reflow stats into any grid (`1x6`, `2x3`, `3x2`, `3x3`, `6x1`, etc.).
- **Custom Stat Order (`Order` Tab)**: Reorder any stat with `Top` / `Up` / `Dn` / `End` buttons and toggle visibility live.
- **Advanced Customization (`Advanced` Tab)**:
  - Edit formula parameters (armor constants, armor DR cap, defense %/point, base miss/crit, level penalty, and cap thresholds).
  - Add **Custom SpellID Rules** (positive values for buffs, negative values for boss debuffs) to modify `DR`, `AVO`, `CRITR`, `ARMOR`, `HIT`, or `EXP` while that aura is active.
- **Minimap Quick Button**: Left-click to toggle display On/Off, Shift+Left-click to lock/unlock, Right-click to open Options, drag to move around the minimap, or hide it in `/ts`.
- **Raid-Optimized & Combat-Safe**:
  - Uses `RegisterUnitEvent("player")`, O(1) `C_UnitAuras.GetPlayerAuraBySpellID`, reusable zero-allocation tables, dirty-text layout skipping, and `issecretvalue` guards for Interface `16001` combat safety.

---

## WoW Forever Formulas (Default: Level 60 vs Level 63 Raid Boss)

- **Armor Physical DR**: `min(0.75, Armor / (Armor + 400 + 85 * targetLevel))` (capped at `75%` at `17,265` armor vs Lv63).
- **Crit Reduction (`CRITR`)**: `(totalDefense - playerLevel * 5) * 0.04` (+ Resilience crit-taken if present). Raid boss crit immunity is **5.60%** (**440 Defense**).
- **Avoidance (`AVO`)**: Classic/Forever linear Defense scaling (`+0.04%` per Defense point, `-0.20%` per level difference on Dodge/Parry/Block):
  - `enemyMiss = 5.0 + (totalDefense - targetLevel * 5) * 0.04`
  - `AVO = enemyMiss + effDodge + effParry` (`+ effBlock` when *Include Block in AVO* is enabled).
- **Effective Health (`EHP`)**: `MaxHealth / ((1 - armorDR) * classDR * buffDR)`
  - Automatically detects Warrior *Defensive Stance* (`-10%`), Paladin *Improved Righteous Fury* (`-4% / -8% / -12%` via `C_Traits`) and *Iron Creed* (`-6%`), optional temporary defensive CDs (*Shield Wall*, *Barkskin*, *Stoneform*, *Divine Protection*, *Blessing of Sacrifice*), and any custom SpellID DR rules.

---

## Installation

1. Download or clone this repository into your WoW Forever `AddOns` directory:
   ```text
   World of Warcraft/_forever_/Interface/AddOns/TankStats/
   ```
2. Launch WoW Forever (or type `/reload` in-game) and enable **TankStats** in the AddOns list.

---

## Slash Commands

| Command | Description |
| --- | --- |
| `/ts` or `/tankstats` | Open the TankStats options window (`General` / `Order` / `Advanced`) |
| `/ts toggle` | Toggle the TankStats display On / Off |
| `/ts lock` / `/ts unlock` | Lock or unlock frame movement & corner resizing |
| `/ts reset` | Reset frame position to center |
| `/ts theme` | Cycle color theme |
| `/ts style` | Cycle display style (*Bar* / *Stacked Tiles* / *Minimal Inline*) |
| `/ts border` | Cycle frame border style |
| `/ts block` | Toggle Block inclusion in Avoidance (`AVO`) |
| `/ts minimap` | Show or hide the Minimap quick button |
| `/ts debug` | Print raw WoW Forever API values and computed stats to chat |
