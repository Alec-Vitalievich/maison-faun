require 'xcodeproj'
p = Xcodeproj::Project.new('/tmp/faun/Flows.xcodeproj')
t = p.new_target(:ui_test_bundle, 'Flows', :ios, '17.0')
t.add_file_references([p.new_file(File.expand_path('ci/Flows.swift'))])
t.build_configurations.each { |c| c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER' => 'test.faun.flows', 'GENERATE_INFOPLIST_FILE' => 'YES', 'SWIFT_VERSION' => '5.0', 'CODE_SIGNING_ALLOWED' => 'NO', 'TARGETED_DEVICE_FAMILY' => '1') }
p.save
s = Xcodeproj::XCScheme.new
s.add_build_target(t); s.add_test_target(t)
s.save_as(p.path, 'Flows', true)
