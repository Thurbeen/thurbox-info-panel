#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
UI=${UI:-.cache/check/ui}
bash tests/independence.sh
bash tests/recipe.sh
bash tests/media.sh
python3 scripts/interface.py .cache/check
stylua --check info_panel.lua lib dev tests
selene info_panel.lua lib
selene dev tests --config dev/selene.toml
rumdl check README.md
node --check extension/refresh.mjs
lua tests/format.lua
lua tests/quota.lua
lua tests/host-quota.lua
lua tests/panel.lua "$UI"
lua tests/remote-hosts.lua "$UI"
lua tests/probe.lua "$UI"
lua tests/many-hosts.lua "$UI"
lua tests/scroll.lua "$UI"
lua tests/snapshot.lua "$UI"
lua tests/runtime.lua "$UI"
lua tests/look.lua "$UI"
for scenario in full no-session bare; do
  for width in 28 36 44 80; do
    lua dev/preview.lua "$UI" "$width" "$scenario" >/dev/null
  done
done
python3 tests/smoke.py
python3 tests/look.py
if [ -n "${INFO_PANEL_CORE_BIN:-}" ]; then
  python3 tests/remote-smoke.py --core-bin-dir "$INFO_PANEL_CORE_BIN" \
    --evidence-dir .cache/remote-smoke
fi
