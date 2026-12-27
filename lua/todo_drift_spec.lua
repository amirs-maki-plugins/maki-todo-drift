-- todo_drift_spec: pure-logic cases for the todo_drift plugin.
-- Run with /spec. Everything here goes through the _test seam, so no slot
-- is layered and no autocmd fired.

local t = require("todo_drift")._test
local ingest = t.ingest
local ITEMS = {
  { content = "write the plugin", status = "completed" },
  { content = "wire the runner", status = "in_progress" },
  { content = "dry-run it", status = "pending" },
}

local function tool_done(tool, input, is_error)
  return { tool = tool, input = input, is_error = is_error or false }
end

local function entry_with(calls)
  return { calls = calls, items = ITEMS }
end

local cases = {}

cases.no_list_means_no_counting = function(check)
  check.eq(ingest(nil, tool_done("read", { path = "/x" })), nil)
end

cases.plain_calls_count_only_while_a_list_is_open = function(check)
  local e = ingest(entry_with(2), tool_done("read", { path = "/x" }))
  check.eq(e.calls, 3)
  check.eq(e.items, ITEMS)
end

cases.todo_write_resets_and_snapshots = function(check)
  local e = ingest(entry_with(3), tool_done("todo_write", { todos = ITEMS }))
  check.eq(e.calls, 0)
  check.eq(#e.items, 3)
end

cases.todo_write_without_open_items_drops_the_entry = function(check)
  local done = { { content = "all set", status = "completed" } }
  check.eq(ingest(entry_with(3), tool_done("todo_write", { todos = done })), nil)
end

cases.failed_todo_write_keeps_the_previous_entry = function(check)
  local e = ingest(entry_with(3), tool_done("todo_write", { todos = ITEMS }, true))
  check.eq(e.calls, 3)
end

cases.todo_write_without_input_keeps_the_previous_entry = function(check)
  local e = ingest(entry_with(3), tool_done("todo_write", nil))
  check.eq(e.calls, 3)
end

cases.open_items_picks_current_and_pending = function(check)
  local current, pending = t.open_items(ITEMS)
  check.eq(current, "wire the runner")
  check.eq(pending, 1)
  check.eq(t.open_items(nil), nil)
end

cases.reminder_names_the_current_step = function(check)
  local text = t.reminder(12, "wire the runner", 1)
  check.has(text, "12 calls")
  check.has(text, '"wire the runner"')
  check.has(text, "1 pending")
  check.has(text, "Call todo_write now")
end

cases.default_threshold_is_ten = function(check)
  check.eq(t.DEFAULT_CALLS, 10)
  check.eq(t.due(entry_with(8)), false)
  check.eq(t.due(entry_with(9)), true)
end

cases.subagent_round_adds_five_calls = function(check)
  local e = t.subagent_round(entry_with(2))
  check.eq(e.calls, 2 + t.SUBAGENT_CALLS)
  check.eq(e.items, ITEMS)
  check.eq(t.subagent_round(nil), nil)
end

cases.due_fires_on_the_threshold_call_itself = function(check)
  -- The slot sees N-1 completed calls when wrapping the Nth call's output.
  check.eq(t.due(entry_with(t.DEFAULT_CALLS - 2)), false)
  check.eq(t.due(entry_with(t.DEFAULT_CALLS - 1)), true)
  check.eq(t.due(entry_with(t.DEFAULT_CALLS)), true)
  check.eq(t.due(nil), false)
end

cases.a_cancelled_turn_keeps_the_list = function(check)
  check.eq(t.keeps_on({ event = "TurnEnd", data = { reason = "cancelled" } }), true)
  check.eq(t.keeps_on({ event = "TurnEnd", data = { reason = "finished" } }), false)
  check.eq(t.keeps_on({ event = "SessionReset", data = {} }), false)
end

cases.a_custom_threshold_moves_the_due_call = function(check)
  check.eq(t.due(entry_with(3), 5), false)
  check.eq(t.due(entry_with(4), 5), true)
end

return { cases = cases, name = "todo_drift" }
