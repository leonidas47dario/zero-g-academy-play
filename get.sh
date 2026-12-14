#!/bin/sh
# Zero-G Academy: Live Mode for a Mac, in one line.
#   curl -fsSL https://leonidas47dario.github.io/zero-g-academy-play/get.sh | sh
# Downloads the game into ~/zero-g-academy/game (replacing an older copy there), then starts it.
# The game checks this Mac and asks before it installs anything.
set -e
SITE="${ZGA_SITE:-https://leonidas47dario.github.io/zero-g-academy-play}"
DEST="$HOME/zero-g-academy/game"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
echo
echo "  Downloading Zero-G Academy..."
/usr/bin/curl -fsSL "$SITE/zero-g-academy.zip" -o "$TMP/game.zip"
/usr/bin/unzip -q "$TMP/game.zip" -d "$TMP/x"
mkdir -p "$HOME/zero-g-academy"
rm -rf "$DEST"
mv "$TMP/x/zero-g-academy" "$DEST"
echo "  The game is in $DEST"
START="$DEST/Start Zero-G Academy (Mac).command"
# Questions are read from the keyboard, also though this script came through a pipe
if [ -z "$ZGA_YES" ] && (: < /dev/tty) 2>/dev/null; then exec /bin/sh "$START" "$@" < /dev/tty; fi
exec /bin/sh "$START" "$@"
