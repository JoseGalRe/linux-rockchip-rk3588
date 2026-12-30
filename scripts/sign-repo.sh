#!/usr/bin/env bash
# Run locally in a fresh directory of reviewed, unsigned draft assets.

set -euo pipefail

cd "${1:?Usage: sign-repo.sh ASSETS_DIRECTORY OPENPGP_FINGERPRINT}"

key=${2:?Provide the OpenPGP signing key fingerprint}

if [[ ! $key =~ ^[A-Fa-f0-9]{40}$ ]]; then
  echo 'Expected a full OpenPGP v4 fingerprint.' >&2
  exit 1
fi

repo=josegalre-rockchip
shopt -s nullglob
packages=(*.pkg.tar.zst)

if [[ ${#packages[@]} != 4 || -e $repo.db || -e $repo.db.tar.gz ]]; then
  echo 'Expected four packages and no previous repository.' >&2
  exit 1
fi

for series in 6.1 6.12; do
  sha256sum --strict --check "SHA256SUMS-$series"
done

expected=(
  linux-josegalre-rk3588
  linux-josegalre-rk3588-headers
  linux-josegalre-rk3588-legacy
  linux-josegalre-rk3588-legacy-headers
)

for name in "${expected[@]}"; do
  files=("$name"-[0-9]*-aarch64.pkg.tar.zst)

  if [[ ${#files[@]} != 1 || $(pacman -Qqp "${files[0]}") != "$name" ]]; then
    echo "Expected one aarch64 package for $name" >&2
    exit 1
  fi

  grep -Fqx "$(sha256sum -- "${files[0]}")" SHA256SUMS-6.1 SHA256SUMS-6.12
done

for file in "${packages[@]}" SHA256SUMS-6.1 SHA256SUMS-6.12; do
  gpg --local-user "$key" --detach-sign -- "$file"
  gpg --verify "$file.sig" "$file"
done

repo-add --include-sigs --sign --key "$key" "$repo.db.tar.gz" "${packages[@]}"

for extension in db files; do
  # GitHub Releases cannot serve symlinks. Materialize the names requested by pacman.
  for suffix in '' .sig; do
    file="$repo.$extension$suffix"

    if [[ -L $file ]]; then
      cp --remove-destination "$repo.$extension.tar.gz$suffix" "$file"
    fi
  done

  gpg --verify "$repo.$extension.sig" "$repo.$extension"
done
