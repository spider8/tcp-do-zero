#!/bin/bash
# Compila AppIcon.icon em Assets.car + AppIcon.icns, em Icon/out.
# Caminhos absolutos: o actool repassa o trabalho a um daemon compartilhado, que resolve
# caminhos relativos a partir da pasta de quem o abriu primeiro.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
rm -rf "$HERE/out" && mkdir -p "$HERE/out"
xcrun actool "$HERE/AppIcon.icon" --compile "$HERE/out" --platform macosx \
  --minimum-deployment-target 26.0 --app-icon AppIcon \
  --output-partial-info-plist "$HERE/out/partial.plist" >/dev/null
[ -f "$HERE/out/Assets.car" ] || { echo "actool não gerou o Assets.car" >&2; exit 1; }
