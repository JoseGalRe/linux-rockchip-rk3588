# Publishing immutable kernel prereleases

**Build kernel** produces Arch Linux ARM packages from `6.12.y`, `6.1.y` or both. The default build uploads Actions artifacts and runs [compiler cache cleanup](../README.md#native-arm64-packages) without publishing. With **Publish release** checked, the workflow verifies the SSH signature on the selected `main` packaging commit. Both tag modes point to that commit. GitHub locks the tag and assets on publication. Neither a signed Git tag nor the `PACKAGER` field authenticates a package to pacman. Packages have no OpenPGP signatures or pacman repository indexes. See [manual installation](device.md#manual-installation) to use the published packages.

## One-time setup

1. Publish the independent `main` history only after reviewing its initial signed commit. Confirm the remote has no conflicting `main`. Keep `6.1.y` and `6.12.y` intact. Set the GitHub default branch to `main` for manual and scheduled workflows. Review inherited workflows on the two source branches separately.
2. Protect `main`, both kernel branches, the `6.1.*-*` and `6.12.*-*` tags and the `release` environment. Only trusted maintainers should update kernel branches: the workflow builds commits from their history without checking individual kernel commit signatures. Allow the publish job to create tags and forbid moving or deleting them. Require approval for the environment where available. Review who can edit workflows and repository variables.
3. Set the **repository variable** `RELEASE_ALLOWED_SIGNERS` to the trusted Git SSH public key(s) in `allowed_signers` format: `maintainer@example.org namespaces="git" <key-type> <base64-public-key>`. Verify the fingerprint independently. Never put a private key or hardware token credential in it.
4. [Enable release immutability](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/establish-provenance-and-integrity/prevent-release-changes) **before** publishing. The publish job uses the built-in `GITHUB_TOKEN` with `contents: write`. Keep signing keys off the runner.

## Choose the tag mode

- **Automatic (default):** Actions derives the tag name and creates a lightweight tag after validating the draft. `6.1.172-1` used this mode. The tag itself has no signature.
- **Signed:** update [packages/targets](../packages/targets) with the reviewed kernel version, commit and archive SHA-256. Sign and push that packaging commit to `main`. Create an annotated SSH tag locally on the same commit and push it before dispatching. Check **Require a pre-signed SSH tag** when publishing. Both verification and publication require a trusted SSH signature, the derived tag name, the exact `main` commit and a selected kernel commit and archive matching the signed pin. For `both`, prepare both pins and tags on the same `main` commit.

Example for a new signed release, from a clean `main` with SSH signing configured and an independently verified `gpg.ssh.allowedSignersFile`. Derive the name from the selected kernel Makefile (`6.1.172` with `-josegalre.2` gives `6.1.172-2`). Never recreate a published tag.

```bash
tag=6.1.172-2
git verify-commit HEAD &&
  git tag -s "$tag" -m "Orange Pi 5 Plus · $tag" HEAD &&
  git verify-tag "$tag" &&
  git push --no-follow-tags origin "refs/tags/$tag"
```

## Release notes

Before signing the packaging commit, add a section to [CHANGELOG.md](../CHANGELOG.md) on `main`
for each new tag. Use `## [6.1.172-3] - 2026-12-30` as the heading format. Use `###` for subsections.
The release body runs from the version heading (excluded) to the next `##` heading or end of file.
Use absolute links so they work on GitHub Releases. Preview the body with `bash scripts/release-notes.sh 6.1.172-3`.

Leave the workflow notes blank to use the matching entry for each new draft. A missing entry logs a
warning and uses the generic unsigned test build notice. Duplicate or empty entries stop draft creation.
Retries with blank notes preserve the existing draft or published description. Explicit workflow notes
replace the entire description for each selected series.

## Publish

1. Push reviewed changes to the desired kernel branches. Set `EXTRAVERSION = -josegalre.N` in each selected Makefile, increasing `N` for a new build of the same base version. Keep the packaging commit signed on `main`.
2. Open **Actions → Build kernel → Run workflow** on `main`. Choose `6.1`, `6.12` or `both`, select `clang` (LLVM 23) or `gcc`, check **Publish release** and optionally override the [release notes](#release-notes). With `both`, the two series publish independently with the same compiler. A failure in one series does not cancel the other. Only one publish job per series can execute at a time.
3. Leave `commit_sha` blank for the branch tip. For a single series, an optional full kernel SHA must identify the tip or an ancestor of the tip observed by Resolve. Review the commit and the tag derived from its Makefile. The ARM64 build downloads that commit's archive once, even if the branch advances. It checks the SHA-256 against a matching pin before compilation. For an unpinned automatic release, the build records the digest before running kernel code and publication checks the manifest against that digest.
4. Before approving the `release` environment, download the Actions artifacts from this run, verify the manifests and review the exact packages against [device.md](device.md). **Without a required reviewer, dispatch authorizes automatic publication.**
5. The publish job validates each selected kernel and headers pair, source archive, config, recipe and manifest. It creates or resumes a draft and checks all remote asset digests. Once they match, it checks the signed tag again or creates and verifies the lightweight tag, then publishes the prerelease. After publication it verifies `immutable: true`, the tag and the digests. Confirm the **Immutable** badge on GitHub.

Download `*.pkg.tar.zst` (Arch Linux ARM) or `linux-{image,headers}-*_arm64.deb` (Debian / Ubuntu) from the release assets. Each release includes the Arch kernel and headers packages, Debian / Ubuntu `arm64` kernel image and headers `.deb` packages, full kernel source, recipe, effective config, `SHA256SUMS-<series>` and `release-targets.txt`. The latter records the series, upstream branch, package name, base version, fork SHA, archive SHA-256 and `pkgrel`, in that order. Retain the corresponding sources and build inputs. GitHub's automatic source archive for `main` contains only the packaging tree.

## Retry and recovery

- **Draft:** retry the failed job with the same selection and commits. A full rerun resolves branch tips again unless `commit_sha` selects a specific commit, in which case it rechecks ancestry. If the draft already contains a different `release-targets.txt`, publication stops for review. Only missing, incomplete or changed files are uploaded. A draft targeting another packaging commit or containing unexpected assets also blocks publication. Signed mode also accepts GitHub's default `target_commitish` of `main`: it omits `--target` on creation and publication and checks the existing SSH-signed tag against the original packaging commit, even if `main` advances.
- **Tag created, publication failed:** retry with the same tag mode and commits. The workflow never moves a tag. Signed mode rejects missing, lightweight, untrusted or mismatched tags. Automatic mode rejects annotated tags. A conflicting commit requires a different version.
- **Published:** select the series with the same kernel and `main` commits. After deriving the tag, the workflow skips compilation, compares the source metadata with `release-targets.txt` and verifies the original manifest against GitHub's asset digests. Supplying notes updates only the notes. Leaving notes blank preserves them. To publish changed sources or packages for the same base version, increment `N` in `EXTRAVERSION`.
- **Testing an existing tag after `main` changes:** leave **Publish release** unchecked. Use the fifth field of the release's `release-targets.txt` as `commit_sha` to rebuild that kernel with the current recipe. A publish run rejects a tag pointing to a different packaging commit.
- **Changing compilers:** use a build-only run to compare artifacts. Both compilers produce the same filenames for a given version. Increment `EXTRAVERSION` before distributing a different build of a published version.
- **Unconfirmed protection:** if immutability is disabled, the workflow detects it only after publication. The job fails and the release remains public. Inspect GitHub before distributing anything. Never move the tag to repair it.

Run `bash tests/check-release.sh` with Bash and `jq` for offline checks. The tests simulate GitHub CLI and require no credentials or network access. The release runner uses `gh` for authenticated GitHub operations and `jq` to validate the API responses.

## Future offline signing

`scripts/sign-repo.sh` remains a local tool for preparing a separate signed snapshot. It takes a fresh directory of reviewed build assets and the full OpenPGP v4 fingerprint. It signs the packages, manifests and pacman indexes using GnuPG and `repo-add`. Plan a separate publication with all signatures and indexes attached before the release becomes immutable. They cannot be added to a published prerelease.
