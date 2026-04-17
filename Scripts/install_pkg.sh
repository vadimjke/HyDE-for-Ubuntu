#!/usr/bin/env bash
# shellcheck disable=SC2154
# shellcheck disable=SC1091
#|---/ /+----------------------------------------+---/ /|#
#|--/ /-| Script to install pkgs from input list |--/ /-|#
#|-/ /--| Prasanth Rangan                        |-/ /--|#
#|/ /---+----------------------------------------+/ /---|#
#
# Ubuntu port: apt + source builds (install_src.sh) replace pacman + AUR.

scrDir=$(dirname "$(realpath "$0")")
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

flg_DryRun=${flg_DryRun:-0}
export log_section="package"

listPkg="${1:-"${scrDir}/pkg_core.lst"}"
aptPkg=()
srcPkg=()

#-----------------------------------------------------#
# Hyprland verify-only: Hyprland itself is user-built #
# or installed from PPA. We do NOT reinstall it, but  #
# we DO install the apt hyprland package's declared   #
# runtime dependencies so linking stays consistent.   #
#-----------------------------------------------------#
HYPRLAND_CORE_BINS=(hyprland hyprctl)
HYPRLAND_STACK_BINS=(hyprlock hypridle hyprpaper hyprpicker hyprsunset waybar)

missing_core=()
for bin in "${HYPRLAND_CORE_BINS[@]}"; do
    command -v "${bin}" >/dev/null 2>&1 || missing_core+=("${bin}")
done
if [ ${#missing_core[@]} -gt 0 ]; then
    print_log -r "[hyprland] " -crit "missing" "required binaries: ${missing_core[*]}"
    print_log -r "[hyprland] " "Install Hyprland before running this script (e.g. via the hyprland PPA or from source)."
    exit 1
fi
hypr_ver=$(hyprland --version 2>/dev/null | awk 'NR==1 {print; exit}')
print_log -g "[hyprland] " "detected :: ${hypr_ver:-installed}"

missing_stack=()
for bin in "${HYPRLAND_STACK_BINS[@]}"; do
    command -v "${bin}" >/dev/null 2>&1 || missing_stack+=("${bin}")
done
if [ ${#missing_stack[@]} -gt 0 ]; then
    print_log -y "[hyprland] " "stack tooling missing: ${missing_stack[*]} — apt will install them below."
fi

# Install Hyprland's runtime deps declared by the apt package, without
# touching hyprland itself. This preserves any custom build the user runs.
if pkg_available hyprland; then
    mapfile -t hypr_deps < <(apt-cache depends --no-recommends --no-suggests --no-enhances --no-breaks --no-conflicts --no-replaces hyprland 2>/dev/null \
        | awk '/Depends:/ && $2 !~ /^</ {print $2}' \
        | sort -u)
    if [ ${#hypr_deps[@]} -gt 0 ]; then
        print_log -b "[hyprland] " "pulling apt hyprland runtime deps: ${#hypr_deps[@]} packages"
        if [ "${flg_DryRun}" -eq 1 ]; then
            for d in "${hypr_deps[@]}"; do print_log -b "[dep] " "${d}"; done
        else
            sudo apt-get install -y --no-install-recommends "${hypr_deps[@]}" || \
                print_log -y "[hyprland] " "some hyprland deps failed to install (continuing)"
        fi
    fi
fi

ofs=$IFS
IFS='|'

#-----------------------------#
# remove blacklisted packages #
#-----------------------------#
if [ -f "${scrDir}/pkg_black.lst" ]; then
    grep -v -f <(grep -v '^#' "${scrDir}/pkg_black.lst" | sed 's/#.*//;s/ //g;/^$/d') <(sed 's/#.*//' "${scrDir}/install_pkg.lst") >"${scrDir}/install_pkg_filtered.lst"
    mv "${scrDir}/install_pkg_filtered.lst" "${scrDir}/install_pkg.lst"
fi

#------------------------------------------------------#
# triage each package into apt / src / skip / error    #
#------------------------------------------------------#
while read -r pkg deps; do
    pkg="${pkg// /}"
    if [ -z "${pkg}" ]; then
        continue
    fi

    if [ -n "${deps}" ]; then
        deps="${deps%"${deps##*[![:space:]]}"}"
        pass=
        while read -r cdep; do
            pass=$(cut -d '#' -f 1 "${listPkg}" | awk -F '|' -v chk="${cdep}" '{if($1 == chk) {print 1;exit}}')
            if [ -z "${pass}" ]; then
                if pkg_installed "${cdep}"; then
                    pass=1
                else
                    break
                fi
            fi
        done < <(xargs -n1 <<<"${deps}")

        if [[ ${pass} -ne 1 ]]; then
            print_log -warn "missing" "dependency [ ${deps} ] for ${pkg}..."
            continue
        fi
    fi

    if pkg_installed "${pkg}"; then
        print_log -y "[skip] " "${pkg}"
    elif pkg_available "${pkg}"; then
        print_log -b "[queue] " "${pkg}" -b " :: " -g "apt"
        aptPkg+=("${pkg}")
    elif aur_available "${pkg}"; then
        print_log -b "[queue] " "${pkg}" -b " :: " -g "source-build"
        srcPkg+=("${pkg}")
    else
        print_log -r "[error] " "unknown package ${pkg}..."
    fi
done < <(cut -d '#' -f 1 "${listPkg}")

IFS=${ofs}

install_apt() {
    if [[ ${#aptPkg[@]} -eq 0 ]]; then
        return 0
    fi
    print_log -b "[install] " "apt packages (${#aptPkg[@]})..."
    if [ "${flg_DryRun}" -eq 1 ]; then
        for p in "${aptPkg[@]}"; do print_log -b "[pkg] " "${p}"; done
        return 0
    fi
    local assume_yes=()
    # use_default is "--noconfirm" for pacman in the original; translate.
    if [ -n "${use_default:-}" ]; then
        assume_yes=(-y)
    fi
    sudo apt-get install "${assume_yes[@]}" "${aptPkg[@]}"
}

install_src() {
    if [[ ${#srcPkg[@]} -eq 0 ]]; then
        return 0
    fi
    print_log -b "[install] " "source packages (${#srcPkg[@]})..."
    if [ "${flg_DryRun}" -eq 1 ]; then
        for p in "${srcPkg[@]}"; do print_log -b "[pkg] " "${p} (src)"; done
        return 0
    fi
    "${scrDir}/install_src.sh" build "${srcPkg[@]}"
}

echo ""
install_apt
echo ""
install_src
