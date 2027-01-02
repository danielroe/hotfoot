-- What happens in the recording. Run by record.sh, with the session to use in `rex.args.session` and the
-- shell in it in `rex.args.shell`.
-- Prints an event for each caption and key, which compose.swift shows below the window.
local session = rex.args.session
local home = os.getenv("HOME")
rex.call("session.attach", { session_id = session })

local SHOWN = { space = "space", tab = "tab" }

-- Presses each key in `keys`, `gap` seconds apart, then waits `rest` seconds.
local function press(keys, gap, rest)
  for name in keys:gmatch("%S+") do
    local letter = #name == 1
    local lower = name:lower()
    local shift = lower ~= name and "shift" or ""
    print("key " .. (SHOWN[name] or name))
    local _, err = rex.call("client.key", {
      session_id = session,
      key = {
        action = "press",
        composing = false,
        key = letter and "key_" .. lower or name,
        mods = shift,
        consumed_mods = shift,
        text = letter and name or name == "space" and " " or "",
        unshifted_codepoint = letter and lower:byte() or name == "space" and 32 or 0,
      },
    })
    if err then error(err, 0) end
    rex.sleep(gap)
  end
  rex.sleep(rest)
end

-- Types `text` in the shell.
local function type_in_shell(text)
  for letter in text:gmatch(".") do
    local _, err = rex.block.call("com.superlogical.terminal", "write", {
      session_id = session,
      block_id = rex.args.shell,
      data = letter,
    })
    if err then error(err, 0) end
    rex.sleep(0.035)
  end
end

rex.sleep(0.3)
type_in_shell("git status --short")
rex.sleep(0.2)
type_in_shell("\n")
rex.sleep(0.5)
print("say open hotfoot")
rex.sleep(0.3)
print("key ctrl A")
print("key G")
local _, err = rex.invoke("hotfoot", { cwd = home .. "/kettle" })
-- Without hotfoot, the keys would go to the shell.
if err then error(err, 0) end
-- The app sizes only the panes that no other client owns.
rex.call("session.disown_block", { session_id = session })
rex.sleep(1)

print("say read every change")
press("j j j j j j j j j j j", 0.06, 0.35)
press("k k k k k k k", 0.06, 0.5)

print("say stage one line")
press("tab n", 0.25, 0.15)
press("space", 0, 0.7)

print("say commit it")
local answer = assert(io.open(home .. "/answer", "w"))
answer:write("feat: whistle when it boils")
answer:close()
press("tab c", 0.2, 3.1)

print("say reorder commits")
press("j j j j j j j j", 0.05, 0.3)
press("space", 0, 0.3)
press("j j", 0.3, 0.1)
press("space", 0, 1.1)

print("say sign them all")
press("S", 0, 1.1)

print("say push")
press("P", 0, 2)
