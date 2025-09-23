# Semantic Timestamp Specification (SemTS) v1.0.0

[![Release](https://img.shields.io/github/v/release/NomadicDaddy/semts?display_name=tag)](https://github.com/NomadicDaddy/semts/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

## 1. Abstract

The Semantic Timestamp Specification (SemTS) defines a convention for encoding a software's Semantic Version (SemVer) number into the "last modified" timestamp of its release artifacts. The primary goal is to create deterministic, reproducible builds while embedding version metadata directly into the file system in a universally accessible way. This method also provides a powerful, at-a-glance mechanism for verifying file integrity post-deployment.

This specification is intended exclusively for final, read-only build artifacts (e.g., in a `dist` directory) and is not suitable for files in active development.

## 2. Rationale

Standard file timestamps present challenges for software distribution:

1. **Non-Deterministic Builds:** A timestamp changes with every build, preventing byte-for-byte reproducible artifacts even when the source code is identical.
2. **Implicit Metadata:** File timestamps typically reflect when a file was created, not what it is. Version information must be stored elsewhere (e.g., filename, internal metadata), where it may not be easily visible.
3. **Integrity Obscurity:** When a deployed file is modified (for legitimate or malicious reasons), its new timestamp may not stand out, making it difficult to spot unauthorized changes.

## 3. Specification

### 3.1. Core Principle

The file's timestamp shall be set to the date of the release, with the time component directly mapping to the software's version number.

- **Date Component (`YYYY-MM-DD`):** The Coordinated Universal Time (UTC) date on which the version was officially released.
- **Time Component (`HH:MM:SS.sss`):** A direct mapping of the `MAJOR.MINOR.PATCH` and pre-release identifiers from the SemVer string.
- **Time Zone:** UTC MUST be used for both date and time components.
- **File attributes:** Tools MUST set the "last modified" timestamp. Tools MAY also set the file "creation" timestamp where supported.

### 3.2. Version Component Mapping

The version-to-time mapping is as follows, using a 24-hour clock format:

| SemVer Component | Timestamp Component | Format | Constraints     |
| :--------------- | :------------------ | :----- | :-------------- |
| **MAJOR**        | Hour                | `HH`   | 0-23            |
| **MINOR**        | Minute              | `MM`   | 0-59            |
| **PATCH**        | Second              | `SS`   | 0-59            |
| **Pre-release**  | Millisecond         | `sss`  | See Section 3.3 |

### 3.3. Pre-Release Identifier Mapping

Pre-release tags (e.g., `-alpha.1`, `-rc.2`) are encoded into the millisecond component of the timestamp to preserve SemVer precedence rules. A numeric base is assigned to each common tag, and the tag's version is added to this base.

| Pre-Release Tag | Base Value | Millisecond Range | Example (`TAG.N`)      | Encoded `sss` |
| :-------------- | :--------- | :---------------- | :--------------------- | :------------ |
| `alpha`         | 100        | 100-199           | `alpha.1` -> `100 + 1` | `101`         |
| `beta`          | 200        | 200-299           | `beta.3` -> `200 + 3`  | `203`         |
| `rc`            | 300        | 300-399           | `rc.12` -> `300 + 12`  | `312`         |
| _final release_ | 999        | 999               | (no tag)               | `999`         |

- **Precedence:** This scheme ensures that `v1.2.3-alpha.1` (`.101`) correctly sorts before `v1.2.3-beta.1` (`.201`), which in turn sorts before the final `v1.2.3` (`.999`) within the same second.
- **Unknown/Unassigned Tags:** Implementations MAY define additional tags in unused ranges (e.g., `dev` in 400s). Pre-release tags not recognized by this specification MUST be encoded using base `900` with `sss = 900 + N`, where `N` is in `[0, 99]`.
- **Constraint:** The pre-release version number MUST be an integer between 0 and 99 inclusive to stay within the allocated 100-millisecond range. Negative values are not allowed.

### 3.4. Build Metadata

Build metadata identifiers (e.g., `+build.1453`, `+git.deadbeef`) are ignored. As per the SemVer specification, this information does not affect version precedence and therefore must not be encoded in the timestamp.

### 3.5. Full Example

**Version String:** `v2.3.1-rc.2`
**Release Date:** September 23, 2025

1. **Date:** `2025-09-23`
2. **Major (2):** `02` (Hour)
3. **Minor (3):** `03` (Minute)
4. **Patch (1):** `01` (Second)
5. **Pre-release (`rc.2`):** Base `300` + `2` = `302` (Milliseconds)

**Resulting Timestamp:** `2025-09-23T02:03:01.302Z`

Additional example (final release for same core version):

**Version String:** `v2.3.1`
**Release Date:** September 23, 2025

1. **Date:** `2025-09-23`
2. **Major (2):** `02` (Hour)
3. **Minor (3):** `03` (Minute)
4. **Patch (1):** `01` (Second)
5. **Pre-release:** (none) → Milliseconds `999`

**Resulting Timestamp:** `2025-09-23T02:03:01.999Z`

## 4. Constraints and Limitations

- **Version Range:** The specification is limited to `MAJOR` versions 0-23 and `MINOR`/`PATCH` versions 0-59.
- **Filesystem Precision:** The target filesystem and associated tools must support millisecond timestamp resolution to fully implement this specification.
- **Tooling Compatibility:** Standard tools that rely on accurate "last modified" times (e.g., `make`, some incremental backup systems) will not function as expected with SemTS-stamped files. This reinforces that SemTS is for read-only distribution artifacts, not source files.

## 5. Reference Implementations

- [PowerShell Script (`set-semts.ps1`)](./set-semts.ps1)
- [Bash Script (`set-semts.sh`)](./set-semts.sh)

## 6. Batch Demonstration

Assuming a version string of `v2.3.1-rc.2`, a release date of `2025-09-23`, and a release directory of `./dist`, the following commands will set the timestamp of all files in the directory to the SemTS value:

```powershell
Get-ChildItem -Path "./dist" -Recurse | foreach { .\set-semts.ps1 -Version "2.3.1-rc.2" -ReleaseDate "2025-09-23" -File $_.FullName }
```

```bash
find ./dist -type f -print0 | while IFS= read -r -d '' f; do ./set-semts.sh --version "2.3.1-rc.2" --release-date "2025-09-23" --file "$f"; done
```

### Notes

- Uses UTC date component from Release Date and encodes version into time.
- Requires GNU coreutils 'touch' for sub-second precision. On macOS: `brew install coreutils` (provides `gtouch` and `gdate`).

## 7. Security Considerations

- Semantic timestamps are forgeable and do not provide tamper resistance. They SHOULD be used alongside cryptographic signatures or checksums for authenticity and integrity.
- SemTS is intended for read-only distribution artifacts and quick, at-a-glance verification of expected versions.
- The scheme preserves SemVer ordering for a given date by mapping pre-releases to lower millisecond ranges and the final release to `999` milliseconds within the same second.

## 8. Decoding Guide (Timestamp → Version)

Given a UTC timestamp `YYYY-MM-DDTHH:MM:SS.sssZ` applied via SemTS:

1. Extract components: `HH` → `MAJOR`, `MM` → `MINOR`, `SS` → `PATCH`.
2. Determine pre-release from `sss`:
    - `999` → final release (no pre-release tag).
    - `100-199` → `alpha.N` where `N = sss - 100`.
    - `200-299` → `beta.N` where `N = sss - 200`.
    - `300-399` → `rc.N` where `N = sss - 300`.
    - `900-999` → unknown pre-release tag with `N = sss - 900` (tag name implementation-defined).
3. Release date is the UTC date component `YYYY-MM-DD`.

Notes:

- Only the first numeric identifier in the pre-release is encoded (e.g., `alpha.1.x` decodes as `alpha.1`).
- Build metadata (`+...`) is not encoded.

## 9. Compliance Test Cases

The following examples illustrate the mapping from SemVer to UTC timestamp time components (time-of-day only shown):

| Version                 | HH:MM:SS.sss   |
| :---------------------- | :------------- |
| `1.2.3-alpha.0`         | `01:02:03.100` |
| `1.2.3-alpha.1`         | `01:02:03.101` |
| `1.2.3-beta.5`          | `01:02:03.205` |
| `1.2.3-rc.12`           | `01:02:03.312` |
| `1.2.3`                 | `01:02:03.999` |
| `1.2.3-dev.7` (unknown) | `01:02:03.907` |
