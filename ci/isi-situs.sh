#!/bin/sh
# Fill the version, size (MB) and SHA-256 of a release into site/index.html. Used by pages.yml.
# Needs gh. GITHUB_REPOSITORY is owner/name; VERSION is a tag, or empty for the latest stable release.
set -eu
api="repos/$GITHUB_REPOSITORY/releases"
[ -n "${VERSION:-}" ] || VERSION=$(gh api "$api/latest" --jq .tag_name)
printf '%s' "$VERSION" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$' || { echo "invalid version '$VERSION'" >&2; exit 1; }
img="ruztpi-os-pi1-$VERSION.img.gz"
set -- $(gh api "$api/tags/$VERSION" --jq ".assets[] | select(.name == \"$img\") | \"\(.size) \(.digest)\"")
[ $# = 2 ] || { echo "$img is not attached to release $VERSION" >&2; exit 1; }
sum=${2#sha256:}
[ "${#sum}" = 64 ] || { echo "no SHA-256 for $img" >&2; exit 1; }
sed -i "s/@VERSION@/$VERSION/g; s/@SIZE@/$((($1 + 500000) / 1000000))/g; s/@SHA256@/$sum/g" site/index.html
if grep -n '@[A-Z0-9]*@' site/index.html; then echo "placeholder left on the page" >&2; exit 1; fi
echo "site: $VERSION, $1 bytes, $sum"
