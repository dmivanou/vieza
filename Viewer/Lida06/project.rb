require 'xcodeproj'

root = File.dirname(File.expand_path(__FILE__))
project_path, resources_path = ARGV.map { |path| File.expand_path(path) }
project = Xcodeproj::Project.new(project_path)
target = project.new_target(:application, 'LidaViewer', :ios, '18.0')
sources = project.main_group.new_group('Sources', root)
Dir.glob(File.join(root, '*.swift')).sort.each do |path|
  target.source_build_phase.add_file_reference(sources.new_file(File.basename(path)))
end
resources = project.main_group.new_group('Resources', resources_path)
Dir.children(resources_path).sort.each do |name|
  target.resources_build_phase.add_file_reference(resources.new_file(name))
end
target.build_configurations.each do |config|
  config.build_settings.merge!({
    'CODE_SIGNING_ALLOWED' => 'NO',
    'SUPPORTED_PLATFORMS' => 'iphonesimulator',
    'PRODUCT_BUNDLE_IDENTIFIER' => 'by.dima.vieza.lida06.viewer',
    'SWIFT_VERSION' => '6.0',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'INFOPLIST_KEY_CFBundleDisplayName' => 'Лида 06',
    'INFOPLIST_KEY_UIApplicationSceneManifest_Generation' => 'YES',
    'INFOPLIST_KEY_UILaunchScreen_Generation' => 'YES',
    'INFOPLIST_KEY_UISupportedInterfaceOrientations' => 'UIInterfaceOrientationPortrait',
    'TARGETED_DEVICE_FAMILY' => '1',
    'MARKETING_VERSION' => '0.6',
    'CURRENT_PROJECT_VERSION' => '6'
  })
end
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.set_launch_target(target)
project.save
scheme.save_as(project_path, target.name, true)
