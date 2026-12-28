#!/bin/zsh
# Builds scan.edit from source and installs it in ~/Applications.
set -e
"${0:A:h}/app/build.sh" --install
open -R "$HOME/Applications/scan.edit.app"
