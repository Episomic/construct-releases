#!/bin/sh
# construct installer.
#
#   curl -fsSL https://raw.githubusercontent.com/Episomic/construction-cli/main/install.sh | sh /dev/stdin
#
# Options (pass through `sh -s --` when piping):
#   -v, --version <tag>   release to install, e.g. v0.1.0 (default: latest);
#                         a channel tag such as `preview` installs that
#                         branch's rolling prerelease
#   -p, --prefix <dir>    install root (default: ~/.local); binary goes to <dir>/bin
#   -h, --help
#
# Environment:
#   CONSTRUCT_RELEASE_URL  alternate release URL prefix (mirrors, tests); a
#                          mirror cannot resolve "latest", so pass --version
#   CONSTRUCT_REPOSITORY   repo to download from (default: the source repo)
#   CONSTRUCT_SIGNER      repo whose workflow signed the assets (default: the
#                          source repo); set when releases are mirrored
#
# Verifies the tarball against the release checksums.txt, and against the
# sigstore bundle when `cosign` is installed.
set -eu

# Defaults; a distribution build rewrites source_repo to the public mirror.
source_repo="https://github.com/Episomic/construct-releases"
repo="${CONSTRUCT_REPOSITORY:-$source_repo}"
# Signatures come from the workflow that built the assets, not from the mirror.
signer="${CONSTRUCT_SIGNER:-https://github.com/Episomic/construction-cli}"
version="preview"
prefix=""
base="${CONSTRUCT_RELEASE_URL:-$repo/releases}"

die() { echo "construct installer: $*" >&2; exit 1; }
say() { echo "construct installer: $*"; }

usage() {
  cat <<'EOF'
construct installer

  curl -fsSL https://raw.githubusercontent.com/Episomic/construction-cli/main/install.sh | sh /dev/stdin

Options (pass through `sh -s --` when piping):
  -v, --version <tag>   release to install, e.g. v0.1.0 (default: latest)
  -p, --prefix <dir>    install root (default: ~/.local); binary goes to <dir>/bin
  -h, --help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    -v|--version) [ $# -ge 2 ] || die "--version needs a value"; version="$2"; shift 2 ;;
    --version=*) version="${1#*=}"; shift ;;
    -p|--prefix) [ $# -ge 2 ] || die "--prefix needs a value"; prefix="$2"; shift 2 ;;
    --prefix=*) prefix="${1#*=}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
done

prefix="${prefix:-${HOME:-$PWD}/.local}"

# ── platform ────────────────────────────────────────────────────────────────
case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  *) die "unsupported OS $(uname -s); use $repo/releases" ;;
esac

if [ "$os" = linux ] && ldd --version 2>&1 | grep -qi musl; then
  die "musl libc (Alpine); install the .apk from $repo/releases instead"
fi

case "$(uname -m)" in
  x86_64|amd64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) die "unsupported architecture $(uname -m); use $repo/releases" ;;
esac

command -v tar >/dev/null 2>&1 || die "tar is required"

# ── version ─────────────────────────────────────────────────────────────────
if [ -z "$version" ]; then
  [ -n "${CONSTRUCT_RELEASE_URL:-}" ] && die "CONSTRUCT_RELEASE_URL needs an explicit --version"
  command -v curl >/dev/null 2>&1 || die "curl is required to resolve the latest version; pass --version instead"
  latest=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$base/latest" 2>/dev/null) ||
    die "cannot reach $base/latest"
  version=${latest##*/}
  [ -n "$version" ] || die "cannot determine the latest release; pass --version"
fi
# `v0.1.0` and `0.1.0` are releases; any other tag (`preview`) is a channel
# whose assets are named after it: construct_preview_<os>_<arch>.tar.gz.
case "$version" in
  v*) ;;
  [0-9]*) version="v$version" ;;
esac
number=${version#v}
case "$number" in
  ''|*[!A-Za-z0-9._-]*) die "not a version or channel: $version" ;;
esac

asset="construct_${number}_${os}_${arch}.tar.gz"
url="$base/download/$version/$asset"

# ── download ────────────────────────────────────────────────────────────────
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

fetch() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL -o "$2" "$1"
  else
    wget -q -O "$2" "$1"
  fi
}

say "downloading $asset ($version)"
fetch "$url" "$tmp/$asset" ||
  die "download failed: $url (a 404 usually means the repository is private; use 'npm install -g' or point CONSTRUCT_RELEASE_URL at a mirror)"
fetch "$base/download/$version/checksums.txt" "$tmp/checksums.txt" ||
  die "download failed: $base/download/$version/checksums.txt"

# ── verify ──────────────────────────────────────────────────────────────────
expected=$(awk -v f="$asset" '$2 == f { print $1; exit }' "$tmp/checksums.txt")
[ -n "$expected" ] || die "$asset is not listed in checksums.txt"

if command -v sha256sum >/dev/null 2>&1; then
  actual=$(sha256sum "$tmp/$asset" | cut -d' ' -f1)
elif command -v shasum >/dev/null 2>&1; then
  actual=$(shasum -a 256 "$tmp/$asset" | cut -d' ' -f1)
else
  die "neither sha256sum nor shasum is available; cannot verify the download"
fi
[ "$actual" = "$expected" ] || die "checksum mismatch for $asset (expected $expected, got $actual)"

if command -v cosign >/dev/null 2>&1; then
  if fetch "$base/download/$version/checksums.txt.sigstore.json" "$tmp/checksums.txt.sigstore.json" 2>/dev/null; then
    cosign verify-blob "$tmp/checksums.txt" \
      --bundle "$tmp/checksums.txt.sigstore.json" \
      --certificate-identity-regexp "^$signer/" \
      --certificate-oidc-issuer https://token.actions.githubusercontent.com >/dev/null 2>&1 ||
      die "sigstore signature verification failed for checksums.txt"
    say "sigstore signature verified"
  else
    say "no sigstore bundle published for $version; checksum only"
  fi
else
  say "checksum verified (install cosign for signature verification)"
fi

# ── install ─────────────────────────────────────────────────────────────────
tar -xzf "$tmp/$asset" -C "$tmp" || die "cannot extract $asset"
[ -f "$tmp/construct" ] || die "$asset does not contain a construct binary"

bindir="$prefix/bin"
mkdir -p "$bindir" || die "cannot create $bindir"
cp "$tmp/construct" "$bindir/construct.$$" &&
  chmod 0755 "$bindir/construct.$$" &&
  mv -f "$bindir/construct.$$" "$bindir/construct" ||
  die "cannot install to $bindir"

say "installed $bindir/construct ($number)"

case ":$PATH:" in
  *":$bindir:"*) ;;
  *) say "note: $bindir is not on PATH; add it with:"
     printf '  export PATH="%s:$PATH"\n' "$bindir" ;;
esac
