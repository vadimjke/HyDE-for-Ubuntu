#!/usr/bin/env bash
# HyDE update checker — Ubuntu/apt variant.
# Emits waybar JSON on stdout; "up" arg spawns a kitty window to apply updates.
scrDir=$(dirname "$(realpath "$0")")
source "$scrDir/globalcontrol.sh"
export -f pkg_installed
fpk_exup="pkg_installed flatpak && flatpak update"
temp_file="$XDG_RUNTIME_DIR/hyde/update_info"
mkdir -p "$(dirname "$temp_file")"
[ -f "$temp_file" ] && source "$temp_file"

if [ "$1" == "up" ]; then
    if [ -f "$temp_file" ]; then
        trap 'pkill -RTMIN+20 waybar' EXIT
        while IFS="=" read -r key value; do
            case "$key" in
                OFFICIAL_UPDATES) official=$value ;;
                FLATPAK_UPDATES) flatpak=$value ;;
            esac
        done < "$temp_file"
        command="
        hyde-shell fastfetch
        printf '[Official] %-10s\n[Flatpak]  %-10s\n' '$official' '$flatpak'
        sudo apt update && sudo apt -y upgrade
        $fpk_exup
        read -n 1 -p 'Press any key to continue...'
        "
        kitty --title systemupdate sh -c "$command"
    else
        echo "No upgrade info found. Please run the script without parameters first."
    fi
    exit 0
fi

# Count upgradable packages. Requires an up-to-date apt cache; we don't
# force `apt update` here (needs sudo) — rely on unattended-upgrades or
# a manual refresh. The -oquiet flags silence apt's "don't parse" warning.
ofc=0
if command -v apt >/dev/null 2>&1; then
    ofc=$(apt list --upgradable 2>/dev/null | grep -c '/')
fi

if pkg_installed flatpak; then
    fpk=$(flatpak remote-ls --updates 2>/dev/null | wc -l)
    fpk_disp="\n󰏓 Flatpak $fpk"
else
    fpk=0
    fpk_disp=""
fi
upd=$((ofc + fpk))
cat > "$temp_file" <<EOF
OFFICIAL_UPDATES=$ofc
FLATPAK_UPDATES=$fpk
EOF
if [ $upd -eq 0 ]; then
    upd=""
    echo "{\"text\":\"$upd\", \"tooltip\":\" Packages are up to date\"}"
else
    echo "{\"text\":\"󰮯 $upd\", \"tooltip\":\"󱓽 Official $ofc$fpk_disp\"}"
fi
