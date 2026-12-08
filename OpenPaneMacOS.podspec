Pod::Spec.new do |s|
  s.name = 'OpenPaneMacOS'
  s.version = '0.1.7'
  s.summary = 'Native Office and PDF previews for macOS.'
  s.homepage = 'https://github.com/JackCaow/OpenPane'
  s.license = { :type => 'Apache-2.0', :file => 'LICENSE' }
  s.author = 'JackCaow'
  s.platform = :osx, '12.0'
  s.source = {
    :http => "https://github.com/JackCaow/OpenPane/releases/download/v#{s.version}/OpenPaneMacOSCocoaPods.zip",
    :sha256 => '5c3fb93ce0787c72932eb8e224faa38b1ed5bd302e0337f50a42d7c95b88a1e6'
  }
  s.vendored_frameworks = 'OpenPaneMacOS.xcframework'
  s.preserve_paths = 'OpenPaneLibreOffice.app', 'THIRD_PARTY_NOTICES.md'
  s.pod_target_xcconfig = { 'EXCLUDED_ARCHS[sdk=macosx*]' => 'x86_64' }
end
