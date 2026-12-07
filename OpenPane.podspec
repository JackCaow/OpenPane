Pod::Spec.new do |s|
  s.name = 'OpenPane'
  s.version = '0.1.6'
  s.summary = 'Native Office and PDF previews for iOS.'
  s.homepage = 'https://github.com/JackCaow/OpenPane'
  s.license = { :type => 'Apache-2.0', :file => 'LICENSE' }
  s.author = 'JackCaow'
  s.platform = :ios, '15.0'
  s.source = {
    :http => "https://github.com/JackCaow/OpenPane/releases/download/v#{s.version}/OpenPaneCocoaPods.zip",
    :sha256 => '5599d21dcf19bd2628d1800a0925a41505b423284cf24a7726a77b4895a1dfef'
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
