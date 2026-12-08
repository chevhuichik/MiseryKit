# Rules for stable mods

UE4SS runs Lua inside the game's own threads. A mistake does not throw a friendly error: the game freezes, crashes to desktop, or crashes an hour later somewhere unrelated. Each rule below comes from a crash or freeze we had in a MISERY mod, and the kit enforces most of them for you. The ones it cannot enforce are marked.

## 1. Never look up a path that might not exist with plain `StaticFindObject`

When UE4SS cannot find a path in its object hash, it walks every object in memory. That takes tens of milliseconds on a loaded world. Do it once per frame and the game freezes; on some objects it crashes outright.

The kit: `Kit.Find` remembers a miss for 10 seconds and logs the path once. Loading the kit also replaces the global `StaticFindObject` in your mod's Lua state with `Kit.Find`. For assets, use `Kit.Asset`, which asks the asset registry first and loads what is not in memory yet.

## 2. Do not hold engine objects across ticks

An actor or widget you stored in a Lua variable can be destroyed by the game at any moment: a level change, an enemy dying, garbage collection. The Lua wrapper does not know. Calling a method on it later reads freed memory.

The kit: every helper (`Kit.Pawn`, `Kit.HUD`, `Kit.Camera` and the rest) finds the object again on each call, and none caches across ticks except default objects that live as long as the game.

**Your part.** Store paths (`Kit.PathOf(o)`) or plain values, and find the object again when you need it. If you must keep a reference for a short while, check `Kit.V(o)` before every use and drop it in `M:OnWorld`.

## 3. Do almost nothing inside a hook

A hooked function runs in the middle of the engine's own work: damage being applied, a ragdoll starting, a widget being built. Loading an asset, spawning an actor or running a trace from there froze the game for us more than once. Blood trails in a damage hook did exactly that.

The kit: `M:OnHook(path, capture, handler)`. `capture` reads the parameters and returns plain values; `handler` gets them on the next tick, outside the engine call.

**Your part.** In `M:Hook` and in an `OnHook` capture, read and return. No `Kit.Asset`, no spawning, no traces, no loops over actors.

## 4. Never let one piece of a mod take the game down

The kit: every step, hook and handler runs under a guard. Errors are counted, slow runs are counted, endless loops are cut. When a piece crosses a limit, it is switched off and the log says why. The rest of the mod, and the game, keep running.

## 5. Spread work over ticks

A mod with ten steps that each take 2 ms costs 20 ms in the frames where they line up: a visible stutter.

The kit: one tick spends at most 6 ms on a mod's steps. Steps that did not fit run on the next tick, and the step that waited goes first.

**Your part.** Split big jobs (scanning hundreds of actors, building a mesh) into chunks of a few dozen items per run, and keep state between runs.

## 6. Leave a trail for freezes

A freeze leaves no error. The last log line belongs to whichever mod printed last, which is usually not the one that froze.

The kit: before each step, hook and handler, the mod writes its name to `ue4ss/Mods/<mod>/step.txt`, and `idle` after. After a freeze, open every mod's `step.txt`. The one that does not say `idle` was running when the game stopped.

## 7. Use the game thread loop

`LoopAsync` with `ExecuteInGameThread` inside crashed for us under load. The kit ticks with `LoopInGameThreadWithDelay`, which runs on the game thread without the extra hop.

**Your part.** Do not start your own loops; use `M:Every`.

## 8. One copy of each mod

An old manual copy of a mod next to the Workshop one means two copies running, both hooking the same functions.

The kit: on start, each mod tells the others where it was loaded from. A second copy with the same name logs a warning naming the other folder.

## 9. Write files atomically

A crash while writing `config.ini` used to leave it empty, and the mod started with defaults next time.

The kit: settings and data files are written to a temporary file and renamed over the old one. If you write files yourself, use `Kit.Config.WriteText(path, text)`.

## Checklist before publishing

- [ ] No `StaticFindObject` or `FindFirstOf` in a step that runs every tick unless the result is cached as a path
- [ ] No engine object kept in a variable across ticks without a `Kit.V` check
- [ ] Hooks read and return; real work is in `OnHook` handlers or steps
- [ ] No step takes more than a few milliseconds on a big save
- [ ] The mod does nothing when `Kit.Pawn()` is nil (menus, loading, death)
- [ ] The mod's name in `Kit.Mod` matches its folder
- [ ] `needs = 200` is set
