-- todo_drift: nudges the model back to todo_write when a list with open
-- items goes stale. ToolDone counts main-task calls since the last
-- todo_write and snapshots its list. A subagent fires no tool events, so
-- each subagent TurnComplete counts as SUBAGENT_CALLS calls. A
-- tool.*.output layer then acts on the threshold call (the layer runs
-- before that call's ToolDone, so it counts the call in flight). It sends
-- the reminder as a message through maki.session.notify, which lands as a
-- user observation on the next request. With no live session (headless,
-- ACP) it appends the reminder to the tool result instead. The counter
-- re-arms after each reminder, so a model that keeps ignoring it is
-- reminded every threshold calls. State is event-built, so after a /reload
-- or session load the detector stays dormant until the next todo_write.

local DEFAULT_CALLS = 10
local MIN_CALLS = 1
local MAX_CALLS = 50
-- One subagent TurnComplete is a full model round trip of tool work.
local SUBAGENT_CALLS = 5

-- opts.calls is how many tool calls pass before the reminder lands.
-- opts.enabled is the /todo-drift on/off switch.
local opts = { calls = DEFAULT_CALLS, enabled = true }

-- state[session_id] = { calls = n, items = <last todo_write todos> };
-- an entry exists exactly while the last list still had open items.
local state = {}

local function open_items(items)
  local current, pending = nil, 0
  for _, it in ipairs(items or {}) do
    if it.status == "in_progress" then
      current = it.content
    elseif it.status == "pending" then
      pending = pending + 1
    end
  end
  return current, pending
end

local function reminder(calls, current, pending)
  local line = string.format("[todo] Your todo list is stale: about %d calls since your last todo_write.", calls)
  if current then
    line = line .. ' Current step: "' .. current .. '".'
  end
  return line .. string.format(" %d pending.", pending)
    .. " Call todo_write now: mark finished steps completed and the current step in_progress."
end

-- Pure half of the ToolDone handler: the entry to keep after one call.
local function ingest(entry, data)
  if data.tool == "todo_write" then
    if data.is_error or type(data.input) ~= "table" or type(data.input.todos) ~= "table" then
      return entry
    end
    local items = data.input.todos
    local current, pending = open_items(items)
    if current == nil and pending == 0 then
      return nil
    end
    return { calls = 0, items = items }
  end
  if entry == nil then
    return nil
  end
  return { calls = entry.calls + 1, items = entry.items }
end

-- Pure half of the subagent TurnComplete handler: one subagent round trip.
local function subagent_round(entry)
  if entry == nil then
    return nil
  end
  return { calls = entry.calls + SUBAGENT_CALLS, items = entry.items }
end

-- counts the call in flight: the slot wraps output before ToolDone fires
-- for that call, so on the Nth call the entry holds N-1.
local function due(entry, calls)
  calls = calls or opts.calls
  return entry ~= nil and entry.calls + 1 >= calls
end

-- Sends the reminder as a user observation when the session is live.
-- Returns true when the message was queued, false when no live session
-- accepted it (headless, ACP).
local function send_message(sid, calls, text)
  if not (maki.session and maki.session.notify) then
    return false
  end
  local ok, sent = pcall(maki.session.notify, text, {
    session = sid,
    display = string.format("[todo] reminder: %d calls since last todo_write", calls),
  })
  return ok and sent == true
end

maki.api.set_slot("tool.*.output", function(prev, out, ctx)
  if not opts.enabled then
    return prev(out, ctx)
  end
  local sid = ctx.session_id or ""
  local entry = state[sid]
  if entry and ctx.tool ~= "todo_write" and due(entry) then
    local current, pending = open_items(entry.items)
    local calls = entry.calls + 1
    local text = reminder(calls, current, pending)
    local sent = send_message(sid, calls, text)
    if not sent then
      out.text = out.text ~= nil and out.text ~= "" and (out.text .. "\n\n" .. text) or text
    end
    -- -1, not 0: the in-flight call's ToolDone increments right after and
    -- must land back at 0, keeping the every-threshold rhythm.
    entry.calls = -1
    maki.log.debug("todo_drift: reminder via " .. (sent and "message" or "footer") .. " on " .. tostring(ctx.tool))
  end
  return prev(out, ctx)
end)

maki.api.create_autocmd("ToolDone", {
  callback = function(ev)
    if not opts.enabled then
      return
    end
    local sid = ev.data and ev.data.session_id or ""
    state[sid] = ingest(state[sid], ev.data)
  end,
})

-- A subagent fires no tool events, only TurnComplete with its task id in
-- data.id. Count each round trip instead of every call it made, so the
-- plugin stays light on hooking.
maki.api.create_autocmd("TurnComplete", {
  callback = function(ev)
    if not opts.enabled then
      return
    end
    local d = ev.data
    if not (d and d.id) then
      return
    end
    local sid = d.session_id or ""
    local entry = subagent_round(state[sid])
    if entry == nil then
      return
    end
    if due(entry) then
      local current, pending = open_items(entry.items)
      if send_message(sid, entry.calls, reminder(entry.calls, current, pending)) then
        entry.calls = 0
      end
    end
    state[sid] = entry
  end,
})

-- Same lifetimes the todo panel keeps: a turn boundary or a session exit
-- drops the list, so a stale count never nags the next turn. A cancelled
-- turn keeps it, since the list is still the plan the user stopped.
local function keeps_on(ev)
  return ev.event == "TurnEnd" and ev.data and ev.data.reason == "cancelled"
end

maki.api.create_autocmd({ "TurnEnd", "SessionReset", "SessionEnd" }, {
  callback = function(ev)
    if keeps_on(ev) then
      return
    end
    state[(ev.data or {}).session_id or ""] = nil
  end,
})

local function set_enabled(enabled)
  opts.enabled = enabled
  if not enabled then
    state = {}
  end
  maki.ui.flash("todo_drift: " .. (enabled and "on" or "off"))
end

maki.api.register_command({
  name = "/todo-drift",
  description = "Toggle the todo reminder or set its call threshold: /todo-drift [on|off|<calls>]",
  nargs = "?",
  handler = function(copts)
    local arg = (copts.fargs or {})[1]
    if arg == nil then
      set_enabled(not opts.enabled)
      return
    end
    if arg == "on" or arg == "off" then
      set_enabled(arg == "on")
      return
    end
    local n = tonumber(arg)
    if not n or n % 1 ~= 0 or n < MIN_CALLS or n > MAX_CALLS then
      maki.ui.flash("todo_drift: use /todo-drift [on|off|" .. MIN_CALLS .. "-" .. MAX_CALLS .. "]")
      return
    end
    opts.calls = n
    opts.enabled = true
    maki.ui.flash("todo_drift: on, remind after " .. n .. " calls")
  end,
})

maki.log.info("todo_drift: loaded")

return {
  _test = {
    DEFAULT_CALLS = DEFAULT_CALLS,
    MIN_CALLS = MIN_CALLS,
    MAX_CALLS = MAX_CALLS,
    opts = opts,
    ingest = ingest,
    open_items = open_items,
    reminder = reminder,
    subagent_round = subagent_round,
    SUBAGENT_CALLS = SUBAGENT_CALLS,
    due = due,
    keeps_on = keeps_on,
  },
}
