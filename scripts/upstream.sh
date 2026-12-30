#!/usr/bin/env bash
# Report drift without changing the kernel branches or package pins.

set -euo pipefail

cd "$(dirname "$0")/.."

repo=JoseGalRe/linux-rockchip-rk3588
summary=()

if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
  summary+=("$GITHUB_STEP_SUMMARY")
fi

while read -r series upstream name version pin _; do
  if [[ -z $series || $series == \#* ]]; then
    continue
  fi

  fork=$(git ls-remote --exit-code "https://github.com/$repo.git" "refs/heads/$series.y")
  vendor=$(git ls-remote --exit-code https://github.com/armbian/linux-rockchip.git "refs/heads/$upstream")

  fork=${fork%%[[:space:]]*}
  vendor=${vendor%%[[:space:]]*}

  printf '%s %s\n  pinned: %s\n  fork:   %s\n  vendor: %s\n' "$name" "$version" "$pin" "$fork" "$vendor"

  if [[ $pin != "$fork" ]]; then
    echo "::notice::$series.y differs from the package pin. Review before updating packages/targets."
  fi

  # Compare fork...vendor so only commits missing from the fork count as pending.
  pending=0

  if [[ $fork != "$vendor" ]]; then
    pending=$(
      curl -fsS --max-time 45 "https://api.github.com/repos/$repo/compare/$fork...$vendor?per_page=1" |
        python3 -c 'import json, sys; print(json.load(sys.stdin)["ahead_by"])'
    )

    if [[ ! $pending =~ ^[0-9]+$ ]]; then
      echo "Invalid comparison for $series.y" >&2
      exit 1
    fi
  fi

  if [[ $pending != 0 ]]; then
    echo "::warning::$series.y is missing $pending commit(s) from Armbian $upstream. Review and merge manually."
  else
    echo "  $series.y includes all commits from Armbian $upstream."
  fi
done < packages/targets | tee -a "${summary[@]}"
