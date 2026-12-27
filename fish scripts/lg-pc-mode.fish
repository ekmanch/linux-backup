#!/usr/bin/env fish
#
# Marks an HDMI input as a PC on an LG webOS TV: sets the hdmiPcMode flag and
# gives the input the "PC" label and icon that the source list shows.
# With --take-over it first turns the TV on and switches it to that input.
# Both services, at boot and on resume from suspend, run it with --take-over.

argparse take-over -- $argv; or exit 2

set -l TV_IP 192.168.0.12
set -l PORT 2
set -l CMD $HOME/.local/bin/bscpylgtvcommand
# Since the 2026 webOS firmware the TV rejects bscpylgtv's built-in signed
# pairing manifest ("blacklisted certificate"), so pair with an unsigned one.
set -l MANIFEST $HOME/.config/lg-pc-mode/manifest-unsigned.json
# Always name the key file: bscpylgtv otherwise looks in the current directory,
# which is / for the resume service.
set -l KEY_FILE $HOME/.aiopylgtv.sqlite
# The TV's MAC address on one line, needed to turn it on over the network.
set -l MAC_FILE $HOME/.config/lg-pc-mode/tv-mac

# Seconds before giving up: the network and the TV may not be up yet.
set -l GIVE_UP 120

if not test -x $CMD
    echo "lg-pc-mode: $CMD not found or not executable" >&2
    exit 1
end

set -l MAC
if set -q _flag_take_over
    test -r $MAC_FILE; and set MAC (string trim < $MAC_FILE)
    test -n "$MAC"; or echo "lg-pc-mode: no MAC address in $MAC_FILE, can't turn the TV on" >&2
end

# timeout: a TV in a bad state can leave a write hanging forever.
set -l TV_ARGS -p $KEY_FILE -m $MANIFEST $TV_IP
set -l TV timeout 20 $CMD --connect_retry_attempts 2 $TV_ARGS
# For the check whether the TV is on: fail fast, it is repeated until it works.
set -l TV_CHECK timeout 3 $CMD --timeout_connect 1 --connect_retry_attempts 1 $TV_ARGS

# Sends a Wake-on-LAN packet (6 bytes of ff, then the MAC address 16 times)
# every 0.3 s for the given number of seconds. It runs in the background, so a
# check that hangs never holds the packets back: some get lost while the
# network is reconnecting.
set -l SEND_WOL 'import socket, sys, time
packet = b"\xff" * 6 + bytes.fromhex(sys.argv[1].replace(":", "")) * 16
end = time.monotonic() + float(sys.argv[2])
while time.monotonic() < end:
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            s.sendto(packet, ("255.255.255.255", 9))
    except OSError:
        pass
    time.sleep(0.3)'

# After a resume KWin keeps the screen off until there is mouse or keyboard
# input, and the TV shows its screensaver for lack of a signal. This turns the
# screen on. It goes through the user's systemd, which knows the Wayland session.
function screen_on
    set -lx XDG_RUNTIME_DIR /run/user/(id -u)
    timeout 5 systemd-run --user --quiet --collect kscreen-doctor --dpms on &>/dev/null
end

set -l start (date +%s.%N)
set -l sender
if set -q _flag_take_over
    screen_on
    if test -n "$MAC"
        python3 -c $SEND_WOL $MAC $GIVE_UP &
        set sender $last_pid
    end
end

set -l taken_over no
while test (math (date +%s.%N) - $start) -lt $GIVE_UP
    if set -q _flag_take_over; and test $taken_over = no
        # In standby the TV refuses every command, so this only works once it is on.
        if not string match -q "*'state': 'Active',*" -- "$($TV_CHECK get_power_state 2>/dev/null)"
            sleep 0.3
            continue
        end
        $TV launch_app com.webos.app.hdmi$PORT &>/dev/null
        sleep 0.5
        if test "$($TV get_current_app 2>/dev/null)" != com.webos.app.hdmi$PORT
            continue
        end
        set taken_over yes
        test -n "$sender"; and kill $sender 2>/dev/null
        screen_on
        echo "lg-pc-mode: TV is on and showing HDMI $PORT after" (math -s1 (date +%s.%N) - $start)"s"
    end

    # The "True" these return only means the request was sent, not that the TV
    # applied it, so read the input list back and check the label.
    $TV set_settings other "{\"hdmiPcMode\": {\"hdmi$PORT\": true}}" &>/dev/null
    $TV set_device_info_luna HDMI_$PORT pc PC &>/dev/null
    set -l inputs ($TV get_inputs 2>/dev/null)
    if string match -q "*'id': 'HDMI_$PORT', 'label': 'PC'*" -- "$inputs"
        echo "lg-pc-mode: HDMI $PORT is labelled PC after" (math -s1 (date +%s.%N) - $start)"s"
        exit 0
    end
    sleep 1
end

test -n "$sender"; and kill $sender 2>/dev/null
echo "lg-pc-mode: gave up after $GIVE_UP seconds (TV off or unreachable?)" >&2
exit 1
