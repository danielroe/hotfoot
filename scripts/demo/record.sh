#!/usr/bin/env bash
# Records hotfoot in Rex: scripts/demo/record.sh [OUTPUT_DIR]
#
# Writes demo.webp, which the README shows, and demo.mp4, which is sharper and smoother. GitHub plays an
# mp4 in a README only if it was uploaded on its website, so that one isn't committed.
#
# Needs macOS 15 or newer, Xcode's command line tools, Rex, jq, ffmpeg and img2webp (`brew install jq
# ffmpeg webp`), and permission to record the screen for the terminal it runs in. It uses a copy of Rex
# with a home directory, settings and server of its own, so your sessions are neither shown nor changed.
#
# REX_APP     the app to copy (default: /Applications/Rex.app)
# REX_SERVER_BIN  the `rex` that runs the server (default: the one in PATH)
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="${1:-$root/docs}"
app="${REX_APP:-/Applications/Rex.app}"
rex="${REX_SERVER_BIN:-$(command -v rex)}"
bundle=dev.roe.hotfoot.demo
# A socket's path has to be short, so this isn't in TMPDIR.
home=/tmp/hotfoot-demo
state="$home/Library/Application Support/rex"
socket="unix://${state// /%20}/server.sock"
fps=60

if ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked | grep -q true; then
  echo 'record: unlock the screen first, since macOS does not record windows behind the lock' >&2
  exit 1
fi
caffeinate -d -w $$ &

unset REX_BLOCK REX_SERVER REX_SESSION REX_CLIENT
on_demo() { "$rex" -S "$socket" "$@"; }
pause() { perl -e 'select undef, undef, undef, shift' "$1"; }

server_pid='' app_pid='' recorder_pid=''
clean_up() {
  for pid in $recorder_pid $app_pid $server_pid; do
    kill "$pid" 2>/dev/null || true
    # Rex writes its settings as it quits.
    for _ in {1..50}; do kill -0 "$pid" 2>/dev/null || break; pause 0.1; done
  done
  defaults delete "$bundle" 2>/dev/null || true
  rm -rf "$home" "$HOME/Library/Preferences/$bundle.plist"
}
rm -rf "$home"
trap clean_up EXIT

mkdir -p "$home/.config/rex" "$home/bin" "$state" "$home/frames" "$out"
(cd "$root" && blood build --release -o "$home/bin/hotfoot")
"$here/repo.sh" "$home"
cp "$root/rex/init.lua" "$home/.config/rex/init.lua"
# The remote is a directory, so there is nothing to ask GitHub.
printf '#!/bin/sh\necho "none of the git remotes configured" >&2\nexit 1\n' > "$home/bin/gh"
chmod +x "$home/bin/gh"

cp -cR "$app" "$home/Rex.app"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle" "$home/Rex.app/Contents/Info.plist"
codesign --force --deep --sign - "$home/Rex.app" 2>/dev/null
xcrun clang -fobjc-arc -dynamiclib -framework AppKit -o "$home/typist.dylib" "$here/typist.m"
xcrun swiftc -O -o "$home/record" "$here/record.swift"
xcrun swiftc -O -o "$home/compose" "$here/compose.swift"
defaults write "$bundle" Onboarding.firstRun -string not-needed
defaults write "$bundle" rex.client.remoteControl -bool true
defaults write "$bundle" 'NSWindow Frame Workspace' '200 300 1000 600 0 0 2560 1440 '

env -i HOME="$home" USER="$USER" SHELL=/bin/zsh LANG=en_GB.UTF-8 \
  PATH="$home/bin:$(dirname "$rex"):/usr/bin:/bin" \
  "$rex" server run --listen "$socket" --state-dir "$state" > "$home/server.log" 2>&1 &
server_pid=$!
until on_demo whoami > /dev/null 2>&1; do pause 0.2; done

# Rex's own shells log in as you, and would show your prompt and suggest commands from your history.
shell=(env -i HOME="$home" TERM=xterm-256color COLORTERM=truecolor PATH=/usr/bin:/bin
  PROMPT='%F{magenta}%1~%f ❯ ' /bin/zsh -f)
read -r session pane < <(on_demo new kettle --window kettle --cwd "$home/kettle" --shell none --json -- "${shell[@]}" \
  | jq -r '"\(.session_id) \(.initial_windows[0].block_ids[0])"')
for tab in tests notes; do
  on_demo window new "$tab" -s "$session" --focus=false --cwd "$home/kettle" --shell none -- "${shell[@]}" > /dev/null
done

env -i PATH=/usr/bin:/bin open -n -g -a "$home/Rex.app" \
  --env HOME="$home" --env CFFIXED_USER_HOME="$home" --env SHELL=/bin/zsh \
  --env DYLD_INSERT_LIBRARIES="$home/typist.dylib"
until app_pid="$(pgrep -f "^$home/Rex.app/Contents/MacOS/Rex|^/private$home/Rex.app/Contents/MacOS/Rex")"; do pause 0.2; done
pause 4
client="$(on_demo client ls --json | jq -r '.clients[] | select(.info.kind == "app").client_id')"
set_to() { on_demo -C "$client" 'do' "client.setting.$1" value="$2" > /dev/null; }
set_to terminal.typography.size 15
set_to terminal.cursor.shader comet
set_to terminal.cursor.shaders true
set_to interface.active_panes.active_border true
set_to interface.active_panes.active_border_color cyan
set_to interface.active_panes.active_border_opacity 100
set_to interface.active_panes.active_border_animation move
# Rex shows a notice for a few seconds when a setting is changed from outside.
pause 5

# Puts the time before each line.
# shellcheck disable=SC2016
stamp=(perl -MTime::HiRes=time -e '$| = 1; printf "%.3f %s", time, $_ while <STDIN>')
"$home/record" "$app_pid" "$home/demo.mp4" > >("${stamp[@]}" > "$home/record.log") &
recorder_pid=$!
until grep -q recording "$home/record.log"; do
  kill -0 "$recorder_pid" || exit 1
  pause 0.1
done
HOME="$home" on_demo 'do' -s "$session" "$here/film.lua" session="$session" shell="$pane" | "${stamp[@]}" > "$home/events.log"
if [ -n "$(git -C "$home/kettle" rev-list '@{upstream}..HEAD')" ]; then
  echo 'record: the film did not end with everything pushed' >&2
  exit 1
fi
kill -INT "$recorder_pid"
wait "$recorder_pid"
recorder_pid=''

size="$(ffprobe -v error -select_streams v -show_entries stream=width,height -of csv=p=0 "$home/demo.mp4")"
IFS=, read -r width height <<< "$size"
ffmpeg -v error -i "$home/demo.mp4" -vf "fps=$fps" -f rawvideo -pix_fmt bgra - |
  "$home/compose" "$width" "$height" "$fps" "$(cut -d' ' -f1 "$home/record.log")" "$home/events.log" |
  ffmpeg -v error -y -f rawvideo -pix_fmt bgra -s 1920x1290 -r "$fps" -i - \
    -vf scale=out_color_matrix=bt709:out_range=tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -c:v libx264 -preset slow -crf 18 -pix_fmt yuv420p -movflags +faststart "$out/demo.mp4"

# A frame of a WebP lasts a whole number of milliseconds, which 60 a second don't.
ffmpeg -v error -i "$out/demo.mp4" -vf fps=50,scale=1280:-2:flags=lanczos "$home/frames/%05d.png"
# Without -exact, what was on screen before shows through in dark areas.
img2webp -loop 0 -lossy -exact -q 75 -m 4 -d 20 "$home"/frames/*.png -o "$out/demo.webp" > /dev/null
ls -lh "$out"/demo.*
