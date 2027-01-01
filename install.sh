#!/bin/bash
# Builds the app, puts it into ~/Applications and links the `wa` command into ~/.local/bin.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
name="WhatsApp CLI (unofficial).app"
mkdir -p ~/Applications ~/.local/bin
rm -rf ~/Applications/"$name"
mv "build/$name" ~/Applications/  # moved, so that Spotlight finds only one
ln -sfn ~/Applications/"$name/Contents/Resources/wa" ~/.local/bin/wa
echo "Installed. Open \"WhatsApp CLI (unofficial)\" to choose what is shared."
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "Add ~/.local/bin to your PATH to use the wa command." ;; esac
