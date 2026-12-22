# SIGHUP Distribution Maintenance Guide

In this document you can find the steps needed to cook a new release of SD.

Some things to know before starting:

- We maintain the latest 3 "minor" versions of SD so, when you release a new version, you usually need to actually release 3 new versions. See the [versioning](docs/VERSIONING.md) file for more details if you are not familiar with SD's versioning.
- Each release of SD is tightly coupled with a release of `furyctl`. So you'll need to be able to update furyctl too, or ask for help from somebody that can.

Usually, a new release of SD is triggered by one of these events:

- One or more core modules have been updated (new versions have been released), could be a bug fix or a simple bump of version to add new features.
- A new version with a bug fix or new features of one or more of the installers (on-premises, EKS, etc.) has been released.
- A new feature or a bug fix has been introduced into the template files of the distribution.
- A new release of Kubernetes is out and must be supported (usually triggers all the 3 previous points).

The release is needed to render this updates available to SD's user base.

## CI/CD Pipeline Triggers

Different tag patterns trigger specific combinations of test pipelines to optimize CI resource usage and testing coverage:

| Tag Pattern                 | Pipelines Triggered                                                           |
| --------------------------- | ----------------------------------------------------------------------------- |
| **Any push**                | QA only                                                                       |
| **`e2e-all-*`**             | QA + ALL e2e tests (kfddistro, eks, eks-selfmanaged, onpremises) - NO release |
| **`e2e-eks-*`**             | QA + ALL EKS e2e only (standard + selfmanaged + upgrades)                     |
| **`e2e-kfddistribution-*`** | QA + kfddistro e2e only                                                       |
| **`e2e-onpremises-*`**      | QA + onpremises e2e only                                                      |
| **`v1.XX.X`**               | QA → release (stable) - NO e2e                                                |
| **`v1.XX.X-rc.X`**          | QA → release (prerelease) - NO e2e                                            |

## Process

The update process usually involves going back and forward between SD (this repo) and furyctl.

> [!NOTE]
> Some of the following steps may not apply in some specific cases, for example if you are only releasing a patch version that fixes an issue on the templates, maybe you can skip some steps.

With no further ado, the steps to release a new version are:

### fury-distribution

> [!WARNING]
> If you are releasing a new `x.y.0` version, create a `release-vX.<y-1>` branch for the previous release (to be used later for backporting) starting from the **latest stable tag** of that minor (e.g. `release-v1.34` from tag `v1.34.1`), **not** from `main`.

1. Create a new branch `feat/release-vx.y.z` (`feat/release-v1.29.4`, for example) where to work on.
2. Create the PRs fixing the issues or adding new features to the templates or other files of fury-distribution, test them and merge them.
3. Update the `kfd.yaml` file, bumping the distribution version, adjusting the modules and installers versions where needed.
   1. Regenerate the templates test suite baselines with `mise run test:templates:update-baseline`, and commit them together with the `kfd.yaml` change. Every test case that enables Headlamp renders the `sd-spec` ConfigMap, which contains the distribution and module versions from `kfd.yaml`. Every test case with the `prometheus` or `mimir` monitoring type also renders `manifests/monitoring/resources/sd-version-check.yaml`, which contains the next SD versions to check for. So any version change makes `mise run test:templates:regressions` fail until the baselines are updated.
4. If the distribution schemas have been changed:
   1. If you haven't already, install the needed tools with `mise install`.
   2. Generate the new docs with `mise run generate-docs`.
5. Update the CI and e2e tests to point to the new version:
   1. `.drone.yaml`
   2. `tests/e2e/{ekscluster,kfddistribution,onpremises,immutable}/*.yaml`
   3. `tests/e2e/{ekscluster,kfddistribution,onpremises,immutable}/upgrades/`
   4. `tests/e2e/{ekscluster,kfddistribution,onpremises,immutable}upgrades/furyctl-init-cluster.yaml`
6. Update the documentation:
   1. `README.md`
   2. `docs/COMPATIBILITY_MATRIX.md`
   3. Bump the version in the `banners/*.md` files, then regenerate the schema docs with `mise run generate-docs`
   4. Write the release notes for the new version (`docs/releases/vx.y.z.md`)
      1. Add an "Upgrade paths" section with one row for each version that furyctl can upgrade from (the `<from>-<to>` folders in furyctl's `configs/upgrades/<kind>/`). For each row, write what changes for a user who comes from that version:
         - From the previous release of the same minor: only the changes in the new note.
         - From a backport release of another minor (for example `v1.35.2` to `v1.36.1`): the changes in the new note, plus what the backport does not include. The note of the backport lists these differences (for example the Kubernetes minor and the modules that only the newer minor has). Do not send the user to the full note of the newer minor: the backport already has most of its changes.
         - After the table, link to the [upgrade docs](https://docs.sighup.io/docs/manual/upgrade/). This section replaces the "Upgrade procedure" section at the end of older release notes.
         - If a new furyctl upgrade path ends at a version that is already released (for example `1.35.3-1.36.1`, added after `v1.36.1`), add a row for it to the note of that version on `main`. Give the minimum furyctl version that has the path in the "From" column. Then update the text of its GitHub release with `gh release edit vx.y.z --notes-file docs/releases/vx.y.z.md`, because the CI copies the note only when the tag is pushed.
7. Use the `e2e-all-*` tag pattern to trigger all the e2e tests, fix eventual problems and finally tag a release candidate

At this point, you'll need to switch to pushing some changes in furyctl

### furyctl

8. Create a new branch for the WIP release like `feat/vx.y.z` (`v0.29.8`, for example)
9. Add the new versions to the `internal/distribution/compatibility.go` file.
10. Add the migration paths to the corresponding kinds in `configs/upgrades/{onpremises,kfddistribution,ekscluster}/`, creating the needed folders for each new version.
11. Update the documentation:
    1. `README.md`.
    2. `docs/COMPATIBILITY_MATRIX.md`.
    3. `docs/releases/unreleased.md`.
12. Update the compatibility unit tests with the new versions (`internal/distribution/compatibility_test.go`)
13. If the distribution schemas changed in fields that furyctl reads or injects, update furyctl's hand-maintained config types accordingly in `internal/apis/kfd/v1alpha2/<kind>/{public,private}/schema.go`, keeping the `yaml` **and** `json` struct tags in sync (the `json` tags drive the runtime Terraform/OpenTofu data injection). The distribution no longer ships generated Go types and furyctl no longer imports it as a Go module (see furyctl#674), so this is now a manual step instead of a `go get` of the `fury-distribution` library.
14. Align the mise release that furyctl bundles to the `quay.io/sighup/mise` image used in this repo's `.drone.yml`. furyctl downloads its own mise binary to install the distribution tools (the `Downloading mise-vX.Y.Z-...` line in the logs), so bumping the CI image here does not change it:
    1. Set `Version` in furyctl's `internal/tool/mise/mise.go`.
    2. Update `binChecksums` in the same file with the `linux-{x64,arm64}-musl` and `macos-{x64,arm64}` lines of that release's `SHASUMS256.txt` (`https://github.com/jdx/mise/releases/download/<version>/SHASUMS256.txt`).
    3. Bump the `quay.io/sighup/mise` image in furyctl's `.drone.yml` to the same version.
15. Tag a release candidate with the changes. This will be used in the e2e tests of the distribution.

### Back to fury-distribution

16. Update the CI's `.drone.yaml` file to use the release candidate for furyctl that you released in step `15`.
17. Update the e2e tests with the new upgrade paths.
18. Tag with the `e2e-all-*` pattern to run the e2e tests using the new upgrade paths and furyctl's RC, then tag a release candidate.
19. After the CI passes and the PR has been approved, merge into `main`
20. Tag the final release and let the CI run again and do the release.
21. **Repeat all the process for the other 2 "minor" versions that need to be updated**, but targeting `release-vx.y` branches instead of `main`.

### Back to furyctl

22. Once SD new releases are live and the PR with the update to furyctl has been approved, merge and tag the final release.

### Other changes

After the release of the distribution and furyctl have been done, there are some other places that need to be updated to reflect the new releases, in no particular order:

1. Update the quick-start guides in https://github.com/sighupio/getting-started/
2. Update SD's documentation site with the new versions https://github.com/sighupio/docs/. Follow the release checklist in its README: https://github.com/sighupio/docs#release-checklist
3. Run the CVE patching pipeline by adding the newly released SIGHUP versions https://github.com/sighupio/container-image-sync/
