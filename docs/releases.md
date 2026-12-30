# Publishing immutable kernel prereleases

**New release** publishes Arch Linux ARM packages from `6.12.y`, `6.1.y` or both. The workflow verifies the SSH signature on the selected `main` packaging commit. The lightweight release tag points to that commit and has no separate signature. GitHub locks the tag and assets on publication. Packages have no OpenPGP signatures or pacman repository indexes.

## One-time setup

1. Publish the independent `main` history only after reviewing its initial signed commit. Confirm the remote has no conflicting `main`. Keep `6.1.y` and `6.12.y` intact. Set the GitHub default branch to `main` for manual and scheduled workflows. Review inherited workflows on the two source branches separately.
2. Protect `main`, both kernel branches, the `v*` tag namespace and the `release` environment. Only trusted maintainers should update kernel branches: the workflow builds their tips without checking their signatures. Allow the publish job to create tags and forbid moving or deleting them. Require approval for the environment where available. Review who can edit workflows and repository variables.
3. Set the **repository variable** `RELEASE_ALLOWED_SIGNERS` to the trusted Git SSH public key(s) in `allowed_signers` format: `maintainer@example.org namespaces="git" <key-type> <base64-public-key>`. Verify the fingerprint independently. Never put a private key or hardware token credential in it.
4. [Enable release immutability](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/establish-provenance-and-integrity/prevent-release-changes) **before** publishing. The publish job uses the built-in `GITHUB_TOKEN` with `contents: write`. Keep signing keys off the runner.

## Publish

1. Push reviewed changes to the desired kernel branches. Set `EXTRAVERSION = -josegalre.N` in each selected Makefile, increasing `N` for a new build of the same base version. Keep the packaging commit signed on `main`.
2. Open **Actions → New release → Run workflow** on `main`. Choose `6.12`, `6.1` or `both` in `series`. Enter a new `vMAJOR.MINOR.PATCH` in `tag` (for example, `v0.1.0`) and optional notes. This tag identifies the publication independently of the kernel versions. Only one run per tag can execute at a time.
3. Review the resolved commits in the verification job. It reads the selected branch tips once, computes each archive's SHA-256 and reads the base version and package revision from its Makefile. The ARM64 builds use those exact commits and hashes even if a branch advances. Local and standalone builds keep using `packages/targets`.
4. Before approving the `release` environment, download the Actions artifacts from this run, verify the manifests and review the exact packages against [device.md](device.md). **Without a required reviewer, dispatch authorizes automatic publication.**
5. The publish job validates each selected kernel and headers pair, source archive, config, recipe and manifest. It creates or resumes a draft and checks all remote asset digests. Once they match, it creates and verifies the tag, then publishes the prerelease. After publication it verifies `immutable: true`, the tag and the digests. Confirm the **Immutable** badge on GitHub.

Download `*.pkg.tar.zst` from the release assets. Each series contributes six files: the kernel, headers, full kernel source, recipe, effective config and `SHA256SUMS-<series>`. The shared `release-targets.txt` records the series, upstream branch, package name, base version, fork SHA, archive SHA-256 and `pkgrel`, in that order. Retain the corresponding sources and build inputs. GitHub's automatic source archive for `main` contains only the packaging tree.

## Retry and recovery

- **Draft:** retry the failed job with the same selection and commits. A full rerun resolves branch tips again. If the draft already contains a different `release-targets.txt`, publication stops for review. Only missing, incomplete or changed files are uploaded. A draft targeting another packaging commit or containing unexpected assets also blocks publication.
- **Tag created, publication failed:** tag creation and publication are separate requests. A retry reuses a lightweight tag only if it points directly to the same verified commit. The workflow never moves a tag. An annotated tag or a conflicting commit requires a different version.
- **Published:** use the same selection and `main` commit. The workflow skips source resolution and compilation, downloads the original targets and manifests and checks them against GitHub's asset digests. Supplying notes updates only the notes. Leaving notes blank preserves them. If a published asset is missing or incorrect, use a new version.
- **Unconfirmed protection:** if immutability is disabled, the workflow detects it only after publication. The job fails and the release remains public. Inspect GitHub before distributing anything. Never move the tag to repair it.

Run `bash tests/check-release.sh` with Bash and `jq` for offline checks. The tests simulate GitHub CLI and require no credentials or network access. The release runner uses `gh` for authenticated GitHub operations and `jq` to validate the API responses.

## Future offline signing

`scripts/sign-repo.sh` remains a local tool for preparing a separate signed snapshot. It takes a fresh directory of reviewed build assets and the full OpenPGP v4 fingerprint. It signs the packages, manifests and pacman indexes using GnuPG and `repo-add`. Plan a separate publication with all signatures and indexes attached before the release becomes immutable. They cannot be added to a published prerelease.
