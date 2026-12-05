# Zabuton package repositories

APT and RPM repositories for the [Zabuton apps](https://github.com/zabuton-app) on x86-64 Linux. They hold [Meguri](https://github.com/zabuton-app/meguri) for now.

## Debian and Ubuntu (APT)

Add the signing key and the repository once:

```bash
curl -fsSL https://raw.githubusercontent.com/zabuton-app/packages/main/zabuton-archive-keyring.gpg \
  | sudo tee /usr/share/keyrings/zabuton-archive-keyring.gpg >/dev/null
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/zabuton-archive-keyring.gpg] https://github.com/zabuton-app/ packages/releases/download/index/" \
  | sudo tee /etc/apt/sources.list.d/zabuton.list
sudo apt update
sudo apt install meguri
```

New versions then come with `sudo apt update && sudo apt upgrade`.

To remove it:

```bash
sudo apt remove meguri
sudo rm /etc/apt/sources.list.d/zabuton.list /usr/share/keyrings/zabuton-archive-keyring.gpg
```

## Fedora (dnf)

```bash
sudo curl -fsSL -o /etc/yum.repos.d/zabuton.repo https://raw.githubusercontent.com/zabuton-app/packages/main/zabuton.repo
sudo dnf install meguri
```

dnf asks once to import the signing key. New versions then come with `sudo dnf upgrade`. To remove it: `sudo dnf remove meguri`, then delete `/etc/yum.repos.d/zabuton.repo`.

## openSUSE (zypper)

```bash
sudo zypper addrepo https://raw.githubusercontent.com/zabuton-app/packages/main/zabuton.repo
sudo zypper install meguri
```

zypper asks once to trust the signing key. New versions then come with `sudo zypper update`. To remove it: `sudo zypper remove meguri`, then `sudo zypper removerepo zabuton`.

## The signing key

Both repositories are signed with the same key, kept only for them. Its fingerprint is `A7B3B3EE414CD7CBEE6F9D3CC11EB6CD8CFDACFF`. To check it:

```bash
gpg --show-keys /usr/share/keyrings/zabuton-archive-keyring.gpg   # APT
curl -fsSL https://raw.githubusercontent.com/zabuton-app/packages/main/zabuton-archive-key.asc | gpg --show-keys   # RPM
```

## How it works

- The packages stay in each app's releases. This repository holds only the signed indexes, as release assets:
  - APT: the [`index`](https://github.com/zabuton-app/packages/releases/tag/index) release (`InRelease`, `Release`, `Packages`). Each `Filename` is relative to `https://github.com/zabuton-app/`, for example `meguri/releases/download/v0.17.0/Meguri-0.17.0-linux-amd64.deb`.
  - RPM: the [`repodata`](https://github.com/zabuton-app/packages/releases/tag/repodata) release (`repomd.xml`, its signature and the `*.xml.gz` files), so the `baseurl` is `https://github.com/zabuton-app/packages/releases/download/`. Each package location is relative to it, `../../../meguri/releases/download/…`. zypper ignores `xml:base`, so it is not used.
- The [Update indexes](.github/workflows/update-indexes.yml) workflow runs every hour and can be run by hand. When an app's latest stable release has a package an index does not list, [`build-apt-index.sh`](scripts/build-apt-index.sh) or [`build-rpm-repodata.sh`](scripts/build-rpm-repodata.sh) downloads it, checks it against the digest GitHub recorded, rebuilds and signs the index, and replaces the assets. Only the latest version of each app is listed, and pre-releases are skipped. To add an app, add its repository name to `APPS` in the workflow.
- The RPM metadata is signed (`repo_gpgcheck=1`) and holds each package's checksum, so the packages themselves are not signed (`gpgcheck=0`).
- A new version reaches the repositories up to an hour after it is published. Right after the assets are replaced, GitHub may serve the old files for a minute or two.
- The secret key is the `APT_SIGNING_KEY` secret.
