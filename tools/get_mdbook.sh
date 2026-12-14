#!/usr/bin/env bash
# Pinned mdBook for Linux x86_64. Change both values together.
set -eu

VERSION=0.5.4
SHA256=5222beabd3e37dc5be0d18ff99b79058469354db5c220153a1b92db5ba12be89

dir=$(cd "$(dirname "$0")/.." && pwd)/build/mdbook
if [ -x "$dir/mdbook" ] && [ "$("$dir/mdbook" --version)" = "mdbook v$VERSION" ]; then exit 0; fi

mkdir -p "$dir"
tarball=$dir/mdbook.tar.gz
curl -fsSL --retry 3 -o "$tarball" \
    "https://github.com/rust-lang/mdBook/releases/download/v$VERSION/mdbook-v$VERSION-x86_64-unknown-linux-musl.tar.gz"
echo "$SHA256  $tarball" | sha256sum -c --quiet -
tar -xzf "$tarball" -C "$dir" mdbook
rm "$tarball"
"$dir/mdbook" --version
