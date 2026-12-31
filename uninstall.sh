#!/bin/zsh
LABEL=com.jacklusher.voxelreverie
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootout "gui/$(id -u)/$LABEL.menu" 2>/dev/null || true
fixer="$HOME/Applications/VoxelReverie.app/Contents/Resources/fixer"
[[ -x "$fixer" ]] && "$fixer" off
for f in "$HOME/Library/LaunchAgents/$LABEL.plist" "$HOME/Library/LaunchAgents/$LABEL.menu.plist" "$HOME/Applications/VoxelReverie.app"; do
  [[ -e "$f" ]] && trash "$f"
done
echo "Uninstalled."
