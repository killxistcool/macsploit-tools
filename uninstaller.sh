#!/usr/bin/env bash
set -Eeuo pipefail

{

VERSION_API="https://clientsettingscdn.roblox.com/v2/client-version/MacPlayer"
CDN="https://setup.rbxcdn.com/mac"
WORK=""

# Colors
RESET=$'\033[0m'
BOLD=$'\033[1m'
RED=$'\033[31m'
GREEN=$'\033[32m'
BLUE=$'\033[34m'
CYAN=$'\033[36m'

cleanup() {
  [[ -z "$WORK" ]] || rm -rf "$WORK"
}
trap cleanup EXIT
trap 'printf "%s✘ Something went wrong on line %s%s\n" "$RED" "$LINENO" "$RESET" >&2' ERR

step() { printf '\n%s==> %s%s\n' "$BOLD$CYAN" "$1" "$RESET"; }
ok()   { printf '%s✔%s %s%s%s\n' "$GREEN" "$RESET" "$BOLD" "$1" "$RESET"; }
info() { printf '%s➜%s %s%s%s\n' "$CYAN" "$RESET" "$BOLD" "$1" "$RESET"; }
bad()  { printf '%s✘ %s%s\n' "$RED" "$1" "$RESET" >&2; exit 1; }

need() {
  command -v "$1" >/dev/null 2>&1 || bad "Missing command: $1"
}

remove_path() {
  local match
  while IFS= read -r match; do
    [[ -e "$match" || -L "$match" ]] || continue
    rm -rf -- "$match"
    ok "Removed ${match##*/}"
  done < <(compgen -G "$1" || true)
}

remove_app() {
  [[ -e "$1" ]] || return 0
  sudo rm -rf -- "$1"
  ok "Removed ${1##*/}"
}

ROBLOX_APP="/Applications/Roblox.app"
MACSPLOIT_APP="/Applications/MacSploit.app"

has_roblox() { [[ -d "$ROBLOX_APP" ]]; }

has_macsploit() {
  [[ -d "$MACSPLOIT_APP" || -d "$HOME/Library/Application Support/MacSploit" ]]
}

is_injected() {
  has_roblox || return 1
  [[ -n "$(find "$ROBLOX_APP" -iname '*macsploit*' 2>/dev/null)" ]] ||
    grep -qi macsploit "$ROBLOX_APP/Contents/MacOS/RobloxPlayer" 2>/dev/null
}

status_line() {
  if "$2"; then
    printf '%s%s:%s %s✔%s\n' "$BOLD" "$1" "$RESET" "$GREEN" "$RESET"
  else
    printf '%s%s:%s %s✘%s\n' "$BOLD" "$1" "$RESET" "$RED" "$RESET"
  fi
}

check_status() {
  step "Status"
  status_line "MacSploit Installed" has_macsploit
  status_line "Roblox Installed" has_roblox
  status_line "MacSploit Injected" is_injected
}

confirm() {
  local answer=""
  printf '\n%s%s%s\n' "$BOLD" "$1" "$RESET"
  read -r -p "Are you sure? (y/n) " answer </dev/tty || true
  [[ "$answer" =~ ^[Yy]$ ]]
}

get_admin() {
  sudo -v || bad "Could not get admin access."
}

delete_macsploit() {
  step "Deleting MacSploit"
  pkill -x MacSploit || true
  remove_app "$MACSPLOIT_APP"
  remove_path "$HOME/Library/Application Support/MacSploit"
  remove_path "$HOME/Library/Saved Application State/com.macsploit.*"
  remove_path "$HOME/Library/Preferences/com.macsploit.*"
  ok "MacSploit files deleted"
}

delete_roblox() {
  step "Deleting Roblox"
  pkill -x RobloxPlayer || true
  ok "Killing Roblox Processes"
  remove_app "$ROBLOX_APP"
  remove_path "$HOME/Library/Application Support/Roblox"
  remove_path "$HOME/Library/Preferences/com.roblox.*"
  remove_path "$HOME/Library/Preferences/com.Roblox.*"
  remove_path "$HOME/Library/Saved Application State/com.roblox.*"
  remove_path "$HOME/Library/Logs/Roblox"
  ok "Roblox files deleted"
}

reinstall_roblox() {
  local VERSION cdn="$CDN" choice=""
  step "Fetching client version"
  VERSION="$(curl --fail --silent --show-error --location "$VERSION_API" |
    sed -n 's/.*"clientVersionUpload":"\([^"]*\)".*/\1/p')" || bad "Could not reach Roblox."
  [[ "$VERSION" =~ ^version-[0-9a-f]+$ ]] || bad "Could not read the Roblox version."
  info "Version: $VERSION"

  if [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" == "1" ]]; then
    cdn="$cdn/arm64"
  fi

  step "Downloading Roblox"
  WORK="$(mktemp -d)"
  curl --fail --location --progress-bar -o "$WORK/roblox.zip" "$cdn/$VERSION-RobloxPlayer.zip" ||
    bad "Could not download Roblox."
  ditto -x -k "$WORK/roblox.zip" "$WORK" || bad "Could not unpack Roblox."
  [[ -d "$WORK/RobloxPlayer.app" ]] || bad "Could not find RobloxPlayer.app in the download."
  ok "Downloading Roblox"

  delete_macsploit
  delete_roblox

  step "Installing Roblox"
  sudo ditto "$WORK/RobloxPlayer.app" "/Applications/Roblox.app" || bad "Install failed."
  sudo chown -R "$(id -un)" "/Applications/Roblox.app"
  ok "Installed Roblox.app"
  rm -rf "$WORK"
  WORK=""

  read -r -p "Open Roblox now? (y/N) " choice </dev/tty || true
  if [[ "$choice" =~ ^[Yy]$ ]]; then
    open "$ROBLOX_APP" || bad "Installed Roblox, but could not open it."
    ok "Launching Roblox"
  fi
}

printf '\n%s=[ MacSploit Uninstaller ]=%s\n' "$BOLD$BLUE" "$RESET"
printf '%sDeveloped by Flawless%s\n' "$BOLD$CYAN" "$RESET"

need curl
need ditto
need open
need pkill
need mktemp

check_status

while true; do
  step "Menu"
  echo "  1) Remove everything and reinstall Roblox"
  echo "  2) Delete Roblox"
  echo "  3) Delete (only) MacSploit"
  echo "  4) Check status"
  echo "  0) Exit"
  option=""
  read -r -p "Choose an option: " option </dev/tty || break

  case "$option" in
    1)
      if confirm "This deletes MacSploit and Roblox (including settings), then installs a fresh Roblox."; then
        get_admin
        reinstall_roblox
        printf '\n%sUninstall complete.%s\n' "$BOLD$GREEN" "$RESET"
      else
        info "Cancelled"
      fi
      ;;
    2)
      if confirm "This deletes Roblox, including its settings."; then
        get_admin
        delete_roblox
      else
        info "Cancelled"
      fi
      ;;
    3)
      if confirm "This deletes MacSploit and keeps Roblox as it is."; then
        get_admin
        injected=0
        is_injected && injected=1
        delete_macsploit
        if [[ $injected == 1 ]]; then
          info "Roblox still has MacSploit injected. Use option 1 for a clean Roblox."
        fi
      else
        info "Cancelled"
      fi
      ;;
    4) check_status ;;
    0) break ;;
    *) info "Please choose 0-4"; continue ;;
  esac

  echo
  read -r -p "Press Enter to go back to the menu..." _ </dev/tty || break
done

exit 0
}
