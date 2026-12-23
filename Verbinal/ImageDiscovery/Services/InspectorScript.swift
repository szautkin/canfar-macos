// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Inspector-mode probe script. Runs inside a *known-good headless
/// image* (default: `images.canfar.net/skaha/terminal:1.1.2`) and
/// introspects a *different* target image — one whose `types` array
/// doesn't include `"headless"` and so can't host the in-target
/// probe (notebook / desktop / carta / firefly / contributed).
///
/// Approach: when the image has no `syft`, install one release of it,
/// checked against its checksum (a static binary, in `~/.local/bin`);
/// point it at the target image, parse its JSON SBOM, transform into the same
/// `ImageManifest` schema the in-target probe writes. Output lands
/// at `$HOME/.verbinal/manifests/<sanitized-target-id>.json` —
/// identical path so the coordinator's existing recovery + cache
/// layers don't need to know which path produced it.
///
/// Schema-version pinned to `ImageManifest` via
/// `ManifestParser.maxSupportedSchemaVersion`. The in-container
/// `contentHash` is `"sha256:syft"` (stable string) rather than the
/// in-target probe's marker-file hash — distinguishes the strategy
/// for stale-detection without being meaningfully different per
/// image (syft is deterministic for a given image digest).
enum InspectorScript {

    // Inspector-path `capabilities` are read from the package list
    // alone: behaviour (does fitsio import? is there a GPU?) needs the
    // in-target probe, which runs inside the image.
    static let schemaVersion: Int = 3

    /// The content hash every syft manifest carries — how its manifests
    /// are told from the in-image probe's.
    static let contentHash = "sha256:syft"

    /// 12-hex-char identity for the inspector script body. Used to
    /// derive the upload filename — bumping the body auto-busts
    /// any prior upload in VOSpace.
    static let scriptHash = String(ImageProbeScriptHash.sha256Hex(of: body).prefix(12))

    static let uploadFilename = "inspector-\(scriptHash).sh"

    /// User-overridable default for the headless image that hosts
    /// inspections. UserDefaults key allows the user (or a future
    /// settings panel) to swap in a different known-good image
    /// without a recompile.
    static let inspectorImageDefaultsKey = "com.codebg.Verbinal.imageDiscovery.inspectorImage"

    /// Built-in default. `terminal` is the canonical small headless
    /// image from CADC's catalogue (also the example image in the
    /// Python `canfar` client).
    static let builtinInspectorImageID: String =
        "images.canfar.net/skaha/terminal:1.1.2"

    /// Resolved inspector image id: UserDefaults override falls
    /// through to the builtin.
    static func resolvedInspectorImageID(defaults: UserDefaults = .standard) -> String {
        let override = defaults.string(forKey: inspectorImageDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return override.isEmpty ? builtinInspectorImageID : override
    }

    /// Inspector script body. Single bash file. Reads target image
    /// from `TARGET_IMAGE` env var. Atomic write via `.partial`
    /// rename. Embeds a Python transformer for syft → ImageManifest
    /// schema conversion (matches the in-target probe's JSON shape).
    ///
    /// **Pipeline fix (2026-05-02)**: previously did
    /// `syft | python3 - <<'PYEOF'` — bash gives the heredoc
    /// precedence over the pipe for stdin, so python received its
    /// own source as stdin and syft's output was thrown away. Empty
    /// stdin → JSON parse error → fast exit → 0-byte manifest →
    /// `echo "ok:"` lied because there's no `pipefail` to abort.
    /// Fixed by writing the python transformer to a tempfile, then
    /// running `python3 $TRANSFORMER` with the syft pipe as stdin.
    /// Plus `set -o pipefail` so syft / python failures surface,
    /// and a size guard before `mv` so we never swap in an empty
    /// manifest.
    static let body: String = #"""
    #!/usr/bin/env bash
    # verbinal-image-inspector v2
    # Runs inside a known-good headless container to inspect a
    # *different* target image whose own type doesn't allow
    # headless launch (notebook/desktop/carta/firefly/contributed).
    set -u
    set -o pipefail

    USER_HOME="${HOME:-/arc/home/$(whoami)}"
    : "${TARGET_IMAGE:?TARGET_IMAGE env var must be set by the launcher}"

    OUT_DIR="$USER_HOME/.verbinal/manifests"
    mkdir -p "$OUT_DIR"

    SAFE_ID=$(printf '%s' "$TARGET_IMAGE" | tr '/:?*<>|"\\' '_')
    OUT="$OUT_DIR/$SAFE_ID.json"
    TMP="$OUT.partial"
    # GNU mktemp's suffix flag is not POSIX. The inspector host is Alpine,
    # so mktemp is BusyBox: it prints usage, the assignment is empty, and
    # the next `cat > "$TRANSFORMER"` dies with "No such file or directory"
    # (live: wzvbjl5j on verbinal-inspector:1.0.0). An explicit TEMPLATE
    # ending in XXXXXX is POSIX; python3 does not need a .py suffix.
    new_temp() {
        mktemp "${TMPDIR:-/tmp}/verbinal-$1-XXXXXX" 2>/dev/null
    }
    SYFT_OUT="$(new_temp syft-out)"
    SYFT_ERR="$(new_temp syft-err)"
    TRANSFORMER="$(new_temp transform)"

    # syft unpacks every target layer to disk. Default /tmp is the
    # pod overlay (shared ephemeral storage); kubelet then kills the
    # container with neither logs nor a stub manifest. Skaha's
    # /scratch is per-session disk. Only use it if the mount already
    # exists — `mkdir -p /scratch` on a host without the mount would
    # create a directory on the overlay, which is the bug this avoids.
    # SYFT_SCRATCH is set only when this run owns the directory, so
    # cleanup can never `rm -rf` the shared TMPDIR.
    SYFT_SCRATCH="/scratch/verbinal-syft.$$"
    if ! { [ -d /scratch ] && mkdir -p "$SYFT_SCRATCH" 2>/dev/null; }; then
        SYFT_SCRATCH=""
    fi
    SYFT_TMPDIR="${SYFT_SCRATCH:-${TMPDIR:-/tmp}}"
    echo "syft scratch: $SYFT_TMPDIR" >&2

    cleanup() {
        rm -f "$SYFT_OUT" "$SYFT_ERR" "$TRANSFORMER" "$TMP"
        if [ -n "$SYFT_SCRATCH" ]; then
            rm -rf "$SYFT_SCRATCH"
        fi
    }
    trap cleanup EXIT

    json_text() {
        local text
        text="$(printf '%s' "$1" | LC_ALL=C tr -cd '\040-\176')"
        text="${text//\\/\\\\}"
        printf '%s' "${text//\"/\\\"}"
    }

    # Helper: write a minimal manifest with a `probeNotes` field set
    # to the supplied reason and atomically swap into place. Used by
    # every error branch so the caller always sees structured data.
    write_minimal() {
        local reason="$1"
        local now
        now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        # Printable ASCII only (syft colours its errors, and a cut can
        # split a character), then escape for JSON.
        reason="$(json_text "$reason")"
        local image
        image="$(json_text "$TARGET_IMAGE")"
        cat > "$TMP" <<MINIMAL
    {"schemaVersion":3,"imageID":"$image","contentHash":"sha256:syft","capturedAt":"$now","osFamily":"unknown","osVersion":"unknown","osRelease":"unknown","kernel":"unknown","dpkgPackages":[],"rpmPackages":[],"apkPackages":[],"pythonPackages":[],"rPackages":[],"condaEnvs":[],"capabilities":[],"pythonVersion":"unknown","shells":[],"probeNotes":"$reason"}
    MINIMAL
        mv "$TMP" "$OUT"
    }

    if [ -z "$SYFT_OUT" ] || [ -z "$SYFT_ERR" ] || [ -z "$TRANSFORMER" ]; then
        write_minimal "mktemp failed in the inspector image; cannot stage temporary files"
        echo "mktemp failed; minimal manifest written"
        exit 0
    fi

    # ---- Install syft (binary, ~90MB) into ~/.local/bin if missing: this
    # release, its archive checked before anything of it is unpacked. This
    # container has the person's home, so nothing fetched runs unchecked.
    # Change the two together (docs/inspector-image.md, 7).
    SYFT_VERSION="1.58.0"
    SYFT_SHA256="8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8"
    SYFT_PROBLEM="inspector image lacks curl/wget or has no network egress"
    SYFT="$(command -v syft || true)"
    KEPT="$USER_HOME/.local/bin/syft"
    # An earlier probe's install serves again, when it still runs.
    if [ -z "$SYFT" ] && [ -x "$KEPT" ] && "$KEPT" version >/dev/null 2>&1; then
        SYFT="$KEPT"
    fi
    if [ -z "$SYFT" ]; then
        mkdir -p "$USER_HOME/.local/bin"
        # Installed aside, then moved in: probes running together must
        # never run a half-written binary.
        STAGING="$(mktemp -d "$USER_HOME/.local/bin/.syft-XXXXXX" 2>/dev/null)"
        if [ -n "$STAGING" ]; then
            ARCHIVE="$STAGING/syft.tar.gz"
            URL="https://github.com/anchore/syft/releases/download/v${SYFT_VERSION}/syft_${SYFT_VERSION}_linux_amd64.tar.gz"
            if command -v curl >/dev/null 2>&1; then
                curl -sSfL -o "$ARCHIVE" "$URL" >&2 || rm -f "$ARCHIVE"
            elif command -v wget >/dev/null 2>&1; then
                wget -qO "$ARCHIVE" "$URL" >&2 || rm -f "$ARCHIVE"
            fi
            if [ -s "$ARCHIVE" ]; then
                if [ "$(sha256sum "$ARCHIVE" | cut -d' ' -f1)" = "$SYFT_SHA256" ]; then
                    tar -xzf "$ARCHIVE" -C "$STAGING" syft >&2
                    [ -x "$STAGING/syft" ] && mv -f "$STAGING/syft" "$KEPT"
                else
                    SYFT_PROBLEM="the download is not the release Verbinal knows (its checksum differs)"
                fi
            fi
            rm -rf "$STAGING"
        fi
        SYFT="$KEPT"
    fi
    if [ ! -x "$SYFT" ]; then
        write_minimal "syft installation failed; $SYFT_PROBLEM"
        echo "syft missing; minimal manifest written"
        exit 0
    fi

    if ! command -v python3 >/dev/null 2>&1; then
        write_minimal "python3 not found in inspector image; cannot transform syft output"
        echo "python3 missing; minimal manifest written"
        exit 0
    fi

    # ---- Stage the python transformer to a real file. Avoids the
    # `python3 - <<'PYEOF'` + pipe collision that fed python its own
    # source as stdin (and silently 0-byte'd every manifest).
    cat > "$TRANSFORMER" <<'PYEOF'
    import json, sys, os, time, re

    target = os.environ["TARGET_IMAGE"]

    try:
        raw = sys.stdin.read()
        if not raw.strip():
            print(json.dumps({
                "schemaVersion": 3, "imageID": target,
                "contentHash": "sha256:syft",
                "capturedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                "osFamily": "unknown", "osVersion": "unknown", "osRelease": "unknown",
                "kernel": "unknown",
                "dpkgPackages": [], "rpmPackages": [], "apkPackages": [],
                "pythonPackages": [], "rPackages": [], "condaEnvs": [],
                "capabilities": [],
                "pythonVersion": "unknown", "shells": [],
                "probeNotes": "syft produced no output"
            }, separators=(",", ":")))
            sys.exit(0)
        sbom = json.loads(raw)
    except Exception as e:
        print(json.dumps({
            "schemaVersion": 3, "imageID": target,
            "contentHash": "sha256:syft",
            "capturedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "osFamily": "unknown", "osVersion": "unknown", "osRelease": "unknown",
            "kernel": "unknown",
            "dpkgPackages": [], "rpmPackages": [], "apkPackages": [],
            "pythonPackages": [], "rPackages": [], "condaEnvs": [],
            "capabilities": [],
            "pythonVersion": "unknown", "shells": [],
            "probeNotes": f"syft output unreadable: {e}"
        }, separators=(",", ":")))
        sys.exit(0)

    artifacts = sbom.get("artifacts", []) or []
    distro = sbom.get("distro", {}) or {}

    dpkg, rpm_pkgs, apk_pkgs, py_pkgs, r_pkgs = [], [], [], [], []
    conda_env_packages = {}

    # The env a package is in, and that env's prefix; ("", "") outside conda.
    def env_for(locations):
        for loc in locations:
            path = loc.get("path", "") or ""
            if "/envs/" in path:
                root, rest = path.split("/envs/", 1)
                env = rest.split("/")[0]
                if "conda" in root or "mamba" in root or "forge" in root:
                    return env, f"{root}/envs/{env}"
            if path.startswith("/opt/conda/"):
                return "base", "/opt/conda"
            if "/conda-meta/" in path:
                return "base", path.split("/conda-meta/")[0]
        return "", ""

    conda_prefixes = {}

    for a in artifacts:
        name = a.get("name") or ""
        version = a.get("version") or ""
        if not name:
            continue
        typ = (a.get("type") or "").lower()
        if typ in ("deb", "dpkg"):
            dpkg.append({"name": name, "version": version})
        elif typ == "rpm":
            rpm_pkgs.append({"name": name, "version": version})
        elif typ in ("apk", "alpine-apk"):
            apk_pkgs.append({"name": name, "version": version})
        elif typ in ("python", "wheel", "egg-info", "python-package"):
            env, prefix = env_for(a.get("locations", []) or [])
            if env:
                conda_prefixes.setdefault(env, prefix)
            py_pkgs.append({
                "name": name, "version": version,
                "source": "conda" if env else "pip",
                "env": env
            })
            if env:
                conda_env_packages.setdefault(env, []).append({
                    "name": name, "version": version,
                    "source": "conda", "env": env
                })
        elif typ in ("r-package", "r"):
            r_pkgs.append({"name": name, "version": version})

    conda_envs = [
        {"name": env, "prefix": conda_prefixes[env],
         "packages": pkgs}
        for env, pkgs in sorted(conda_env_packages.items())
    ]

    notes = None
    if not (dpkg or rpm_pkgs or apk_pkgs or py_pkgs or r_pkgs):
        notes = "syft scan returned no recognisable packages"

    # Inspector-path capabilities are inferred from syft's
    # package list — we can't run python imports against a
    # non-running target. The detections below are
    # version-aware where it matters (photutils-iterative-psf
    # needs 1.13+), name-aware where it doesn't (fitsio's
    # presence implies importability since it ships as a wheel
    # with bundled cfitsio). Misses some behavioural truths
    # (does python3 actually start? is the GPU runtime
    # wired up?) that only an in-target probe can answer; the
    # in-target probe path detects those when scheduled.
    capabilities = []
    py_names = {p["name"].lower() for p in py_pkgs}
    if "fitsio" in py_names:
        capabilities.append("fitsio")
    # Any env's photutils will do; "1.13rc1" is 1.13 too.
    for p in py_pkgs:
        found = re.match(r"(\d+)\.(\d+)", p["version"]) if p["name"].lower() == "photutils" else None
        if found and (int(found.group(1)), int(found.group(2))) >= (1, 13):
            capabilities.append("photutils-iterative-psf")
            break
    if py_pkgs:
        capabilities.append("python3")
    if conda_envs:
        capabilities.append("conda")
    if r_pkgs:
        capabilities.append("rscript")

    # Interpreter version. Syft surfaces the `python` /
    # `python3` interpreter as a `binary` artifact in many
    # images; we try both names and fall back to extracting
    # from a pip's "python" library entry. "unknown" when none
    # of these signals are present (e.g. images with conda
    # envs but no system `python3` symlink).
    python_version_str = "unknown"
    for a in artifacts:
        name = (a.get("name") or "").lower()
        if name in ("python", "python3"):
            v = a.get("version") or ""
            if v:
                python_version_str = v
                break

    # osRelease: prefer syft's prettyName (Ubuntu 22.04.3 LTS),
    # fall back to composing name + version, then to "unknown".
    pretty = distro.get("prettyName") or ""
    if not pretty:
        name = distro.get("name") or ""
        version = distro.get("version") or ""
        if name and version:
            pretty = f"{name} {version}".strip()
    os_release_str = pretty or "unknown"

    # Shell list — best-effort name-match against the dpkg
    # / rpm / apk catalogue. Inspector path doesn't see the
    # filesystem, so we can't verify the binary actually
    # exists, but the package presence is a reliable proxy
    # for "installed at image-build time."
    shell_names_observed = []
    pkg_name_set = (
        {p["name"].lower() for p in dpkg}
        | {p["name"].lower() for p in rpm_pkgs}
        | {p["name"].lower() for p in apk_pkgs}
    )
    for shell in ("bash", "zsh", "sh", "dash", "fish", "ksh"):
        if shell in pkg_name_set:
            shell_names_observed.append(shell)
    shells_list = sorted(set(shell_names_observed))

    manifest = {
        "schemaVersion": 3,
        "imageID": target,
        "contentHash": "sha256:syft",
        "capturedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "osFamily": (distro.get("name") or "unknown").lower(),
        "osVersion": distro.get("version") or "unknown",
        "osRelease": os_release_str,
        "kernel": "unknown (static layer scan)",
        "dpkgPackages": dpkg,
        "rpmPackages": rpm_pkgs,
        "apkPackages": apk_pkgs,
        "pythonPackages": py_pkgs,
        "rPackages": r_pkgs,
        "condaEnvs": conda_envs,
        "capabilities": capabilities,
        "pythonVersion": python_version_str,
        "shells": shells_list,
    }
    if notes:
        manifest["probeNotes"] = notes

    print(json.dumps(manifest, separators=(",", ":")))
    PYEOF

    # ---- Run syft against the target image. We capture stdout +
    # stderr to disk so a failure produces a useful manifest rather
    # than a silent 0-byte file. `set -o pipefail` makes syft
    # failures abort the pipeline below.
    syft_rc=0
    TMPDIR="$SYFT_TMPDIR" "$SYFT" "registry:$TARGET_IMAGE" -o syft-json \
        >"$SYFT_OUT" 2>"$SYFT_ERR" || syft_rc=$?

    if [ "$syft_rc" -ne 0 ]; then
        # Truncate stderr to ~400 chars so the manifest stays small.
        snippet="$(head -c 400 "$SYFT_ERR" | tr '\n' ' ' | tr -d '\r')"
        write_minimal "syft failed (rc=$syft_rc): $snippet"
        echo "syft failed (rc=$syft_rc); minimal manifest written"
        exit 0
    fi

    # Run the transformer — stdin = syft's JSON, stdout = manifest.
    py_rc=0
    python3 "$TRANSFORMER" < "$SYFT_OUT" > "$TMP" 2>>"$SYFT_ERR" || py_rc=$?

    if [ "$py_rc" -ne 0 ] || [ ! -s "$TMP" ]; then
        snippet="$(head -c 400 "$SYFT_ERR" | tr '\n' ' ' | tr -d '\r')"
        write_minimal "transformer failed (rc=$py_rc): $snippet"
        echo "transformer failed (rc=$py_rc); minimal manifest written"
        exit 0
    fi

    mv "$TMP" "$OUT"
    echo "ok: $OUT"
    """#

}
