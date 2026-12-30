#!/usr/bin/env bash

printf '\n\033[1;34m=[ MacSploit Manager ]=\033[0m\n'
printf '\033[1;36mDeveloped by Flawless\033[0m\n'

set -Eeuo pipefail

VERSION_API="https://clientsettingscdn.roblox.com/v2/client-version/MacPlayer"
CDN="https://setup.rbxcdn.com/mac"
USER_INSTALLER="https://api.macsploit.dev/user/install.sh"
ADMIN_INSTALLER="https://api.macsploit.dev/main/install.sh"
WORK=""

# Colors
RESET=$'\033[0m'
BOLD=$'\033[1m'
RED=$'\033[31m'
GREEN=$'\033[32m'
BLUE=$'\033[34m'
CYAN=$'\033[36m'

export BASH_SILENCE_DEPRECATION_WARNING=1

cleanup() {
  [[ -z "$WORK" ]] || rm -rf "$WORK"
}
trap cleanup EXIT
trap 'printf "%s✘ Something went wrong on line %s%s\n" "$RED" "$LINENO" "$RESET" >&2' ERR

step() { printf '\n%s==> %s%s\n' "$BOLD$CYAN" "$1" "$RESET"; }
ok()   { printf '%s✔%s %s%s%s\n' "$GREEN" "$RESET" "$BOLD" "$1" "$RESET"; }
info() { printf '%s➜%s %s%s%s\n' "$CYAN" "$RESET" "$BOLD" "$1" "$RESET"; }
bad()  { printf '%s✘ %s%s\n' "$RED" "$1" "$RESET" >&2; exit 1; }

cls() { printf '\033[H\033[2J\033[3J'; }

if ! ( : </dev/tty ) 2>/dev/null; then
  printf '✘ This script needs an interactive terminal.\n' >&2
  exit 1
fi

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
MACSPLOIT_DATA="$HOME/Library/Application Support/MacSploit"

has_roblox() { [[ -d "$ROBLOX_APP" ]]; }

has_macsploit() { [[ -d "$MACSPLOIT_APP" ]]; }

has_macsploit_data() { [[ -d "$MACSPLOIT_DATA" ]]; }

is_injected() {
  has_roblox || return 1
  [[ -n "$(find "$ROBLOX_APP" -iname '*macsploit*' 2>/dev/null)" ]] ||
    grep -qi macsploit "$ROBLOX_APP/Contents/MacOS/RobloxPlayer" 2>/dev/null
}

is_admin() {
  id -Gn 2>/dev/null | tr ' ' '\n' | grep -qx admin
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
  status_line "MacSploit Data Kept" has_macsploit_data
  status_line "Roblox Installed" has_roblox
  status_line "MacSploit Injected" is_injected
  status_line "Admin Account" is_admin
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

install_macsploit() {
  local url tmp
  step "Installing MacSploit"

  if is_admin; then
    url="$ADMIN_INSTALLER"
    info "Admin account detected - running the standard installer"
  else
    url="$USER_INSTALLER"
    info "Non-admin account detected - running the user installer"
  fi

  if has_macsploit; then
    confirm "MacSploit looks like it is already installed. Run the installer anyway?" || {
      info "Cancelled"
      return 0
    }
  fi

  tmp="$(mktemp -d)"
  step "Downloading installer"
  if ! curl --fail --silent --show-error --location \
      --connect-timeout 15 --retry 2 --retry-connrefused \
      -o "$tmp/install.sh" "$url"; then
    rm -rf "$tmp"
    bad "Could not download the installer. Check your connection or DNS - a VPN is a known workaround."
  fi
  [[ "$(head -c 2 "$tmp/install.sh")" == "#!" ]] || {
    rm -rf "$tmp"
    bad "Downloaded installer is not a script. Check your connection or DNS - a VPN is a known workaround."
  }
  ok "Installer downloaded"

  step "Running installer"
  if ! ( cd "$HOME" && bash --noprofile --norc "$tmp/install.sh" </dev/tty ); then
    rm -rf "$tmp"
    bad "MacSploit installation failed."
  fi
  rm -rf "$tmp"
  ok "MacSploit installer finished"
}

delete_macsploit() {
  step "Deleting MacSploit"
  pkill -x MacSploit || true
  remove_app "$MACSPLOIT_APP"
  ok "MacSploit.app deleted"
  if has_macsploit_data; then
    info "Kept MacSploit data, scripts and preferences"
  fi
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

roblox_download() {
  local VERSION cdn="$CDN"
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
  ok "Downloaded Roblox"
}

roblox_install() {
  local choice=""
  step "Installing Roblox"
  remove_app "$ROBLOX_APP"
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

install_roblox() {
  step "Installing Roblox"
  if has_roblox; then
    confirm "Roblox is already installed. Replace it with a fresh copy? Any MacSploit injection is lost." || {
      info "Cancelled"
      return 0
    }
  fi
  get_admin
  roblox_download
  roblox_install
}

reinstall_roblox() {
  roblox_download
  delete_macsploit
  delete_roblox
  roblox_install
}

need curl
need ditto
need open
need pkill
need mktemp
need id

while true; do
  cls
  printf '\n%s=[ MacSploit Manager ]=%s\n' "$BOLD$BLUE" "$RESET"
  printf '%sDeveloped by Flawless%s\n' "$BOLD$CYAN" "$RESET"

  check_status

  step "Menu"
  echo "  1) Install MacSploit"
  echo "  2) Install Roblox"
  echo "  3) Delete Roblox & Reinstall Roblox"
  echo "  4) Delete Roblox"
  echo "  5) Delete (only) MacSploit"
  echo "  0) Exit"
  option=""
  read -r -p "Choose an option: " option </dev/tty || break

  cls

  case "$option" in
    1)
      install_macsploit
      ;;
    2)
      install_roblox
      ;;
    3)
      if confirm "This deletes the MacSploit app and Roblox (including settings), then installs a fresh Roblox. MacSploit data is kept."; then
        get_admin
        reinstall_roblox
        printf '\n%sUninstall complete.%s\n' "$BOLD$GREEN" "$RESET"
      else
        info "Cancelled"
      fi
      ;;
    4)
      if confirm "This deletes Roblox, including its settings."; then
        get_admin
        delete_roblox
      else
        info "Cancelled"
      fi
      ;;
    5)
      if confirm "This deletes the MacSploit app only. Your data, scripts and preferences are kept."; then
        get_admin
        injected=0
        is_injected && injected=1
        delete_macsploit
        if [[ $injected == 1 ]]; then
          info "Roblox still has MacSploit injected. Use option 3 for a clean Roblox."
        fi
      else
        info "Cancelled"
      fi
      ;;
    0) cls; break ;;
    *) info "Please choose 0-5"; continue ;;
  esac

  echo
  read -r -p "Press Enter to go back to the menu..." _ </dev/tty || break
done

printf '\n%sDone. Run this again any time with:%s\n' "$BOLD" "$RESET"
printf 'curl -fsSL https://raw.githubusercontent.com/killxistcool/macsploit-tools/main/macsploit-manager.sh | bash'
exit 0
