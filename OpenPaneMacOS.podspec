Pod::Spec.new do |s|
  s.name = 'OpenPaneMacOS'
  s.version = '0.1.0'
  s.summary = 'Native Office and PDF previews for macOS.'
  s.homepage = 'https://github.com/JackCaow/OpenPane'
  s.license = { :type => 'Apache-2.0', :file => 'LICENSE' }
  s.author = 'JackCaow'
  s.platform = :osx, '12.0'
  # Version 0.1.0 shipped before the macOS SDK joined the shared release.
  release_tag = s.version.to_s == '0.1.0' ? 'macos-v0.1.0' : "v#{s.version}"
  s.source = {
    :http => "https://github.com/JackCaow/OpenPane/releases/download/#{release_tag}/OpenPaneMacOSCocoaPods.zip",
    :sha256 => '8651a228cb27daad79cfc4b41b630e63c58c35e485693375045718a312ced5c1'
  }
  s.vendored_frameworks = 'OpenPaneMacOS.xcframework'
  s.preserve_paths = 'OpenPaneLibreOffice.app', 'THIRD_PARTY_NOTICES.md'
  s.pod_target_xcconfig = { 'EXCLUDED_ARCHS[sdk=macosx*]' => 'x86_64' }
end
