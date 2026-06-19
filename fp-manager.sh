#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════
#  HP Fingerprint Manager
#  ─────────────────────────────────────────────────────────────────
#  Run as normal user (no sudo needed for enrollment)
#  Usage:  fp-manager   or   ./fp-manager.sh
# ══════════════════════════════════════════════════════════════════

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Handle symlinked invocation from /usr/local/bin/fp-manager
if [ -L "${BASH_SOURCE[0]}" ]; then
    SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
fi
LIB_DIR="$SCRIPT_DIR/lib"

source "$LIB_DIR/colors.sh"
source "$LIB_DIR/detect.sh"

# ── Where we remember the last python-validity version we saw ─────
# (per-user, no sudo needed to read/write — just for the "version
#  changed → here's why" message; the actual patch check below is
#  always live, so this is purely informational, never a blocker)
VERSION_CACHE_DIR="$HOME/.cache/hp-fingerprint"
VERSION_CACHE_FILE="$VERSION_CACHE_DIR/pv-version"

# ── All 10 valid fprintd finger names ─────────────────────────────
ALL_FINGERS=(
    "right-thumb"
    "right-index-finger"
    "right-middle-finger"
    "right-ring-finger"
    "right-little-finger"
    "left-thumb"
    "left-index-finger"
    "left-middle-finger"
    "left-ring-finger"
    "left-little-finger"
)

# Friendly labels for display
declare -A FINGER_LABEL
FINGER_LABEL["right-thumb"]="Right Thumb"
FINGER_LABEL["right-index-finger"]="Right Index Finger"
FINGER_LABEL["right-middle-finger"]="Right Middle Finger"
FINGER_LABEL["right-ring-finger"]="Right Ring Finger"
FINGER_LABEL["right-little-finger"]="Right Little Finger / Pinky"
FINGER_LABEL["left-thumb"]="Left Thumb"
FINGER_LABEL["left-index-finger"]="Left Index Finger"
FINGER_LABEL["left-middle-finger"]="Left Middle Finger"
FINGER_LABEL["left-ring-finger"]="Left Ring Finger"
FINGER_LABEL["left-little-finger"]="Left Little Finger / Pinky"

# ══════════════════════════════════════════════════════════════════
#  Helper: Get list of currently enrolled fingers
# ══════════════════════════════════════════════════════════════════
get_enrolled() {
    mapfile -t ENROLLED < <(fprintd-list "$USER" 2>/dev/null | \
        grep -oE 'right-[a-z-]+|left-[a-z-]+')
}

is_enrolled() {
    local finger="$1"
    for f in "${ENROLLED[@]}"; do
        [ "$f" = "$finger" ] && return 0
    done
    return 1
}

# ══════════════════════════════════════════════════════════════════
#  Helper: Check services
# ══════════════════════════════════════════════════════════════════
get_service_status() {
    PV_ACTIVE=$(systemctl is-active python3-validity.service 2>/dev/null || echo "inactive")
    OF_ACTIVE=$(systemctl is-active open-fprintd.service    2>/dev/null || echo "inactive")
}

services_ok() {
    [ "$PV_ACTIVE" = "active" ] && [ "$OF_ACTIVE" = "active" ]
}

print_service_status() {
    local pv_state of_state
    [ "$OF_ACTIVE" = "active" ] && of_state="ok" || of_state="fail"
    [ "$PV_ACTIVE" = "active" ] && pv_state="ok" || pv_state="fail"
    print_status_row "open-fprintd"      "$OF_ACTIVE"   "$of_state"
    print_status_row "python3-validity"  "$PV_ACTIVE"   "$pv_state"
}

# ══════════════════════════════════════════════════════════════════
#  Auto-check: catch a TLS patch that got reverted by an upgrade
# ══════════════════════════════════════════════════════════════════
#  python-validity gets reinstalled (e.g. an apt/pip auto-upgrade,
#  or a manual `pip install --upgrade python-validity`), tls.py is
#  written back to its stock, unpatched state and the sensor breaks
#  again with "unexpected TLS version".
#
#  Rather than trust version numbers alone (a reinstall of the SAME
#  version can still drop the patch), the live, authoritative check
#  is "is tls.py patched right now?" (check_tls_patch, from
#  detect.sh — it just greps the actual installed file). Version
#  tracking is layered on top purely so we can tell you *why* —
#  i.e. "this happened because python-validity went from 0.x to 0.y".
# ══════════════════════════════════════════════════════════════════
check_and_fix_tls_patch() {
    get_pv_version      # sets PV_VERSION    (detect.sh)
    check_tls_patch     # sets TLS_PATCHED   (detect.sh) — live, authoritative

    mkdir -p "$VERSION_CACHE_DIR" 2>/dev/null
    local last_seen=""
    [ -r "$VERSION_CACHE_FILE" ] && last_seen="$(cat "$VERSION_CACHE_FILE" 2>/dev/null)"

    if [ "$TLS_PATCHED" = "true" ]; then
        # All good. Just keep the version cache current for next time.
        [ "$PV_VERSION" != "$last_seen" ] && echo "$PV_VERSION" > "$VERSION_CACHE_FILE" 2>/dev/null
        return 0
    fi

    # ── Patch is missing right now — fix it before showing the menu ──
    clear
    print_section "TLS Patch Auto-Repair"
    echo ""
    print_warn "python-validity's TLS patch is missing."

    if [ -n "$last_seen" ] && [ "$last_seen" != "$PV_VERSION" ]; then
        print_info "python-validity version changed: ${last_seen} → ${PV_VERSION}"
        print_info "A system upgrade likely reinstalled the package and reverted the patch."
    else
        print_info "Installed version: ${PV_VERSION}"
    fi

    echo ""
    print_arrow "Re-applying the patch now (you may be asked for your sudo password)..."
    echo ""

    if sudo python3 "$LIB_DIR/tls_patch.py"; then
        echo "$PV_VERSION" > "$VERSION_CACHE_FILE" 2>/dev/null
        print_ok "TLS patch re-applied"
        print_arrow "Restarting python3-validity service..."
        sudo systemctl restart python3-validity.service 2>/dev/null
        sleep 3
        get_service_status
        if [ "$PV_ACTIVE" = "active" ]; then
            print_ok "python3-validity is active again — sensor should work"
        else
            print_warn "Service didn't come back up cleanly."
            print_info "Check: sudo journalctl -u python3-validity -n 20 --no-pager"
        fi
    else
        print_fail "Automatic patch failed."
        print_info "Try manually: sudo python3 $LIB_DIR/tls_patch.py"
    fi

    echo ""
    read -rp "  Press Enter to continue to fp-manager..." _
}

# ══════════════════════════════════════════════════════════════════
#  Main screen render
# ══════════════════════════════════════════════════════════════════
render_main() {
    clear
    print_manager_banner
    get_service_status
    get_enrolled
    get_pv_version

    print_section "Service Status"
    print_service_status
    print_status_row "python-validity ver" "$PV_VERSION" "info"
    echo ""

    if ! services_ok; then
        print_warn "Services are not running — fingerprint enrollment won't work."
        print_info "To fix:  sudo systemctl start open-fprintd python3-validity"
        echo ""
    fi

    print_section "Enrolled Fingerprints for: $USER"
    if [ ${#ENROLLED[@]} -eq 0 ]; then
        echo -e "     ${DGRAY}None enrolled yet${NC}"
    else
        for finger in "${ENROLLED[@]}"; do
            label="${FINGER_LABEL[$finger]:-$finger}"
            echo -e "     ${ICON_FINGER}  ${GREEN}${label}${NC}  ${DGRAY}(${finger})${NC}"
        done
    fi

    local available=0
    for f in "${ALL_FINGERS[@]}"; do
        is_enrolled "$f" || (( available++ )) || true
    done
    echo -e "\n     ${GRAY}${#ENROLLED[@]}/10 enrolled  ·  ${available} slots available${NC}"

    echo ""
    print_divider
    echo -e "  ${BOLD}${WHITE}  ACTIONS${NC}"
    print_divider
    echo -e "    ${CYAN}[1]${NC}  Add a fingerprint"
    echo -e "    ${CYAN}[2]${NC}  Enroll ALL 10 fingerprints"
    echo -e "    ${CYAN}[3]${NC}  Delete a fingerprint"
    echo -e "    ${CYAN}[4]${NC}  Delete ALL fingerprints"
    echo -e "    ${CYAN}[5]${NC}  Verify a fingerprint (test scan)"
    echo -e "    ${CYAN}[6]${NC}  Restart fingerprint services (needs sudo)"
    echo -e "    ${CYAN}[7]${NC}  Refresh / back to main menu"
    echo -e "    ${CYAN}[0]${NC}  Exit"
    print_divider
    ask_choice 7
}

# ══════════════════════════════════════════════════════════════════
#  Action: Enroll a single finger
# ══════════════════════════════════════════════════════════════════
action_add_one() {
    clear
    print_section "Add a Fingerprint"
    echo ""

    if ! services_ok; then
        print_fail "Services are not running. Cannot enroll."
        print_info "Run: sudo systemctl start open-fprintd python3-validity"
        echo ""; read -rp "  Press Enter to return..." _; return
    fi

    echo -e "  ${BOLD}${WHITE}Select a finger to enroll:${NC}\n"

    local i=1
    local available_fingers=()
    for finger in "${ALL_FINGERS[@]}"; do
        local label="${FINGER_LABEL[$finger]:-$finger}"
        if is_enrolled "$finger"; then
            printf "    ${DGRAY}[%-2s]  %-30s (already enrolled)${NC}\n" "--" "$label"
        else
            printf "    ${CYAN}[%-2s]${NC}  ${WHITE}%-30s${NC}\n" "$i" "$label"
            available_fingers+=("$finger")
            (( i++ ))
        fi
    done

    local max=$(( i - 1 ))
    if [ "$max" -eq 0 ]; then
        echo ""
        print_warn "All 10 fingers are already enrolled!"
        echo ""; read -rp "  Press Enter to return..." _; return
    fi

    echo -e "    ${CYAN}[0]${NC}  Back"
    ask_choice "$max"
    [[ "$CHOICE" =~ ^[0-9]+$ ]] || { return; }
    [ "$CHOICE" -eq 0 ] && return
    [ "$CHOICE" -gt "$max" ] && { print_warn "Invalid choice."; sleep 1; action_add_one; return; }

    local selected="${available_fingers[$((CHOICE - 1))]}"
    local label="${FINGER_LABEL[$selected]}"

    echo ""
    echo -e "  ${BOLD}${WHITE}Enrolling: ${LPURPLE}${label}${NC}"
    echo ""
    echo -e "  ${YELLOW}Instructions:${NC}"
    echo -e "   1. Swipe your finger slowly and consistently"
    echo -e "   2. Lift and re-place between each swipe"
    echo -e "   3. Aim for 5–8 good scans"
    echo ""

    fprintd-enroll -f "$selected" 2>&1
    local status=$?

    echo ""
    if [ $status -eq 0 ]; then
        print_done_box "Enrolled: $label"
    else
        print_fail "Enrollment failed or was cancelled."
        print_info "If the sensor timed out, try again — normal on first attempt."
    fi
    read -rp "  Press Enter to continue..." _
}

# ══════════════════════════════════════════════════════════════════
#  Action: Enroll all 10 fingers
# ══════════════════════════════════════════════════════════════════
action_add_all() {
    clear
    print_section "Enroll ALL 10 Fingerprints"

    if ! services_ok; then
        print_fail "Services not running. Cannot enroll."
        read -rp "  Press Enter to return..." _; return
    fi

    echo ""
    echo -e "  ${YELLOW}This will enroll all 10 fingers one by one.${NC}"
    echo -e "  ${GRAY}Already-enrolled fingers will be skipped.${NC}"
    echo ""
    ask_yn "Continue with enrolling all 10 fingers?" "y" || return

    local enrolled_count=0
    local skipped_count=0
    local failed_count=0

    for finger in "${ALL_FINGERS[@]}"; do
        local label="${FINGER_LABEL[$finger]}"
        get_enrolled  # refresh

        if is_enrolled "$finger"; then
            echo -e "\n  ${ICON_SKIP}  ${DGRAY}Skipping ${label} (already enrolled)${NC}"
            (( skipped_count++ )) || true
            continue
        fi

        echo ""
        print_divider
        echo -e "  ${BOLD}${WHITE}Now enrolling: ${LPURPLE}${label}${NC}"
        print_divider
        echo -e "  ${YELLOW}Swipe your ${label} slowly 5–8 times.${NC}"
        echo -e "  ${GRAY}Lift your finger between each swipe.${NC}"
        echo ""

        fprintd-enroll -f "$finger" 2>&1
        local status=$?

        if [ $status -eq 0 ]; then
            print_ok "$label enrolled"
            (( enrolled_count++ )) || true
        else
            print_warn "$label — enrollment failed or skipped"
            (( failed_count++ )) || true
            if ! ask_yn "Continue to next finger?" "y"; then
                break
            fi
        fi
        sleep 1
    done

    echo ""
    print_section "Enrollment Summary"
    print_status_row "Newly enrolled"  "$enrolled_count fingers"   "ok"
    [ "$skipped_count" -gt 0 ] && \
        print_status_row "Skipped"     "$skipped_count (already done)" "skip"
    [ "$failed_count" -gt 0 ] && \
        print_status_row "Failed"      "$failed_count fingers"    "warn"
    echo ""
    get_enrolled
    print_status_row "Total enrolled" "${#ENROLLED[@]}/10"        "ok"
    echo ""
    read -rp "  Press Enter to continue..." _
}

# ══════════════════════════════════════════════════════════════════
#  Action: Delete a specific finger
# ══════════════════════════════════════════════════════════════════
action_delete_one() {
    clear
    print_section "Delete a Fingerprint"
    get_enrolled

    if [ ${#ENROLLED[@]} -eq 0 ]; then
        print_warn "No fingerprints enrolled — nothing to delete."
        read -rp "  Press Enter to return..." _; return
    fi

    echo ""
    echo -e "  ${BOLD}${WHITE}Currently enrolled fingers:${NC}\n"

    local i=1
    for finger in "${ENROLLED[@]}"; do
        local label="${FINGER_LABEL[$finger]:-$finger}"
        printf "    ${CYAN}[%-2s]${NC}  ${WHITE}%-35s${NC}${DGRAY}(%s)${NC}\n" "$i" "$label" "$finger"
        (( i++ ))
    done
    echo -e "    ${CYAN}[0]${NC}  Back"

    local max=$(( i - 1 ))
    ask_choice "$max"
    [[ "$CHOICE" =~ ^[0-9]+$ ]] || return
    [ "$CHOICE" -eq 0 ] && return
    [ "$CHOICE" -gt "$max" ] && { print_warn "Invalid choice."; sleep 1; action_delete_one; return; }

    local selected="${ENROLLED[$((CHOICE - 1))]}"
    local label="${FINGER_LABEL[$selected]:-$selected}"

    echo ""
    ask_yn "Delete '${label}'?" "n" || return

    # Try individual deletion first (fprintd ≥ 1.94)
    if fprintd-delete --finger "$selected" "$USER" 2>/dev/null; then
        print_done_box "Deleted: $label"
    else
        # Fallback: delete all, re-enroll the rest
        print_warn "fprintd does not support individual deletion on this version."
        print_info "This will delete ALL fingerprints, then re-enroll the remaining ones."
        ask_yn "Continue? (remaining fingers will be re-enrolled)" "n" || return

        local to_keep=()
        for f in "${ENROLLED[@]}"; do
            [ "$f" != "$selected" ] && to_keep+=("$f")
        done

        fprintd-delete "$USER" 2>/dev/null || true
        print_ok "All fingerprints cleared"

        if [ ${#to_keep[@]} -gt 0 ]; then
            echo ""
            echo -e "  ${YELLOW}Re-enrolling ${#to_keep[@]} remaining finger(s)...${NC}"
            for finger in "${to_keep[@]}"; do
                local rlabel="${FINGER_LABEL[$finger]:-$finger}"
                echo ""
                echo -e "  ${BOLD}Enrolling: ${LPURPLE}${rlabel}${NC}"
                fprintd-enroll -f "$finger" 2>&1
            done
        fi

        print_done_box "Done. '$label' removed."
    fi
    read -rp "  Press Enter to continue..." _
}

# ══════════════════════════════════════════════════════════════════
#  Action: Delete ALL fingerprints
# ══════════════════════════════════════════════════════════════════
action_delete_all() {
    clear
    print_section "Delete ALL Fingerprints"
    get_enrolled

    if [ ${#ENROLLED[@]} -eq 0 ]; then
        print_warn "No fingerprints enrolled — nothing to delete."
        read -rp "  Press Enter to return..." _; return
    fi

    echo ""
    echo -e "  ${LRED}${BOLD}WARNING: This will delete all ${#ENROLLED[@]} enrolled fingerprint(s).${NC}"
    echo -e "  ${GRAY}You will need to re-enroll before fingerprint auth works again.${NC}"
    echo ""
    ask_yn "Are you sure you want to delete ALL fingerprints?" "n" || return

    fprintd-delete "$USER" 2>/dev/null && \
        print_done_box "All fingerprints deleted." || \
        print_fail "Deletion failed. Are services running?"

    read -rp "  Press Enter to continue..." _
}

# ══════════════════════════════════════════════════════════════════
#  Action: Verify a fingerprint
# ══════════════════════════════════════════════════════════════════
action_verify() {
    clear
    print_section "Verify Fingerprint"
    get_enrolled

    if ! services_ok; then
        print_fail "Services not running."
        read -rp "  Press Enter to return..." _; return
    fi

    if [ ${#ENROLLED[@]} -eq 0 ]; then
        print_warn "No fingerprints enrolled. Enroll first."
        read -rp "  Press Enter to return..." _; return
    fi

    echo ""
    echo -e "  ${WHITE}Place your finger on the sensor when prompted...${NC}"
    echo ""
    fprintd-verify "$USER" 2>&1
    echo ""
    read -rp "  Press Enter to continue..." _
}

# ══════════════════════════════════════════════════════════════════
#  Action: Restart services
# ══════════════════════════════════════════════════════════════════
action_restart_services() {
    clear
    print_section "Restart Fingerprint Services"
    echo ""
    print_info "This requires sudo (will prompt for password or fingerprint)."
    echo ""

    sudo systemctl restart open-fprintd.service 2>&1 && \
        print_ok "open-fprintd restarted" || \
        print_fail "Failed to restart open-fprintd"

    sleep 3
    sudo systemctl restart python3-validity.service 2>&1 && \
        print_ok "python3-validity restarted" || \
        print_fail "Failed to restart python3-validity"

    sleep 4
    get_service_status
    print_service_status

    read -rp "  Press Enter to continue..." _
}

# ══════════════════════════════════════════════════════════════════
#  Main loop
# ══════════════════════════════════════════════════════════════════
main() {
    check_and_fix_tls_patch
    while true; do
        render_main

        case "$CHOICE" in
            1) action_add_one         ;;
            2) action_add_all         ;;
            3) action_delete_one      ;;
            4) action_delete_all      ;;
            5) action_verify          ;;
            6) action_restart_services ;;
            7) continue               ;;  # refresh
            0|q|Q|exit|quit)
                echo ""
                echo -e "  ${GRAY}Goodbye!${NC}"
                echo ""
                exit 0
                ;;
            *)
                print_warn "Invalid choice. Enter a number from 0 to 7."
                sleep 1
                ;;
        esac
    done
}

main
