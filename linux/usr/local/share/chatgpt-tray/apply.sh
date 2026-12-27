#!/bin/sh
# White, sharp ChatGPT tray icon. Run by the pacman hook after each update.
res=${1:-/usr/lib/chatgpt/resources}
src=${2:-/usr/local/share/chatgpt-tray}
asar=$res/app.asar
export LC_ALL=C

install -m644 "$src/icon-chatgpt.png" "$res/icon-chatgpt.png" || exit 1

# Tray icon size: 16 -> 32 logical pixels (64 px at 200% scale).
# Same byte length, so the offsets inside the archive stay valid.
old='i.resize({width:16,height:16,quality:"best"})'
new='i.resize({width:32,height:32,quality:"best"})'
count() { grep -aoF "$1" "$asar" | wc -l; }

if [ "$(count "$old")" -eq 1 ]; then
    tmp=$(mktemp "$res/app.asar.XXXXXX") || exit 1
    sed "s/$old/$new/" "$asar" > "$tmp" &&
        [ "$(stat -c %s "$tmp")" = "$(stat -c %s "$asar")" ] &&
        chmod 644 "$tmp" && mv "$tmp" "$asar" ||
        { rm -f "$tmp"; echo "ChatGPT tray: patch failed, app.asar left alone"; exit 1; }
elif [ "$(count "$new")" -eq 1 ]; then
    :
else
    echo "ChatGPT tray: size code changed, app.asar left alone (icon will be softer)"
fi
