#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 5 ] || [ "$#" -gt 6 ]; then
  echo "usage: $0 <version> <sha_macos_arm64> <sha_macos_x86_64> <sha_linux_arm64> <sha_linux_x86_64> [repo]" >&2
  exit 2
fi

version="$1"
sha_macos_arm64="$2"
sha_macos_x86_64="$3"
sha_linux_arm64="$4"
sha_linux_x86_64="$5"
repo="${6:-danielroe/hotfoot}"

case "$version" in
  *[!0-9A-Za-z.+-]*|"")
    echo "invalid version: $version" >&2
    exit 2
    ;;
esac

for sha in "$sha_macos_arm64" "$sha_macos_x86_64" "$sha_linux_arm64" "$sha_linux_x86_64"; do
  if ! printf '%s' "$sha" | grep -Eq '^[0-9a-f]{64}$'; then
    echo "invalid sha256: $sha" >&2
    exit 2
  fi
done

base_url="https://github.com/${repo}/releases/download/v${version}"

cat <<EOF
class Hotfoot < Formula
  desc "Fast git client for Rex and any terminal"
  homepage "https://github.com/${repo}"
  version "${version}"
  license "MIT"

  on_macos do
    on_arm do
      url "${base_url}/hotfoot-${version}-macos-arm64.tar.gz"
      sha256 "${sha_macos_arm64}"
    end

    on_intel do
      url "${base_url}/hotfoot-${version}-macos-x86_64.tar.gz"
      sha256 "${sha_macos_x86_64}"
    end
  end

  on_linux do
    on_arm do
      url "${base_url}/hotfoot-${version}-linux-arm64.tar.gz"
      sha256 "${sha_linux_arm64}"
    end

    on_intel do
      url "${base_url}/hotfoot-${version}-linux-x86_64.tar.gz"
      sha256 "${sha_linux_x86_64}"
    end
  end

  def install
    bin.install "hotfoot"
    pkgshare.install "rex" if File.exist?("rex/init.lua")
  end

  def caveats
    <<~EOS
      To use hotfoot as a Rex block plugin, copy the sample config into your Rex config:
        #{opt_pkgshare}/rex/init.lua
    EOS
  end

  test do
    assert_match "hotfoot #{version}", shell_output("#{bin}/hotfoot --version")
  end
end
EOF
