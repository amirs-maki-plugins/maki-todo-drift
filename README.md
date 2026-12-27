# maki-todo-drift

Nudges a [maki](https://github.com/tontinton/maki) agent back to
`todo_write` when it stops updating an open todo list. When a list with
open items exists and the threshold (10 by default) of calls pass without
a `todo_write`, the plugin sends a one-line reminder as a message:

```
[todo] Your todo list is stale: about 10 calls since your last todo_write. Current step: "wire the runner". 1 pending. Call todo_write now: mark finished steps completed and the current step in_progress.
```

In the TUI the reminder goes through `maki.session.notify`, so it lands
as a user observation message on the next request. With no live session
(headless, ACP) it is appended to the tool result instead.

The counter re-arms after each reminder, so an agent that keeps ignoring
the reminder is reminded every threshold calls. `/todo-drift` toggles
the reminder, and `/todo-drift <calls>` sets the threshold (1 to 50).

## Install

Declare it in your global `init.lua` (`~/.config/maki/init.lua`), then
restart maki and accept the install prompt:

```lua
maki.pack.add({
  { src = "https://github.com/amirs-maki-plugins/maki-todo-drift", version = "v1.3.0" },
})
```

Requires maki 0.7.0 or newer. Update with `/packupdate maki-todo-drift`.

## Behavior

- Arms only after a `todo_write` whose list still has an `in_progress`
  or `pending` item; a fully completed list disarms it.
- Counts every main-task tool call except the arming `todo_write`;
  failed `todo_write` calls do not reset or disarm anything.
- A subagent fires no tool events, so each subagent `TurnComplete`
  counts as 5 calls. This keeps the reminder working in workflow turns
  without hooking every subagent tool call.
- State is per session and per turn: a turn boundary or session exit
  drops the count, so a stale list never nags the next turn. After a
  `/reload` or session load it stays dormant until the next
  `todo_write`.
- The reminder fires on the threshold call itself, not the one after:
  the `tool.*.output` layer counts the call in flight, which is still
  finishing when the reminder is written.
- Declares every permission: layering `tool.*` wraps tools that
  declare no capability, which costs every permission, and a package
  that does not hold one is silently skipped when the slot fires. The
  plugin listens to events, layers tool output, and sends session
  messages (`session_write`); it never reads files or starts processes
  at runtime.

## Layout

```
plugin/todo_drift.lua    entrypoint maki runs at startup: loads the
                         module and registers /todo-drift-spec
lua/todo_drift.lua       the plugin (slot + autocmds)
lua/todo_drift_spec.lua  pure-logic spec cases
```

A package's `lua/` dir is only on its own require path, not the
global config's, which is why the spec command lives in the package.

## Tests

`lua/todo_drift_spec.lua` holds the pure-logic contract. Run it with
`/todo-drift-spec` after installing (the module loads the `maki`
global, so plain `lua` cannot execute it directly).

## Tuning

`/todo-drift <calls>` sets the threshold and enables the reminder.
`/todo-drift on` and `/todo-drift off` enable or disable it. The setting lasts
until `/reload`.
