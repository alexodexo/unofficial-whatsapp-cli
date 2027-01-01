#!/bin/bash
# Removes the app, the command, the login service, the skill link and the settings. Keeps the chats in ~/.wacli.
set -uo pipefail
service="unofficial-whatsapp-cli.sync"
launchctl bootout "gui/$(id -u)/$service" 2>/dev/null
rm -f ~/Library/LaunchAgents/"$service.plist"
for link in ~/.local/bin/wa ~/.claude/skills/whatsapp; do [ -L "$link" ] && rm "$link"; done
rm -rf ~/Applications/"WhatsApp CLI (unofficial).app" "/Applications/WhatsApp CLI (unofficial).app" ~/.config/wa ~/.cache/wa
echo "Removed. Your chats are still in ~/.wacli."
