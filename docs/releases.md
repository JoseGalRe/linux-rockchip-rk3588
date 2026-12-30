# Publishing a signed package snapshot

Keep development builds in Actions. A release is an immutable, versioned package repository after publication. The workflow stops at a draft so the package signing key stays on the maintainer's workstation.

## One-time setup

1. Publish the independent `main` history only after reviewing its initial signed commit. Confirm the remote has no conflicting `main`. Keep `6.1.y` and `6.12.y` intact. Set the GitHub default branch to `main` for manual and scheduled workflows. Review inherited workflows on the two source branches separately.
2. Protect `main`, the `v*` tag namespace and the `release` environment. Require approval for the environment where available. Forbid moving release tags. Review who can edit workflows and repository variables.
3. Set the **repository variable** `RELEASE_ALLOWED_SIGNERS` to the trusted Git SSH public key(s) in `allowed_signers` format: `maintainer@example.org namespaces="git" <key-type> <base64-public-key>`. Verify the fingerprint independently. Never put a private key or hardware token credential in it.
4. Use a separate OpenPGP signing key for pacman. Provide its public key and fingerprint through an authenticated channel. Test client trust and revocation procedures on disposable media.

## Candidate

1. Run both series through `build.yml`. Inspect the package contents. On hardware follow [device.md](device.md).
2. After explicit approval, create a signed annotated tag `vMAJOR.MINOR.PATCH` at the signed `main` commit. Verify both signatures locally, push the tag and leave it fixed.
3. Dispatch **Prepare signed-tag release draft** on `main` with that tag. The selected commit must match the tag. GitHub verifies both signatures against the allowed signers, builds the two series and creates a draft prerelease. Only the draft job gets write permission. Recheck the tag before approving publication.
4. Download the draft into an empty directory. Review the sources, recipes and effective configs. These packages were rebuilt; retest the exact candidates on spare media before publication. Check that the hashes correspond to the reviewed artifacts. A checksum from the same download alone cannot prove authorship.

```bash
repo=JoseGalRe/linux-rockchip-rk3588
tag=v0.1.0  # example
gh release download "$tag" --repo "$repo" --dir "out/$tag"
bash scripts/sign-repo.sh "out/$tag" "$OPENPGP_FINGERPRINT"
```

Use Linux with `pacman`, `repo-add`, GNU coreutils and GnuPG for signing. Use the full 40-hex-digit OpenPGP v4 fingerprint. The script checks the four package names, manifests and signatures and creates `josegalre-rockchip.db` and `.files` with detached signatures. Start again in a clean directory if interrupted. Upload the six asset signatures and both signed indexes to the same draft:

```bash
gh release upload "$tag" --repo "$repo" \
  "out/$tag/"*.pkg.tar.zst.sig "out/$tag/"SHA256SUMS-*.sig \
  "out/$tag/"josegalre-rockchip.{db,db.sig,files,files.sig}
```

Confirm that the draft contains both complete kernel archives, both recipe archives, both effective configs, both manifests, the four packages, all signatures and both indexes. Record test results in the notes before explicitly publishing. Retain the full corresponding sources with every release. A GitHub-generated source zip of `main` alone does not include the kernel.

## pacman

After trusting the verified signing key, point a test client at the exact published tag. This example does not refer to an existing release:

```ini
[josegalre-rockchip]
SigLevel = Required DatabaseRequired
Server = https://github.com/JoseGalRe/linux-rockchip-rk3588/releases/download/v0.1.0
```

Change the version deliberately for each approved snapshot. A rolling channel is outside this initial setup. Test database refresh, package signature rejection and recovery before using it on a production system.
