# Zabuton APT repository

An APT repository for the [Zabuton apps](https://github.com/zabuton-app) on Debian, Ubuntu and their derivatives (amd64). It holds [Meguri](https://github.com/zabuton-app/meguri) for now.

## Install

Add the signing key and the repository once:

```bash
curl -fsSL https://raw.githubusercontent.com/zabuton-app/apt/main/zabuton-archive-keyring.gpg \
  | sudo tee /usr/share/keyrings/zabuton-archive-keyring.gpg >/dev/null
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/zabuton-archive-keyring.gpg] https://github.com/zabuton-app/ apt/releases/download/index/" \
  | sudo tee /etc/apt/sources.list.d/zabuton.list
sudo apt update
sudo apt install meguri
```

New versions then come with `sudo apt update && sudo apt upgrade`.

The key's fingerprint is `A7B3B3EE414CD7CBEE6F9D3CC11EB6CD8CFDACFF`. To check it:

```bash
gpg --show-keys /usr/share/keyrings/zabuton-archive-keyring.gpg
```

## Remove

```bash
sudo apt remove meguri
sudo rm /etc/apt/sources.list.d/zabuton.list /usr/share/keyrings/zabuton-archive-keyring.gpg
```

## How it works

- The `.deb` files stay in each app's releases. This repository holds only the signed index (`InRelease`, `Release`, `Packages`) as assets of the [`index`](https://github.com/zabuton-app/apt/releases/tag/index) release. Each `Filename` in the index points into an app's releases, relative to `https://github.com/zabuton-app/`.
- The [Update index](.github/workflows/update-index.yml) workflow runs every hour and can be run by hand. When an app's latest stable release has a `.deb` the index does not list, [`scripts/build-index.sh`](scripts/build-index.sh) downloads it, checks it against the digest GitHub recorded, rebuilds and signs the index, and replaces the assets. Only the latest version of each app is listed, and pre-releases are skipped.
- A new version reaches APT up to an hour after it is published. Right after the assets are replaced, GitHub may serve the old index for a minute or two.
- The index is signed with a key kept only for this repository. Its secret key is the `APT_SIGNING_KEY` secret.
