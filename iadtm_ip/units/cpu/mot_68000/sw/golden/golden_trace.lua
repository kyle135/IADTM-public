-- Author: Kyle D. Gilsdorf
-- Log every bus access of MAME's Atari ST 68000, with its clock, to $GOLDEN_LOG.
local cpu = manager.machine.devices[":m68000"]
f = io.open(os.getenv("GOLDEN_LOG"), "w")
taps, finished, on = {}, false, false            -- global: a local would be collected and the taps lost
local function tap(name)
  local sp = cpu.spaces[name]
  if not sp then return end
  local tag = (name == "cpu_space") and "C" or "P"
  -- Only from a case's START write to its END write
  local function log(k) return function(o, d, m)
    if k == "w" and o == 0x1800 then
      on, count = true, 0
      if d == 0xffff then finished = true end
    end
    if not on then return end
    f:write(string.format("%s %s %06x %04x %04x %.2f\n", tag, k, o, d & m, m, manager.machine.time:as_double() * 8021247))
    if k == "w" and o == 0x1802 then on = false end
    count = count + 1
    if count == 3000 then print("golden_trace: a case never ends") finished = true on = false end
  end end
  taps[#taps + 1] = sp:install_read_tap(0, 0xffffff, "r" .. name, log("r"))
  taps[#taps + 1] = sp:install_write_tap(0, 0xffffff, "w" .. name, log("w"))
end
tap("program") tap("uprogram") tap("cpu_space")
sub = emu.add_machine_frame_notifier(function() if finished then f:close() manager.machine:exit() end end)
