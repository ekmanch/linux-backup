--[[
devialet-volume.lua - route mpv's mouse wheel to a Devialet Expert amplifier

Scrolling over the mpv window changes the amplifier's volume instead of
mpv's own software volume. mpv's volume is left untouched (keep it at 100
in mpv.conf so the digital signal to the DAC is unattenuated).

INSTALL
    cp devialet-volume.lua ~/.config/mpv/scripts/
    cp devialet-volume.conf ~/.config/mpv/script-opts/      # optional, see OPTIONS

    No input.conf line is needed. mp.add_key_binding() overrides mpv's
    builtin "WHEEL_UP add volume 2" defaults directly. If you *do* bind
    WHEEL_UP/WHEEL_DOWN yourself in input.conf, that wins over this script;
    point them at the script instead:
        WHEEL_UP    script-binding devialet-volume/up
        WHEEL_DOWN  script-binding devialet-volume/down

REQUIRES
    devialet-ctl          on PATH (/usr/local/bin or /usr/bin) - sends the UDP command.
    devialet-remote-daemon running (systemctl --user status devialet-remote-daemon).
                          devialet-ctl only accepts an absolute dB value, so the
                          current level, mute state, power state and the selected
                          amp's IP are read from the daemon over D-Bus with busctl.
                          After every accepted command the daemon is told what was
                          sent (NotifyVolumeCommand / NotifyMuteCommand, also via
                          busctl) so it mirrors the value at once and the Plasma
                          widget shows its volume toast.

OPTIONS  (~/.config/mpv/script-opts/devialet-volume.conf, or
          --script-opts=devialet-volume-step_db=0.5)
    step_db          dB per wheel notch. Default 1.0 (widget default; widget offers 0.5/1/2).
    follow_widget_limits
                     Take the ceiling and floor from the Plasma widget's own settings
                     (ConfigDialog "Volume ceiling" / "Volume floor"), read from
                     ~/.config/plasma-org.kde.plasma.desktop-appletsrc. Default yes.
                     Re-read at the start of every scroll burst, so a change in the
                     ConfigDialog applies without an mpv restart. See WIDGET LIMITS.
    hard_limit_db    Ceiling the amp is never sent past. Default -10. Only used when
                     follow_widget_limits is off or the widget's settings have never
                     been readable in this mpv session. The effective ceiling is
                     passed to devialet-ctl --hard-limit-db, so the clamp is enforced
                     by the CLI as well as here.
    floor_db         Lowest level a scroll will go to. Default -45. Same fallback
                     role as hard_limit_db.
    unmute_on_scroll Scrolling while muted sends "mute off" first, like the widget. Default yes.
    min_interval_ms  Minimum spacing between two UDP commands. Default 40.
    resync_after_s   After this much scroll-free time, re-read the level from the
                     daemon instead of trusting the last value we sent. Default 1.5.
    osd_mode         Where the new level is shown after a scroll. Default "widget".
                       widget  only the Plasma widget's toast: the daemon is told about
                               each command over D-Bus, nothing is drawn in the mpv window
                       mpv     only mpv's own on-screen text: the D-Bus notification is
                               skipped entirely, so the widget shows no toast
                       widget_mpv  widget toast and mpv text together
                       native  mpv's native scroll behaviour, i.e. the PC's own volume
                               (mpv's stream volume on the audio device it plays through)
                               instead of the amp. The wheel bindings are not registered,
                               so WHEEL_UP/WHEEL_DOWN do mpv's default "add volume 2" /
                               "add volume -2" exactly as if this script were not loaded.
                     Any other value logs a warning and behaves as "widget".
                     Read once at load; changing it needs an mpv restart.
                     Error messages (devialet-ctl missing, daemon down, amp off, a
                     rejected command) are always shown on mpv's OSD, whatever osd_mode is.
    osd_duration_s   How long mpv's own on-screen level stays visible ("mpv"/"widget_mpv").
                     Default 1.0.

WIDGET LIMITS
    The widget keeps its settings in Plasma's applet config, in the group
    "[Containments][N][Applets][M][Configuration][General]" of the applet whose
    plugin is com.ekmanch.devialetremote. The applet is found by that plugin
    id, so its N/M numbers may change (widget removed and re-added). KConfig
    does not write a key that is at its default, so a missing hardLimitDb /
    volumeFloorDb means the widget default (-10 / -50). With several widget
    instances the lowest ceiling and the highest floor win.
    If the file or the applet cannot be found, or the values are unusable
    (not numbers, floor >= ceiling), a warning is logged and the limits last
    read from the widget stay in force; before any successful read those are
    hard_limit_db / floor_db.

HOW RAPID SCROLLING IS HANDLED
    Wheel notches only accumulate a pending delta. At most one devialet-ctl
    process is ever in flight, and a new one is started no sooner than
    min_interval_ms after the previous one; when it starts, it sends the
    *current* accumulated target, not one packet per notch. Spinning the wheel
    hard therefore produces a handful of packets that converge on the final
    value, never a queue of stale steps. Within a burst the base level is the
    value we last sent (the amp's status broadcast lags by up to ~1s); after
    resync_after_s of quiet the daemon is asked again, so changes made from the
    remote or the widget in between are picked up.

FAILURE MODES  (all shown as an mpv OSD message regardless of osd_mode, nothing is silent)
    - devialet-ctl not on PATH
    - busctl missing or the daemon not running / not on the session bus
    - no amp selected in the daemon, or the amp powered off
    - devialet-ctl exiting non-zero
    - NotifyVolumeCommand / NotifyMuteCommand rejected by the daemon: the amp
      already has the packet, so this is logged (msg.error) on every occurrence
      and shown on the OSD once per mpv session. Successful calls are logged at
      verbose level (mpv -v, or --msg-level=devialet_volume=v).
]]

local mp = require "mp"
local msg = require "mp.msg"

local o = {
    step_db = 1.0,
    hard_limit_db = -10.0,
    floor_db = -45.0,
    follow_widget_limits = true,
    unmute_on_scroll = true,
    min_interval_ms = 40,
    resync_after_s = 1.5,
    osd_duration_s = 1.0,
    osd_mode = "widget",
}
require("mp.options").read_options(o, "devialet-volume")

-- mp.options stores string values verbatim with no validation, so an unknown
-- osd_mode would otherwise silently disable both kinds of feedback.
local OSD_MODES = { widget = true, mpv = true, widget_mpv = true, native = true }
if not OSD_MODES[o.osd_mode] then
    msg.warn(string.format("osd_mode '%s' is not one of widget/mpv/widget_mpv/native, using 'widget'",
        tostring(o.osd_mode)))
    o.osd_mode = "widget"
end
-- The two feedback gates. Error messages bypass both (see fail()). "native"
-- is handled at the bottom of the file by not binding the wheel at all.
local show_mpv_osd  = o.osd_mode == "mpv"    or o.osd_mode == "widget_mpv"
local notify_widget = o.osd_mode == "widget" or o.osd_mode == "widget_mpv"

local CTL = "devialet-ctl"
local BUS = "busctl"
local DBUS_NAME = "com.ekmanch.DevialetRemote"
local DBUS_PATH = "/com/ekmanch/DevialetRemote/Amp"
local DBUS_IFACE = "com.ekmanch.DevialetRemote.Amp1"

-- ---------------------------------------------------------------- state --
local pending_db = 0          -- accumulated, not yet sent wheel delta
local inflight = false        -- a subprocess chain is running
local timer = nil             -- min-interval / coalescing timer
local last_sent_db = nil      -- last target we handed to devialet-ctl
local last_sent_at = -math.huge
local known_muted = false     -- mute state as last read from the daemon
local known_ip = nil          -- selected amp IP as last read from the daemon
local ctl_missing = false     -- set once devialet-ctl fails to spawn

-- ------------------------------------------------------------- helpers --
local function osd(text, dur)
    mp.osd_message(text, dur or o.osd_duration_s)
end

-- Level feedback after a scroll, gated on osd_mode. Errors call osd()
-- directly and are never gated: a scroll that changed nothing must be
-- visible whichever success-path feedback the user prefers.
local function level_osd(text)
    if show_mpv_osd then osd(text) end
end

local function fail(text)
    msg.error(text)
    osd("Devialet: " .. text, 3)
end

-- ------------------------------------------------------- widget limits --
-- Effective ceiling/floor. Starts as the conf values and is replaced by the
-- Plasma widget's own settings whenever those can be read (see WIDGET LIMITS
-- in the header).
local limits = { ceiling = o.hard_limit_db, floor = o.floor_db, source = "conf" }

local WIDGET_PLUGIN = "com.ekmanch.devialetremote"
-- Defaults of hardLimitDb / volumeFloorDb in the widget's
-- plasmoid/contents/config/main.xml. KConfig leaves a key at its default out
-- of the file, so these must match that file.
local WIDGET_DEFAULT_CEILING_DB = -10.0
local WIDGET_DEFAULT_FLOOR_DB = -50.0

local function appletsrc_path()
    local base = os.getenv("XDG_CONFIG_HOME")
    if not base or base == "" then
        local home = os.getenv("HOME")
        if not home or home == "" then return nil end
        base = home .. "/.config"
    end
    return base .. "/plasma-org.kde.plasma.desktop-appletsrc"
end

-- A failed read keeps whatever limits are in force (the last good widget
-- values, or the conf values if there never were any) rather than dropping
-- back to the conf, which may well be the louder of the two.
local limits_warned = {}

local function limits_unreadable(why)
    if limits_warned[why] then return end
    limits_warned[why] = true
    msg.warn(string.format("widget limits not read (%s), keeping limit %s dB, floor %s dB (%s)",
        why, tostring(limits.ceiling), tostring(limits.floor), limits.source))
end

local function refresh_limits()
    if not o.follow_widget_limits then return end
    local path = appletsrc_path()
    if not path then return limits_unreadable("HOME not set") end
    local f = io.open(path, "r")
    if not f then return limits_unreadable("cannot open " .. path) end

    local groups, cur = {}, nil
    for line in f:lines() do
        local header = line:match("^(%[.*%])%s*$")
        if header then
            cur = groups[header] or {}
            groups[header] = cur
        elseif cur then
            local k, v = line:match("^([^=]+)=(.*)$")
            if k then cur[k] = v end
        end
    end
    f:close()

    local ceiling, floor
    for header, g in pairs(groups) do
        if g.plugin == WIDGET_PLUGIN then
            local cfg = groups[header .. "[Configuration][General]"] or {}
            local c = cfg.hardLimitDb == nil and WIDGET_DEFAULT_CEILING_DB or tonumber(cfg.hardLimitDb)
            local fl = cfg.volumeFloorDb == nil and WIDGET_DEFAULT_FLOOR_DB or tonumber(cfg.volumeFloorDb)
            if not c or not fl then
                return limits_unreadable("hardLimitDb/volumeFloorDb is not a number")
            end
            -- several instances: the most restrictive pair
            ceiling = ceiling and math.min(ceiling, c) or c
            floor = floor and math.max(floor, fl) or fl
        end
    end
    if not ceiling then return limits_unreadable("no " .. WIDGET_PLUGIN .. " applet in " .. path) end
    if floor >= ceiling then
        return limits_unreadable(string.format("floor %s >= ceiling %s", tostring(floor), tostring(ceiling)))
    end

    if ceiling ~= limits.ceiling or floor ~= limits.floor or limits.source ~= "widget" then
        msg.verbose(string.format("limits from widget: limit %s dB, floor %s dB",
            tostring(ceiling), tostring(floor)))
    end
    limits.ceiling, limits.floor, limits.source = ceiling, floor, "widget"
end

local function clamp(db)
    return math.min(limits.ceiling, math.max(limits.floor, db))
end

-- amp resolution is 0.5 dB (raw status byte / 2), keep targets on that grid
local function snap(db)
    return math.floor(db * 2 + 0.5) / 2
end

local function fmt_db(db)
    return string.format("%.1f", db)
end

-- Async subprocess. playback_only=false is essential: the default (true)
-- refuses to start the process while nothing is playing (idle / keep-open
-- after EOF) and kills it when the current file ends.
local function run(args, capture, cb)
    mp.command_native_async({
        name = "subprocess",
        args = args,
        playback_only = false,
        capture_stdout = capture,
        capture_stderr = true,
    }, function(ok, res, err)
        if not ok or not res then
            cb(nil, err or "subprocess failed")
            return
        end
        cb(res)
    end)
end

-- Returns true if the process could not even be started (binary missing).
local function spawn_failed(res)
    return res.error_string == "init"
end

-- ---------------------------------------------------- daemon state read --
-- busctl prints one "<sig> <value>" line per property, in argument order.
local function parse_busctl(stdout)
    local lines = {}
    for line in stdout:gmatch("[^\n]+") do lines[#lines + 1] = line end
    if #lines < 4 then return nil end
    local ip = lines[1]:match('^s%s+"(.*)"$')
    local power = lines[2]:match('^s%s+"(.*)"$')
    local muted = lines[3]:match('^b%s+(%a+)$')
    local vol = tonumber(lines[4]:match('^d%s+(%S+)$'))
    if ip == nil or power == nil or muted == nil or vol == nil then return nil end
    return { ip = ip, power = power, muted = (muted == "true"), volume_db = vol }
end

local function read_state(cb)
    run({ BUS, "--user", "get-property", DBUS_NAME, DBUS_PATH, DBUS_IFACE,
          "AmpIp", "PowerState", "Muted", "VolumeDb" }, true,
        function(res, err)
            if not res then return cb(nil, err) end
            if spawn_failed(res) then return cb(nil, "busctl not found on PATH") end
            if res.status ~= 0 then
                local e = (res.stderr or ""):gsub("%s+$", "")
                if e:find("ServiceUnknown") or e:find("not provided") then
                    return cb(nil, "daemon not running (devialet-remote-daemon)")
                end
                return cb(nil, "busctl failed: " .. (e ~= "" and e or ("exit " .. tostring(res.status))))
            end
            local st = parse_busctl(res.stdout or "")
            if not st then return cb(nil, "unexpected busctl output") end
            cb(st)
        end)
end

-- ---------------------------------------------------- daemon notification --
-- Tell the daemon what was just sent, after devialet-ctl returned 0. The
-- daemon mirrors the value into VolumeDb / Muted immediately (its 400 ms
-- pending mask, hiding the ~1 s status-broadcast lag) and emits
-- VolumeCommandNotified / MuteCommandNotified, which the Plasma widget turns
-- into its OSD toast. Changes the daemon only observes from the amp never
-- take that path, so without this call the widget stays silent for scrolls.
--
-- The "--" is mandatory: without it busctl parses a negative dB value as a
-- command-line option ("busctl: unrecognized option '-2'") and exits 1.
--
-- The amp already has the packet by the time this runs, so a failure here
-- never counts as a failed step: it is logged every time and put on the OSD
-- once per session, then the chain continues.
--
-- Skipped entirely (no D-Bus call) when osd_mode is "mpv" (and never reached
-- in "native", which binds nothing). The
-- only other effect of the call is the daemon's 400 ms pending mirror of
-- VolumeDb/Muted, which just makes the widget's own readout update at once
-- instead of on the amp's next status broadcast; the amp itself is never
-- touched by it, and this script re-reads the daemon only after
-- resync_after_s, past that window.
local notify_warned = false

local function notify(method, sig, ip, value, cb)
    if not notify_widget then cb(); return end
    local label = string.format("%s(%s, %s)", method, ip, value)
    local function report(why)
        msg.error(label .. " failed: " .. why)
        if not notify_warned then
            notify_warned = true
            osd("Devialet: " .. method .. " failed (see log)", 3)
        end
    end
    run({ BUS, "--user", "call", "--", DBUS_NAME, DBUS_PATH, DBUS_IFACE, method, sig, ip, value },
        false,
        function(res, err)
            if not res then
                report("could not run busctl: " .. tostring(err))
            elseif spawn_failed(res) then
                report("busctl not found on PATH")
            elseif res.status ~= 0 then
                local e = (res.stderr or ""):gsub("%s+$", "")
                report(e ~= "" and e or ("busctl exit " .. tostring(res.status)))
            else
                msg.verbose(label .. " ok")
            end
            cb()
        end)
end

local function notify_volume(ip, db, cb)
    notify("NotifyVolumeCommand", "sd", ip, fmt_db(db), cb)
end

local function notify_mute(ip, muted, cb)
    notify("NotifyMuteCommand", "sb", ip, muted and "true" or "false", cb)
end

-- --------------------------------------------------------------- sending --
local function send_volume(ip, target, cb)
    msg.verbose("send volume " .. fmt_db(target) .. " to " .. ip)
    run({ CTL, "--ip", ip, "volume", fmt_db(target), "--hard-limit-db", fmt_db(limits.ceiling) },
        false, cb)
end

local function send_unmute(ip, cb)
    run({ CTL, "--ip", ip, "mute", "off" }, false, cb)
end

local schedule -- forward declaration

local function finish(ok_target)
    inflight = false
    if ok_target then
        last_sent_db = ok_target
        last_sent_at = mp.get_time()
    end
    if pending_db ~= 0 then schedule() end
end

local function check_ctl(res, err)
    if not res then fail(err or "devialet-ctl failed to run"); return false end
    if spawn_failed(res) then
        ctl_missing = true
        fail("devialet-ctl not found on PATH")
        return false
    end
    if res.status ~= 0 then
        local e = (res.stderr or ""):gsub("%s+$", "")
        fail("devialet-ctl exit " .. tostring(res.status) .. (e ~= "" and (": " .. e) or ""))
        return false
    end
    return true
end

local function apply(ip, base_db, muted)
    local target = snap(clamp(base_db + pending_db))
    pending_db = 0
    local do_unmute = muted and o.unmute_on_scroll

    if target == base_db and last_sent_db ~= nil and not do_unmute then
        -- already at the floor/limit; nothing to send. The daemon is still
        -- told, with the unchanged value, so the widget's toast shows the
        -- limit - the daemon emits its signal even then, like KDE's own OSD
        -- at max volume, and this is the case that was designed for.
        level_osd(string.format("Devialet  %s dB  (limit)", fmt_db(target)))
        notify_volume(ip, target, function() finish(nil) end)
        return
    end

    level_osd(string.format("Devialet  %s dB%s", fmt_db(target), do_unmute and "  (unmuted)" or ""))

    local function volume_step()
        send_volume(ip, target, function(res, err)
            if not check_ctl(res, err) then finish(nil); return end
            notify_volume(ip, target, function() finish(target) end)
        end)
    end

    if do_unmute then
        send_unmute(ip, function(res, err)
            if not check_ctl(res, err) then finish(nil); return end
            known_muted = false
            notify_mute(ip, false, volume_step)
        end)
    else
        volume_step()
    end
end

local function flush()
    timer = nil
    if pending_db == 0 or inflight then return end
    inflight = true

    local fresh = last_sent_db ~= nil and (mp.get_time() - last_sent_at) < o.resync_after_s
    if fresh then
        -- mid-burst: trust what we last sent, skip the D-Bus round trip
        apply(known_ip, last_sent_db, known_muted)
        return
    end

    refresh_limits()
    read_state(function(st, err)
        if not st then
            pending_db = 0
            fail(err)
            finish(nil)
            return
        end
        if st.ip == "" then
            pending_db = 0
            fail("no amplifier selected in the daemon")
            finish(nil)
            return
        end
        if st.power ~= "On" then
            pending_db = 0
            fail("amplifier is " .. st.power:lower())
            finish(nil)
            return
        end
        known_ip = st.ip
        known_muted = st.muted
        apply(st.ip, st.volume_db, st.muted)
    end)
end

schedule = function()
    if inflight or timer then return end
    local wait = o.min_interval_ms / 1000 - (mp.get_time() - last_sent_at)
    if wait > 0 then
        timer = mp.add_timeout(wait, flush)
    else
        flush()
    end
end

-- ---------------------------------------------------------- wheel input --
local function on_wheel(direction)
    return function(ev)
        if ev and ev.event == "up" then return end
        if ctl_missing then
            fail("devialet-ctl not found on PATH")
            return
        end
        pending_db = pending_db + direction * o.step_db
        schedule()
    end
end

-- osd_mode "native": register nothing, so mpv's builtin wheel bindings
-- ("add volume 2" / "add volume -2", priority below any script section)
-- stay in effect, the PC's own volume is what scrolls, and the amp is never
-- commanded. Options are read once at load, so this is a load-time decision
-- like every other option here.
if o.osd_mode == "native" then
    msg.info("osd_mode native: wheel not bound, mpv's own volume bindings apply; amp not controlled")
    return
end

-- complex=true so each notch is delivered as one "press" table with a scale
-- field; without the scalable flag mpv accumulates high-resolution touchpad
-- deltas into whole notches for us, so every call is exactly one step.
mp.add_key_binding("WHEEL_UP",   "up",   on_wheel(1),  { complex = true })
mp.add_key_binding("WHEEL_DOWN", "down", on_wheel(-1), { complex = true })

-- ------------------------------------------------------- startup checks --
-- devialet-ctl with no args exits 1 and prints usage; only a spawn failure
-- (error_string == "init") means it is absent from PATH.
run({ CTL }, false, function(res, err)
    if not res then return end
    if spawn_failed(res) then
        ctl_missing = true
        fail("devialet-ctl not found on PATH - wheel will not control the amp")
    else
        refresh_limits()
        msg.info(string.format("ready: step %s dB, limit %s dB, floor %s dB (from %s), osd_mode %s",
            fmt_db(o.step_db), fmt_db(limits.ceiling), fmt_db(limits.floor), limits.source, o.osd_mode))
    end
end)
