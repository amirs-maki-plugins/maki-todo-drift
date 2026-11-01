# maki-todo-drift

Nudges a [maki](https://github.com/tontinton/maki) agent back to
`todo_write` when it stops updating an open todo list. When a list with
open items exists and the threshold (3 by default) of tool calls pass
without a `todo_write`, a one-line footer is appended to the result of
that call:

```
[todo] 3 tool calls since your last todo_write. In progress: "wire the runner". 1 pending. If a step finished, mark it completed and set the next in_progress.
```

The counter re-arms after each footer, so an agent that keeps ignoring
the reminder is reminded every threshold calls. `/todo-drift` toggles
the reminder, and `/todo-drift <calls>` sets the threshold (1 to 50).

## Install

Declare it in your global `init.lua` (`~/.config/maki/init.lua`), then
restart maki and accept the install prompt:

```lua
maki.pack.add({
  { src = "https://github.com/amirs-maki-plugins/maki-todo-drift", version = "v1.0.0" },
})
```

Requires maki 0.7.0 or newer. Update with `/packupdate maki-todo-drift`.

## Behavior

- Arms only after a `todo_write` whose list still has an `in_progress`
  or `pending` item; a fully completed list disarms it.
- Counts every tool call except the arming `todo_write`; failed
  `todo_write` calls do not reset or disarm anything.
- State is per session and per turn: a turn boundary or session exit
  drops the count, so a stale list never nags the next turn. After a
  `/reload` or session load it stays dormant until the next
  `todo_write`.
- The footer lands on the result of the threshold call itself, not the
  one after: the `tool.*.output` layer counts the call in flight,
  which is still finishing when the footer is written.
- Declares every permission: layering `tool.*` wraps tools that
  declare no capability, which costs every permission, and a package
  that does not hold one is silently skipped when the slot fires. The
  plugin itself only listens to events and layers tool output; it
  never reads files or starts processes at runtime.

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
