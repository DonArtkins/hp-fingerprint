#!/usr/bin/env python3
"""
HP Fingerprint — TLS Version Patch
═══════════════════════════════════════════════════════════════════════════════
Root Cause:
  The HP EliteBook G5/G6 fingerprint sensor (USB 06cb:00b7, firmware type
  0xd51) ships from the factory with a Windows TLS session stored in its
  flash (version 4.0). When python-validity reads this version string, it
  raises an exception instead of continuing, making the sensor completely
  unusable on Linux.

Fix:
  Convert the hard exception into a logged warning so the driver continues
  past the version mismatch and establishes a fresh Linux TLS session.

Affected file:  validitysensor/tls.py  (installed by pip)

Usage:
  sudo python3 tls_patch.py            → Apply patch
  sudo python3 tls_patch.py --check    → Check status (exit 0 = patched)
  sudo python3 tls_patch.py --revert   → Restore original line
═══════════════════════════════════════════════════════════════════════════════
"""

import sys
import os
import site
import argparse

# ── The exact strings to swap ───────────────────────────────────────────────
ORIGINAL = "raise Exception('unexpected TLS version %s' % hexlify(p[:2]).decode())"
PATCHED  = "logging.warning('non-standard TLS version %s, continuing' % hexlify(p[:2]).decode())"


def find_tls_py() -> str | None:
    """Locate validitysensor/tls.py wherever pip installed it."""
    # Method 1: import and inspect
    try:
        import validitysensor.tls as t  # noqa: F401
        import inspect
        path = inspect.getfile(t)
        if os.path.exists(path):
            return path
    except ImportError:
        pass

    # Method 2: search all site-packages directories
    search_dirs = []
    try:
        search_dirs.extend(site.getsitepackages())
    except AttributeError:
        pass
    try:
        search_dirs.append(site.getusersitepackages())
    except AttributeError:
        pass

    for base in search_dirs:
        candidate = os.path.join(base, "validitysensor", "tls.py")
        if os.path.exists(candidate):
            return candidate

    # Method 3: common Debian paths
    import glob
    for pattern in [
        "/usr/local/lib/python3*/dist-packages/validitysensor/tls.py",
        "/usr/local/lib/python3*/site-packages/validitysensor/tls.py",
        "/usr/lib/python3*/dist-packages/validitysensor/tls.py",
    ]:
        matches = glob.glob(pattern)
        if matches:
            return matches[0]

    return None


def get_status(filepath: str) -> str:
    """Return 'patched', 'original', or 'unknown'."""
    try:
        src = open(filepath).read()
        if PATCHED   in src: return "patched"
        if ORIGINAL  in src: return "original"
        return "unknown"
    except OSError as e:
        return f"error: {e}"


def apply_patch(filepath: str) -> bool:
    """Patch tls.py to treat unexpected TLS version as a warning."""
    try:
        src = open(filepath).read()
    except OSError as e:
        print(f"ERROR: Cannot read {filepath}: {e}")
        return False

    if PATCHED in src:
        print("PATCH OK (already applied)")
        return True

    if ORIGINAL not in src:
        print("ERROR: Target string not found in tls.py.")
        print("       The file may have changed in a newer version of python-validity.")
        print("       Manual patch required — look for a line containing:")
        print(f"         raise Exception('unexpected TLS version ...')")
        # Diagnostic: show similar lines
        for i, line in enumerate(src.splitlines(), 1):
            if "tls version" in line.lower() and (
                "raise" in line or "exception" in line.lower()
            ):
                print(f"       Line {i}: {line.strip()!r}")
        return False

    patched_src = src.replace(ORIGINAL, PATCHED)
    try:
        with open(filepath, "w") as f:
            f.write(patched_src)
    except OSError as e:
        print(f"ERROR: Cannot write {filepath}: {e}")
        print("       Try: sudo python3 tls_patch.py")
        return False

    print("PATCH OK")
    return True


def revert_patch(filepath: str) -> bool:
    """Restore the original exception line."""
    try:
        src = open(filepath).read()
    except OSError as e:
        print(f"ERROR: Cannot read {filepath}: {e}")
        return False

    if ORIGINAL in src:
        print("Already original — nothing to revert.")
        return True

    if PATCHED not in src:
        print("ERROR: Patched string not found. Cannot revert.")
        return False

    try:
        with open(filepath, "w") as f:
            f.write(src.replace(PATCHED, ORIGINAL))
    except OSError as e:
        print(f"ERROR: Cannot write: {e}")
        return False

    print("REVERT OK")
    return True


def main():
    parser = argparse.ArgumentParser(
        description="Apply/check/revert TLS version patch for validitysensor/tls.py",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument(
        "--check",  action="store_true",
        help="Check patch status only (exit 0 = patched, 1 = not patched)"
    )
    parser.add_argument(
        "--revert", action="store_true",
        help="Revert the patch, restoring the original exception"
    )
    args = parser.parse_args()

    # ── Locate tls.py ──────────────────────────────────────────────────────
    tls_py = find_tls_py()
    if not tls_py:
        print("ERROR: validitysensor/tls.py not found.")
        print("       Is python-validity installed?  Run: pip3 install python-validity")
        sys.exit(1)

    print(f"tls.py → {tls_py}")
    status = get_status(tls_py)

    # ── --check ─────────────────────────────────────────────────────────────
    if args.check:
        print(f"Status: {status.upper()}")
        sys.exit(0 if status == "patched" else 1)

    # ── Root check for write operations ─────────────────────────────────────
    if os.geteuid() != 0:
        print("ERROR: Root required to modify system files.")
        print("       Run: sudo python3 tls_patch.py")
        sys.exit(1)

    # ── --revert ────────────────────────────────────────────────────────────
    if args.revert:
        sys.exit(0 if revert_patch(tls_py) else 1)

    # ── Default: apply patch ────────────────────────────────────────────────
    sys.exit(0 if apply_patch(tls_py) else 1)


if __name__ == "__main__":
    main()
