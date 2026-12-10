# MiseryKit

Небольшая Lua-библиотека для модов [MISERY](https://store.steampowered.com/app/2119830/MISERY/) на UE4SS 4.0. Каждый мод на ней сам появляется во внутриигровом меню **МОДЫ**.

[English](README.md) · документация пока на английском: [начало](docs/getting-started.md), [API](docs/api.md), [настройки](docs/settings.md), [кооп](docs/networking.md), [правила](docs/safety.md), [публикация](docs/publishing.md)

```lua
local Kit = require("MiseryKit")
local C = { Enabled = true, Radius = 300 }

local M = Kit.Mod("MyMod", {
    title = "Мой мод", description = "Что делает, одной строкой.", version = "1.0", needs = 200,
    config = C,
    settings = {
        { key = "Enabled", type = "bool", label = "Включён" },
        { key = "Radius", type = "number", min = 100, max = 1000, step = 50, label = "Радиус (см)" },
    },
})

M:Every(0.5, "scan", function()
    if C.Enabled then ... end
end)
```

Это уже готовый мод. В меню МОДЫ у него будут переключатель и ползунок, настройки лежат в `config.ini` рядом с ним. Игрок меняет их в игре или в [MISERY Launcher](https://github.com/chevhuichik/MiseryLauncher), и новые значения попадают в `C` без перезапуска.

Название, описание и подписи могут быть на нескольких языках: вместо строки пишется `{ ru = "Включён", en = "Enabled" }`. Меню показывает их на языке игры. Подробнее в [docs/settings.md](docs/settings.md#languages).

## Зачем

Наши первые моды роняли и вешали игру так, что искать причину приходилось днями. Поиск несуществующего объекта, который перебирал всю память. Объект движка, который держали на кадр дольше, чем можно. Загрузка ассета прямо в хуке урона. Бесконечный цикл. Каждый такой случай теперь правило, которое кит соблюдает сам:

- Код мода работает шагами с именами. Если шаг 10 раз упал с ошибкой, 8 раз подряд шёл дольше 40 мс или завис в цикле, кит его выключает и пишет об этом в лог. Игра и остальной мод работают дальше.
- `M:OnHook` читает нужное внутри вызова движка, а работу делает на следующем тике, уже снаружи.
- За один кадр шаги всех модов на ките вместе тратят не больше 6 мс. Что не влезло, ждёт следующего тика.
- `Kit.Find` помнит промах 10 секунд, так что отсутствующий объект стоит одного прохода по памяти, а не прохода на каждый кадр.
- Мод пишет в `step.txt`, какой шаг сейчас идёт. Если игра зависла, этот файл покажет виноватого.

Подробно, с причинами: [docs/safety.md](docs/safety.md).

## Установка

Игрокам проще всего взять MiseryKit в [Мастерской Steam](https://steamcommunity.com/sharedfiles/filedetails/?id=3852381147) или через [MISERY Launcher](https://github.com/chevhuichik/MiseryLauncher), он же ставит UE4SS.

Руками: скопировать всё из `kit/Mods/` в `MISERY/Binaries/Win64/ue4ss/Mods/` в папке игры. Меню берёт язык игры (русский или английский), файл `ue4ss/Mods/MiseryMenu/lang.txt` с `ru` или `en` его перебивает. Нужен [RE-UE4SS 4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0), обычная сборка, не zDEV.

## Свой мод

Скопируй `template/Mods/MyMod` в `ue4ss/Mods/`, переименуй папку и поменяй `"MyMod"` в `main.lua` на её имя. Дальше по [docs/getting-started.md](docs/getting-started.md). Примеры поменьше лежат в `examples/`.

Тесты гоняют кит без игры: `pip install lupa`, потом `python tests/run.py`.

Моды под MiseryKit 1 работают и на второй версии без правок.

## Авторы

dramaforever, loisov, agonia, chevhuichik. Вопросы и баги: [Discord](https://discord.gg/XB27nrbFeJ) или [issues](https://github.com/chevhuichik/MiseryKit/issues).

Лицензия MIT, см. [LICENSE](LICENSE).
