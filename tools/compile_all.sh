#!/bin/bash
# tools/compile_all.sh - compile every bots GSC with gsc-tool the way the loader will (includes resolvable),
# then copy the sources into dist/. Exit 1 on the first error.
# Usage: tools/compile_all.sh [--dist]
set -u
cd "$(dirname "$0")/.."
GT=tools/gsc-tool.exe
STOCK="C:/Games/Call of Duty - Modern Warfare 3/custom_scripts/stock"
W=$(mktemp -d)
cp -r "$STOCK/." "$W/"
rm -rf compiled
fail=0
cc() { # compile one file, copy its gscbin into the workdir so later includes resolve
  local src="$1" rel="$2" name; name=$(basename "$1" .gsc)
  out=$("$GT" -m comp -g iw5 -s pc -i server -w "$W" "$src" 2>&1 | grep -v "GSC Tool 1.6\|^compiled")
  if [ -n "$out" ]; then echo "FAIL $rel: $out"; fail=1; return 1; fi
  mkdir -p "$W/$(dirname "$rel")"; cp "compiled/iw5/$name.gscbin" "$W/$rel.gscbin"
}
# the module files that bots.gsc includes (order matters: each needs the previous ones in the workdir)
for m in bots_nav bots_aim bots_weapon bots_objective; do cc "examples/bots/$m.gsc" "maps/mp/$m" || break; done
# waypoint files (data): the ones bots.gsc includes must resolve at compile time
for d in examples/bots/mp_*; do n=$(basename "$d"); for f in "$d"/wps_*.gsc; do cc "$f" "maps/mp/$n/$(basename "$f" .gsc)" || break 2; done; done
[ $fail = 0 ] && cc examples/bots/bots_wp.gsc maps/mp/bots_wp
[ $fail = 0 ] && cc examples/bots/bots_grenade.gsc maps/mp/bots_grenade
[ $fail = 0 ] && cc examples/bots/bots_chat.gsc maps/mp/bots_chat
[ $fail = 0 ] && cc examples/bots/bots_killstreak.gsc maps/mp/bots_killstreak
# bots.gsc far-calls maps/mp/bots_wp_cur (a virtual script the loader writes per map, hook_core.h
# WriteWaypointSelector). For the CLI compile a static stand-in with the mp_dome selector is used.
printf '// compile stand-in for the loader-generated selector (tools/compile_all.sh)\nload()\n{\n\tmaps\\mp\\mp_dome\\wps_dome::load_waypoints();\n}\n' > examples/bots/_bots_wp_cur.gsc
cc examples/bots/_bots_wp_cur.gsc maps/mp/bots_wp_cur; rm -f examples/bots/_bots_wp_cur.gsc
python - <<'PY'
s=open('examples/bots/bots.gsc',encoding='utf-8').read()
key='#include maps\\mp\\bots_wp;\n'
assert key in s, 'bots.gsc lost its bots_wp include'
s=s.replace(key,key+'#include maps\\mp\\bots_wp_cur;\n',1)
open('examples/bots/_bots_full.gsc','w',encoding='utf-8').write(s)
PY
cc examples/bots/_bots_full.gsc maps/mp/_bots_full; r=$?; rm -f examples/bots/_bots_full.gsc
[ $r = 0 ] && cp "$W/maps/mp/_bots_full.gscbin" "$W/maps/mp/bots.gscbin" || fail=1
rm -rf "$W"; [ "${2:-}" = "--keep" ] || rm -rf compiled disassembled
if [ $fail != 0 ]; then echo "COMPILE FAILED"; exit 1; fi
echo "all GSC compiled clean"
if [ "${1:-}" = "--dist" ]; then
  for m in bots bots_nav bots_aim bots_weapon bots_objective bots_wp bots_grenade bots_chat bots_killstreak; do cp "examples/bots/$m.gsc" "dist/custom_scripts/maps/mp/$m.gsc"; done
  echo "copied to dist/custom_scripts/maps/mp"
fi
