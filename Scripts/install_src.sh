#!/usr/bin/env bash
# shellcheck disable=SC2154
# shellcheck disable=SC1091
#|---/ /+--------------------------------------------+---/ /|#
#|--/ /-| Source-build recipes for packages with no  |--/ /-|#
#|-/ /--| apt equivalent on Ubuntu 25.10             |-/ /--|#
#|/ /---+--------------------------------------------+/ /---|#
#
# Replaces install_aur.sh. Callable two ways:
#
#   install_src.sh list                 # print known recipes, one per line
#   install_src.sh build <pkg> [<pkg>]  # build each package
#
# A package recipe is a case branch below. The case pattern is parsed by
# aur_available() in global_fn.sh to decide whether a package is buildable,
# so keep the "    <name>)" format on its own line for every recipe.

set -eu

scrDir=$(dirname "$(realpath "$0")")
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..." >&2
    exit 1
fi

export log_section="source-build"

buildDir="${cloneDir:-$HOME}/.cache/hyde/build"
mkdir -p "${buildDir}"

ensure_apt() {
    local missing=()
    for dep in "$@"; do
        if ! dpkg-query -W -f='${Status}' "${dep}" 2>/dev/null | grep -q "ok installed"; then
            missing+=("${dep}")
        fi
    done
    if [ ${#missing[@]} -gt 0 ]; then
        print_log -b "[build-dep] " "installing ${missing[*]}"
        sudo apt-get install -y "${missing[@]}"
    fi
}

ensure_rustup() {
    if ! command -v cargo >/dev/null 2>&1; then
        ensure_apt rustup
        rustup default stable >/dev/null
    fi
}

git_sync() {
    local url=$1 dest=$2 ref=${3:-}
    if [ -d "${dest}/.git" ]; then
        git -C "${dest}" fetch --depth 1 origin "${ref:-HEAD}"
        git -C "${dest}" reset --hard FETCH_HEAD
    else
        git clone --depth 1 ${ref:+--branch "$ref"} "${url}" "${dest}"
    fi
}

build_pkg() {
    local pkg=$1
    local workdir="${buildDir}/${pkg}"
    mkdir -p "${workdir}"

    case "${pkg}" in
    awww)
        # Maintained successor to swww (same author, LGFae). Rust / cargo.
        ensure_apt build-essential pkg-config libwayland-dev liblz4-dev scdoc
        ensure_rustup
        git_sync "https://codeberg.org/LGFae/awww.git" "${workdir}"
        ( cd "${workdir}" && cargo build --release )
        sudo install -Dm755 "${workdir}/target/release/awww"        /usr/local/bin/awww
        sudo install -Dm755 "${workdir}/target/release/awww-daemon" /usr/local/bin/awww-daemon
        ;;
    satty)
        ensure_apt build-essential pkg-config libgtk-4-dev libadwaita-1-dev libepoxy-dev
        ensure_rustup
        git_sync "https://github.com/gabm/Satty.git" "${workdir}"
        ( cd "${workdir}" && cargo build --release )
        sudo install -Dm755 "${workdir}/target/release/satty" /usr/local/bin/satty
        ;;
    wl-clip-persist)
        ensure_apt build-essential pkg-config libwayland-dev
        ensure_rustup
        git_sync "https://github.com/Linus789/wl-clip-persist.git" "${workdir}"
        ( cd "${workdir}" && cargo build --release )
        sudo install -Dm755 "${workdir}/target/release/wl-clip-persist" /usr/local/bin/wl-clip-persist
        ;;
    wttrbar)
        ensure_apt build-essential pkg-config libssl-dev
        ensure_rustup
        git_sync "https://github.com/bjesus/wttrbar.git" "${workdir}"
        ( cd "${workdir}" && cargo build --release )
        sudo install -Dm755 "${workdir}/target/release/wttrbar" /usr/local/bin/wttrbar
        ;;
    spicetify-cli)
        # Upstream provides an install script that drops the binary into ~/.spicetify.
        curl -fsSL https://raw.githubusercontent.com/spicetify/cli/main/install.sh | sh
        ;;
    spotify)
        # Spotify publishes only .deb/snap. snap is the low-friction path on 25.10.
        ensure_apt snapd
        sudo snap install spotify
        ;;
    code)
        # VS Code via snap (Microsoft's official channel).
        ensure_apt snapd
        sudo snap install code --classic
        ;;
    *)
        print_log -r "[error] " "no build recipe for ${pkg}"
        return 1
        ;;
    esac

    print_log -g "[built] " "${pkg}"
}

cmd=${1:-}
shift || true

case "${cmd}" in
list)
    # Parse our own case branches so callers can verify recipe existence.
    awk '/^    [a-z][a-zA-Z0-9_-]*\)$/ {sub(/\)/,""); print $1}' "$0"
    ;;
build)
    if [ $# -eq 0 ]; then
        echo "usage: install_src.sh build <pkg> [<pkg>...]" >&2
        exit 1
    fi
    for pkg in "$@"; do
        if pkg_installed "${pkg}"; then
            print_log -y "[skip] " "${pkg} (already installed)"
            continue
        fi
        build_pkg "${pkg}"
    done
    ;;
*)
    cat >&2 <<EOF
usage:
  $0 list                   # list known source-build package names
  $0 build <pkg> [<pkg>...] # build and install the given packages
EOF
    exit 1
    ;;
esac
