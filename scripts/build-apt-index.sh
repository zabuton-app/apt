#!/usr/bin/env bash
# Rebuild and publish the APT index when an app's latest stable release has a
# .deb the index does not list yet.
#
# Needs: gh (GH_TOKEN), apt-ftparchive (apt-utils), gpg with the signing key.
# Env: APPS (space-separated repositories in zabuton-app), FORCE=true to
# rebuild even when the index is current, DRY_RUN=true to build without
# uploading.
set -euo pipefail

OWNER=zabuton-app
INDEX_REPO="$OWNER/packages"
INDEX_TAG=index
# apt compares Suite with the directory in the source line; without it, it
# warns "Conflicting distribution".
SUITE="packages/releases/download/$INDEX_TAG/"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root="$work/root" # mirrors https://github.com/$OWNER/
out="$work/out"
mkdir -p "$root" "$out"

# The .deb each app's latest stable release has, as Filename paths that
# resolve against https://github.com/$OWNER/.
declare -a wanted=() dirs=()
for app in ${APPS:?}; do
  release=$(gh api "repos/$OWNER/$app/releases/latest")
  tag=$(jq -r .tag_name <<<"$release")
  debs=$(jq -r '.assets[] | select(.name | endswith("-amd64.deb")) | .name' <<<"$release")
  if [[ -z "$debs" ]]; then
    echo "::warning::$app $tag has no amd64 .deb; skipping"
    continue
  fi
  for deb in $debs; do
    wanted+=("$app/releases/download/$tag/$deb")
  done
  dirs+=("$app/releases/download/$tag")
done
if [[ ${#wanted[@]} -eq 0 ]]; then
  echo "::error::no .deb found in any app"
  exit 1
fi

listed=$(gh release download "$INDEX_TAG" -R "$INDEX_REPO" -p Packages -O - 2>/dev/null |
  sed -n 's/^Filename: //p' | sort || true)
want_sorted=$(printf '%s\n' "${wanted[@]}" | sort)
if [[ "$listed" == "$want_sorted" && "${FORCE:-false}" != true ]]; then
  echo "The index is current:"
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

(cd "$root" && for d in "${dirs[@]}"; do apt-ftparchive packages "$d"; done) >"$out/Packages"
gzip -9nk "$out/Packages"
(cd "$out" && apt-ftparchive \
  -o APT::FTPArchive::Release::Origin=Zabuton \
  -o APT::FTPArchive::Release::Label=Zabuton \
  -o APT::FTPArchive::Release::Suite="$SUITE" \
  -o APT::FTPArchive::Release::Description="Zabuton apps" \
  release . >"$work/Release")
mv "$work/Release" "$out/Release"
gpg --batch --yes --clearsign -o "$out/InRelease" "$out/Release"
gpg --batch --yes --armor --detach-sign -o "$out/Release.gpg" "$out/Release"

echo "New index:"
grep -E '^(Package|Version|Filename):' "$out/Packages"
if [[ "${DRY_RUN:-false}" == true ]]; then
  cp -R "$out" "${DRY_RUN_OUT:-./index-out}"
  exit 0
fi

if ! gh release view "$INDEX_TAG" -R "$INDEX_REPO" >/dev/null 2>&1; then
  gh release create "$INDEX_TAG" -R "$INDEX_REPO" --title "APT index" \
    --notes "The signed APT index. It is replaced automatically; see the README to add the repository." \
    --latest
fi
# The lists first and the signed Release last, so a client that reads the
# new Release finds lists that match it.
gh release upload "$INDEX_TAG" -R "$INDEX_REPO" --clobber "$out/Packages" "$out/Packages.gz"
gh release upload "$INDEX_TAG" -R "$INDEX_REPO" --clobber "$out/Release" "$out/Release.gpg" "$out/InRelease"
