#!/usr/bin/env fish
#
# Marks an HDMI input as a PC on an LG webOS TV: sets the hdmiPcMode flag and
# gives the input the "PC" label and icon that the source list shows.
# Run on boot and on resume from suspend.

set -l TV_IP 192.168.0.12
set -l PORT 2
set -l CMD $HOME/.local/bin/bscpylgtvcommand
# Since the 2026 webOS firmware the TV rejects bscpylgtv's built-in signed
# pairing manifest ("blacklisted certificate"), so pair with an unsigned one.
set -l MANIFEST $HOME/.config/lg-pc-mode/manifest-unsigned.json
# Always name the key file: bscpylgtv otherwise looks in the current directory,
# which is / for the resume service.
set -l KEY_FILE $HOME/.aiopylgtv.sqlite

# The TV may not be powered on / reachable yet at boot.
set -l MAX_TRIES 12
set -l DELAY 10

if not test -x $CMD
    echo "lg-pc-mode: $CMD not found or not executable" >&2
    exit 1
end

# timeout: a TV in a bad state can leave a write hanging forever.
set -l TV timeout 20 $CMD -p $KEY_FILE -m $MANIFEST $TV_IP

for i in (seq $MAX_TRIES)
    # The "True" these return only means the request was sent, not that the TV
    # applied it, so read the input list back and check the label.
    $TV set_settings other "{\"hdmiPcMode\": {\"hdmi$PORT\": true}}" &>/dev/null
    $TV set_device_info_luna HDMI_$PORT pc PC &>/dev/null
    set -l inputs ($TV get_inputs 2>/dev/null)
    if string match -q "*'id': 'HDMI_$PORT', 'label': 'PC'*" -- "$inputs"
        echo "lg-pc-mode: HDMI $PORT is labelled PC (attempt $i)"
        exit 0
    end
    echo "lg-pc-mode: attempt $i/$MAX_TRIES failed" >&2
    test $i -lt $MAX_TRIES; and sleep $DELAY
end

echo "lg-pc-mode: gave up after $MAX_TRIES attempts (TV off or unreachable?)" >&2
exit 1
