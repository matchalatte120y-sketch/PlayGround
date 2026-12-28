#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
DIST_DIR="$PROJECT_DIR/dist"
DEPLOYMENT_DIR="/home/runner/work/_temp/omgithub-web"
DEPLOYMENT_FILE="$DEPLOYMENT_DIR/deployment-output.json"

printf 'Project: %s\nPort: %s\n' "$PROJECT_DIR" "$PORT"
/usr/bin/time -p test -f "$PROJECT_DIR/public/index.html"

# Install project dependencies only when this project declares them.
if [[ -f "$PROJECT_DIR/package.json" ]]; then
  /usr/bin/time -p npm install
  if npm run 2>/dev/null | grep -qE '^[[:space:]]+build([[:space:]]|$)'; then
    /usr/bin/time -p npm run build
  else
    /usr/bin/time -p mkdir -p "$DIST_DIR"
    /usr/bin/time -p cp -a "$PROJECT_DIR/public/." "$DIST_DIR/"
  fi
else
  /usr/bin/time -p python3 -c 'from pathlib import Path; assert Path("public/index.html").is_file(); print("Static project: no package dependencies to install")'
  /usr/bin/time -p mkdir -p "$DIST_DIR"
  /usr/bin/time -p cp -a "$PROJECT_DIR/public/." "$DIST_DIR/"
fi

/usr/bin/time -p test -f "$DIST_DIR/index.html"
/usr/bin/time -p mkdir -p "$DEPLOYMENT_DIR"
/usr/bin/time -p python3 -c 'import json,os; p=os.path.realpath(os.getcwd()); d=os.path.join(p,"dist"); f="/home/runner/work/_temp/omgithub-web/deployment-output.json"; open(f,"w",encoding="utf-8").write(json.dumps({"project":p,"directory":d},separators=(",",":"))+"\n")'

printf 'Serving %s on 0.0.0.0:%s\n' "$DIST_DIR" "$PORT"
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$DIST_DIR"
