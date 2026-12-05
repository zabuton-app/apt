#!/usr/bin/env bash
# Rebuild and publish the RPM repository metadata when an app's latest stable
# release has an .rpm the metadata does not list yet.
#
# Needs: gh (GH_TOKEN), jq, createrepo_c, gpg with the signing key.
# Env: APPS (space-separated repositories in zabuton-app), FORCE=true to
# rebuild even when the metadata is current, DRY_RUN=true to build without
# uploading.
set -euo pipefail

OWNER=zabuton-app
REPO="$OWNER/packages"
# dnf and zypper read <baseurl>/repodata/repomd.xml. With the baseurl
# https://github.com/$REPO/releases/download/, that is this release's assets.
TAG=repodata
# Package locations are relative to the baseurl, and lead back to
# https://github.com/$OWNER/<app>/releases/download/<tag>/<file>. xml:base
# would be cleaner, but zypper ignores it.
PREFIX=../../../

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root="$work/root" # mirrors https://github.com/$OWNER/
out="$work/out"
mkdir -p "$root" "$out"

declare -a wanted=()
for app in ${APPS:?}; do
  release=$(gh api "repos/$OWNER/$app/releases/latest")
  tag=$(jq -r .tag_name <<<"$release")
  rpms=$(jq -r '.assets[] | select(.name | endswith("-x86_64.rpm")) | .name' <<<"$release")
  if [[ -z "$rpms" ]]; then
    echo "::notice::$app $tag has no x86_64 .rpm; skipping"
    continue
  fi
  for rpm in $rpms; do
    wanted+=("$app/releases/download/$tag/$rpm")
  done
done
if [[ ${#wanted[@]} -eq 0 ]]; then
  echo "No app has an .rpm yet; nothing to publish."
  exit 0
fi

# What the published metadata lists, read from its primary.xml.gz.
listed=""
if gh release download "$TAG" -R "$REPO" -p repomd.xml -D "$work/current" 2>/dev/null; then
  primary=$(grep -o 'href="repodata/[^"]*-primary.xml.gz"' "$work/current/repomd.xml" | sed 's|href="repodata/||; s|"$||')
  if gh release download "$TAG" -R "$REPO" -p "$primary" -D "$work/current" 2>/dev/null; then
    listed=$(zcat "$work/current/$primary" | grep -o '<location href="[^"]*"' |
      sed "s|<location href=\"$PREFIX||; s|\"$||" | sort)
  fi
fi
want_sorted=$(printf '%s\n' "${wanted[@]}" | sort)
if [[ "$listed" == "$want_sorted" && "${FORCE:-false}" != true ]]; then
  echo "The metadata is current:"
  echo "$listed"
  exit 0
fi

for path in "${wanted[@]}"; do
  app=${path%%/*}
  tag=$(cut -d/ -f4 <<<"$path")
  name=${path##*/}
  mkdir -p "$root/${path%/*}"
  gh release download "$tag" -R "$OWNER/$app" -p "$name" -D "$root/${path%/*}"
  # Check the download against the digest GitHub recorded at upload.
  digest=$(gh api "repos/$OWNER/$app/releases/tags/$tag" \
    -q ".assets[] | select(.name == \"$name\") | .digest")
  echo "${digest#sha256:}  $root/$path" | sha256sum -c -
done

createrepo_c --quiet --no-database --general-compress-type gz --location-prefix "$PREFIX" \
  --outputdir "$out" "$root"
md="$out/repodata"
gpg --batch --yes --armor --detach-sign -o "$md/repomd.xml.asc" "$md/repomd.xml"
# zypper offers to import the key it finds next to repomd.xml.
gpg --batch --yes --armor --export -o "$md/repomd.xml.key"

echo "New metadata:"
zcat "$md"/*-primary.xml.gz | grep -oE '<(name|version|location) [^>]*>|<name>[^<]*</name>'
if [[ "${DRY_RUN:-false}" == true ]]; then
  cp -R "$md" "${DRY_RUN_OUT:-./repodata-out}"
  exit 0
fi

if ! gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" -R "$REPO" --title "RPM repository metadata" \
    --notes "The signed RPM repository metadata. It is replaced automatically; see the README to add the repository." \
    --latest=false
fi
old=$(gh release view "$TAG" -R "$REPO" --json assets -q '.assets[].name')
# The data files first and the signed repomd.xml last, so a client that reads
# the new repomd.xml finds the files it names. The data files have content
# hashes in their names, so they never overwrite each other.
mapfile -t data < <(find "$md" -name '*.xml.gz')
gh release upload "$TAG" -R "$REPO" --clobber "${data[@]}"
gh release upload "$TAG" -R "$REPO" --clobber "$md/repomd.xml" "$md/repomd.xml.asc" "$md/repomd.xml.key"
for name in $old; do
  if [[ "$name" == *.xml.gz && ! -e "$md/$name" ]]; then
    gh release delete-asset "$TAG" "$name" -R "$REPO" --yes
  fi
done
