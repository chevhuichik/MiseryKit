# Rules for stable mods

UE4SS runs Lua inside the game's own threads. A mistake does not throw a friendly error: the game freezes, crashes to desktop, or crashes an hour later somewhere unrelated. Each rule below comes from a crash or freeze we had in a MISERY mod, and the kit enforces most of them for you. The ones it cannot enforce are marked.

## 1. Never look up a path that might not exist with plain `StaticFindObject`

When UE4SS cannot find a path in the engine's object hash, it walks every object in memory. We measured the walk at about 2.3 ms, so the time is not the problem. The problem is that it takes no lock: the engine's loading and garbage-collection threads change those objects while it reads them. All seven crash dumps we analysed ended inside that walk, each with a missing path on the stack, most of them while the game was loading or right after a garbage collection.

What is and is not known:

- A lookup that **finds** a top-level object (a class, a default object, an asset) answers from the hash in about 0.1 ms. No dump ever pointed at one.
- A lookup that **misses** is the crash above.
- A lookup of a **nested** path (an actor in a level, a component of an actor) took 2 ms or more in our logs even when it found the object. We do not know whether that slow road is the same unlocked walk. Treat it as unsafe until someone proves otherwise.
- `FindFirstOf`, `FindAllOf` and registering a hook on a function that is not loaded search objects too. `UEHelpers.GetWorld()` and `GetPlayerController()` are `FindAllOf` on every call in UE4SS 4.0.

The kit: `Kit.Find` remembers a miss for 10 seconds and logs the path once; a slow hit is logged once as `slow lookup (scan?)`. Loading the kit also replaces the global `StaticFindObject` in your mod's Lua state with `Kit.Find`. For assets, use `Kit.Asset`, which asks the asset registry first and loads what is not in memory yet. `Kit.World`, `Kit.PC` and what hangs off them are read from the engine object without any search. `M:Hook` registers a hook only once its Blueprint is loaded.

**Your part.** After a play session, search `UE4SS.log` for `lookup miss` and `slow lookup` and remove each site: a miss means the code asks for something that is not there; a slow lookup means a nested path that should be a property read from its owner (`pawn.FirstPersonCamera`, not the camera's path).

## 2. Check an engine object before every use

An actor or widget you stored in a Lua variable can be destroyed by the game at any moment: a level change, an enemy dying, garbage collection. The Lua wrapper is a raw pointer and does not know.

What is safe on such a wrapper is exactly one call: `IsValid()`, which `Kit.V(o)` wraps. UE4SS keeps its own list of the objects Lua has seen and is told when one is deleted, so `IsValid()` answers false without touching freed memory. None of our crash dumps was a stale wrapper. Every other call on a dead wrapper (a property, a method, `GetFullName`) does read freed memory.

Two things `Kit.V` cannot see:

- An actor that was destroyed but not yet collected is still "valid" for up to a minute. If that matters, ask the engine: `actor:IsActorBeingDestroyed()`.
- The engine reuses addresses. If the object died and another object was created at the same address, the old wrapper says valid and points at the new object. It is rare, and the symptom is a Lua error such as calling a function the object does not have. Dropping what you kept in `M:OnWorld` removes most of the chance.

So keeping a reference is fine, and is safer than the alternative. Looking an object up by its path on every tick is the worse habit: the path of something that died is a guaranteed miss (rule 1), and nested paths are slow even when they hit.

The kit: `Kit.Pawn`, `Kit.HUD`, `Kit.Inventory` and `Kit.Camera` read the object from its owner on each call; the world and the local controller come from the engine object, the controller kept for a second at most while valid.

**Your part.** `Kit.V(o)` before every use of anything you kept, and drop it in `M:OnWorld`. Prefer reading a property from the owner over storing its result. Keep paths only for things that live as long as the game (classes, assets, default objects). Never keep an object that came out of a hook parameter past the hook: copy the numbers and names you need.

## 3. Do almost nothing inside a hook

A hooked function runs in the middle of the engine's own work: damage being applied, a ragdoll starting, a widget being built. Loading an asset, spawning an actor or running a trace from there froze the game for us more than once. Blood trails in a damage hook did exactly that.

Know when your hook runs: on a Blueprint function always after the function has finished, on a native (`/Script/`) function before it unless you ask for `post`. See [api.md](api.md#hooks).

The kit: `M:OnHook(path, capture, handler)`. `capture` reads the parameters and returns plain values; `handler` gets them on the next tick, outside the engine call.

**Your part.** In `M:Hook` and in an `OnHook` capture, read and return. No `Kit.Asset`, no spawning, no traces, no loops over actors.

## 4. Never let one piece of a mod take the game down

The kit: every step, hook and handler runs under a guard. Errors are counted, slow runs are counted, endless loops are cut. When a piece crosses a limit, it is switched off and the log says why. The rest of the mod, and the game, keep running.

## 5. Spread work over ticks

A mod with ten steps that each take 2 ms costs 20 ms in the frames where they line up: a visible stutter. And UE4SS runs the timers of every mod one after another inside the same frame, so ten mods with a modest budget each add up just the same.

The kit: all kit mods together spend at most 6 ms of one frame on steps (they keep count through two shared numbers). Steps that did not fit run on the next tick, and the step that waited goes first. A mod that finds the frame already spent still runs one step, so a heavy mod cannot starve the others. A single step that takes 30 ms still takes 30 ms: the budget decides what starts, it cannot interrupt. Mods that do not use the kit, and loops a mod starts by itself, are outside the count.

**Your part.** Split big jobs (scanning hundreds of actors, building a mesh) into chunks of a few dozen items per run, and keep state between runs.

## 6. Leave a trail for freezes

A freeze leaves no error. The last log line belongs to whichever mod printed last, which is usually not the one that froze.

The kit: before each step, hook and handler, the mod writes its name and the time to `ue4ss/Mods/<mod>/step.txt`, and `idle` when it is done (inside the scheduler: when the tick is done). After a freeze, open every mod's `step.txt`. The one that does not say `idle` was running when the game stopped. One mark is one small write, about 4 microseconds measured, so this is on for every mod all the time.

## 7. Use the game thread loop

`LoopAsync` with `ExecuteInGameThread` inside crashed for us under load. The kit ticks with `LoopInGameThreadWithDelay`, which runs on the game thread without the extra hop.

Two facts about these loops that are easy to get wrong. What the callback returns is ignored: `return true` or `return false` stops nothing, only `CancelDelayedAction(handle)` does. And key callbacks (`RegisterKeyBind`) do not run on the game thread at all: touching the engine from one races the game. `M:OnKey` only sets a flag there and runs your function on the next tick.

**Your part.** Do not start your own loops; use `M:Every`. If you must, keep the handle and cancel it in `M:OnUnload`.

## 8. One copy of each mod

An old manual copy of a mod next to the Workshop one means two copies running, both hooking the same functions.

The kit: on start, each mod tells the others where it was loaded from. A second copy with the same name logs a warning naming the other folder.

## 9. Write files atomically

A crash while writing `config.ini` used to leave it empty, and the mod started with defaults next time.

The kit: settings and data files are written to a temporary file and renamed over the old one. If you write files yourself, use `Kit.Config.WriteText(path, text)`.

## Checklist before publishing

- [ ] No `StaticFindObject`, `FindFirstOf`, `FindAllOf` or `UEHelpers.GetWorld/GetPlayerController` in a step that runs every tick
- [ ] No `lookup miss` or `slow lookup` lines from the mod in `UE4SS.log` after a session
- [ ] No engine object used without a `Kit.V` check; kept ones are dropped in `M:OnWorld`
- [ ] Hooks read and return; real work is in `OnHook` handlers or steps
- [ ] No step takes more than a few milliseconds on a big save
- [ ] The mod does nothing when `Kit.Pawn()` is nil (menus, loading, death)
- [ ] The mod's name in `Kit.Mod` matches its folder
- [ ] `needs` is set to the kit version the mod was written for (`210` if it uses anything added in 2.1)
