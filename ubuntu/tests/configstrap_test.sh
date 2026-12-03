#!/usr/bin/env bash
# configstrap contract: the real config lives in <repo>/../.nodes, the in-repo
# ubuntu/config.sh is always a symlink, and a legacy real file is migrated.
# Hermetic: every case runs in a mktemp copy of ubuntu/, nothing touches the
# real shared tree.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UBUNTU="$(dirname "$SCRIPT_DIR")"
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
no(){ FAIL=$((FAIL+1)); printf 'FAIL %s\n' "$1"; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkrepo(){ mkdir -p "$1/repo"; cp -a "$UBUNTU" "$1/repo/ubuntu"; rm -f "$1/repo/ubuntu/config.sh"; }

# 1. fresh checkout: no ../.nodes, no in-repo config -> both created
mkrepo "$T/c1"
if bash "$T/c1/repo/ubuntu/bin/configstrap.sh" >"$T/c1/out" 2>&1 \
   && [ -f "$T/c1/.nodes/config.sh" ] \
   && [ -L "$T/c1/repo/ubuntu/config.sh" ] \
   && [ "$(readlink "$T/c1/repo/ubuntu/config.sh")" = "../../.nodes/config.sh" ]; then
  ok "fresh: shared config created + in-repo symlink auto-created"
else no "fresh case"; cat "$T/c1/out"; fi

# 2. legacy real file, shared config absent -> wholesale migration, values win
mkrepo "$T/c2"
printf 'MAINT_USER="fleetadmin"\nSSHKEYS="custom-key"\n' > "$T/c2/repo/ubuntu/config.sh"
if bash "$T/c2/repo/ubuntu/bin/configstrap.sh" >"$T/c2/out" 2>&1 \
   && grep -q 'MAINT_USER="fleetadmin"' "$T/c2/.nodes/config.sh" \
   && grep -q '^BACKUP_CONF=' "$T/c2/.nodes/config.sh" \
   && [ -L "$T/c2/repo/ubuntu/config.sh" ]; then
  ok "legacy real file migrated wholesale, values preserved, example keys appended"
else no "migration-absent"; cat "$T/c2/out"; fi

# 3. legacy real file, shared config exists -> append missing, shared wins conflicts
mkrepo "$T/c3"; mkdir -p "$T/c3/.nodes"
printf 'MAINT_USER="shared"\n' > "$T/c3/.nodes/config.sh"
printf 'MAINT_USER="local"\nEXTRA_KEY="x"\n' > "$T/c3/repo/ubuntu/config.sh"
if bash "$T/c3/repo/ubuntu/bin/configstrap.sh" >"$T/c3/out" 2>&1 \
   && grep -q 'MAINT_USER="shared"' "$T/c3/.nodes/config.sh" \
   && grep -q 'EXTRA_KEY="x"' "$T/c3/.nodes/config.sh" \
   && [ -L "$T/c3/repo/ubuntu/config.sh" ]; then
  ok "legacy real file with existing shared config: append missing, shared wins"
else no "migration-exists"; cat "$T/c3/out"; fi

# 4. no-op: correct symlink + complete shared config
mkrepo "$T/c4"; mkdir -p "$T/c4/.nodes"
cp "$UBUNTU/config.sh.example" "$T/c4/.nodes/config.sh"
ln -s ../../.nodes/config.sh "$T/c4/repo/ubuntu/config.sh"
if bash "$T/c4/repo/ubuntu/bin/configstrap.sh" >"$T/c4/out" 2>&1 \
   && grep -q 'up to date' "$T/c4/out" \
   && [ -L "$T/c4/repo/ubuntu/config.sh" ]; then
  ok "no-op: up to date, symlink intact, exit 0"
else no "no-op"; cat "$T/c4/out"; fi

# 5. IH_CONFIG override is honoured and never touches the in-repo pointer
mkrepo "$T/c5"; mkdir -p "$T/c5/elsewhere"
bash "$T/c5/repo/ubuntu/bin/configstrap.sh" >/dev/null 2>&1
if IH_CONFIG="$T/c5/elsewhere" bash "$T/c5/repo/ubuntu/bin/configstrap.sh" >"$T/c5/out" 2>&1 \
   && [ -f "$T/c5/elsewhere/config.sh" ] \
   && [ "$(readlink "$T/c5/repo/ubuntu/config.sh")" = "../../.nodes/config.sh" ]; then
  ok "IH_CONFIG honoured, in-repo link untouched"
else no "IH_CONFIG"; cat "$T/c5/out"; fi

echo
echo "configstrap: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]