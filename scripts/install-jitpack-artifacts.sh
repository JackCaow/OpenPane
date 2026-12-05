#!/usr/bin/env bash
set -euo pipefail

tag="${VERSION:?JitPack must provide the release tag}"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
version="${tag#v}"
expected_version=$(awk '$1 == "version:" {print $2}' flutter/packages/openpane/pubspec.yaml)
test "$version" = "$expected_version"

release="https://github.com/JackCaow/OpenPane/releases/download/$tag"
output=build/jitpack
mkdir -p "$output"
curl --fail --silent --show-error --location --retry 3 --max-time 180 \
  --output "$output/OpenPaneMaven.zip" "$release/OpenPaneMaven.zip"
curl --fail --silent --show-error --location --retry 3 --max-time 30 \
  --output "$output/SHA256SUMS" "$release/SHA256SUMS"
(
  cd "$output"
  awk '$2 == "OpenPaneMaven.zip" {print}' SHA256SUMS | sha256sum --check
)
python3 scripts/stage-jitpack-artifacts.py \
  "$output/OpenPaneMaven.zip" "$output/repository" "$tag"
repository="$HOME/.m2/repository/com/github/JackCaow"
mkdir -p "$repository"
cp -R "$output/repository/com/github/JackCaow/OpenPane" "$repository/"
