#!/bin/bash
# Records the demo on this Mac: 45 seconds, hands off. Everything you see is real:
# keyboard and mouse events, the app that jumps to the front, Cua Driver as the agent.
# Touch the mouse or the keyboard and it ends at once.
# Needs PeekStage with both permissions and Cua Driver, which also films.
set -uo pipefail
cd "$(dirname "$0")"
D=/tmp/psdemo; P="$HOME/.local/bin/peekstage"; C="$HOME/.local/bin/cua-driver"; out=$D/take; hands=$D/hands
say() { printf '%s' "$1" > $D/caption; }
desk() { open $D/Desk.app; sleep .3; }
[[ -x $hands ]] || ./build.sh $D
# Cua Driver only runs while somebody uses it.
ready() { "$C" status 2>/dev/null | grep -q "capture_ready: true"; }
ready || open -g -a CuaDriver --args serve
for _ in {1..40}; do ready && break; sleep .5; done
ready || { echo "Cua Driver does not start"; exit 4; }
pkill -x Shop; pkill -x Desk; "$P" on >/dev/null; "$P" back >/dev/null
rm -rf $out $D/touched; say " "
stop() { "$C" recording stop >/dev/null 2>&1; pkill -x Shop; pkill -x Desk; kill $watch 2>/dev/null; "$P" view close >/dev/null 2>&1; [[ -e $D/touched ]] || $hands move "$mx" "$my" .1; }
read -r mx my < <($hands where); $hands move 700 880 .1
$hands watch $$ > $D/watch.log & watch=$!
trap 'stop; echo "stopped: somebody touched the mouse or the keyboard"; exit 3' TERM
open -n $D/Desk.app --args $D/caption; sleep 1.5
"$P" off >/dev/null; sleep .5
defaults write local.peekstage "NSWindow Frame main" "776 250 700 469 0 0 1512 949 "
# Cua films the real screen only if the stage is added later.
"$C" recording start $out --video >/dev/null || { stop; echo "Cua Driver does not record"; exit 4; }
"$P" on >/dev/null; sleep 1.5

say "clear Your agent tests an app. You write."
sleep 1.2
$hands type "Dear Sam, the numbers for this week look good. We sold more coffee " & h=$!
sleep 1.8; open $D/Shop.app; wait $h
say "Your words land in the wrong app."; sleep 2
pkill -x Shop; sleep .8
say "It rebuilds, and jumps in your face again."
$hands type "than ever, " & h=$!; sleep .3; open $D/Shop.app; wait $h; sleep 2
pkill -x Shop; sleep .5

say "clear The same, with PeekStage."
"$P" view >/dev/null; sleep .6; desk; sleep 1
$hands type "Dear Sam, the numbers for this week look good. We sold more coffee than ever, and the new shop opens on Monday. " & h=$!
sleep .8; pid=$("$P" open $D/Shop.app | sed 's/.*"pid":\([0-9]*\).*/\1/')
say "The app runs on its own screen. You keep writing."
python3 agent.py "$pid" Sam 3; wait $h
sleep 1.2; pkill -x Shop
say "It rebuilds. You don't even notice."
$hands type "See you there!" & h=$!
pid=$("$P" open $D/Shop.app | sed 's/.*"pid":\([0-9]*\).*/\1/'); python3 agent.py "$pid" Eva 1; wait $h; sleep 1
say "Want to step in? Move your mouse into the picture."
. ./move.sh
say "Its own screen. Your mouse and keyboard stay yours."; sleep 2.5
stop; sleep 1
[[ -s $out/recording.mp4 ]] || { echo "no film"; exit 4; }
echo $out/recording.mp4
