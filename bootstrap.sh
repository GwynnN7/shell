#!/usr/bin/env bash
#
# bootstrap.sh — kept so the old one-line install keeps working. The installer now lives in
# novae-dots/dotfiles, which installs the shell along with everything around it; this
# fetches that repo's bootstrap.sh and hands every flag over to it.
#
#   curl -fsSL https://raw.githubusercontent.com/novae-dots/dotfiles/main/bootstrap.sh | bash

set -euo pipefail

URL="https://raw.githubusercontent.com/novae-dots/dotfiles/main/bootstrap.sh"

echo "The installer has moved to novae-dots/dotfiles; running it from there."
script=$(curl -fsSL "$URL")
exec bash -c "$script" bootstrap.sh "$@"
