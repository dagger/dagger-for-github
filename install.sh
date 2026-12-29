#!/usr/bin/env bash
set -euo pipefail

prefix_dir=${RUNNER_TEMP:-/usr/local}
if [[ ! -d "$prefix_dir" || ! -w "$prefix_dir" ]]; then
  prefix_dir=$(mktemp -d)
fi
bin_dir="$prefix_dir/bin"
printf '%s\n' "$bin_dir" >> "$GITHUB_PATH"

version=${INPUT_VERSION:-latest}
if [[ "$version" != latest && "$version" != v* ]]; then
  version="v$version"
fi
commit=${INPUT_COMMIT:-}

repo=github.com/dagger/dagger
authenticated=false
if [[ -z "$commit" && -n "${GH_TOKEN:-}" ]]; then
  if command -v gh >/dev/null; then
    authenticated=true
    if [[ "$version" == latest ]]; then
      version=$(gh release view --repo "$repo" --json tagName --jq .tagName)
    fi
  else
    echo '::warning::GitHub CLI not found; falling back to dl.dagger.io for the Dagger install'
  fi
fi

if [[ -z "$commit" ]] && command -v dagger >/dev/null &&
   installed=$(dagger version | awk '$1 == "dagger" || $1 == "version:" { print $2; exit }'); then
  if [[ "$version" == latest ]]; then
    latest=$(curl -fsSL https://dl.dagger.io/dagger/versions/latest)
  else
    latest=$version
  fi
  if [[ -n "$installed" && "${installed#v}" == "${latest#v}" ]]; then
    echo "dagger $installed is already installed, skipping installation"
    exit 0
  fi
fi

echo '::group::Installing dagger'
if [[ "$authenticated" == true ]]; then
  case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    MINGW*|MSYS*|CYGWIN*) os=windows ;;
    *) echo "Unsupported operating system: $(uname -s)" >&2; exit 1 ;;
  esac
  case "$(uname -m)" in
    x86_64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    armv7*) arch=armv7 ;;
    *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
  esac
  if [[ "$os" == windows ]]; then
    archive="dagger_${version}_${os}_${arch}.zip"
    binary=dagger.exe
  else
    archive="dagger_${version}_${os}_${arch}.tar.gz"
    binary=dagger
  fi

  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' EXIT
  cd "$tmpdir"
  gh release download "$version" --repo "$repo" --pattern "$archive" --pattern checksums.txt
  checksum=$(awk -v file="$archive" '$2 == file { print }' checksums.txt)
  if command -v sha256sum >/dev/null; then
    sha256sum -c <<< "$checksum"
  else
    shasum -a 256 -c <<< "$checksum"
  fi
  if [[ "$os" == windows ]]; then
    unzip -q "$archive" "$binary"
  else
    tar -xzf "$archive" "$binary"
  fi
  mkdir -p "$bin_dir"
  install -m 0755 "$binary" "$bin_dir/$binary"
else
  curl -fsSL https://dl.dagger.io/dagger/install.sh | \
    GH_TOKEN='' GITHUB_TOKEN='' BIN_DIR="$bin_dir" DAGGER_VERSION="$version" DAGGER_COMMIT="$commit" sh
fi
echo '::endgroup::'
