function adb-qr --description "Pair an Android phone for wireless debugging by QR code"
    set -l name pc-(random 1000 9999)
    set -l pass (openssl rand -hex 8)
    adb start-server
    qrencode -t ANSIUTF8 "WIFI:T:ADB;S:$name;P:$pass;;"
    echo "Waiting for the phone (60 s)..."
    for i in (seq 60)
        set -l addr (adb mdns services | string match -rg "^$name\s+_adb-tls-pairing\._tcp\.?\s+([\d.]+:\d+)")
        if test -n "$addr"
            adb pair $addr[1] $pass
            return
        end
        sleep 1
    end
    echo "No phone found."
    return 1
end