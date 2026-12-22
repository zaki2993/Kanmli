#!/bin/bash
# Remove Kanmli for Fcitx5: the addon, the model, the word list and kanmli-ctl.
#
#   linux/scripts/uninstall.sh              remove the files (sudo is asked for), restart Fcitx5
#   linux/scripts/uninstall.sh --profile    also take Kanmli out of your Fcitx5 input methods
#   linux/scripts/uninstall.sh --purge      also delete your learned words and settings (asks first)
#   linux/scripts/uninstall.sh --no-restart do not restart Fcitx5
#
# Installed with the package? Use: sudo pacman -Rns kanmli-fcitx5-git
# PREFIX=/usr is where install.sh puts the files. DESTDIR=/some/folder removes from that folder
# only, without sudo and without touching your profile, settings or Fcitx5.
set -euo pipefail
PREFIX="${PREFIX:-/usr}"
PROFILE=0
PURGE=0
RESTART=1
for arg in "$@"; do
  case "$arg" in
    --profile) PROFILE=1 ;;
    --purge) PURGE=1 ;;
    --no-restart) RESTART=0 ;;
    *) echo "unknown option: $arg"; exit 2 ;;
  esac
done

if [ "$RESTART" = 0 ] && { [ "$PROFILE" = 1 ] || [ "$PURGE" = 1 ]; }; then
  echo "--profile and --purge need Fcitx5 to stop: run without --no-restart"
  exit 2
fi

FILES=(
  "$PREFIX/bin/kanmli-ctl"
  "$PREFIX/lib/fcitx5/libkanmli.so"
  "$PREFIX/share/fcitx5/addon/kanmli.conf"
  "$PREFIX/share/fcitx5/inputmethod/kanmli.conf"
  "$PREFIX/share/kanmli/type3arabi.dat"
  "$PREFIX/share/kanmli/default-words.tsv"
)
DATA="${KANMLI_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/kanmli}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

# Refuse to delete files that a package owns: pacman must remove them.
if [ -z "${DESTDIR:-}" ] && command -v pacman >/dev/null 2>&1 \
   && pacman -Qo "${FILES[0]}" >/dev/null 2>&1; then
  echo "pacman owns these files: $(pacman -Qo "${FILES[0]}")"
  echo "run: sudo pacman -Rns kanmli-fcitx5-git"
  exit 1
fi

echo "== remove files"
EXISTING=()
for f in "${FILES[@]}"; do
  if [ -e "${DESTDIR:-}$f" ] || [ -L "${DESTDIR:-}$f" ]; then EXISTING+=("${DESTDIR:-}$f"); fi
done
if [ "${#EXISTING[@]}" = 0 ]; then
  echo "no Kanmli files under ${DESTDIR:-}$PREFIX"
else
  printf 'remove %s\n' "${EXISTING[@]}"
  if [ -n "${DESTDIR:-}" ] || [ -w "$PREFIX" ]; then
    rm -f -- "${EXISTING[@]}"
    rmdir --ignore-fail-on-non-empty "${DESTDIR:-}$PREFIX/share/kanmli" 2>/dev/null || true
  else
    sudo rm -f -- "${EXISTING[@]}"
    sudo rmdir --ignore-fail-on-non-empty "$PREFIX/share/kanmli" 2>/dev/null || true
  fi
fi

if [ -n "${DESTDIR:-}" ]; then
  echo "== removed from $DESTDIR; your profile, data and Fcitx5 are not touched"
  exit 0
fi

# Delete every item named kanmli from the profile and number the others again, so that no gap is left.
# Fcitx5 writes this file when it stops, so it must be stopped first.
remove_from_profile() {
  local profile="$CONFIG_HOME/fcitx5/profile"
  if [ ! -f "$profile" ] || ! grep -q '^Name=kanmli$' "$profile"; then
    echo "Kanmli is not in $profile"
    return
  fi
  cp "$profile" "$profile.before-uninstall"
  awk '
    function flush(   i) {
      if (head == "") return
      if (isitem && name == "kanmli") { head = ""; n = 0; return }
      if (isitem) {
        sub(/Items\/[0-9]+\]$/, "Items/" count[grp]++ "]", head)
      }
      print head
      for (i = 1; i <= n; i++) print body[i]
      head = ""; n = 0
    }
    /^\[/ {
      flush()
      head = $0; isitem = 0; name = ""
      if ($0 ~ /^\[Groups\/[0-9]+\/Items\/[0-9]+\]$/) {
        isitem = 1
        grp = $0; sub(/^\[Groups\//, "", grp); sub(/\/.*/, "", grp)
      }
      next
    }
    head == "" { print; next }
    $0 == "DefaultIM=kanmli" { next }
    { body[++n] = $0; if ($0 ~ /^Name=/) name = substr($0, 6) }
    END { flush() }
  ' "$profile.before-uninstall" > "$profile"
  echo "Kanmli removed from $profile (the old one is $profile.before-uninstall)"
}

purge_data() {
  local conf="$CONFIG_HOME/fcitx5/conf/kanmli.conf"
  echo "this deletes your learned words and settings:"
  echo "  $DATA"
  echo "  $conf"
  if [ ! -t 0 ]; then echo "no terminal to ask: not deleted"; return; fi
  read -r -p "type yes to delete them: " answer
  if [ "$answer" = yes ]; then
    rm -rf -- "$DATA"
    rm -f -- "$conf"
    echo "deleted"
  else
    echo "kept"
  fi
}

restart_fcitx5() {
  if systemctl --user cat omarchy-fcitx5.service >/dev/null 2>&1; then
    systemctl --user restart omarchy-fcitx5.service
  else
    pkill -x fcitx5 || true
    fcitx5 -d -r >/dev/null 2>&1 || echo "could not start Fcitx5: start it yourself"
  fi
}

stop_fcitx5() {
  if systemctl --user cat omarchy-fcitx5.service >/dev/null 2>&1; then
    systemctl --user stop omarchy-fcitx5.service
  else
    pkill -x fcitx5 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x fcitx5 >/dev/null || break; sleep 0.5; done
  fi
}

if [ "$PROFILE" = 1 ] || [ "$PURGE" = 1 ]; then
  echo "== stop Fcitx5"
  stop_fcitx5
  trap restart_fcitx5 EXIT
  if [ "$PROFILE" = 1 ]; then remove_from_profile; fi
  if [ "$PURGE" = 1 ]; then purge_data; fi
elif [ "$RESTART" = 1 ]; then
  echo "== restart Fcitx5"
  restart_fcitx5
fi
echo "== Kanmli removed."
