# Settings

A mod declares its settings once, in Lua. From that declaration the kit writes `config.ini`, the mods menu draws switches and sliders, and the launcher shows the same controls outside the game. Whoever changes a value, the mod picks it up: at once from the menu, within 2 seconds from anywhere else.

## Declaring

```lua
local C = {
    Enabled = true,
    Depth = 40,
    Volume = 0.8,
    ShowIcon = true,
    LogFile = "snow.log",      -- not in settings: saved in config.ini, edited by hand
}

local M = Kit.Mod("DeepSnow", {
    title = "Deep snow", description = "Snow that piles up where you walk.", version = "1.2",
    config = C,
    settings = {
        { key = "Enabled", type = "bool", label = "Enabled", help = "Turns the whole mod off without uninstalling it." },
        { category = "Look",
            { key = "Depth", type = "number", min = 0, max = 100, step = 5, label = "Depth (cm)" },
            { key = "ShowIcon", type = "bool", icon = "snow.png", label = "Snow icon" },
        },
        { category = "Sound",
            { key = "Volume", type = "number", min = 0, max = 1, step = 0.05, label = "Volume" },
        },
    },
})
```

`config` is the table of defaults. After `Kit.Mod` returns, it holds the player's values instead, and it keeps following the file for as long as the game runs. Read `C.Depth` wherever you need it; there is nothing to call.

## Setting fields

| Field | |
|---|---|
| `key` | the key in `config` and in `config.ini`: Latin letters, digits and `_` only |
| `type` | `"bool"`, `"number"` or `"string"`; taken from the default value when left out |
| `label` | text in the menu; a string or `{ ru = ..., en = ... }` ([languages](#languages)) |
| `help` | longer text the menu shows for the selected setting; a string or a translation table |
| `min`, `max`, `step` | for numbers: slider range and step. Values outside the range are clamped when read |
| `icon` | for bools: a PNG file in the mod's folder; the menu shows it as a picture toggle |

String settings are saved in `config.ini` and can be edited by hand or in the launcher, but the in-game menu does not show them.

Keys of `config` that are not in `settings` (like `LogFile` above) are also saved, under a "Not in the menu" line at the end of `config.ini`, so players can still change them by hand.

## Languages

Every text a player reads can be one string or a table with a text per language: `title`, `description`, and a setting's `label`, `help` and `category`.

```lua
local M = Kit.Mod("DeepSnow", {
    title = { ru = "Глубокий снег", en = "Deep snow" },
    description = { ru = "Снег копится там, где ходишь.", en = "Snow that piles up where you walk." },
    config = C,
    settings = {
        { key = "Enabled", type = "bool", label = { ru = "Включён", en = "Enabled" } },
        { category = { ru = "Вид", en = "Look" },
            { key = "Depth", type = "number", min = 0, max = 100, step = 5, label = { ru = "Глубина (см)", en = "Depth (cm)" } },
        },
    },
})
```

The mods menu shows the texts in the game's language: Russian for a Russian game, English for any other. A text without a translation for that language shows as written. Players can pick the language by hand with `ru` or `en` in `ue4ss/Mods/MiseryMenu/lang.txt`.

In `config.ini` the usual lines keep one text (Russian if there is one, otherwise English), so older tools read the file as before. The other languages go to `; @tr` lines at the top, see the [format reference](#format-reference).

For texts your mod shows itself, use [`Kit.Text`](api.md#languages).

## Groups

A setting list can contain categories in two forms. A table with `category` and settings inside it groups those settings:

```lua
{ category = "Look", { key = "Depth", ... }, { key = "ShowIcon", ... } }
```

A table with only `category` starts a group that runs until the next one:

```lua
{ category = "Look" },
{ key = "Depth", ... },
{ key = "ShowIcon", ... },
```

The menu shows settings without a category first, then each category in the order they appear.

## The files

`config.ini` after the declaration above:

```ini
; @title Deep snow
; @desc Snow that piles up where you walk.
; @version 1.2
; @help Enabled Turns the whole mod off without uninstalling it.
; Settings of Deep snow. Change them in game (mods menu, F9) or in the launcher.
; @bool Enabled
Enabled=true
; @category 1 Look
; @number 0 100 5 Depth (cm)
Depth=40
; @category 1 Look
; @icon snow.png Snow icon
ShowIcon=true
; @category 2 Sound
; @number 0 1 0.05 Volume
Volume=0.8
; Not in the menu:
LogFile=snow.log
```

The kit writes it on every start from the current declaration, keeping the player's values. Renamed labels, new ranges and new settings appear after an update without the player losing anything. When nothing changed, the file is not touched.

`config.default.ini` holds the defaults. The menu's reset buttons and the launcher copy values back from it.

Both files are written atomically: a crash in the middle of a save leaves the previous version.

## Reacting to changes

`config` updates by itself. When something has to happen on a change, such as rebuilding a material or restarting a timer, use `M:OnSettings`:

```lua
M:OnSettings(function(key, new, old)
    if key == "Depth" then RebuildSnow() end
end)
```

It runs once per changed key, in a guarded step, after `config` already holds the new value. It does not run for the values read at start.

## How a change travels

1. The menu writes the new value into `config.ini` and increases a shared counter, `MISERY_ConfigWrites`. The launcher runs outside the game and only writes the file.
2. Every mod's tick compares the counter with the last one it saw. When it changed, the mod re-reads its file.
3. Without a counter change, a mod still re-reads its file every 2 seconds, so a hand edit in a text editor is picked up too.

The kit also calls `KismetSystemLibrary:IsUnattended` after each write. ModdingFramework mods from Nexus hook that call to re-read their settings, so they pick up changes made in the mods menu too.

## Format reference

For tools that read or write these files without the kit.

| Line | Meaning |
|---|---|
| `; @title text` | mod name |
| `; @desc text` | description, one line |
| `; @version text` | version |
| `; @author text` | author |
| `; @help Key text` | help for one setting |
| `; @tr lang what text` | a translation: `what` is `title`, `desc`, `label Key`, `help Key` or `category N`. `lang` is a language code such as `en` |
| `; @category N name` | the next setting belongs to category `name`; `N` orders categories. Repeat it before each setting of the group |
| `; @bool label` | the next `key=value` is a switch |
| `; @number min max step label` | the next `key=value` is a slider |
| `; @icon file label` | the next `key=value` is a picture switch; `file` is a PNG in the mod's folder |
| `key=value` | a value; `true`/`false` for switches. A comment after the value (`key=value ; note`) survives a change from the menu, but the mod rewrites the whole file when it starts, and hand-written comments are lost then |

Any other `;` line is a comment. A file without `@` lines is valid: its keys just do not appear in the menu.
