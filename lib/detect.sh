#!/usr/bin/env bash
# ══════════════════════════════════════════
#  HP Fingerprint — System Detection Library
# ══════════════════════════════════════════

# ── Detect Linux distro ────────────────────
detect_distro() {
    DISTRO_ID="unknown"
    DISTRO_NAME="Unknown Linux"
    DISTRO_VERSION="?"
    DISTRO_FAMILY="unknown"
    PKG_MGR="apt"

    if [ -f /etc/os-release ]; then
        # shellcheck source=/dev/null
        . /etc/os-release
        DISTRO_ID="${ID:-unknown}"
        DISTRO_NAME="${NAME:-Unknown}"
        DISTRO_VERSION="${VERSION_ID:-?}"
        local like="${ID_LIKE:-}"

        if echo "$DISTRO_ID $like" | grep -qiE "debian|ubuntu|mint|parrot|kali|pop|elementary|zorin|mx|deepin|lmde"; then
            DISTRO_FAMILY="debian"
            PKG_MGR="apt"
        elif echo "$DISTRO_ID $like" | grep -qiE "fedora|rhel|centos|rocky|alma"; then
            DISTRO_FAMILY="fedora"
            PKG_MGR="dnf"
        elif echo "$DISTRO_ID $like" | grep -qiE "arch|manjaro|garuda|endeavour"; then
            DISTRO_FAMILY="arch"
            PKG_MGR="pacman"
        fi
    fi
}

# ── Detect fingerprint sensor ──────────────
detect_sensor() {
    SENSOR_FOUND="false"
    SENSOR_ID=""
    SENSOR_NAME=""
    HP_G6_SENSOR="false"

    local line
    line=$(lsusb 2>/dev/null | grep -i -E 'validity|synaptics' | head -1)
    [ -z "$line" ] && return 1

    SENSOR_FOUND="true"
    SENSOR_ID=$(echo "$line" | grep -oE '[0-9a-f]{4}:[0-9a-f]{4}' | head -1)
    SENSOR_NAME=$(echo "$line" | sed 's/.*ID [0-9a-f:]*[[:space:]]*//')

    [ "$SENSOR_ID" = "06cb:00b7" ] && HP_G6_SENSOR="true"
    return 0
}

# ── Find Python site-packages ──────────────
get_sitepackages() {
    SITEPACKAGES=$(python3 -c \
        "import site; print(site.getsitepackages()[0])" 2>/dev/null || \
        echo "/usr/local/lib/python3/dist-packages")
}

# ── Check if TLS patch is applied ─────────
check_tls_patch() {
    TLS_PATCHED="false"
    TLS_PY=""

    TLS_PY=$(python3 -c \
        "import validitysensor.tls as t, inspect; print(inspect.getfile(t))" \
        2>/dev/null) || return 1

    grep -q "non-standard TLS version" "$TLS_PY" 2>/dev/null && TLS_PATCHED="true"
}

# ── Installed python-validity version ──────
# Used by fp-manager to notice when an apt/pip upgrade has bumped
# the package (and likely overwritten the TLS patch in tls.py).
get_pv_version() {
    PV_VERSION=$(python3 -c \
        "import importlib.metadata as m; print(m.version('python-validity'))" \
        2>/dev/null)
    [ -z "$PV_VERSION" ] && PV_VERSION="unknown"
}

# ── pip compatibility flag ─────────────────
check_pip_flags() {
    PIP_FLAGS=""
    python3 -m pip install --help 2>/dev/null | grep -q 'break-system-packages' && \
        PIP_FLAGS="--break-system-packages"
}

# ── Get the real (non-root) user ───────────
get_real_user() {
    REAL_USER="${SUDO_USER:-$USER}"
    REAL_HOME=$(getent passwd "$REAL_USER" 2>/dev/null | cut -d: -f6 || echo "$HOME")
}

# ── Full install state summary ─────────────
check_install_state() {
    PV_INSTALLED="false"
    OF_INSTALLED="false"
    DBUS_SVC_OK="false"
    SERVICES_ENABLED="false"
    SERVICES_RUNNING="false"
    TLS_PATCHED="false"
    FIRMWARE_PRESENT="false"
    PAM_CONFIGURED="false"
    FINGERPRINTS_ENROLLED="false"

    python3 -c "import validitysensor" 2>/dev/null && PV_INSTALLED="true"

    [ -f /usr/local/lib/open-fprintd/open-fprintd ] && OF_INSTALLED="true"

    [ -f /usr/local/bin/dbus-service ] && \
    [ "$(stat -c%s /usr/local/bin/dbus-service 2>/dev/null || echo 0)" -gt 100 ] && \
        DBUS_SVC_OK="true"

    local pv_en of_en
    pv_en=$(systemctl is-enabled python3-validity.service 2>/dev/null || echo "disabled")
    of_en=$(systemctl is-enabled open-fprintd.service    2>/dev/null || echo "disabled")
    [ "$pv_en" = "enabled" ] && [ "$of_en" = "enabled" ] && SERVICES_ENABLED="true"

    local pv_act of_act
    pv_act=$(systemctl is-active python3-validity.service 2>/dev/null || echo "inactive")
    of_act=$(systemctl is-active open-fprintd.service    2>/dev/null || echo "inactive")
    [ "$pv_act" = "active" ] && [ "$of_act" = "active" ] && SERVICES_RUNNING="true"

    check_tls_patch

    ls /run/python-validity/*.xpfwext 2>/dev/null | head -1 | grep -q . && FIRMWARE_PRESENT="true"
    ls /var/lib/python-validity/*.xpfwext 2>/dev/null | head -1 | grep -q . && FIRMWARE_PRESENT="true"

    grep -r "pam_fprintd" /etc/pam.d/ 2>/dev/null | grep -v "^#" | grep -q . && \
        PAM_CONFIGURED="true"

    fprintd-list "$USER" 2>/dev/null | grep -qE 'right-|left-' && \
        FINGERPRINTS_ENROLLED="true"
}

# ── State string helpers ───────────────────
state_flag() {
    # Returns "ok" if var is "true", else "fail"
    [ "$1" = "true" ] && echo "ok" || echo "fail"
}

state_flag_soft() {
    # Returns "ok" if "true", else "warn" (non-critical)
    [ "$1" = "true" ] && echo "ok" || echo "warn"
}

installed_str() {
    [ "$1" = "true" ] && echo "INSTALLED" || echo "NOT INSTALLED"
}
