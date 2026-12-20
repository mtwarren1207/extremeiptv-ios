# Third-party code used by the app (installed by CocoaPods during the build).
# MobileVLCKit = VLC's player engine for iPhone, used for streams Apple's player can't play (.ts, .mkv, .avi).
platform :ios, '18.0'

target 'ExtremeIPTV' do
  use_frameworks!
  pod 'MobileVLCKit', '~> 3.7'
end

post_install do |installer|
  installer.pods_project.targets.each do |t|
    t.build_configurations.each do |c|
      c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
    end
  end
end
