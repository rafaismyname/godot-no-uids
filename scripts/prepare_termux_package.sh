#!/usr/bin/env bash
# No UID - Turn Termux's official `godot` package into `godot-nouid`.
#
# Copies x11-packages/godot from a termux-packages checkout to
# x11-packages/godot-nouid and adds the No-UID patch (PR #100973, with
# the default forced to false). Everything else comes from the official
# recipe: its build flags, its Termux source patches, and its dependencies.
#
# Usage: ./prepare_termux_package.sh <godot-tag> <termux-packages-dir>
#   godot-tag  Upstream Godot tag, e.g. 4.7.2-stable
#
# Then, from the termux-packages checkout:
#   ./scripts/run-docker.sh ./build-package.sh -I -a aarch64 godot-nouid
set -euo pipefail

TAG="${1:?usage: $0 <godot-tag> <termux-packages-dir>}"
TP="${2:?usage: $0 <godot-tag> <termux-packages-dir>}"
VERSION="${TAG%-stable}"

SRC="$TP/x11-packages/godot"
DST="$TP/x11-packages/godot-nouid"
[ -f "$SRC/build.sh" ] || { echo "ERROR: $SRC/build.sh not found" >&2; exit 1; }

rm -rf "$DST"
cp -r "$SRC" "$DST"
BUILD="$DST/build.sh"

# Build the requested version. If Termux packages a different one, point the
# recipe at our tag; Termux's patches usually still apply across patch
# releases, and the build fails loudly if they don't.
TERMUX_VERSION=$(sed -n 's/^TERMUX_PKG_VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$BUILD")
if [ "$TERMUX_VERSION" != "$VERSION" ]; then
  echo "Termux packages godot $TERMUX_VERSION; building $VERSION instead"
  SHA=$(curl -fsSL "https://github.com/godotengine/godot/archive/refs/tags/$TAG.tar.gz" | sha256sum | cut -d' ' -f1)
  sed -i \
    -e "s|^TERMUX_PKG_VERSION=.*|TERMUX_PKG_VERSION=\"$VERSION\"|" \
    -e "s|^TERMUX_PKG_SHA256=.*|TERMUX_PKG_SHA256=$SHA|" \
    -e '/^TERMUX_PKG_REVISION=/d' \
    "$BUILD"
fi

# Our own package, a drop-in replacement for the stock one. It installs the
# same files (bin/godot etc.), so it conflicts with `godot` rather than
# installing side by side.
sed -i \
  -e '/^TERMUX_PKG_AUTO_UPDATE=/d' \
  -e '/^TERMUX_PKG_UPDATE_VERSION_REGEXP=/d' \
  -e 's|^TERMUX_PKG_DESCRIPTION="\(.*\)"$|TERMUX_PKG_DESCRIPTION="\1 (No-UID build: .uid files off by default)"|' \
  -e 's|^TERMUX_PKG_HOMEPAGE=.*|TERMUX_PKG_HOMEPAGE=https://github.com/rafaismyname/godot-no-uids|' \
  -e 's|^TERMUX_PKG_MAINTAINER=.*|TERMUX_PKG_MAINTAINER="@rafaismyname"|' \
  "$BUILD"
cat >> "$BUILD" <<'EOF'

# --- godot-no-uids additions ---
TERMUX_PKG_CONFLICTS="godot"
TERMUX_PKG_REPLACES="godot"
TERMUX_PKG_PROVIDES="godot"

# Runs after the *.patch files (including zz-no-uid.patch) are applied.
termux_step_pre_configure() {
	local f=editor/register_editor_types.cpp
	sed -i 's|GLOBAL_DEF("editor/resource/generate_uid_files", true)|GLOBAL_DEF("editor/resource/generate_uid_files", false)|' "$f"
	if ! grep -q 'GLOBAL_DEF("editor/resource/generate_uid_files", false)' "$f"; then
		termux_error_exit "Could not force generate_uid_files to false; PR #100973 may have changed."
	fi
}

# Keep the `godot-nouid` command that earlier releases installed.
termux_step_post_make_install() {
	ln -sf godot "$TERMUX_PREFIX/bin/godot-nouid"
}
EOF

# Sorted last, so it applies on top of Termux's own patches.
curl -fsSL https://github.com/godotengine/godot/pull/100973.diff -o "$DST/zz-no-uid.patch"

echo "Prepared $DST (godot $VERSION + No-UID patch)"
