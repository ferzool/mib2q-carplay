#!/bin/sh
# GEM CarPlay-RGI menu on a fake unit: menu_install copies the screen + scripts,
# every .esd button points at an installed executable wrapper, actions are
# byte-identical to the mods, the dispatcher finds a card for logs, fails cleanly
# without a release, rejects unknown actions, and remove_menu cleans up.
# Every POSIX/ksh shell here (QNX 6.5 /bin/sh is pdksh).
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL ($1): $2"; exit 1; }
bash "$ROOT/scripts/build_gem_menu.sh" > /dev/null
MOD=$ROOT/mods/menu_install_MoreIncredibleBash/mod
# QNX fs-dos cannot stat "."/".." inside FAT card folders: no recursive copy/find from the card.
grep -nE '^[^#]*(cp -R|cp -r|find )' "$MOD/custom.sh" && { echo "FAIL: recursive copy from the card in menu_install"; exit 1; }
shells=
for s in /bin/ksh /bin/mksh "$(command -v mksh 2>/dev/null)" /bin/dash /bin/sh; do [ -x "$s" ] && shells="$shells $s"; done
for sh in $shells; do
    rm -rf "$T/gem" "$T/card" "$T/src" "$T/sd"
    mkdir -p "$T/gem" "$T/card/mod" "$T/src"
    cp -R "$MOD/." "$T/card/mod/"
    G=$T/gem
    CP_GEM_DIR=$G "$sh" "$T/card/mod/custom.sh" > "$T/out" 2>&1 || { cat "$T/out"; fail "$sh" "menu_install"; }
    [ -f "$G/mib2q-carplay.esd" ] || fail "$sh" "no esd installed"
    # every button path in the .esd exists (relocated to the test GEM dir) and is executable
    for p in $(sed -n 's/.*sys 1 0x0100 "\(.*\)".*/\1/p' "$G/mib2q-carplay.esd"); do
        f=$G/${p#/mnt/app/eso/hmi/engdefs/}
        [ -x "$f" ] || fail "$sh" "button target missing/not executable: $p"
    done
    for a in install uninstall logging extract_lsd altscreen_on altscreen_off rgd_enable rgd_disable altscreen_grid altscreen_safearea aa_cluster_on aa_cluster_off touchpad_dpad_on touchpad_dpad_off; do
        cmp -s "$ROOT/mods/${a}_MoreIncredibleBash/mod/custom.sh" "$G/scripts/carplay/actions/$a/custom.sh" \
            || fail "$sh" "action $a differs from its mod"
    done
    R=$G/scripts/carplay/run.sh
    set +e
    CP_GEM_DIR=$G "$sh" "$R" bogus > /dev/null 2>&1; rc=$?
    [ $rc -eq 2 ] || fail "$sh" "unknown action rc=$rc"
    CP_GEM_DIR=$G CP_CARDS="$T/nocard" "$sh" "$R" install > "$T/out" 2>&1; rc=$?
    [ $rc -eq 1 ] && grep -q "no release on the SD card" "$T/out" || fail "$sh" "install without release rc=$rc"
    mkdir -p "$T/sd"; echo h > "$T/src/carplay_hook.log"
    CP_GEM_DIR=$G CP_CARDS="$T/nocard $T/sd" CP_LOG_SRC=$T/src "$sh" "$R" logs > "$T/out" 2>&1; rc=$?
    [ $rc -eq 0 ] && [ -f "$T/sd/carplay_logs/001/tmp/carplay_hook.log" ] || { cat "$T/out"; fail "$sh" "logs not saved to card rc=$rc"; }
    # status page: read-only, from fake /tmp, /mnt/app/root, and /mnt/persist/carplay files
    mkdir -p "$T/st/tmp" "$T/st/root" "$T/st/persist/pairing/peer1" "$T/st/persist/pairing/peer2"
    printf 'state=decoding\nsource=carplay\ndecoder=hardware\nhw_off=none\nframes=42\n' > "$T/st/tmp/altscreen_render.status"
    printf '1\n' > "$T/st/tmp/carplay_wireless_ready"
    printf 'AA:BB:CC:DD:EE:FF\n' > "$T/st/tmp/carplay_rfcomm_active"
    printf '11:22:33:44:55:66\n' > "$T/st/tmp/carplay_bt_fallback"
    : > "$T/st/root/cluster_video.pause_hidden"
    : > "$T/st/root/aa_cluster.turncard_off"
    : > "$T/st/root/aa_cluster.keyframe_refocus_off"
    : > "$T/st/root/mibr-carplay111-zoom.inverted"
    echo 30 > "$T/st/root/mibr-carplay111-wireless-fps"
    echo electric > "$T/st/root/carplay_vehicle_engine"
    echo 160 > "$T/st/root/aa_cluster.dpi"
    echo audi > "$T/st/root/cluster_map_source"
    CP_GEM_DIR=$G CP_TMP=$T/st/tmp CP_ROOT=$T/st/root CP_PERSIST=$T/st/persist "$sh" "$R" status > "$T/out" 2>&1; rc=$?
    [ $rc -eq 0 ] && grep -q '^decoder=hardware' "$T/out" && grep -q 'no CarPlay cluster session' "$T/out" \
        && grep -q '^daemon: ready$' "$T/out" \
        && grep -q '^rfcomm active: AA:BB:CC:DD:EE:FF$' "$T/out" \
        && grep -q '^bt fallback: 11:22:33:44:55:66$' "$T/out" \
        && grep -q '^paired peers: 2$' "$T/out" \
        && grep -q '^wireless CarPlay FPS cap: 30$' "$T/out" \
        && grep -q '^vehicle engine: electric$' "$T/out" \
        && grep -q '^Android Auto DPI: 160$' "$T/out" \
        && grep -q 'set: .*cluster_video.pause_hidden' "$T/out" \
        && grep -q 'set: .*aa_cluster.turncard_off' "$T/out" \
        && grep -q 'set: .*aa_cluster.keyframe_refocus_off' "$T/out" \
        && grep -q 'set: .*mibr-carplay111-zoom.inverted' "$T/out" \
        && grep -q '^cluster map choice (long roller press): Audi$' "$T/out" || { cat "$T/out"; fail "$sh" "status page rc=$rc"; }
    # No saved choices: defaults match Java/C defaults.
    rm -f "$T/st/root/cluster_map_source" "$T/st/root/mibr-carplay111-wireless-fps" \
          "$T/st/root/carplay_vehicle_engine" "$T/st/root/aa_cluster.dpi" \
          "$T/st/root/mibr-carplay111-zoom.inverted"
    CP_GEM_DIR=$G CP_TMP=$T/st/tmp CP_ROOT=$T/st/root CP_PERSIST=$T/st/persist "$sh" "$R" status > "$T/out" 2>&1; rc=$?
    [ $rc -eq 0 ] && grep -q '^cluster map choice (long roller press): phone$' "$T/out" \
        && grep -q '^wireless CarPlay FPS cap: 24 (default)$' "$T/out" \
        && grep -q '^vehicle engine: gasoline (default)$' "$T/out" \
        && grep -q '^Android Auto DPI: 125 (default)$' "$T/out" \
        || { cat "$T/out"; fail "$sh" "status page default rc=$rc"; }
    # wireless_fps cycle: default(24) -> 30 -> 15 -> removed(24)
    CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" wireless_fps > /dev/null 2>&1 && [ "$(cat "$T/st/root/mibr-carplay111-wireless-fps")" = 30 ] \
        || fail "$sh" "wireless_fps -> 30"
    CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" wireless_fps > /dev/null 2>&1 && [ "$(cat "$T/st/root/mibr-carplay111-wireless-fps")" = 15 ] \
        || fail "$sh" "wireless_fps -> 15"
    CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" wireless_fps > /dev/null 2>&1 && [ ! -e "$T/st/root/mibr-carplay111-wireless-fps" ] \
        || fail "$sh" "wireless_fps -> default"
    # zoom_invert toggle: off -> on -> off
    CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" zoom_invert > /dev/null 2>&1 && [ -e "$T/st/root/mibr-carplay111-zoom.inverted" ] \
        || fail "$sh" "zoom_invert -> on"
    CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" zoom_invert > /dev/null 2>&1 && [ ! -e "$T/st/root/mibr-carplay111-zoom.inverted" ] \
        || fail "$sh" "zoom_invert -> off"
    # vehicle_engine cycle: default(gasoline) -> diesel -> electric -> cng -> removed(gasoline)
    for ve in diesel electric cng; do
        CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" vehicle_engine > /dev/null 2>&1 \
            && [ "$(cat "$T/st/root/carplay_vehicle_engine")" = "$ve" ] || fail "$sh" "vehicle_engine -> $ve"
    done
    CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" vehicle_engine > /dev/null 2>&1 \
        && [ ! -e "$T/st/root/carplay_vehicle_engine" ] || fail "$sh" "vehicle_engine -> default"
    # aa_dpi cycle: default(125) -> 160 -> 200 -> 100 -> removed(125)
    for dpi in 160 200 100; do
        CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" aa_dpi > /dev/null 2>&1 \
            && [ "$(cat "$T/st/root/aa_cluster.dpi")" = "$dpi" ] || fail "$sh" "aa_dpi -> $dpi"
    done
    CP_GEM_DIR=$G CP_ROOT=$T/st/root "$sh" "$R" aa_dpi > /dev/null 2>&1 \
        && [ ! -e "$T/st/root/aa_cluster.dpi" ] || fail "$sh" "aa_dpi -> default"
    # 1.6: the 1.5 turn-card switch is gone (always on with route guidance, issue #56)
    [ ! -e "$G/scripts/carplay/aa_turncard.sh" ] || fail "$sh" "aa_turncard button still in the menu"
    CP_GEM_DIR=$G "$sh" "$R" remove_menu > /dev/null 2>&1; rc=$?
    set -e
    [ $rc -eq 0 ] && [ ! -e "$G/mib2q-carplay.esd" ] && [ ! -d "$G/scripts/carplay" ] || fail "$sh" "remove_menu rc=$rc"
done
echo "GEM menu: install, button targets, actions = mods, card discovery, remove:$shells PASS"
