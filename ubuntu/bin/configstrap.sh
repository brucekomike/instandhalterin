#!/bin/bash
#
# configstrap.sh — bootstrap the shared config and keep the in-repo pointer a symlink.
#
# Contract (owner rule 2026-12-03: config files stay out of the repo):
#   - the real config.sh lives at <repo>/../.nodes/config.sh (created if missing);
#   - ubuntu/config.sh is ALWAYS a symlink to ../../.nodes/config.sh — created if
#     absent, and a legacy real file there is migrated into the shared tree and
#     replaced by the link;
#   - new options in config.sh.example are appended to the shared config without
#     discarding existing values.
# An explicit IH_CONFIG overrides the destination and is created if missing; that
# flow never touches the in-repo pointer (it is used by fixtures and probes).
#
# Usage: bin/configstrap.sh
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -n "${IH_CONFIG:-}" ]]; then
    cfg="$IH_CONFIG"
    manage_link=0
else
    cfg="$here/../../.nodes"   # shared fleet config dir: <repo>/../.nodes
    manage_link=1
fi
mkdir -p "$cfg"
src="$here/config.sh.example"
dst="$cfg/config.sh"
link="$here/config.sh"

# A legacy real file inside the checkout is site config that belongs in the shared
# tree. Move it there wholesale when the shared config does not exist yet (values
# win over example defaults); otherwise append the keys the shared config lacks.
if [[ "$manage_link" -eq 1 && -f "$link" && ! -L "$link" ]]; then
    if [[ ! -e "$dst" ]]; then
        mv "$link" "$dst"
        echo "Migrated in-repo config.sh to $dst (values preserved)"
    else
        while IFS= read -r line; do
            key="${line%%=*}"
            grep -Eq "^[[:space:]]*#?[[:space:]]*${key}=" "$dst" || printf '%s\n' "$line" >> "$dst"
        done < <(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$link")
        rm "$link"
        echo "Migrated in-repo config.sh keys into $dst; shared values kept on conflict"
    fi
fi

if [[ ! -e "$dst" ]]; then
    cp "$src" "$dst"
    echo "Created $dst from config.sh.example"
fi

# Append any option the example has and this config does not, so a new setting in
# config.sh.example reaches existing fleets without discarding their values.
# A key counts as handled whether assigned OR commented out: a deliberately
# commented default is an intentional choice, not a missing option.
# Append with >>, deliberately: >> writes to the existing inode, while sed -i /
# awk -i / write-then-mv REPLACE the inode — which would break any symlink whose
# target is this file and drop a real config inside a checkout.
added=0
while IFS= read -r line; do
    key="${line%%=*}"
    if grep -Eq "^[[:space:]]*#?[[:space:]]*${key}=" "$dst"; then
        continue
    fi
    printf '%s\n' "$line" >> "$dst"
    echo "  + $line"
    added=$((added+1))
done < <(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$src")

if [[ "$added" -eq 0 ]]; then
    echo "$dst is up to date (no new options in config.sh.example)"
else
    echo "Appended $added option(s) to $dst; existing values untouched"
fi

# Ensure the in-repo pointer exists and is a symlink into the shared tree. An
# existing symlink is left alone (its target may be deliberately custom).
if [[ "$manage_link" -eq 1 && ! -e "$link" && ! -L "$link" ]]; then
    ln -s "../../.nodes/config.sh" "$link"
    echo "Linked $link -> ../../.nodes/config.sh"
fi
if [[ "$manage_link" -eq 1 && -L "$link" ]]; then
    echo "  in-repo config.sh is a symlink to $(readlink "$link")"
fi