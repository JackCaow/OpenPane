# Publish OpenPane

## Android Mini

[Mini](../android/mini/README.md) has its own `mini-vX.Y.Z` tags and GitHub
Release assets. These tags skip the Full SDK publishing workflow. Leave
GitHub's Latest marker on Full so existing download links remain stable.

1. Update the version, download links and measured AAR size in the root README
   and both Mini guides. Run the [device tests](../android/mini/README.md#instrumentation-smoke-test)
   and build the Kotlin example in a separate app. Commit the reviewed changes.
2. From a clean checkout at the release commit, build and verify the artifacts.
   Use a new output directory for each version.

```sh
set -e
version=0.1.0
tag="mini-v$version"
name="openpane-mini-$version"
out="dist/$tag"
test -z "$(git status --porcelain)"
mkdir -p dist
mkdir "$out"
(cd android && ./gradlew -PminiOnly :mini:clean :mini:assembleRelease :mini:checkMiniSize)
cp android/mini/build/outputs/aar/mini-release.aar "$out/$name.aar"
git archive --format=zip -o "$out/$name-sources.jar" HEAD:android/mini/src/main/java
cp LICENSE "$out/"
git rev-parse HEAD > "$out/SOURCE_COMMIT"
(cd "$out" && shasum -a 256 "$name.aar" "$name-sources.jar" LICENSE SOURCE_COMMIT > SHA256SUMS &&
  shasum -a 256 -c SHA256SUMS)
```

3. Push the reviewed commit to `main`. Tag that commit with `git tag -a "$tag" -m "OpenPane Mini $version for Android"`
   and push `refs/tags/$tag` to `origin`. Check the tag target before publishing.
4. Publish with `gh release create "$tag" "$out"/* --verify-tag --latest=false --title "OpenPane Mini $version for Android" --notes-file dist/mini-notes.md`
   after preparing the release notes. Download the assets into an empty directory,
   verify `SHA256SUMS`, and confirm `SOURCE_COMMIT` matches the tagged commit.

## Full SDK

A single `vX.Y.Z` tag releases the same version for every Full SDK platform.
Prepare the ARM64 SDK archives before pushing the tag. GitHub Actions checks
the commit, versions, and checksums before publishing.

| SDK | Published by the tag |
| --- | --- |
| iOS | SwiftPM archives, the CocoaPods ZIP, and `OpenPane.podspec` on GitHub Releases |
| macOS | The CocoaPods ZIP and `OpenPaneMacOS.podspec` on the same GitHub Release |
| Android | JitPack runtime, FFI, and preview AARs; Maven Central when enabled |
| Flutter | `openpane` on pub.dev after the matching JitPack coordinates pass verification |

JitPack imports the existing AARs byte for byte and rewrites their Maven
coordinates. Both CocoaPods specs can be installed with `:podspec` from the
versioned GitHub Release. The standalone `macos-v0.1.0` release remains
available at its original URLs.

## Prepare and validate a release

1. Set the same version in `flutter/packages/openpane/pubspec.yaml`,
   `flutter/packages/openpane/android/build.gradle`, both `Package.swift`
   files, `OpenPane.podspec`, and `OpenPaneMacOS.podspec`. Update the Flutter
   changelog and the versioned install examples in the README files.
2. Use the existing staged LibreOfficeKit runtime if it matches the release
   and its minimum OS version. The [runtime build instructions](../README.md)
   cover engine changes. The Android stage must target API 29 or earlier and
   contain `UPSTREAM-LICENSE.txt` and `UPSTREAM-NOTICE.txt`.
3. Build the release archives from that checkout. Prepare `dist/macos-sdk`
   using the [macOS packaging instructions](../macos/README.md#build-the-sdk),
   or reuse the matching stage if the macOS SDK and runtime are unchanged.

   ```sh
   scripts/package-apple-sdk.sh dist/apple-ios15
   scripts/package-android-sdk.sh runtime/android-api29 dist/android
   mkdir -p dist/prepared
   cp dist/apple-ios15/*.zip dist/android/OpenPaneMaven.zip dist/prepared/
   ditto -c -k --sequesterRsrc dist/macos-sdk dist/prepared/OpenPaneMacOSCocoaPods.zip
   (cd dist/prepared && shasum -a 256 *.zip > SHA256SUMS)
   ```

4. Copy the Apple archive digests into the root and Flutter `Package.swift`
   files. Set the checksum in each `.podspec` to the digest of its CocoaPods
   archive. Commit and push the release inputs. Record that commit and verify
   the bundle. In the example below, replace `0.1.5` with your release version.

   ```sh
   VERSION=0.1.5
   git rev-parse HEAD > dist/prepared/SOURCE_COMMIT
   python3 scripts/verify-release-artifacts.py dist/prepared "$VERSION"
   gh release create "runtime-v$VERSION" --draft --target "$(git rev-parse HEAD)" \
     --title "Prepared runtime $VERSION" dist/prepared/*
   gh workflow run release.yml --ref "$(git branch --show-current)" -f version="$VERSION"
   ```

5. After validation succeeds, push the version tag for that exact commit.
   The tag run publishes both CocoaPods specs and the SDK archives before
   requesting the matching JitPack coordinates. The pub.dev job waits for
   those coordinates.

   ```sh
   git tag "v$VERSION" "$(cat dist/prepared/SOURCE_COMMIT)"
   git push origin "refs/tags/v$VERSION"
   ```

Keep the versioned source and build scripts accessible for every shipping
runtime. The release archives carry the third-party notices. The runtime
bundles carry the selected LibreOffice license and notice files. See
[third-party notices](../THIRD_PARTY_NOTICES.md) for the upstream source and
font source links.

## Enable the registries

### Maven Central

Verify `io.github.jackcaow` in Central Portal, obtain a publishing token and
register the artifact-signing public key. Set these secrets on the GitHub
environment `maven-central`:

- `CENTRAL_USERNAME` and `CENTRAL_PASSWORD` from Central Portal
- `CENTRAL_GPG_KEY` with the armored signing private key
- `CENTRAL_GPG_PASSPHRASE` with the key passphrase, if used

Set the repository variable `OPENPANE_MAVEN_CENTRAL=true` to enable this job.
It signs and publishes `openpane-runtime`, `openpane-ffi`, and
`openpane-preview` together. If a submission is still in progress, check the
deployment ID logged by the job before retrying.

### pub.dev

After the first version's Apple release assets and JitPack coordinates are
public, sign in as the package owner and publish from
`flutter/packages/openpane` once with `flutter pub publish`. In the package's
Admin tab, enable GitHub publishing for `JackCaow/OpenPane` with tag pattern
`v{{version}}` and environment `pub.dev`. Set the GitHub repository variable
`OPENPANE_PUB_AUTOMATED=true` for subsequent tags. The workflow uses OIDC and
waits for the matching Android dependencies to resolve.

See [pub.dev automated publishing](https://dart.dev/tools/pub/automated-publishing)
and [Central Portal publishing](https://central.sonatype.org/publish/publish-portal-api/).
