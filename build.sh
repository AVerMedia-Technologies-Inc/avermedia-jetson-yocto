#!/bin/bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Copyright (c) 2026, AVerMedia Technologies, Inc. All rights reserved.

WORK_DIR="$PWD"

# bitbake requires a UTF-8 locale on the build host.
export LC_ALL=en_US.UTF-8
export LANG=en_US.UTF-8

if [ -t 1 ]; then
    COLOR_NONE='\e[0m'; COLOR_RED='\e[0;31m'
    COLOR_GREEN='\e[0;32m'; COLOR_YELLOW='\e[0;33m'
else
    COLOR_NONE=''; COLOR_RED=''; COLOR_GREEN=''; COLOR_YELLOW=''
fi

# Optional per-host bitbake settings. Support symbolic link so the config file
# could be shared across workspaces.
SITE_CONF=""
if [ -f "$(dirname "$0")/site.conf" ]; then
    SITE_CONF=$(readlink -f "$(dirname "$0")/site.conf")
fi

# kas runs from the top of the repo: it clones the layer repos into layers/
# and builds in build/. The selections are written to KAS_CONFIG.
KAS_BASE="kas/avermedia.yml"
KAS_CONFIG="build/avermedia.yml"
# Optional overlay: when present, the BSP layer comes from its directory of
# this tree.
KAS_INTERNAL="kas/internal.yml"
# The Full BSP layer joins the build through this config, unless --lite is given.
KAS_FULL="kas/full/meta-avermedia-tegra-bsp.yml"
# Optional overlays per image: kas/internal/<image>.yml joins the build of that
# image.
KAS_INTERNAL_IMAGE_DIR="kas/internal"

# An AVerMedia layer comes from its directory of this tree when that directory
# exists, and kas clones it into layers/ otherwise.
# $1: layer
function layer_dir() {
    if [ -d "${WORK_DIR}/$1" ]; then
        echo "${WORK_DIR}/$1"
    else
        echo "${WORK_DIR}/layers/$1"
    fi
}

# The Lite BSP layer holds the carrier boards and their machines. The Full BSP
# layer adds its own files to some boards in a settings/ tree of the same shape.
FULL_LAYER="meta-avermedia-tegra-bsp"
BSP_DIR="$(layer_dir meta-avermedia-tegra-lite-bsp)"
FULL_BSP_DIR="$(layer_dir "${FULL_LAYER}")"
LAYER_CONF="${BSP_DIR}/conf/layer.conf"

# bitbake.conf includes conf/site.conf from the build directory, ahead of
# local.conf. Linked rather than copied so edits to the config apply straight
# away, and dropped again once site.conf is gone from the repo.
# $1: build directory
function link_site_conf() {
    if [ -n "${SITE_CONF}" ]; then
        mkdir -p "$1/conf"
        ln -sfn "${SITE_CONF}" "$1/conf/site.conf"
    else
        rm -f "$1/conf/site.conf"
    fi
}

function install_build_host_packages() {
    sudo apt-get update || return $?
    sudo apt-get install build-essential chrpath cpio debianutils diffstat \
        file gawk gcc git iputils-ping libacl1 libcrypt-dev locales python3 \
        python3-git python3-jinja2 python3-pexpect python3-pip \
        python3-subunit socat texinfo unzip wget xz-utils zstd pipx || return $?

    # Generates the locale files bitbake needs. The matching LC_ALL/LANG exports
    # live at the top of this script, so every invocation gets them.
    sudo locale-gen en_US.UTF-8 || return $?

    # kas-container comes with kas. The range keeps the kas 5 behaviour that
    # this release is tested with.
    pipx install 'kas>=5.4,<6' || return $?
    pipx ensurepath
}

# Reads the carrier boards from the BSP layer into PROJECTS.
function load_projects() {
    PROJECTS=()
    [ -f "${LAYER_CONF}" ] || return 1
    mapfile -t PROJECTS < <(awk -F'[/"]' '/:.*\$\{LAYERDIR\}\/settings\// {print $(NF-1)}' "${LAYER_CONF}")
    [ ${#PROJECTS[@]} -gt 0 ]
}

# Joins kas config files with ':'. The internal overlay comes last, so it
# overrides the released AVerMedia layer repos.
function kas_chain() {
    local chain
    chain=$(IFS=:; echo "$*")
    [ -f "${KAS_INTERNAL}" ] && chain+=":${KAS_INTERNAL}"
    echo "${chain}"
}

# Clones the layer repos that are missing and moves each pinned repo to its
# commit, then reads the carrier boards.
function checkout_layers() {
    echo ">> Checking out the layer repositories..."
    kas checkout "$(kas_chain "${KAS_BASE}")" || return 1

    if ! load_projects; then
        echo -e "${COLOR_RED}Error: no settings/ projects found in ${LAYER_CONF}${COLOR_NONE}"
        return 1
    fi

    $BUILD_LITE || checkout_full_layer
}

# Checks out the Full BSP layer. It needs access to its private repository, so
# a failure stops the build and tells how to continue.
function checkout_full_layer() {
    # A Full layer that is a directory of this tree needs no checkout.
    [ -d "${WORK_DIR}/${FULL_LAYER}" ] && return 0

    # Lets the user accept the GitHub host key before kas connects over SSH.
    echo ">> Checking the SSH connection to GitHub..."
    ssh -T git@github.com

    local log
    log=$(mktemp)
    if ! kas checkout "$(kas_chain "${KAS_BASE}" "${KAS_FULL}")" > "$log" 2>&1; then
        grep -m1 'ERROR' "$log"
        rm -f "$log"
        echo -e "${COLOR_RED}Error: the Full BSP layer (${FULL_LAYER}) cannot be checked out (no access?).${COLOR_NONE}"
        echo "The Full BSP adds the AVerMedia proprietary peripherals, tuning and AVerMedia tools."
        echo "Build the Lite BSP with --lite, or contact AVerMedia for access to the Full BSP."
        return 1
    fi
    rm -f "$log"
}

# Each camera layer is checked out on its own, and only the layers that check
# out are offered: a customer has access to the camera layer repos it bought.
# Sets CAMERA_LAYERS to those layer names.
function checkout_camera_layers() {
    CAMERA_LAYERS=()

    # The camera layers need the AVerMedia tools of the Full BSP.
    $BUILD_LITE && return 0

    local file layer log
    for file in kas/camera/*.yml; do
        [ -f "$file" ] || continue
        layer=$(basename "$file" .yml)

        # A camera layer that is a directory of this tree needs no checkout.
        if [ -d "${WORK_DIR}/${layer}" ]; then
            CAMERA_LAYERS+=("$layer")
            continue
        fi

        log=$(mktemp)
        if kas checkout "$(kas_chain "${KAS_BASE}" "$file")" > "$log" 2>&1; then
            CAMERA_LAYERS+=("$layer")
        else
            echo -e "${COLOR_YELLOW}[Notice] ${layer} is not offered: its repository cannot be checked out (no access?).${COLOR_NONE}"
            grep -m1 'ERROR' "$log"
        fi
        rm -f "$log"
    done
}

function list_all_available_project() {
    echo "Available carrier boards:"
    printf '\t%s\n' "${PROJECTS[@]}"
    echo "Available machines:"
    find -L "${BSP_DIR}"/settings/*/conf/machine -maxdepth 1 \
        -name '*.conf' | xargs -n1 basename -s .conf | sort -u | sed 's/^/\t/'
}

function maybe_clean_build() {
    # Check for build/tmp directory and ask for Clean Build (or use -c if given)
    if [ -d "build/tmp" ]; then
        echo -e "${COLOR_YELLOW}[Notice] Existing 'build/tmp' directory found.${COLOR_NONE}"
        local choice
        if [ -n "$ARG_CLEAN" ]; then
            choice="$ARG_CLEAN"
            echo "Clean build choice (non-interactive): ${choice}"
        else
            read -p "Do you want to perform a CLEAN BUILD? (y/N): " choice
        fi

        case "$choice" in
            [yY][eE][sS]|[yY])
                echo ">> Removing 'build/tmp' for a clean build..."
                sudo rm -rf build/tmp
                echo -e "${COLOR_GREEN}>> Clean up complete.${COLOR_NONE}"
                ;;
            *)
                echo ">> Proceeding with incremental build (keeping existing tmp)..."
                ;;
        esac
        echo "-------------------------------------------"
    fi
}

function select_kernel() {
    # Sets KERNEL_PN from -T, or asks; an empty answer or EOF selects the standard kernel.
    local choice
    if [ -n "$ARG_RT" ]; then
        choice="$ARG_RT"
        echo "RT kernel choice (non-interactive): ${choice}"
    else
        read -p "Build the RT kernel? (y/N): " choice
    fi

    case "$choice" in
        [yY][eE][sS]|[yY])
            KERNEL_PN="linux-noble-nvidia-tegra-rt"
            ;;
        ""|[nN][oO]|[nN])
            KERNEL_PN="linux-noble-nvidia-tegra"
            ;;
        *)
            echo -e "${COLOR_RED}Invalid RT kernel choice '${choice}'. Use y or n.${COLOR_NONE}"
            exit 1
            ;;
    esac
    echo "Selected kernel: ${KERNEL_PN}"
}

# A camera entry is declared as a block of '# KEY: value' lines,
# ended by a blank line:
#
# - CAMERA : the id naming it on the command line
# - MENU : the label shown in the menu
# - COMPATIBLE_MACHINE : a space-separated list of machine globs
#                        (absent means every machine)
#
# Emits 'id|label|declaring file' for the entries that fit ${CONF}.
# $@: declaration files
function parse_camera_entries() {
    local file line key value id label compat glob fits

    for file in "$@"; do
        [ -f "$file" ] || continue
        id=""; label=""; compat=""
        # The extra blank line closes the last entry of the file.
        while IFS= read -r line; do
            key="${line%%:*}"
            value="${line#*: }"
            case "$key" in
                "# CAMERA")             id="$value" ;;
                "# MENU")               label="$value" ;;
                "# COMPATIBLE_MACHINE") compat="$value" ;;
                "")
                    [ -n "$id" ] || continue
                    fits=true
                    if [ -n "$compat" ]; then
                        fits=false
                        for glob in $compat; do
                            # shellcheck disable=SC2053  # glob matching is the point
                            [[ "${CONF}" == $glob ]] && fits=true
                        done
                    fi
                    $fits && printf '%s|%s|%s\n' "$id" "${label:-$id}" "$file"
                    id=""; label=""; compat=""
                    ;;
            esac
        done < <(cat "$file"; echo)
    done
}

# Shared menu for both camera dimensions. Sets camera_entry_choice to the chosen
# record, or leaves it empty when nothing is selected. A value that names no
# entry is fatal, so a stale CI argument fails instead of silently building a
# different camera.
# $1: noun used in prompts   $2: non-interactive value   $3..: declaration files
function select_camera_entry() {
    local noun="$1" preset="$2"
    shift 2

    camera_entry_choice=""

    local entries=()
    mapfile -t entries < <(parse_camera_entries "$@")
    if [ ${#entries[@]} -eq 0 ]; then
        case "$preset" in
            ""|0|none) return 0 ;;
        esac
        echo -e "${COLOR_RED}Unknown ${noun}: ${preset}. No ${noun} is available for ${CONF}.${COLOR_NONE}"
        exit 1
    fi

    local i id label
    echo ""
    echo "--------------------------------------------"
    echo "   0) none"
    for (( i=0; i<${#entries[@]}; i++ )); do
        IFS='|' read -r id label _ <<< "${entries[$i]}"
        printf '   %d) %-22s %s\n' "$((i+1))" "$id" "$label"
    done
    echo "--------------------------------------------"

    local uservar

    # At the prompt the menu is on screen, so a number is what a reader expects.
    if [ -z "$preset" ]; then
        while :; do
            read -p "Please select a ${noun} (0 - ${#entries[@]}): " uservar || return 0
            if [[ "$uservar" =~ ^[0-9]+$ ]] && [ "$uservar" -le ${#entries[@]} ]; then
                break
            fi
            echo -e "${COLOR_RED}Invalid selection: ${uservar}${COLOR_NONE}"
        done

        [ "$uservar" -eq 0 ] && return 0
        camera_entry_choice="${entries[$uservar-1]}"
        IFS='|' read -r id _ _ <<< "${camera_entry_choice}"
        echo "Selected ${noun}: ${id}"
        return 0
    fi

    # A number would point at a different entry as soon as one is added, so the
    # non-interactive value is the id.
    uservar="$preset"
    echo "${noun} (non-interactive): ${uservar}"
    case "$uservar" in
        0|none) return 0 ;;
    esac

    for (( i=0; i<${#entries[@]}; i++ )); do
        IFS='|' read -r id _ _ <<< "${entries[$i]}"
        if [ "$uservar" = "$id" ]; then
            camera_entry_choice="${entries[$i]}"
            return 0
        fi
    done

    echo "Unknown ${noun}: ${uservar}"
    echo "Available for ${CONF}:"
    for (( i=0; i<${#entries[@]}; i++ )); do
        IFS='|' read -r id _ _ <<< "${entries[$i]}"
        echo "   ${id}"
    done
    exit 1
}

# Overlay-only cameras: the board include maps the id to a dtbo the BSP layer
# already builds, so selecting one only names the id. Sets camera_id.
# $1: board settings directory
function select_overlay_camera() {
    camera_id=""

    select_camera_entry "camera" "$ARG_CAMERA" "$1"/conf/machine/include/*-cameras.inc
    [ -n "${camera_entry_choice}" ] || return 0

    IFS='|' read -r camera_id _ _ <<< "${camera_entry_choice}"
}

# Camera module layers: the camera needs an out-of-tree driver and a userspace
# package on top of its overlay, so a whole layer joins the build. Offers the
# entries of the layers in CAMERA_LAYERS. Sets camera_layer_id and
# camera_layer_name (the layer to add).
function select_camera_layer() {
    camera_layer_id=""
    camera_layer_name=""

    local layer files=()
    for layer in "${CAMERA_LAYERS[@]}"; do
        files+=("$(layer_dir "$layer")"/conf/machine/include/camera-*.inc)
    done

    select_camera_entry "camera module layer" "$ARG_CAMERA_LAYER" "${files[@]}"
    [ -n "${camera_entry_choice}" ] || return 0

    local selected
    IFS='|' read -r camera_layer_id _ selected <<< "${camera_entry_choice}"
    camera_layer_name=$(basename "${selected%%/conf/machine/include/*}")
    echo "Camera module layer: ${camera_layer_name}"
    checkout_camera_layer_extras
}

# A camera layer can name optional repos in kas/camera/<layer>/*.yml, for
# example a vendor SDK that the customer gets from the vendor. Each one that
# checks out joins the build. Sets camera_layer_extras to those kas files.
function checkout_camera_layer_extras() {
    camera_layer_extras=()

    local file log
    for file in "kas/camera/${camera_layer_name}"/*.yml; do
        [ -f "$file" ] || continue

        log=$(mktemp)
        if kas checkout "$(kas_chain "${KAS_BASE}" "$file")" > "$log" 2>&1; then
            camera_layer_extras+=("$file")
        else
            echo -e "${COLOR_YELLOW}[Notice] $(basename "$file" .yml) is skipped: its repository cannot be checked out (no access?).${COLOR_NONE}"
            grep -m1 'ERROR' "$log"
        fi
        rm -f "$log"
    done
}

# Writes the selections to KAS_CONFIG. Each run replaces the file.
function write_kas_config() {
    local includes=("${KAS_BASE}") local_layers=() layer
    $BUILD_LITE || includes+=("${KAS_FULL}")
    [ -n "${camera_layer_name}" ] && includes+=("kas/camera/${camera_layer_name}.yml" "${camera_layer_extras[@]}")
    [ -f "${KAS_INTERNAL_IMAGE_DIR}/${IMAGE_TARGET}.yml" ] && includes+=("${KAS_INTERNAL_IMAGE_DIR}/${IMAGE_TARGET}.yml")
    [ -f "${KAS_INTERNAL}" ] && includes+=("${KAS_INTERNAL}")

    mkdir -p "$(dirname "${KAS_CONFIG}")"
    {
        echo "# Written by build.sh. Run build.sh again to change the selections."
        echo "header:"
        echo "  version: 14"
        echo "  includes:"
        printf '    - %s\n' "${includes[@]}"
        echo ""
        echo "machine: ${CONF}"
        echo "target:"
        echo "  - ${IMAGE_TARGET}"

        # The Full layer and a camera layer that are directories of this tree
        # replace their repos.
        $BUILD_LITE || [ ! -d "${WORK_DIR}/${FULL_LAYER}" ] || local_layers+=("${FULL_LAYER}")
        [ -n "${camera_layer_name}" ] && [ -d "${WORK_DIR}/${camera_layer_name}" ] \
            && local_layers+=("${camera_layer_name}")
        if [ ${#local_layers[@]} -gt 0 ]; then
            echo ""
            echo "repos:"
            for layer in "${local_layers[@]}"; do
                echo "  ${layer}:"
                echo "    url: null"
                echo "    tag: null"
                echo "    path: ${layer}"
            done
        fi

        cat << EOF

local_conf_header:
  avermedia-board: |
    ENABLE_F1R4D = "${ENABLE_F1R4D}"
    ENABLE_F8G7C = "${ENABLE_F8G7C}"
    AVT_MGBE_SPEED = "${AVT_MGBE_SPEED}"
    AVT_CAMERA = "${camera_id}"
    AVT_CAMERA_LAYER = "${camera_layer_id}"
    TEGRA_DEFAULT_KERNEL = "${KERNEL_PN}"
EOF
    } > "${KAS_CONFIG}"
}

function build_selected_board() {
    # $1: CARRIER_BOARD_NAME, $2: mode_choice ("0"/"1", or "" to prompt/skip)
    local CARRIER_BOARD_NAME="$1"
    local mode_choice="$2"

    case "${CARRIER_BOARD_NAME}" in
        D315*|D317*|D331*|D333*)
            # These boards don't use the generic Normal/Super prompt below —
            # their own addition_machine_setup.sh prints a board-specific menu
            # (e.g. AGX Orin/Industrial/Super, or T5000/T4000 module) and reads
            # $1 itself. Just pass ARG_MODE through as-is (empty falls back to
            # that script's own interactive read -p).
            echo "Module/variant selection for ${CARRIER_BOARD_NAME} is handled by its own addition_machine_setup.sh"
            ;;
        *)
            # Select Mode
            echo ""
            echo "Please select Mode:"
            echo "--------------------------------------------"
            echo "   0) Normal Mode"

            if [ "$CARRIER_BOARD_NAME" == "D115S" ] || \
               [ "$CARRIER_BOARD_NAME" == "D131S" ] || \
               [ "$CARRIER_BOARD_NAME" == "D133S" ] || \
               [ "$CARRIER_BOARD_NAME" == "D137" ]; then
                echo "   1) Super Mode"
            else
                echo "   1) Super Mode (Only for Orin Nano 8G/4G: SKU: 0003/0004)"
            fi

            echo "--------------------------------------------"

            if [ -n "$mode_choice" ]; then
                echo "Mode choice (non-interactive): ${mode_choice}"
            else
                read -p "Enter your choice (0-1): " mode_choice
            fi

            if ! [[ $mode_choice =~ ^[0-1]$ ]]; then
                echo -e "${COLOR_RED}Invalid input. Please select 0 or 1.${COLOR_NONE}"
                exit 1
            fi

            if [ "$mode_choice" == "1" ]; then
                MODE_TYPE="Super"
            else
                MODE_TYPE="Normal"
            fi

            echo "Selected ${MODE_TYPE} mode"
            ;;
    esac

    # Only the D331 and D333 QSFP ports can link at 25G. Other boards ignore
    # -q, so asking them for 25G must fail rather than silently build a 10G
    # image.
    if [ -n "$ARG_QSFP" ] && [ "$ARG_QSFP" != "10" ] && [ "${CARRIER_BOARD_NAME}" != "D331" ] && [ "${CARRIER_BOARD_NAME}" != "D333" ]; then
        echo -e "${COLOR_RED}Error: -q ${ARG_QSFP} is not supported on ${CARRIER_BOARD_NAME}; only D331 and D333 offer 25G.${COLOR_NONE}"
        exit 1
    fi

    # The F1R4D and F8G7C sub-boards are in the Full BSP, which has its own
    # addition_machine_setup.sh for the boards that use them.
    if $BUILD_LITE && { [[ "$ARG_F1R4D" =~ ^[Yy]$ ]] || [[ "$ARG_F8G7C" =~ ^[Yy]$ ]]; }; then
        echo -e "${COLOR_RED}Error: the F1R4D and F8G7C sub-boards are in the Full BSP only; leave out --lite.${COLOR_NONE}"
        exit 1
    fi
    local settings_dir="${BSP_DIR}/settings/${CARRIER_BOARD_NAME}"
    if ! $BUILD_LITE && [ -f "${FULL_BSP_DIR}/settings/${CARRIER_BOARD_NAME}/addition_machine_setup.sh" ]; then
        settings_dir="${FULL_BSP_DIR}/settings/${CARRIER_BOARD_NAME}"
    fi

    pushd "${settings_dir}/" > /dev/null || exit 1
        echo "Current directory: $(pwd)"

        if [ -f "./addition_machine_setup.sh" ]; then
            chmod +x ./addition_machine_setup.sh
            echo "Run addition_machine_setup.sh"
            # Positional contract shared by every board's addition_machine_setup.sh:
            #   $1 = mode/module select   $2 = F1R4D sub-board y/n (D131S/D331/D333 only)
            #   $3 = F8G7C daughter board y/n (D333 only)
            #   $4 = QSFP MGBE speed 10/25 (D331/D333 only)
            # Unused slots are passed through empty; each script ignores what it doesn't need.
            source ./addition_machine_setup.sh "$mode_choice" "$ARG_F1R4D" "$ARG_F8G7C" "$ARG_QSFP"
        fi
    popd

    # Both camera dimensions are offered: a build may take one overlay-only
    # camera and one camera module layer. Each menu is skipped when no entry
    # fits ${CONF}, which the sourced script has just set.
    # The overlay-only cameras are in the Full BSP.
    if $BUILD_LITE; then
        select_overlay_camera "${BSP_DIR}/settings/${CARRIER_BOARD_NAME}"
    else
        select_overlay_camera "${FULL_BSP_DIR}/settings/${CARRIER_BOARD_NAME}"
    fi
    select_camera_layer
    select_kernel

    write_kas_config
}

# Shared by -a, -k and -w: checks out the layers, asks for the selections,
# writes KAS_CONFIG and, except for -w, builds it.
function build_avt_project_image() {
    checkout_layers || return 1
    checkout_camera_layers

    if [ -n "$ARG_MACHINE" ]; then
        # Non-interactive board selection (e.g. Jenkins via -m/-s/-c)
        local found=false
        for p in "${PROJECTS[@]}"; do
            if [ "$p" == "$ARG_MACHINE" ]; then
                found=true
                break
            fi
        done

        if ! $found; then
            echo -e "${COLOR_RED}Error: '${ARG_MACHINE}' is not a valid carrier board."
            echo "Available boards: ${PROJECTS[*]}"
            echo -en "${COLOR_NONE}"
            exit 1
        fi

        echo "-------------------------------------------"
        echo ">> Using carrier board (non-interactive): ${ARG_MACHINE}"
        echo "-------------------------------------------"

        build_selected_board "${ARG_MACHINE}" "${ARG_MODE}" || return 1
    else
        echo "==========================================="
        echo " Please select an AVerMedia carrier board: "
        echo "==========================================="

        # Use 'select' to generate the 1) 2) 3) menu dynamically
        select CARRIER_BOARD_NAME in "${PROJECTS[@]}" "Exit"; do
            if [ "$CARRIER_BOARD_NAME" = "Exit" ]; then
                echo -e "${COLOR_RED}Operation cancelled by user.${COLOR_NONE}"
                exit 0
            elif [ -n "$CARRIER_BOARD_NAME" ]; then
                echo "-------------------------------------------"
                echo ">> You selected: ${CARRIER_BOARD_NAME}"
                echo "-------------------------------------------"

                build_selected_board "${CARRIER_BOARD_NAME}" "${ARG_MODE}" || return 1
                break
            else
                echo -e "${COLOR_RED}Invalid option. Please enter a valid number!${COLOR_NONE}"
            fi
        done
    fi

    echo "-------------------------------------------"
    echo ">> kas config written to ${KAS_CONFIG}. To reuse it without the menus:"
    echo "   ${KAS_CMD[*]} build ${KAS_CONFIG}"
    echo "   ${KAS_CMD[*]} shell ${KAS_CONFIG}"
    echo "-------------------------------------------"

    if $DO_WRITE_ONLY; then
        return 0
    fi

    maybe_clean_build
    link_site_conf build

    echo ">> Building image: ${IMAGE_TARGET}"
    "${KAS_CMD[@]}" build "${KAS_CONFIG}"
}

# The script reads kas/ and writes build/ relative to the current directory.
if [ ! -f "${KAS_BASE}" ]; then
    echo -e "${COLOR_RED}Error: ${KAS_BASE} not found!"
    echo "Please make sure you are executing this script from the top-level directory of the repository."
    echo -en "${COLOR_NONE}"
    exit 1
fi

# The board list in the help text needs the BSP layer.
load_projects

function print_help() {
    echo -e "
usage:

${0} [-hilakw] [--lite] [-m MACHINE] [-s MODE] [-p CAMERA] [-P LAYER] [-f y|n] [-g y|n] [-q 10|25] [-c y|n] [-t IMAGE] [-T y|n]
    -h, display help
  ---------------------------------------------------------------------------
    -i, install required packages and kas
  ---------------------------------------------------------------------------
    -l, list all Available carrier boards & machines (AVT)
  ---------------------------------------------------------------------------
    -a, build AVerMedia Project image with kas on the host
  ---------------------------------------------------------------------------
    -k, build AVerMedia Project image with kas-container, for a host without
        the build dependencies
  ---------------------------------------------------------------------------
    -w, write the selections to ${KAS_CONFIG} and stop before the build.
        Build it later with 'kas build ${KAS_CONFIG}'.
  ---------------------------------------------------------------------------
    --lite, build the Lite BSP: the carrier board bring-up and the public
            peripherals. Without it the build uses the Full BSP, which adds the
            AVerMedia proprietary peripherals, tuning and AVerMedia tools, and
            needs access to the ${FULL_LAYER} repository. The cameras
            (-p, -P) and the F1R4D / F8G7C sub-boards (-f, -g) are in the Full
            BSP only.
  ---------------------------------------------------------------------------
    -m MACHINE, non-interactive carrier board name (e.g. D137).
                Must match one of: ${PROJECTS[*]:-(run ${0} -l)}
  ---------------------------------------------------------------------------
    -s MODE, non-interactive answer to the board's own module/mode prompt.
             Passed through as \$1 to that board's addition_machine_setup.sh:
               - D115/D131/D131S/D135/D137: 0=Normal, 1=Super
               - D315/D317/D317+ETH/D317+USB: 0=AGX Orin, 1=Industrial, 2=Super
               - D331: 0=T5000 module, 1=T4000 module
  ---------------------------------------------------------------------------
    -p CAMERA, non-interactive camera id (Full BSP), for a camera whose whole
               support is one device tree overlay the BSP layer already builds.
               The ids a board offers are declared in that board's
               settings/<BOARD>/conf/machine/include/*-cameras.inc of the Full
               BSP layer; 0 selects none. Boards with no such file skip the menu.
  ---------------------------------------------------------------------------
    -P LAYER, non-interactive camera id, for a camera that needs an
              out-of-tree driver and a userspace package and therefore brings a
              whole meta-avermedia-camera-* layer into the build. The layers
              come from kas/camera/*.yml; only the layers whose repository can
              be checked out are offered. Only entries whose COMPATIBLE_MACHINE
              matches the selected machine are offered; 0 selects none.
              The optional repos in kas/camera/<layer>/*.yml join the build
              when they can be checked out.
  ---------------------------------------------------------------------------
    -f y|n, non-interactive answer to 'has the F1R4D sub-board?'.
            Only used by D131S/D331/D333; ignored by every other board.
  ---------------------------------------------------------------------------
    -g y|n, non-interactive answer to 'is a F8G7C daughter board installed?'.
            Only used by D333; ignored by every other board.
  ---------------------------------------------------------------------------
    -q 10|25, non-interactive answer to 'QSFP MGBE speed?'.
              Only used by D331 and D333; -q 25 fails on every other board.
              D333 links at 25G only with a QSFP28 active cable; 10G also
              links with a passive DAC.
  ---------------------------------------------------------------------------
    -c y|n, non-interactive answer to the 'perform a CLEAN BUILD?' prompt
            for -a / -k, when an existing build/tmp is found.
  ---------------------------------------------------------------------------
    -t IMAGE, image recipe to build. Defaults to demo-image-reference.
  ---------------------------------------------------------------------------
    -T y|n, non-interactive answer to 'build the RT kernel?'.
            y selects the PREEMPT_RT kernel, n the standard kernel. The answer
            overrides the distro default. Not the same option as -t IMAGE.
  ---------------------------------------------------------------------------

per-host settings:

An optional, untracked 'site.conf' next to this script is linked into the build
directory, where bitbake includes it ahead of local.conf. Typical contents are a
shared DL_DIR / SSTATE_DIR, a local mirror and PARALLEL_MAKE. Symlink it to
share one config file across workspaces:

    ln -s \${HOME}/OE4T_Shared/common.conf site.conf

For -k the config file's directory is bind-mounted into the kas container under
the same path, so anything it references must live in that directory.

examples:

display help:
    ${0} -h

install required packages:
    ${0} -i

non-interactive Jenkins build, D137 Super Mode, no clean:
    ${0} -a -m D137 -s 1 -p 0 -T n -c n

non-interactive build of the Lite BSP, D331 T5000, no clean:
    ${0} -a --lite -m D331 -s 0 -q 10 -T n -c n

non-interactive Jenkins build, D317+ETH Industrial variant, no camera, no clean:
    ${0} -a -m D317+ETH -s 1 -P 0 -T n -c n

non-interactive Jenkins build, D131S Normal mode, Raspberry Pi camera, with F1R4D, no clean:
    ${0} -a -m D131S -s 0 -p raspberry_pi_v3 -f y -T n -c n

non-interactive Jenkins build, D333 T5000 with the F8G7C daughter board, no F1R4D:
    ${0} -a -m D333 -s 0 -f n -g y -q 10 -P 0 -T n -c n

non-interactive Jenkins build, D333 T5000 with 25G QSFP (active cable), no F8G7C:
    ${0} -a -m D333 -s 0 -f n -g n -q 25 -P 0 -T n -c n

non-interactive Jenkins build, D331 with the Sensing SG3S camera module layer:
    ${0} -a -m D331 -s 0 -f n -q 10 -P d317gm-sensing-sg3s -T n -c n

non-interactive Jenkins build, D315 AGX Orin with the RT kernel, no clean:
    ${0} -a -m D315 -s 0 -P 0 -T y -c n

kas-container build of a smaller image, for checking the layer stack quickly:
    ${0} -k -m D331 -s 0 -f n -q 10 -P 0 -T n -c n -t demo-image-base

write the kas config for D315 AGX Orin without building, then open a bitbake shell:
    ${0} -w -m D315 -s 0 -p 0 -P 0 -T n
    kas shell ${KAS_CONFIG}
"
}

# If no arguments are passed ($# is 0), show help and exit
if [ $# -eq 0 ]; then
    print_help
    exit 1
fi

# --lite builds the Lite BSP only. getopts reads short options, so the long
# option is taken out of the arguments first.
BUILD_LITE=false
args=()
for arg in "$@"; do
    if [ "$arg" = "--lite" ]; then
        BUILD_LITE=true
    else
        args+=("$arg")
    fi
done
set -- "${args[@]}"

# Non-interactive overrides for the menus. Left empty means "fall back to the
# original interactive prompt".
ARG_MACHINE=""
ARG_MODE=""
ARG_CLEAN=""
ARG_CAMERA=""
ARG_CAMERA_LAYER=""
ARG_F1R4D=""
ARG_F8G7C=""
ARG_QSFP=""
ARG_RT=""

IMAGE_TARGET="demo-image-reference"

DO_INSTALL=false
DO_LIST_AVT=false
DO_BUILD_AVT=false
DO_KAS_BUILD_AVT=false
DO_WRITE_ONLY=false

# Parse all options first (order-independent) so that -m/-s/-c are known
# before -a runs, regardless of the order they're given on the command line.
option_format="h?ilakwm:s:c:p:P:f:g:q:t:T:"
while getopts "$option_format" opt; do
    case "$opt" in
        h)
            print_help
            exit 0
            ;;
        i)
            DO_INSTALL=true
            ;;
        l)
            DO_LIST_AVT=true
            ;;
        a)
            DO_BUILD_AVT=true
            ;;
        k)
            DO_KAS_BUILD_AVT=true
            ;;
        w)
            DO_WRITE_ONLY=true
            ;;
        m)
            ARG_MACHINE="$OPTARG"
            ;;
        s)
            ARG_MODE="$OPTARG"
            ;;
        c)
            ARG_CLEAN="$OPTARG"
            ;;
        p)
            ARG_CAMERA="$OPTARG"
            ;;
        P)
            ARG_CAMERA_LAYER="$OPTARG"
            ;;
        f)
            ARG_F1R4D="$OPTARG"
            ;;
        g)
            ARG_F8G7C="$OPTARG"
            ;;
        q)
            ARG_QSFP="$OPTARG"
            ;;
        t)
            IMAGE_TARGET="$OPTARG"
            ;;
        T)
            ARG_RT="$OPTARG"
            ;;
        *)
            print_help
            exit 1
            ;;
    esac
done

# KAS_CMD builds the image: kas-container with -k, kas on the host otherwise.
# The layer checkout always runs kas on the host.
if $DO_KAS_BUILD_AVT; then
    KAS_CMD=(kas-container)
    # site.conf holds absolute host paths and is reached through a symlink, so
    # its directory is mounted under the very same path.
    if [ -n "${SITE_CONF}" ]; then
        site_conf_dir=$(dirname "${SITE_CONF}")
        KAS_CMD+=(--runtime-args "-v ${site_conf_dir}:${site_conf_dir}")
    fi
else
    KAS_CMD=(kas)
fi

# Only an action that actually ran may set the exit code; a false flag must not.
rc=0
$DO_INSTALL && { install_build_host_packages || rc=$?; }
$DO_LIST_AVT && { { checkout_layers && list_all_available_project; } || rc=$?; }
if $DO_BUILD_AVT || $DO_KAS_BUILD_AVT || $DO_WRITE_ONLY; then
    build_avt_project_image || rc=$?
fi
exit $rc
