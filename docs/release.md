# Publish OpenPane

A version tag publishes the prepared ARM64 runtime to GitHub Releases and
triggers JitPack. SwiftPM and CocoaPods use the checksummed archives on GitHub
Releases. Flutter uses the runtime XCFramework on iOS and the JitPack AARs on
Android. JitPack imports the existing AARs byte for byte and rewrites only
their Maven coordinates.

## Prepare and validate a release

1. Set the same version in `flutter/packages/openpane/pubspec.yaml`,
   `flutter/packages/openpane/android/build.gradle`, both `Package.swift`
   files, and `OpenPane.podspec`. Update the Flutter changelog.
2. Use the existing staged LibreOfficeKit runtime if it matches the release
   and its minimum OS version. The [runtime build instructions](../README.md)
   cover engine changes. The Android stage must target API 29 or earlier and
   contain `UPSTREAM-LICENSE.txt` and `UPSTREAM-NOTICE.txt`.
3. Build the release archives from that checkout.

   ```sh
   scripts/package-apple-sdk.sh dist/apple-ios15
   scripts/package-android-sdk.sh runtime/android-api29 dist/android
   mkdir -p dist/prepared
   cp dist/apple-ios15/*.zip dist/android/OpenPaneMaven.zip dist/prepared/
   (cd dist/prepared && shasum -a 256 *.zip > SHA256SUMS)
   ```

4. Copy the Apple archive digests into the root and Flutter `Package.swift`
   files, and the CocoaPods archive digest into `OpenPane.podspec`. Commit
   and push the release inputs. Record that commit and verify the bundle.

   ```sh
   VERSION=0.1.4
   git rev-parse HEAD > dist/prepared/SOURCE_COMMIT
   python3 scripts/verify-release-artifacts.py dist/prepared "$VERSION"
   gh release create "runtime-v$VERSION" --draft --target "$(git rev-parse HEAD)" \
     --title "Prepared runtime $VERSION" dist/prepared/*
   gh workflow run release.yml -f version="$VERSION"
   ```

5. After the manual validation succeeds, push the version tag for that exact
   commit. The tag run publishes the Apple and Android archives to GitHub
   Releases before requesting the matching JitPack coordinates. The GitHub job for
   pub.dev waits for those coordinates.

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
