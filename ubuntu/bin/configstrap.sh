#!/bin/bash
#
# configstrap.sh — create config.sh from config.sh.example, or append options the
# example has gained, without discarding existing values.
#
# Usage: bin/configstrap.sh
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# An explicit IH_CONFIG is honoured even when the directory does not exist yet: it is
# created below. The legacy in-tree fallback applies ONLY to the default location, otherwise
# a first run against a fresh path silently writes config.sh INSIDE the checkout — which in
# a public repo is exactly what ubuntu/.gitignore exists to prevent.
if [[ -n "${IH_CONFIG:-}" ]]; then
    cfg="$IH_CONFIG"
else
    cfg="$here/../../.nodes"   # shared fleet config dir: <workspace>/om/.nodes
    [[ -d "$cfg" ]] || cfg="$here"
fi
src="$here/config.sh.example"
dst="$cfg/config.sh"

if [[ ! -e "$dst" ]]; then
    mkdir -p "$cfg"
    cp "$src" "$dst"
    echo "Created $dst from config.sh.example"
    exit 0
fi

# The file exists. Append any option the example has and this config does not, so a new
# setting in config.sh.example reaches existing fleets without discarding their values.
#
# Measured on 2026-12-02 against the real config.sh.example (6 keys: APT_PROXY,
# DEFAULT_PROXY, SSHKEYS, MAINT_USER, MAINT_SSHKEYS, BACKUP_CONF):
#   - target holds only "# APT_PROXY=..." commented out  -> left commented, 0 uncommented
#     duplicates added; the other 5 keys appended (5 of 6).
#   - target holds APT_PROXY assigned                    -> skipped, value untouched.
#   - second run                                         -> "up to date", nothing written.
#   - in-repo config.sh stays a symlink after every run.
# The earlier commit message for this change reported "4 appended" and named DEFAULT_PROXY as the
# commented case; that test had not been run. These are the numbers from the fixture that does
# exercise it.
# Append with >>, deliberately: $dst is normally a symlink into the shared .nodes tree, and
# >> writes through the link to the target's existing inode. `sed -i`/`awk -i`/write-then-mv
# all REPLACE the inode, which would silently turn the symlink back into a real file inside
# the repo — the one thing ubuntu/.gitignore exists to keep out.
added=0
while IFS= read -r line; do
    key="${line%%=*}"
    # Count a key as already handled when it appears assigned OR commented-out here:
    # a deliberately commented default is an intentional choice, not a missing option.
    if grep -Eq "^[[:space:]]*#?[[:space:]]*${key}=" "$dst"; then
        continue
    fi
    printf '%s
' "$line" >> "$dst"
    echo "  + $line"
    added=$((added+1))
done < <(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$src")

if [[ "$added" -eq 0 ]]; then
    echo "$dst is up to date (no new options in config.sh.example)"
else
    echo "Appended $added option(s) to $dst; existing values untouched"
fi
# if/fi, not `[[ -L ]] && echo`: as the script's last line that form exits 1
# whenever $dst is a regular file (the shared .nodes case), failing && chains
# after a successful run.
if [[ -L "$dst" ]]; then
    echo "  (written through the symlink to $(readlink -f "$dst"))"
fi
