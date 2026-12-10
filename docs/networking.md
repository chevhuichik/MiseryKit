# Co-op

In MISERY co-op, one player hosts and the others join. Lua mods run on every machine that has them, and the game itself does not carry mod data between machines. `Kit.Net` gives a mod a one-way channel from the host to the guests, with no extra mod or pak on either side.

## Who decides

The host's game is the real one: damage, loot, AI and the world state are decided there. A guest's game shows what the host sends. So the usual shape of a co-op mod is:

- the host notices something (a hit, a kill, an item spawned) and acts on it;
- the host tells the guests what happened;
- each guest shows it.

`Kit.IsHost()` is true in single player and on the host, which is usually what you want: single player is a host with nobody to send to. `Kit.Role()` tells the three apart: `"solo"`, `"host"`, `"guest"`, or nil while the game is still loading. `Kit.NetMode()` answers a different question, whether anyone else is connected right now: a host waiting for its first guest is `"solo"` there.

## Sending and receiving

```lua
local Net = Kit.Net(M)

-- guest side: register handlers once, at load
Net:OnClient("blood", function(payload)
    for item in payload:gmatch("[^;]+") do
        local x, y, z = item:match("^(%-?%d+),(%-?%d+),(%-?%d+)$")
        if x then SpawnDecal(tonumber(x), tonumber(y), tonumber(z)) end
    end
end)

-- both sides: one step polls the channel
M:Every(0.1, "net", function(now) Net:Poll(now) end)

-- host side: send
local function OnHit(pos)
    SpawnDecal(pos.X, pos.Y, pos.Z)
    if Kit.IsHost() then
        Net:ToClients("blood", string.format("%d,%d,%d", pos.X, pos.Y, pos.Z))
    end
end
```

- `Net:ToClients(tag, payload)` queues `payload` for every guest. A payload is a list of items separated by `;`. Items cannot contain `;` or `|`.
- Queued items go out 4 times a second, packed into messages of at most `Kit.NET_MAX` (900) characters. Items are never split, so keep each one well under that.
- `Net:OnClient(tag, fn)` registers the guest's handler. `fn` gets a `;`-separated string of whole items. Items sent together may arrive in more than one call.
- `Net:Poll(now)` delivers received messages to handlers and sends what is queued. Call it from one step.
- Handlers run inside `Poll`, in your step, never inside the engine's network call.

Each mod's messages carry its name, so two mods can use the same tag without mixing.

## How it works

The game has a client RPC on the player's inventory component, `ClientStartCraftingListingTimer`, that takes a name as its argument. The host calls it on each guest's controller with a name like `MK|BloodTrails|blood|1200,340,80;1210,345,80`. The guest's kit hooks the RPC, recognises the `MK|` prefix and queues the message for the mod it names. The game's own handler gets a name it does not know and ignores it.

Other MISERY frameworks use the same RPC with their own prefix, so they do not read each other's messages.

## Limits

- Host to guests only. A guest cannot send to the host.
- No delivery guarantee beyond what the game's reliable RPC gives, and no ordering guarantee between different tags.
- At most 400 items wait per tag; more are dropped until the next send.
- Text only. Send positions as rounded numbers, objects as paths or IDs the guest can find on its side.
- Every message text the engine has not seen before stays in memory on the host and on every guest until the game exits (the carrier is an engine name, and names are never freed). Repeats are free. So send coarse values and nothing that changes each time (counters, timestamps). A mod may send `Kit.LIMITS.netBytes` characters per session (16 million, hours of heavy use); past that its messages are dropped and the log says `net: ... MB of messages sent`.
- Engine names ignore letter case when compared, so a payload can arrive with the capitals of an earlier text that differed only in case. Do not carry meaning in upper and lower case.
- Both sides need the mod. A guest without it ignores the messages.
