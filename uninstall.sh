#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════
#  HP Fingerprint Uninstaller
#  ─────────────────────────────────────────────────────────────────
#  Removes everything installed by install.sh
#  Run as:  sudo ./uninstall.sh
#           sudo /opt/hp-fingerprint/uninstall.sh
# ══════════════════════════════════════════════════════════════════

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$SCRIPT_DIR/lib"
LOG_FILE="/var/log/hp-fingerprint-install.log"
INSTALL_DIR="/opt/hp-fingerprint"

source "$LIB_DIR/colors.sh"

# ── Root check ─────────────────────────────────────────────────────
if [ "$(id -u)" -ne 0 ]; then
    echo -e "${LRED}  ERROR: Run as root: sudo ./uninstall.sh${NC}"
    exit 1
fi

# ══════════════════════════════════════════════════════════════════
print_banner
echo -e "  ${BOLD}${LRED}  UNINSTALLER${NC}"
echo -e "  ${GRAY}This will remove all fingerprint driver components.${NC}"
echo -e "  ${GRAY}System packages (git, python3-*) will NOT be removed.${NC}\n"

ask_yn "Proceed with uninstall?" "n" || { echo "  Aborted."; exit 0; }
echo ""

# ══════════════════════════════════════════════════════════════════
print_step "1" "Stopping and disabling services..."
systemctl stop python3-validity.service open-fprintd.service 2>/dev/null || true
systemctl disable python3-validity.service open-fprintd.service 2>/dev/null || true
systemctl reset-failed 2>/dev/null || true
print_ok "Services stopped and disabled"

# ══════════════════════════════════════════════════════════════════
print_step "2" "Removing systemd service files..."
for svc in python3-validity open-fprintd open-fprintd-suspend open-fprintd-resume; do
    if [ -f "/etc/systemd/system/${svc}.service" ]; then
        rm -f "/etc/systemd/system/${svc}.service"
        print_ok "Removed ${svc}.service"
    fi
done
systemctl daemon-reload
print_ok "systemd reloaded"

# ══════════════════════════════════════════════════════════════════
print_step "3" "Removing D-Bus policy files..."
for conf in io.github.uunicorn.Fprint.conf open-fprintd.conf python-validity.conf; do
    if [ -f "/etc/dbus-1/system.d/$conf" ]; then
        rm -f "/etc/dbus-1/system.d/$conf"
        print_ok "Removed $conf"
    fi
done
systemctl reload dbus 2>/dev/null || true
print_ok "D-Bus reloaded"

# ══════════════════════════════════════════════════════════════════
print_step "4" "Removing udev rules..."
if [ -f /etc/udev/rules.d/60-python-validity.rules ]; then
    rm -f /etc/udev/rules.d/60-python-validity.rules
    udevadm control --reload-rules 2>/dev/null || true
    print_ok "60-python-validity.rules removed"
fi

# ══════════════════════════════════════════════════════════════════
print_step "5" "Removing executables..."
for bin in /usr/local/bin/dbus-service /usr/local/bin/fp-manager \
           /usr/local/bin/validity-sensors-firmware /usr/local/bin/validity-led-dance; do
    if [ -f "$bin" ] || [ -L "$bin" ]; then
        rm -f "$bin"
        print_ok "Removed $bin"
    fi
done

# ══════════════════════════════════════════════════════════════════
print_step "6" "Uninstalling pip packages..."
pip3 uninstall -y python-validity open-fprintd 2>/dev/null && \
    print_ok "pip packages removed" || print_info "pip packages not found (already removed)"

# Remove installed Python modules
for mod in validitysensor openfprintd; do
    MODPATH=$(python3 -c "import $mod, os; print(os.path.dirname(__import__('$mod').__file__))" 2>/dev/null || true)
    if [ -n "$MODPATH" ] && [ -d "$MODPATH" ]; then
        rm -rf "$MODPATH"
        print_ok "Removed $mod module"
    fi
done

# open-fprintd script dir
rm -rf /usr/local/lib/open-fprintd 2>/dev/null || true

# ══════════════════════════════════════════════════════════════════
print_step "7" "Removing firmware and runtime directories..."
rm -rf /var/lib/python-validity 2>/dev/null || true
rm -rf /run/python-validity 2>/dev/null || true
rm -f /etc/tmpfiles.d/python-validity.conf 2>/dev/null || true
print_ok "Firmware directories and tmpfiles config removed"

# ══════════════════════════════════════════════════════════════════
print_step "8" "Restoring fprintd daemon..."
systemctl unmask fprintd.service 2>/dev/null || true
systemctl enable fprintd.service 2>/dev/null || true
print_ok "fprintd daemon unmasked and re-enabled"

# ══════════════════════════════════════════════════════════════════
print_step "9" "Removing PAM fingerprint configuration..."
if command -v pam-auth-update >/dev/null 2>&1; then
    DEBIAN_FRONTEND=noninteractive pam-auth-update --remove fprintd 2>/dev/null || true
    print_ok "PAM fingerprint auth disabled (password auth restored)"
else
    print_warn "pam-auth-update not found."
    print_info "Manually run: sudo pam-auth-update"
    print_info "Then deselect: Fingerprint authentication"
fi

# ══════════════════════════════════════════════════════════════════
print_step "10" "Removing /opt/hp-fingerprint package..."

ask_yn "Remove package directory $INSTALL_DIR?" "y" && {
    # Don't delete ourselves if we're running from there
    if [ "$(realpath "$SCRIPT_DIR")" = "$(realpath "$INSTALL_DIR")" ]; then
        print_warn "Running from $INSTALL_DIR — scheduling deletion after exit."
        trap "rm -rf '$INSTALL_DIR' && echo 'Package directory removed.'" EXIT
    else
        rm -rf "$INSTALL_DIR"
        print_ok "$INSTALL_DIR removed"
    fi
} || print_info "Kept $INSTALL_DIR (you can delete it manually)"

# ══════════════════════════════════════════════════════════════════
print_step "11" "Removing build cache..."
get_real_user 2>/dev/null || true  # get_real_user defined in detect.sh
BUILD_DIR="${REAL_HOME:-$HOME}/.hp-fingerprint-build"

if [ -d "$BUILD_DIR" ]; then
    ask_yn "Remove build cache $BUILD_DIR?" "y" && {
        rm -rf "$BUILD_DIR"
        print_ok "Build cache removed"
    } || print_info "Kept $BUILD_DIR"
fi

# ══════════════════════════════════════════════════════════════════
echo ""
print_done_box "Uninstall Complete"
echo -e "  ${WHITE}What was removed:${NC}"
echo -e "    ${ICON_DOT} Systemd services (open-fprintd, python3-validity)"
echo -e "    ${ICON_DOT} D-Bus policy files"
echo -e "    ${ICON_DOT} udev rules"
echo -e "    ${ICON_DOT} pip packages (python-validity, open-fprintd)"
echo -e "    ${ICON_DOT} Firmware + runtime directories"
echo -e "    ${ICON_DOT} PAM fingerprint configuration"
echo ""
echo -e "  ${WHITE}What was NOT removed:${NC}"
echo -e "    ${ICON_DOT} System packages: git, python3-pip, python3-usb, etc."
echo -e "    ${ICON_DOT} Your enrolled fingerprint data (deleted via fprintd-delete \$USER)"
echo -e "    ${ICON_DOT} Log file: $LOG_FILE"
echo ""
print_info "To re-install, run: sudo ./install.sh"
echo ""
