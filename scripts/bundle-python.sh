#!/usr/bin/env bash
# Build the bundled Python distribution that ships inside VerbinalPi.app.
#
# Stages:
#   1. Download python-build-standalone (CPython 3.12, arm64-apple-darwin, install_only)
#      and check its sha256.
#   2. Build the base: extract, then `pip install` the scientific baseline (numpy, astropy,
#      matplotlib). Cached, and never changed once built.
#   3. Copy the base to $OUTPUT_DIR (the app's Resources, when Xcode runs this).
#   4. Strip from the copy what the app does not need, and the package installers.
#   5. Codesign every Mach-O in the copy.
#
# Inputs  (env):
#   PYTHON_VERSION         — CPython version, e.g. 3.12.7. Default pulled from PBS_INDEX_TAG below.
#   PBS_INDEX_TAG          — python-build-standalone release tag. Update both together.
#   ARCH                   — arm64 (default) | x86_64 | universal2 (universal2 requires two downloads).
#   CACHE_DIR              — where the download and the base are cached. Default: .python-bundle-cache
#   OUTPUT_DIR             — destination prefix, replaced. Default: $CACHE_DIR/python.
#   SIGN_IDENTITY          — code-signing identity. Default: "-" (ad-hoc). Xcode provides the real identity.
#   ENTITLEMENTS           — entitlements plist for the executables in bin/ (the sandboxed interpreter).
#   EXPECTED_SHA256        — hash of the source tarball. Pinned below for the default; required otherwise.
#   SKIP_PACKAGES=1        — skip pip install step (for fast iteration).
#   SKIP_SIGNING=1         — skip codesign (only useful for local experiments; breaks sandboxed launch).
#   KEEP_PIP=1             — keep pip / setuptools / wheel in the final bundle. Default is to
#                            strip them so the app has no way to fetch/install code at runtime —
#                            required for Mac App Store submission (Review Guideline 2.5.2).
#
# Outputs:
#   $OUTPUT_DIR/bin/python3   — the relocatable interpreter.
#   $OUTPUT_DIR/lib/python3.12 — stdlib + site-packages with the bundled scientific stack.
#
# Idempotent: the base is keyed by version, tag, arch and package list, so changing any of
# them builds a new one. Delete $CACHE_DIR to force.

set -euo pipefail

# ------------------------------------------------------------------
# Configuration — keep these two in sync.
# ------------------------------------------------------------------
PBS_INDEX_TAG="${PBS_INDEX_TAG:-20241016}"            # python-build-standalone release tag
PYTHON_VERSION="${PYTHON_VERSION:-3.12.7}"            # CPython version within that release
ARCH="${ARCH:-arm64}"

# ------------------------------------------------------------------
# Derived paths.
# ------------------------------------------------------------------
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE_DIR="${CACHE_DIR:-$REPO_ROOT/.python-bundle-cache}"
OUTPUT_DIR="${OUTPUT_DIR:-$CACHE_DIR/python}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
PY_MM="${PYTHON_VERSION%.*}"                          # e.g. 3.12

case "$ARCH" in
    arm64)       PBS_TRIPLE="aarch64-apple-darwin" ;;
    x86_64)      PBS_TRIPLE="x86_64-apple-darwin"  ;;
    universal2)  echo "ERROR: universal2 not yet implemented — contact dev" >&2; exit 2 ;;
    *)           echo "ERROR: unsupported ARCH=$ARCH" >&2; exit 2 ;;
esac

# The tarballs this script has been built with. Add a line when changing the default.
case "${PYTHON_VERSION}+${PBS_INDEX_TAG}-${ARCH}" in
    3.12.7+20241016-arm64) PINNED_SHA256="95dd397e3aef4cc1846867cf20be704bdd74edd16ea8032caf01e48f0c53d65d" ;;
    *)                     PINNED_SHA256="" ;;
esac
EXPECTED_SHA256="${EXPECTED_SHA256:-$PINNED_SHA256}"

# Exact versions, dependencies included, so every build bundles the same code.
REQUIRED_PACKAGES=(
    "numpy==2.1.3"
    "astropy==6.1.7"
    "astropy-iers-data==0.2026.4.13.0.58.2"
    "pyerfa==2.0.1.5"
    "PyYAML==6.0.3"
    "packaging==26.1"
    "matplotlib==3.9.4"
    "contourpy==1.3.3"
    "cycler==0.12.1"
    "fonttools==4.62.1"
    "kiwisolver==1.5.0"
    "pillow==12.2.0"
    "pyparsing==3.3.2"
    "python-dateutil==2.9.0.post0"
    "six==1.17.0"
)
if [[ "${SKIP_PACKAGES:-0}" == "1" ]]; then
    PACKAGES_KEY="nopackages"
else
    PACKAGES_KEY="$(printf '%s\n' "${REQUIRED_PACKAGES[@]}" | shasum -a 256 | cut -c1-12)"
fi

TARBALL_NAME="cpython-${PYTHON_VERSION}+${PBS_INDEX_TAG}-${PBS_TRIPLE}-install_only_stripped.tar.gz"
DOWNLOAD_URL="https://github.com/astral-sh/python-build-standalone/releases/download/${PBS_INDEX_TAG}/${TARBALL_NAME}"
TARBALL_PATH="$CACHE_DIR/$TARBALL_NAME"
BASE_DIR="$CACHE_DIR/base-${PYTHON_VERSION}-${PBS_INDEX_TAG}-${ARCH}-${PACKAGES_KEY}"

mkdir -p "$CACHE_DIR"

log() { printf '[bundle-python] %s\n' "$*"; }

verify_sha256() {
    local actual
    actual="$(shasum -a 256 "$1" | awk '{print $1}')"
    if [[ "$actual" != "$EXPECTED_SHA256" ]]; then
        echo "ERROR: sha256 mismatch for $TARBALL_NAME" >&2
        echo "  expected: $EXPECTED_SHA256" >&2
        echo "  actual:   $actual" >&2
        rm -f "$1"
        exit 3
    fi
}

# ------------------------------------------------------------------
# 1. Download (skip if cached). Nothing unverified keeps the tarball's name.
# ------------------------------------------------------------------
if [[ -z "$EXPECTED_SHA256" ]]; then
    echo "ERROR: no pinned sha256 for $TARBALL_NAME — set EXPECTED_SHA256" >&2
    exit 3
fi
if [[ ! -f "$TARBALL_PATH" ]]; then
    log "downloading $TARBALL_NAME"
    curl -fSL --retry 3 --retry-delay 2 -o "$TARBALL_PATH.part" "$DOWNLOAD_URL"
    verify_sha256 "$TARBALL_PATH.part"
    mv "$TARBALL_PATH.part" "$TARBALL_PATH"
else
    log "tarball cached at $TARBALL_PATH"
    verify_sha256 "$TARBALL_PATH"
fi

# ------------------------------------------------------------------
# 2. Build the base aside, and give it its name only when it is complete.
# ------------------------------------------------------------------
if [[ ! -d "$BASE_DIR" ]]; then
    BUILDING="$(mktemp -d "$CACHE_DIR/building.XXXXXX")"
    trap 'rm -rf "$BUILDING"' EXIT
    log "extracting"
    tar -xzf "$TARBALL_PATH" -C "$BUILDING"
    PY_BIN="$BUILDING/python/bin/python3"
    if [[ ! -x "$PY_BIN" ]]; then
        echo "ERROR: $PY_BIN not executable after extraction" >&2
        exit 4
    fi
    if [[ "${SKIP_PACKAGES:-0}" == "1" ]]; then
        log "SKIP_PACKAGES=1 — leaving site-packages untouched"
    else
        log "installing: ${REQUIRED_PACKAGES[*]}"
        "$PY_BIN" -m pip install --no-cache-dir --only-binary=:all: "${REQUIRED_PACKAGES[@]}"
    fi
    mv "$BUILDING" "$BASE_DIR"
    trap - EXIT
else
    log "base cached at $BASE_DIR"
fi

# ------------------------------------------------------------------
# 3. Copy the base; everything below changes the copy only.
# ------------------------------------------------------------------
log "copying → $OUTPUT_DIR"
rm -rf "$OUTPUT_DIR"
mkdir -p "$(dirname "$OUTPUT_DIR")"
cp -R "$BASE_DIR/python" "$OUTPUT_DIR"

# ------------------------------------------------------------------
# 4. Strip caches. DO NOT touch "tests"/"test" subdirs blindly — some third-party
# packages (astropy.tests, sklearn.tests, etc.) expose their `tests` directory
# as a public submodule used by internal imports, so stripping them breaks
# `import astropy`. Only strip pycache and stdlib `test/` (always unused at runtime).
# ------------------------------------------------------------------
LIB="$OUTPUT_DIR/lib/python${PY_MM}"
if [[ ! -d "$LIB" ]]; then
    echo "ERROR: no stdlib at $LIB" >&2
    exit 5
fi
log "stripping caches"
find "$OUTPUT_DIR" -type d -name "__pycache__" -prune -exec rm -rf {} +
find "$OUTPUT_DIR" -type f -name "*.pyc" -delete
# Remove only the stdlib's own self-test suite (safe; never imported at runtime).
rm -rf "$LIB/test" "$LIB/unittest/test" "$LIB/lib2to3/tests"

# Strip package managers unless explicitly kept. App Store Review Guideline 2.5.2
# forbids apps from downloading and executing code not reviewed by Apple, so the
# bundled interpreter must not be able to fetch new packages at runtime.
if [[ "${KEEP_PIP:-0}" != "1" ]]; then
    log "stripping pip / setuptools / wheel (set KEEP_PIP=1 to retain — not MAS-safe)"

    # Binaries.
    rm -f "$OUTPUT_DIR/bin/pip" "$OUTPUT_DIR/bin/pip3" "$OUTPUT_DIR/bin/pip3."*
    rm -f "$OUTPUT_DIR/bin/wheel" "$OUTPUT_DIR/bin/wheel3" "$OUTPUT_DIR/bin/wheel3."*

    # Site-packages. The patterns are matched there, not where the script was run from.
    SITE_PACKAGES="$LIB/site-packages"
    for pkg in "$SITE_PACKAGES"/{pip,_distutils_hack,setuptools,pkg_resources,wheel} \
               "$SITE_PACKAGES"/{pip,setuptools,wheel}-*.dist-info; do
        rm -rf "$pkg"
    done

    # distutils command stubs (stdlib is slim without these too, but numpy/matplotlib
    # don't need them at runtime — only at build time).
    rm -rf "$LIB/distutils"
    # ensurepip's wheels (bundled copies of pip + setuptools inside stdlib).
    rm -rf "$LIB/ensurepip"

    if [[ -e "$SITE_PACKAGES/pip" || -e "$LIB/ensurepip" ]]; then
        echo "ERROR: pip is still in the bundle" >&2
        exit 5
    fi
fi

# ------------------------------------------------------------------
# 5. Codesign.
# Every Mach-O needs the app's identity and the hardened runtime. The executables
# also get ENTITLEMENTS (sandbox inherit and the cs.* exceptions CPython needs to
# load extensions Apple didn't sign). A signing failure fails the build.
# ------------------------------------------------------------------
if [[ "${SKIP_SIGNING:-0}" == "1" ]]; then
    log "SKIP_SIGNING=1 — leaving binaries unsigned (sandbox launch WILL fail)"
else
    log "codesigning (identity: $SIGN_IDENTITY)"
    # A secure timestamp needs a real certificate and Apple's server: Release only.
    TIMESTAMP="--timestamp=none"
    if [[ "$SIGN_IDENTITY" != "-" && "${CONFIGURATION:-}" == "Release" ]]; then
        TIMESTAMP="--timestamp"
    fi
    sign() {
        codesign --force --options=runtime "$TIMESTAMP" --sign "$SIGN_IDENTITY" "$@"
    }
    is_mach_o() {
        [[ "$(file -b "$1")" == Mach-O* ]]
    }
    # Sign .so/.dylib first (leaves), then executables (roots).
    while IFS= read -r -d '' bin; do
        if is_mach_o "$bin"; then sign "$bin"; fi
    done < <(find "$OUTPUT_DIR" \( -name "*.so" -o -name "*.dylib" \) -type f -print0)

    while IFS= read -r -d '' bin; do
        if is_mach_o "$bin"; then sign ${ENTITLEMENTS:+--entitlements "$ENTITLEMENTS"} "$bin"; fi
    done < <(find "$OUTPUT_DIR/bin" -type f -perm +111 -print0)
fi

# ------------------------------------------------------------------
# Done.
# ------------------------------------------------------------------
BYTES=$(du -sk "$OUTPUT_DIR" | awk '{print $1 * 1024}')
HUMAN=$(du -sh "$OUTPUT_DIR" | awk '{print $1}')
log "built bundle at $OUTPUT_DIR ($HUMAN / $BYTES bytes)"
log "interpreter: $OUTPUT_DIR/bin/python3"
