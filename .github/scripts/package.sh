#!/usr/bin/env bash
# Packages a built binary of Highlevel as a release carries it, in dist/: an
# archive named for the tag and the target, holding the binary and the
# notices (a .zip for Windows, a .tar.gz otherwise), and its SHA-256 sum.
# The release workflow packages with it, and the install tests too, so that
# they install what a release holds.
#
#   .github/scripts/package.sh <target> <tag> <binary>
set -euo pipefail

target=$1
tag=$2
binary=$3
name="highlevel-$tag-$target"

rm -rf "dist/$name"
mkdir -p "dist/$name"
cp README.md CHANGELOG.md LICENSE THIRD-PARTY-NOTICES.md "dist/$name/"
cd dist
case $target in
    *windows*)
        cp "../$binary" "$name/highlevel.exe"
        archive="$name.zip"
        7z a -tzip "$archive" "$name" > /dev/null
        ;;
    *)
        cp "../$binary" "$name/highlevel"
        chmod 755 "$name/highlevel"
        archive="$name.tar.gz"
        tar -czf "$archive" "$name"
        ;;
esac
if command -v sha256sum > /dev/null; then
    sha256sum "$archive" > "$archive.sha256"
else
    shasum -a 256 "$archive" > "$archive.sha256"
fi
rm -rf "$name"
echo "dist/$archive"
