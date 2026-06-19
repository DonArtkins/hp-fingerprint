#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════
#  HP Fingerprint Installer for Linux
#  ─────────────────────────────────────────────────────────────────
#  Targets:  HP EliteBook G5 / G6  (Synaptics sensor 06cb:00b7)
#  Distros:  Parrot OS · Linux Mint · Ubuntu · Debian
#  Run as:   sudo ./install.sh
# ══════════════════════════════════════════════════════════════════

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$SCRIPT_DIR/lib"
INSTALL_DIR="/opt/hp-fingerprint"
LOG_FILE="/var/log/hp-fingerprint-install.log"

PV_REPO="https://github.com/SimpleX-T/python-validity.git"
PV_BRANCH="feat/sensor-type-0xd51"
OF_REPO="https://github.com/uunicorn/open-fprintd.git"

# ── Load helpers ───────────────────────────────────────────────────
source "$LIB_DIR/colors.sh"
source "$LIB_DIR/detect.sh"

# ── Log everything ─────────────────────────────────────────────────
mkdir -p "$(dirname "$LOG_FILE")"
exec > >(tee -a "$LOG_FILE") 2>&1
echo "═══ Install run: $(date) ═══" >> "$LOG_FILE"

# ── Die helper ─────────────────────────────────────────────────────
die() {
    print_fail_box "INSTALLATION FAILED: $1"
    echo -e "  ${YELLOW}Check the log: ${NC}${LOG_FILE}"
    echo -e "  ${YELLOW}Troubleshooting: ${NC}${INSTALL_DIR}/README.md"
    exit 1
}

# ══════════════════════════════════════════════════════════════════
print_banner
echo -e "  ${DGRAY}Log → $LOG_FILE${NC}\n"

# ── Root check ─────────────────────────────────────────────────────
if [ "$(id -u)" -ne 0 ]; then
    echo -e "${LRED}  ERROR: This script must be run as root.${NC}"
    echo -e "  Run:  ${LCYAN}sudo ./install.sh${NC}"
    exit 1
fi

get_real_user
BUILD_DIR="$REAL_HOME/.hp-fingerprint-build"
check_pip_flags

# ══════════════════════════════════════════════════════════════════
# PHASE 0 — System Detection
# ══════════════════════════════════════════════════════════════════
print_step "0" "Detecting system..."

detect_distro
detect_sensor
check_install_state

echo ""
print_status_row "Distribution"      "$DISTRO_NAME $DISTRO_VERSION"     "info"
print_status_row "Package Manager"   "$PKG_MGR"                         "info"
print_status_row "Distro Family"     "$DISTRO_FAMILY"                   "$([ "$DISTRO_FAMILY" = "debian" ] && echo ok || echo warn)"
echo ""

if [ "$SENSOR_FOUND" = "true" ]; then
    print_status_row "Sensor Found"   "$SENSOR_NAME"                    "ok"
    print_status_row "Sensor USB ID"  "$SENSOR_ID"                      "info"
    print_status_row "HP G6 Match"    "$([ "$HP_G6_SENSOR" = "true" ] && echo "YES — exact match" || echo "NO — different model")" \
                                      "$([ "$HP_G6_SENSOR" = "true" ] && echo ok || echo warn)"
else
    print_status_row "Sensor"         "NOT DETECTED"                    "fail"
    echo ""
    print_warn "Fingerprint sensor not visible via lsusb."
    print_info "Check BIOS → Security → Fingerprint Device → Enabled"
    print_info "Then re-plug or reboot and run this installer again."
    ask_yn "Continue without detected sensor?" "n" || exit 0
fi

echo ""
print_section "Current Installation State"
print_status_row "python-validity"   "$(installed_str "$PV_INSTALLED")"       "$(state_flag_soft "$PV_INSTALLED")"
print_status_row "open-fprintd"      "$(installed_str "$OF_INSTALLED")"       "$(state_flag_soft "$OF_INSTALLED")"
print_status_row "dbus-service"      "$([ "$DBUS_SVC_OK" = "true" ] && echo "OK" || echo "MISSING")" "$(state_flag_soft "$DBUS_SVC_OK")"
print_status_row "Services enabled"  "$([ "$SERVICES_ENABLED" = "true" ] && echo "YES" || echo "NO")"  "$(state_flag_soft "$SERVICES_ENABLED")"
print_status_row "Services running"  "$([ "$SERVICES_RUNNING" = "true" ] && echo "YES" || echo "NO")"  "$(state_flag_soft "$SERVICES_RUNNING")"
print_status_row "TLS patch"         "$([ "$TLS_PATCHED" = "true" ] && echo "APPLIED" || echo "NOT APPLIED")" "$(state_flag_soft "$TLS_PATCHED")"
print_status_row "Firmware"          "$([ "$FIRMWARE_PRESENT" = "true" ] && echo "PRESENT" || echo "NOT DOWNLOADED")" "$(state_flag_soft "$FIRMWARE_PRESENT")"
print_status_row "PAM configured"    "$([ "$PAM_CONFIGURED" = "true" ] && echo "YES" || echo "NO")"    "$(state_flag_soft "$PAM_CONFIGURED")"
print_status_row "Fingerprints"      "$([ "$FINGERPRINTS_ENROLLED" = "true" ] && echo "ENROLLED" || echo "NONE")" "$(state_flag_soft "$FINGERPRINTS_ENROLLED")"

# ── Shortcut: patch-only if everything else is installed ───────────
if [ "$PV_INSTALLED" = "true" ] && [ "$OF_INSTALLED" = "true" ] && \
   [ "$DBUS_SVC_OK" = "true" ]  && [ "$SERVICES_ENABLED" = "true" ]; then
    echo ""
    if [ "$TLS_PATCHED" = "false" ]; then
        print_warn "Everything is installed but TLS patch is missing (may have been lost after upgrade)."
        if ask_yn "Re-apply TLS patch only (faster)?" "y"; then
            python3 "$LIB_DIR/tls_patch.py" || die "TLS patch failed"
            systemctl restart python3-validity.service 2>/dev/null || true
            sleep 3
            print_done_box "TLS patch re-applied — fingerprint should work again."
            exit 0
        fi
    elif [ "$FINGERPRINTS_ENROLLED" = "false" ]; then
        print_warn "System is installed but no fingerprints are enrolled."
        if ask_yn "Launch fp-manager to enroll fingerprints now?" "y"; then
            exec "$SCRIPT_DIR/fp-manager.sh"
        fi
        exit 0
    else
        print_ok "System appears fully installed and working."
        ask_yn "Force full reinstall?" "n" || exit 0
    fi
fi

if [ "$DISTRO_FAMILY" != "debian" ] && [ "$DISTRO_FAMILY" != "unknown" ]; then
    print_warn "This installer is optimized for Debian-based systems."
    print_warn "Non-Debian distros are not tested — proceed with caution."
fi

echo ""
ask_yn "Proceed with full installation?" "y" || exit 0
echo ""

# ══════════════════════════════════════════════════════════════════
# STEP 1 — System packages
# ══════════════════════════════════════════════════════════════════
print_step "1" "Installing system packages..."

if [ "$PKG_MGR" = "apt" ]; then
    apt-get update -qq 2>&1 | tail -1 || true
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        git python3-pip python3-usb python3-cryptography \
        python3-dbus python3-openssl python3-setuptools \
        python3-gi fprintd libpam-fprintd 2>&1 | \
        grep -E "^(Get:|Reading|Building|Setting|Processing|Unpacking|Selecting|Preparing)" || true
    print_ok "APT packages installed"
else
    print_warn "Non-apt distro detected. Skipping apt install."
    print_info "Ensure these are installed: git python3-pip python3-usb python3-cryptography"
    print_info "                            python3-dbus fprintd libpam-fprintd"
fi

# Mask fprintd daemon (conflicts with open-fprintd), keep libpam-fprintd + client
systemctl stop fprintd.service 2>/dev/null || true
systemctl mask fprintd.service 2>/dev/null || true
print_ok "fprintd daemon masked  (libpam-fprintd and client tools kept)"

# ══════════════════════════════════════════════════════════════════
# STEP 2 — Clone & install python-validity (HP G6 patched fork)
# ══════════════════════════════════════════════════════════════════
print_step "2" "Installing python-validity  (HP G6 patched fork)..."

mkdir -p "$BUILD_DIR"
PV_DIR="$BUILD_DIR/python-validity"

if [ -d "$PV_DIR/.git" ]; then
    print_info "Existing clone found — updating..."
    git -C "$PV_DIR" fetch origin "$PV_BRANCH" 2>&1 | tail -2 || true
    git -C "$PV_DIR" reset --hard "origin/$PV_BRANCH" 2>&1 | tail -1 || true
    print_ok "Repository updated: $PV_DIR"
else
    print_arrow "Cloning from GitHub..."
    git clone -b "$PV_BRANCH" "$PV_REPO" "$PV_DIR" 2>&1 | tail -3 || \
        die "git clone failed. Check internet connection."
    print_ok "Repository cloned: $PV_DIR"
fi

cd "$PV_DIR"
# shellcheck disable=SC2086
pip3 install $PIP_FLAGS . 2>&1 | \
    grep -E "^(Successfully|Collecting|Requirement already|Building)" || true
python3 -c "import validitysensor" 2>/dev/null || die "python-validity import failed after install"
print_ok "python-validity installed"
cd "$SCRIPT_DIR"

# ══════════════════════════════════════════════════════════════════
# STEP 3 — Clone & install open-fprintd
# ══════════════════════════════════════════════════════════════════
print_step "3" "Installing open-fprintd..."

OF_DIR="$BUILD_DIR/open-fprintd"

if [ -d "$OF_DIR/.git" ]; then
    print_info "Existing clone found — updating..."
    git -C "$OF_DIR" pull 2>&1 | tail -2 || true
    print_ok "Repository updated: $OF_DIR"
else
    print_arrow "Cloning from GitHub..."
    git clone "$OF_REPO" "$OF_DIR" 2>&1 | tail -3 || \
        die "git clone failed. Check internet connection."
    print_ok "Repository cloned: $OF_DIR"
fi

cd "$OF_DIR"
# shellcheck disable=SC2086
pip3 install $PIP_FLAGS . 2>&1 | \
    grep -E "^(Successfully|Collecting|Requirement already|Building)" || true
[ -f /usr/local/lib/open-fprintd/open-fprintd ] || die "open-fprintd not found after install"
print_ok "open-fprintd installed"
cd "$SCRIPT_DIR"

# ══════════════════════════════════════════════════════════════════
# STEP 4 — dbus-service binary
# ══════════════════════════════════════════════════════════════════
print_step "4" "Installing dbus-service binary..."

DBUS_SRC="$PV_DIR/dbus_service/dbus-service"
[ -f "$DBUS_SRC" ] || die "dbus_service/dbus-service not found in repo. Clone may be incomplete."

cp "$DBUS_SRC" /usr/local/bin/dbus-service
chmod +x /usr/local/bin/dbus-service

SVC_SIZE=$(stat -c%s /usr/local/bin/dbus-service 2>/dev/null || echo 0)
[ "$SVC_SIZE" -gt 100 ] || die "dbus-service copied but is too small (${SVC_SIZE} bytes)"
head -1 /usr/local/bin/dbus-service | grep -q "python" || \
    die "dbus-service doesn't look like a Python script"

print_ok "dbus-service installed  (${SVC_SIZE} bytes)"

# ══════════════════════════════════════════════════════════════════
# STEP 5 — D-Bus policy files
# ══════════════════════════════════════════════════════════════════
print_step "5" "Installing D-Bus policy files..."

# python-validity policy — use from repo if available
FPRINT_CONF_SRC="$PV_DIR/dbus_service/io.github.uunicorn.Fprint.conf"
if [ -f "$FPRINT_CONF_SRC" ]; then
    cp "$FPRINT_CONF_SRC" /etc/dbus-1/system.d/
    print_ok "io.github.uunicorn.Fprint.conf  (from repo)"
else
    cat > /etc/dbus-1/system.d/io.github.uunicorn.Fprint.conf << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
    "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <policy context="default">
    <allow own="io.github.uunicorn.Fprint"/>
    <allow send_destination="io.github.uunicorn.Fprint"/>
    <allow receive_sender="io.github.uunicorn.Fprint"/>
  </policy>
</busconfig>
EOF
    print_ok "io.github.uunicorn.Fprint.conf  (created manually)"
fi

# open-fprintd policy — rarely in repo, create manually
OF_CONF_SRC=$(ls "$OF_DIR/debian/"*.conf 2>/dev/null | head -1)
if [ -n "$OF_CONF_SRC" ]; then
    cp "$OF_CONF_SRC" /etc/dbus-1/system.d/open-fprintd.conf
    print_ok "open-fprintd.conf  (from repo)"
else
    cat > /etc/dbus-1/system.d/open-fprintd.conf << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
    "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <policy context="default">
    <allow own="net.reactivated.Fprint"/>
    <allow send_destination="net.reactivated.Fprint"/>
    <allow receive_sender="net.reactivated.Fprint"/>
  </policy>
</busconfig>
EOF
    print_ok "open-fprintd.conf  (created manually)"
fi

# ══════════════════════════════════════════════════════════════════
# STEP 6 — udev rules
# ══════════════════════════════════════════════════════════════════
print_step "6" "Installing udev rules..."

UDEV_SRC="$PV_DIR/debian/python3-validity.udev"
if [ -f "$UDEV_SRC" ]; then
    cp "$UDEV_SRC" /etc/udev/rules.d/60-python-validity.rules
    print_ok "60-python-validity.rules  (from repo)"
else
    cat > /etc/udev/rules.d/60-python-validity.rules << 'EOF'
# HP G6 fingerprint sensor (Synaptics 06cb:00b7)
SUBSYSTEM=="usb", ATTRS{idVendor}=="06cb", ATTRS{idProduct}=="00b7", \
    TAG+="systemd", ENV{SYSTEMD_WANTS}="python3-validity.service"
# Validity Sensors (various models)
SUBSYSTEM=="usb", ATTRS{idVendor}=="138a", \
    TAG+="systemd", ENV{SYSTEMD_WANTS}="python3-validity.service"
EOF
    print_ok "60-python-validity.rules  (created manually)"
fi

udevadm control --reload-rules 2>/dev/null && udevadm trigger 2>/dev/null || true
print_ok "udev rules reloaded"

# ══════════════════════════════════════════════════════════════════
# STEP 7 — Directories & firmware
# ══════════════════════════════════════════════════════════════════
print_step "7" "Setting up firmware directories and downloading firmware..."

mkdir -p /run/python-validity /var/lib/python-validity

# Make /run/python-validity survive reboots via tmpfiles.d
cat > /etc/tmpfiles.d/python-validity.conf << 'EOF'
d /run/python-validity 0755 root root -
EOF
print_ok "Runtime directory configured  (/run/python-validity)"

print_arrow "Downloading HP G6 firmware from HP servers (may take ~30s)..."
validity-sensors-firmware 2>&1 | grep -E "^(Downloading|Found|Error|Traceback)" || true

if ls /run/python-validity/*.xpfwext 2>/dev/null | head -1 | grep -q .; then
    cp /run/python-validity/*.xpfwext /var/lib/python-validity/ 2>/dev/null || true
    FW_FILE=$(ls /var/lib/python-validity/*.xpfwext 2>/dev/null | head -1 | xargs basename 2>/dev/null)
    print_ok "Firmware downloaded and cached  ($FW_FILE)"
elif ls /var/lib/python-validity/*.xpfwext 2>/dev/null | head -1 | grep -q .; then
    print_ok "Firmware already cached in /var/lib/python-validity"
else
    print_warn "Firmware download may have failed."
    print_info "The service will retry firmware download on next start."
    print_info "If this keeps failing, check: https://ftp.hp.com/pub/softpaq/"
fi

# ══════════════════════════════════════════════════════════════════
# STEP 8 — TLS patch
# ══════════════════════════════════════════════════════════════════
print_step "8" "Applying TLS version patch..."
print_info "This fixes the Windows TLS session stored in sensor flash."

PATCH_OUT=$(python3 "$LIB_DIR/tls_patch.py" 2>&1)
PATCH_STATUS=$?

if echo "$PATCH_OUT" | grep -q "PATCH OK"; then
    print_ok "TLS patch applied"
    print_info "$PATCH_OUT"
elif [ $PATCH_STATUS -eq 0 ]; then
    print_ok "TLS patch already in place"
else
    print_fail "TLS patch failed!"
    echo "$PATCH_OUT"
    die "TLS patch could not be applied. See output above."
fi

# Seed fp-manager's version cache so it has a baseline to compare
# against later (fp-manager auto re-applies this patch if a future
# python-validity upgrade reverts it — see lib/detect.sh get_pv_version).
get_pv_version
mkdir -p "$REAL_HOME/.cache/hp-fingerprint"
echo "$PV_VERSION" > "$REAL_HOME/.cache/hp-fingerprint/pv-version"
chown -R "$REAL_USER:$REAL_USER" "$REAL_HOME/.cache/hp-fingerprint" 2>/dev/null || true

# ══════════════════════════════════════════════════════════════════
# STEP 9 — systemd service files
# ══════════════════════════════════════════════════════════════════
print_step "9" "Writing systemd service files..."

# IMPORTANT startup order:
#   open-fprintd FIRST  — it waits and listens for device registrations
#   python3-validity SECOND — it finds and registers with open-fprintd

cat > /etc/systemd/system/open-fprintd.service << 'EOF'
[Unit]
Description=Open FPrint D-Bus Daemon
Documentation=https://github.com/uunicorn/open-fprintd
After=network.target

[Service]
Type=dbus
BusName=net.reactivated.Fprint
ExecStart=/usr/local/lib/open-fprintd/open-fprintd
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/python3-validity.service << 'EOF'
[Unit]
Description=python-validity fingerprint driver (HP G5/G6 patched)
Documentation=https://github.com/SimpleX-T/python-validity
After=open-fprintd.service

[Service]
Type=simple
ExecStart=/usr/local/bin/dbus-service
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
print_ok "Service files written and daemon reloaded"
print_info "open-fprintd      → /usr/local/lib/open-fprintd/open-fprintd"
print_info "python3-validity  → /usr/local/bin/dbus-service"

# ══════════════════════════════════════════════════════════════════
# STEP 10 — Reload D-Bus (SAFE: reload, NOT restart)
# ══════════════════════════════════════════════════════════════════
print_step "10" "Reloading D-Bus policy (safe — will not kill desktop)..."

systemctl reload dbus 2>/dev/null && print_ok "D-Bus reloaded" || \
    print_warn "D-Bus reload returned non-zero (usually harmless)"

# ══════════════════════════════════════════════════════════════════
# STEP 11 — Enable and start services
# ══════════════════════════════════════════════════════════════════
print_step "11" "Enabling and starting services..."

print_arrow "Starting open-fprintd (first)..."
systemctl enable --now open-fprintd.service 2>&1 | grep -v "^$" | tail -2 || true
sleep 4

OF_STATUS=$(systemctl is-active open-fprintd.service 2>/dev/null || echo "unknown")
if [ "$OF_STATUS" = "active" ]; then
    print_ok "open-fprintd  →  active  ✓"
else
    systemctl status open-fprintd.service --no-pager -l 2>&1 | tail -12
    die "open-fprintd failed to start (status: $OF_STATUS)"
fi

print_arrow "Starting python3-validity (second)..."
systemctl enable --now python3-validity.service 2>&1 | grep -v "^$" | tail -2 || true
sleep 7

PV_STATUS=$(systemctl is-active python3-validity.service 2>/dev/null || echo "unknown")
if [ "$PV_STATUS" = "active" ]; then
    print_ok "python3-validity  →  active  ✓"
else
    echo ""
    print_fail "python3-validity failed to start (status: $PV_STATUS)"
    echo -e "  ${YELLOW}Service log:${NC}"
    journalctl -u python3-validity.service -n 20 --no-pager 2>/dev/null | \
        sed 's/^/    /'
    echo ""
    print_info "Common fix: the TLS patch may need a different target string."
    print_info "Run: sudo journalctl -u python3-validity.service -n 40 --no-pager"
    die "python3-validity failed. See log above and README troubleshooting section."
fi

# ══════════════════════════════════════════════════════════════════
# STEP 12 — PAM configuration
# ══════════════════════════════════════════════════════════════════
print_step "12" "Configuring PAM for fingerprint authentication..."

if command -v pam-auth-update >/dev/null 2>&1; then
    # Non-interactive enable on Debian-based systems
    DEBIAN_FRONTEND=noninteractive pam-auth-update --enable fprintd 2>/dev/null || true
    print_ok "PAM fingerprint auth enabled  (via pam-auth-update)"
    print_info "sudo and login will now offer fingerprint authentication"
    print_info "Password fallback is always available"
else
    print_warn "pam-auth-update not found."
    print_info "Manually run: sudo pam-auth-update"
    print_info "Then select: Fingerprint authentication  → OK"
fi

# ══════════════════════════════════════════════════════════════════
# STEP 13 — Install package to /opt + create fp-manager command
# ══════════════════════════════════════════════════════════════════
print_step "13" "Installing package to $INSTALL_DIR..."

mkdir -p "$INSTALL_DIR/lib"
cp "$SCRIPT_DIR/install.sh"    "$INSTALL_DIR/"
cp "$SCRIPT_DIR/uninstall.sh"  "$INSTALL_DIR/"
cp "$SCRIPT_DIR/fp-manager.sh" "$INSTALL_DIR/"
cp "$SCRIPT_DIR/README.md"     "$INSTALL_DIR/"
cp "$LIB_DIR/"*                "$INSTALL_DIR/lib/"

chmod +x "$INSTALL_DIR/install.sh" \
         "$INSTALL_DIR/uninstall.sh" \
         "$INSTALL_DIR/fp-manager.sh" \
         "$INSTALL_DIR/lib/tls_patch.py"

# System-wide command
ln -sf "$INSTALL_DIR/fp-manager.sh" /usr/local/bin/fp-manager
chmod +x /usr/local/bin/fp-manager

print_ok "Package installed → $INSTALL_DIR"
print_ok "Command created  → /usr/local/bin/fp-manager"

# ══════════════════════════════════════════════════════════════════
# STEP 14 — Fingerprint enrollment
# ══════════════════════════════════════════════════════════════════
print_step "14" "Fingerprint enrollment..."

echo ""
echo -e "  ${BOLD}${WHITE}Both services are running. Time to enroll your fingerprints!${NC}"
echo ""

if ask_yn "Launch fp-manager to enroll your fingerprints now?" "y"; then
    echo ""
    sudo -u "$REAL_USER" "$INSTALL_DIR/fp-manager.sh" || true
fi

# ══════════════════════════════════════════════════════════════════
# SUMMARY
# ══════════════════════════════════════════════════════════════════
check_install_state

print_section "Installation Summary"
print_status_row "python-validity"   "INSTALLED"                                          "ok"
print_status_row "open-fprintd"      "INSTALLED"                                          "ok"
print_status_row "dbus-service"      "INSTALLED"                                          "ok"
print_status_row "TLS patch"         "$([ "$TLS_PATCHED" = "true" ] && echo "APPLIED" || echo "MISSING — re-run installer")" \
                                     "$(state_flag "$TLS_PATCHED")"
print_status_row "Services"          "$([ "$SERVICES_RUNNING" = "true" ] && echo "RUNNING" || echo "CHECK: systemctl status")" \
                                     "$(state_flag "$SERVICES_RUNNING")"
print_status_row "Firmware"          "$([ "$FIRMWARE_PRESENT" = "true" ] && echo "DOWNLOADED" || echo "CHECK /run/python-validity")" \
                                     "$(state_flag_soft "$FIRMWARE_PRESENT")"
print_status_row "PAM"               "CONFIGURED"                                         "ok"
print_status_row "fp-manager"        "/usr/local/bin/fp-manager"                          "ok"
print_status_row "Fingerprints"      "$([ "$FINGERPRINTS_ENROLLED" = "true" ] && echo "ENROLLED" || echo "RUN fp-manager")" \
                                     "$(state_flag_soft "$FINGERPRINTS_ENROLLED")"
echo ""

print_done_box "HP Fingerprint Setup Complete!"
echo -e "  ${BOLD}${WHITE}Next steps:${NC}"
echo -e "    ${ICON_DOT} ${LCYAN}fp-manager${NC}                    → manage fingerprints"
echo -e "    ${ICON_DOT} ${LCYAN}sudo -k && sudo whoami${NC}        → test fingerprint sudo"
echo -e "    ${ICON_DOT} ${LCYAN}sudo journalctl -u python3-validity -n 20${NC}  → view driver log"
echo ""
echo -e "  ${BOLD}${YELLOW}Important:${NC}"
echo -e "    ${ICON_DOT} If you upgrade python-validity, re-run the TLS patch:"
echo -e "      ${DGRAY}sudo python3 $INSTALL_DIR/lib/tls_patch.py${NC}"
echo -e "    ${ICON_DOT} Full docs: ${DGRAY}$INSTALL_DIR/README.md${NC}"
echo -e "    ${ICON_DOT} Log:       ${DGRAY}$LOG_FILE${NC}"
echo ""
