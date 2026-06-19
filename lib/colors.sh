#!/usr/bin/env bash
# ══════════════════════════════════════════
#  HP Fingerprint — Color & Display Library
# ══════════════════════════════════════════

# ── Base colors ────────────────────────────
RED='\033[0;31m';    LRED='\033[1;31m'
GREEN='\033[0;32m';  LGREEN='\033[1;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m';   LBLUE='\033[1;34m'
CYAN='\033[0;36m';   LCYAN='\033[1;36m'
PURPLE='\033[0;35m'; LPURPLE='\033[1;35m'
WHITE='\033[1;37m'
GRAY='\033[0;37m';   DGRAY='\033[1;30m'
NC='\033[0m'         # reset

# ── Styles ─────────────────────────────────
BOLD='\033[1m'; DIM='\033[2m'; ULINE='\033[4m'

# ── Backgrounds ────────────────────────────
BG_RED='\033[41m'; BG_GREEN='\033[42m'
BG_YELLOW='\033[43m'; BG_BLUE='\033[44m'

# ── Icons ──────────────────────────────────
ICON_OK="${LGREEN}✓${NC}"
ICON_FAIL="${LRED}✗${NC}"
ICON_WARN="${YELLOW}⚠${NC}"
ICON_INFO="${LCYAN}ℹ${NC}"
ICON_ARROW="${CYAN}→${NC}"
ICON_DOT="${LBLUE}•${NC}"
ICON_FINGER="${LPURPLE}◈${NC}"
ICON_SKIP="${DGRAY}↷${NC}"

# ══════════════════════════════════════════
#  Print functions
# ══════════════════════════════════════════

print_banner() {
    echo -e "${BOLD}${BLUE}"
    echo "  ╔══════════════════════════════════════════════════════╗"
    echo "  ║   HP FINGERPRINT SETUP FOR LINUX                   ║"
    echo "  ║   HP EliteBook G5 / G6  ·  Sensor 06cb:00b7       ║"
    echo "  ║   Supports: Parrot OS · Linux Mint · Ubuntu        ║"
    echo "  ╚══════════════════════════════════════════════════════╝"
    echo -e "${NC}"
}

print_manager_banner() {
    echo -e "${BOLD}${PURPLE}"
    echo "  ╔══════════════════════════════════════════════════════╗"
    echo "  ║   FINGERPRINT MANAGER                              ║"
    echo "  ║   HP G5 / G6  ·  Enroll · Verify · Delete         ║"
    echo "  ╚══════════════════════════════════════════════════════╝"
    echo -e "${NC}"
}

print_section() {
    echo -e "\n${BOLD}${BLUE}  ┌─ $1 $( printf '%.0s─' $(seq 1 $((48 - ${#1}))) )${NC}"
}

print_step() {
    local num="$1" msg="$2"
    echo -e "\n${BOLD}${CYAN}  [STEP ${num}]${NC}  ${WHITE}${msg}${NC}"
}

print_ok()    { echo -e "     ${ICON_OK}  ${GREEN}$1${NC}"; }
print_fail()  { echo -e "     ${ICON_FAIL}  ${LRED}$1${NC}"; }
print_warn()  { echo -e "     ${ICON_WARN}  ${YELLOW}$1${NC}"; }
print_info()  { echo -e "     ${ICON_INFO}  ${GRAY}$1${NC}"; }
print_arrow() { echo -e "     ${ICON_ARROW} ${CYAN}$1${NC}"; }
print_dot()   { echo -e "     ${ICON_DOT}  $1"; }

print_status_row() {
    # print_status_row "Label" "Value" "ok|warn|fail|info|skip"
    local label="$1" value="$2" state="${3:-info}"
    local icon color
    case "$state" in
        ok)   icon="${ICON_OK}";   color="${GREEN}"  ;;
        warn) icon="${ICON_WARN}"; color="${YELLOW}" ;;
        fail) icon="${ICON_FAIL}"; color="${LRED}"   ;;
        skip) icon="${ICON_SKIP}"; color="${DGRAY}"  ;;
        *)    icon="${ICON_INFO}"; color="${GRAY}"   ;;
    esac
    printf "     ${icon}  ${BOLD}%-26s${NC}${color}%s${NC}\n" "$label" "$value"
}

print_done_box() {
    local msg="$1"
    local pad=52
    echo ""
    echo -e "  ${BOLD}${BG_GREEN}${WHITE}$(printf ' %.0s' $(seq 1 $pad))${NC}"
    printf "  ${BOLD}${BG_GREEN}${WHITE}   ✓  %-${pad}s${NC}\n" "$msg"
    echo -e "  ${BOLD}${BG_GREEN}${WHITE}$(printf ' %.0s' $(seq 1 $pad))${NC}"
    echo ""
}

print_fail_box() {
    local msg="$1"
    local pad=52
    echo ""
    echo -e "  ${BOLD}${BG_RED}${WHITE}$(printf ' %.0s' $(seq 1 $pad))${NC}"
    printf "  ${BOLD}${BG_RED}${WHITE}   ✗  %-${pad}s${NC}\n" "$msg"
    echo -e "  ${BOLD}${BG_RED}${WHITE}$(printf ' %.0s' $(seq 1 $pad))${NC}"
    echo ""
}

ask_yn() {
    # ask_yn "Question" [default=y]
    local prompt="$1" default="${2:-y}"
    local hint
    [ "$default" = "y" ] && hint="${BOLD}[Y/n]${NC}" || hint="${BOLD}[y/N]${NC}"
    echo -ne "\n  ${LCYAN}?${NC}  ${WHITE}${prompt}${NC}  ${hint}  "
    read -r REPLY
    REPLY="${REPLY:-$default}"
    [[ "$REPLY" =~ ^[Yy] ]]
}

ask_choice() {
    # ask_choice [1-N]: sets global CHOICE
    local max="$1"
    echo -ne "\n  ${LCYAN}»${NC}  ${WHITE}Choose [1-${max}]:${NC}  "
    read -r CHOICE
}

print_divider() {
    echo -e "  ${DGRAY}$(printf '─%.0s' $(seq 1 54))${NC}"
}
