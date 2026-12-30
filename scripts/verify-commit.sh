#!/usr/bin/env bash

set -euo pipefail

: "${ALLOWED_SIGNERS:?Missing trusted SSH signers}" "${GITHUB_SHA:?}"

if [[ $(git rev-parse HEAD) != "$GITHUB_SHA" ]]; then
  echo 'Checkout does not match the selected main commit.' >&2
  exit 1
fi

signers=$(mktemp "${RUNNER_TEMP:?}/allowed_signers.XXXXXXXX")
trap 'rm -f -- "$signers"' EXIT

printf '%s\n' "$ALLOWED_SIGNERS" > "$signers"
git -c "gpg.ssh.allowedSignersFile=$signers" verify-commit "$GITHUB_SHA"
