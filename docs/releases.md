# Publishing immutable kernel prereleases

Use **Build Orange Pi 5 Plus packages** for development. **Publish immutable kernel prerelease** publishes individual, unsigned Arch Linux ARM packages. The SSH signatures authenticate the packaging commit and tag. GitHub locks the tag and assets on publication. These packages have no OpenPGP signatures or pacman repository indexes.

## One-time setup

1. Publish the independent `main` history only after reviewing its initial signed commit. Confirm the remote has no conflicting `main`. Keep `6.1.y` and `6.12.y` intact. Set the GitHub default branch to `main` for manual and scheduled workflows. Review inherited workflows on the two source branches separately.
2. Protect `main`, the `v*` tag namespace and the `release` environment. Require approval for the environment where available. Forbid moving release tags. Review who can edit workflows and repository variables.
3. Set the **repository variable** `RELEASE_ALLOWED_SIGNERS` to the trusted Git SSH public key(s) in `allowed_signers` format: `maintainer@example.org namespaces="git" <key-type> <base64-public-key>`. Verify the fingerprint independently. Never put a private key or hardware token credential in it.
4. [Enable release immutability](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/establish-provenance-and-integrity/prevent-release-changes) **before** publishing. In the `release` environment, set `RELEASE_ADMIN_READ_TOKEN` to a fine-grained token limited to this repository with **Administration: read**. GitHub requires this permission to [check the setting](https://docs.github.com/en/rest/repos/repos#check-if-immutable-releases-are-enabled-for-a-repository). Only that check uses the token. The publish job uses `GITHUB_TOKEN` with `contents: write` for release changes. Keep signing keys off the runner.

## Publish

1. Run both series through `build.yml`. Inspect the package contents. On hardware follow [device.md](device.md).
2. After explicit approval, create a signed annotated tag `vMAJOR.MINOR.PATCH` at the signed `main` commit. Verify both signatures locally, push the tag and leave it fixed.
3. Dispatch **Publish immutable kernel prerelease** on `main` with the tag and optional release notes. The workflow verifies the signed commit and annotated tag, then builds both series. Only one run per tag can execute at a time.
4. Before approving the `release` environment, download both Actions artifacts from this run, verify the manifests and review the exact packages against [device.md](device.md). A rebuild can change the binaries. **Without a required reviewer, dispatch authorizes automatic publication.**
5. The publish job checks both manifests, both pinned source hashes, matching kernel and headers versions, configs and recipes. It creates or resumes a draft, checks all twelve remote asset digests, rechecks the policy and tag, then publishes as a prerelease. It verifies `immutable: true` and the digests again. Confirm the **Immutable** badge on GitHub.

Retain both complete kernel archives and corresponding build inputs with every release. GitHub's automatic source archive for `main` contains only the packaging tree.

## Retry and recovery

- **Draft:** retry after correcting the failure. Only missing, incomplete or changed files are uploaded. Unexpected assets, including signatures from a separate signing session, block publication. Review them manually.
- **Published:** the workflow skips compilation, downloads the original manifests and checks them against GitHub's asset digests. Supplying notes updates only the notes. Leaving notes blank preserves them. If a published asset is missing or incorrect, use a new version.
- **Unconfirmed protection:** a failed policy check stops publication. If verification fails after the publish request, inspect GitHub before distributing anything. A failed workflow cannot undo a publication. Never move the tag to repair it.

Run `bash tests/check-release.sh` with Bash and `jq` for offline checks. The tests simulate GitHub CLI and require no credentials or network access. The release runner uses `gh` for authenticated GitHub operations and `jq` to validate the API responses.

## Future offline signing

`scripts/sign-repo.sh` remains a local tool for preparing a separate signed snapshot. It takes a fresh directory of reviewed build assets and the full OpenPGP v4 fingerprint. It signs the packages, manifests and pacman indexes using GnuPG and `repo-add`. Plan a separate publication with all signatures and indexes attached before the release becomes immutable. They cannot be added to a published prerelease.
