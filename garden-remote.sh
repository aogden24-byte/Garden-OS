#!/bin/zsh
# Start Garden OS + a Claude Code Remote Control server you can reach from the Claude iPhone app.
# Keeps the Mac awake (not the display) while it runs. Ctrl-C to stop.
cd "$(dirname "$0")"
DIR="$PWD"

trusted=$(/opt/homebrew/bin/python3.12 -I -c "
import json, os, sys
try:
    p = json.load(open(os.path.expanduser('~/.claude.json'))).get('projects', {}).get(sys.argv[1], {})
    print('yes' if p.get('hasTrustDialogAccepted') else 'no')
except Exception:
    print('no')
" "$DIR")

if [[ "$trusted" != "yes" ]]; then
  echo "First run: Claude Code needs you to trust this folder once so the Garden OS tools can load."
  echo "  1. Accept the trust prompt."
  echo "  2. If asked about the 'gardenos' MCP server from .mcp.json, approve it."
  echo "  3. Type /exit. This script then starts Remote Control."
  echo
  read "?Press Return to open Claude Code here... "
  claude
fi

open -g -b com.rpdockery.gardenos 2>/dev/null || open -g "$HOME/Applications/Garden OS.app"
echo "Garden OS started. Starting Claude Remote Control."
echo "On your phone: Claude app → Code → pick \"Garden OS\" (or press space here for a QR code)."
exec caffeinate -ims claude remote-control --name "Garden OS"
