# construction-cli releases

Prebuilt `construct` binaries, Linux packages and installers for
[Episomic/construction-cli](https://github.com/Episomic/construction-cli) (private).

This repository is generated: `main` carries stable releases cut from the source
`main` branch, `develop` carries the rolling `preview` build of the source
`develop` branch. Files here are pushed by that repository's release workflow —
do not edit them by hand.

## Install

Staging — the current `develop` build, replaced on every push:

```bash
curl -fsSL https://raw.githubusercontent.com/Episomic/construct-releases/develop/install.sh | sh /dev/stdin
```

Production — the latest stable release:

```bash
curl -fsSL https://raw.githubusercontent.com/Episomic/construct-releases/main/install.sh | sh /dev/stdin
```

Both install a single binary to `~/.local/bin` (no Node.js needed), check its
sha256 against the release `checksums.txt`, and verify the sigstore signature
when `cosign` is on `PATH`. Options go after `sh -s --`:

```bash
# somewhere else on PATH
curl -fsSL https://raw.githubusercontent.com/Episomic/construct-releases/main/install.sh |
  sh -s -- --prefix /usr/local

# pin a version instead of taking the channel default
curl -fsSL https://raw.githubusercontent.com/Episomic/construct-releases/main/install.sh |
  sh -s -- --version v0.1.0

# a checkout installs without --version
construct --version
```

The installer refuses musl libc (Alpine) and Windows; use the `.apk` and the
`.zip` below there.

## Assets

`<tag>` is `0.1.0` for a stable release (the `v` of the git tag is dropped) and
`preview` for staging.

| File | For |
| --- | --- |
| `construct_<tag>_linux_amd64.tar.gz` / `_arm64` | Linux tarball |
| `construct_<tag>_linux_amd64.deb` | Debian, Ubuntu |
| `construct_<tag>_linux_amd64.rpm` | Fedora, RHEL |
| `construct_<tag>_linux_amd64.apk` | Alpine |
| `construct_<tag>_darwin_amd64.tar.gz` / `_arm64` | macOS (Intel, Apple silicon) |
| `construct_<tag>_windows_amd64.zip` | Windows |
| `checksums.txt`, `checksums.txt.sigstore.json` | verification material |

## Verify before installing

```bash
sha256sum -c checksums.txt --ignore-missing

cosign verify-blob --bundle checksums.txt.sigstore.json \
  --certificate-identity-regexp '^https://github.com/Episomic/construction-cli/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com checksums.txt
```

The signature identity is the private source repository's workflow, not this
mirror — a mirror cannot mint a signature for assets it did not build.

macOS binaries are unsigned: Gatekeeper quarantines them on first run
(`xattr -d com.apple.quarantine construct`).
