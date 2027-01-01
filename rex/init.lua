-- Opens hotfoot over the current tab with ctrl+a, shift+g.
-- Copy this into ~/.config/rex/init.lua and adjust HOTFOOT or PATH if hotfoot is elsewhere.

local HOME = os.getenv("HOME") or ""
local HOTFOOT = "hotfoot"
local EXTRA_PATH = table.concat({
  HOME .. "/.local/bin",
  "/opt/homebrew/bin",
  "/usr/local/bin",
  "/home/linuxbrew/.linuxbrew/bin",
  "/usr/bin",
  "/bin",
}, ":")
local CURRENT_PATH = os.getenv("PATH")
local PATH = (CURRENT_PATH and #CURRENT_PATH > 0) and (CURRENT_PATH .. ":" .. EXTRA_PATH) or EXTRA_PATH

rex.plugin{
  name = "hotfoot",
  command = { "/usr/bin/env", "PATH=" .. PATH, HOTFOOT, "rex-plugin" },
}

-- Where the program in a terminal is working, or else the terminal's own program.
local function cwd_of(block_id)
  local p = rex.block.call("com.superlogical.terminal", "process", { block_id = block_id }) or {}
  return p.foreground and p.foreground.cwd or p.child and p.child.cwd or os.getenv("HOME")
end

local function hotfoot(session_id, cwd)
  local function pane(kind)
    return rex.layout.block{ flavor = "dev.roe.hotfoot." .. kind, label = kind, options = { cwd = cwd } }
  end
  rex.call("session.attach", { session_id = session_id })
  local _, err = rex.call("session.new_layer", {
    session_id = session_id,
    bounds = { 0, 0, 1, 1 },
    focus = true,
    layout = { split = { direction = "horizontal", ratio = 0.4, before = pane("changes"), after = pane("diff") } },
  })
  if err then error(err, 0) end
end

rex.action{
  name = "hotfoot",
  title = "Hotfoot",
  args = { cwd = "string?" },
  run = function(ctx, args)
    hotfoot(ctx.session_id, args.cwd or cwd_of(ctx.block_id))
  end,
}

-- hotfoot runs this to ask a question in Rex's popup.
rex.action{
  name = "hotfoot_ask",
  title = "Hotfoot: Ask",
  args = { spec = "string?" },
  run = function(_, args)
    if not args.spec then return end
    local q = rex.json.decode(args.spec)
    local ask = q.kind == "pick" and rex.ui.pick or rex.ui.input
    local answer, why = ask(q.prompt)
    if answer == nil then return { why = why } end
    if type(answer) == "table" then return { text = answer.text } end
    if q.kind == "pick" then return { answer = answer } end
    return { text = answer }
  end,
}

rex.bind("ctrl+a>shift+g", "hotfoot")
