Pod::Spec.new do |s|
  s.name = 'OpenPane'
  s.version = '0.1.1'
  s.summary = 'Native Office and PDF previews for iOS.'
  s.homepage = 'https://github.com/JackCaow/OpenPane'
  s.license = { :type => 'Apache-2.0', :file => 'LICENSE' }
  s.author = 'JackCaow'
  s.platform = :ios, '17.0'
  s.source = {
    :http => "https://github.com/JackCaow/OpenPane/releases/download/v#{s.version}/OpenPaneCocoaPods.zip",
    :sha256 => '2fd4e73989c7ac252f18f0748ad636e645f9ef4527a9d8c5be59fa17187c331b'
  }
  s.default_subspec = 'Preview'

  s.subspec 'Runtime' do |runtime|
    runtime.vendored_frameworks = 'OpenPaneRuntime.xcframework'
  end

  s.subspec 'Preview' do |preview|
    preview.dependency 'OpenPane/Runtime', s.version.to_s
    preview.vendored_frameworks = 'OpenPane.xcframework'
  end
end
