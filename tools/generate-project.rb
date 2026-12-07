require 'xcodeproj'
p = Xcodeproj::Project.new('Vieza.xcodeproj')
app = p.new_target(:application, 'Vieza', :ios, '18.0')
test = p.new_target(:unit_test_bundle, 'ViezaTests', :ios, '18.0')
ui = p.new_target(:ui_test_bundle, 'ViezaUITests', :ios, '18.0')
[test,ui].each { |t| t.add_dependency(app) }
[['App',app],['Tests',test],['UITests',ui]].each do |folder,t|
 group = p.main_group.new_group(folder, folder)
 Dir.glob("#{folder}/**/*.swift").sort.each do |path|
  ref = group.new_file(path.delete_prefix("#{folder}/"))
  t.source_build_phase.add_file_reference(ref)
 end
end
shared = p.main_group.new_group('Lida Water', 'Viewer/Lida06')
app.source_build_phase.add_file_reference(shared.new_file('LakeRenderer.swift'))
resources = p.main_group.new_group('Resources','App/Resources')
Dir.glob('App/Resources/*').each do |path|
  ref = resources.new_file(File.basename(path))
  ref.last_known_file_type = 'folder' if File.directory?(path)
  app.resources_build_phase.add_file_reference(ref)
end
p.targets.each do |t|
 t.build_configurations.each do |c|
  c.build_settings.merge!({'SWIFT_VERSION'=>'5.0','GENERATE_INFOPLIST_FILE'=>'YES','IPHONEOS_DEPLOYMENT_TARGET'=>'18.0','TARGETED_DEVICE_FAMILY'=>'1','CODE_SIGN_STYLE'=>'Automatic','DEVELOPMENT_TEAM'=>'X5L3RQ5ZUS','PRODUCT_BUNDLE_IDENTIFIER'=>"by.dima.vieza.#{t.name.downcase}",'CURRENT_PROJECT_VERSION'=>'17','MARKETING_VERSION'=>'0.2.0','ENABLE_USER_SCRIPT_SANDBOXING'=>'YES'})
 end
end
app.build_configurations.each do |c|
 c.build_settings.merge!({'INFOPLIST_KEY_CFBundleDisplayName'=>'Vieža','INFOPLIST_KEY_UILaunchScreen_Generation'=>'YES','INFOPLIST_KEY_UIApplicationSceneManifest_Generation'=>'YES','INFOPLIST_KEY_UISupportedInterfaceOrientations'=>'UIInterfaceOrientationPortrait','SWIFT_EMIT_LOC_STRINGS'=>'YES','EXCLUDED_SOURCE_FILE_NAMES[sdk=iphoneos*]'=>'Mir-city-art-mobile.usdz Mir-city-art-mobile.sha256'})
end
test.build_configurations.each { |c| c.build_settings.merge!({'TEST_HOST'=>'$(BUILT_PRODUCTS_DIR)/Vieza.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Vieza','BUNDLE_LOADER'=>'$(TEST_HOST)'}) }
ui.build_configurations.each { |c| c.build_settings['TEST_TARGET_NAME']='Vieza' }
profiles = {'Lighting' => [19, 'VIEZA_LIGHTING'], 'Center' => [20, 'VIEZA_CENTER'],
            'Streets' => [21, 'VIEZA_STREETS'], 'Park' => [22, 'VIEZA_PARK'],
            'Water' => [23, 'VIEZA_WATER'], 'Horizon' => [24, 'VIEZA_HORIZON'],
            'Fullscreen' => [25, 'VIEZA_FULLSCREEN'], 'Tabletop' => [26, 'VIEZA_TABLETOP'],
            'Walk' => [27, 'VIEZA_WALK'], 'Destinations' => [28, 'VIEZA_DESTINATIONS'],
            'Nesvizh' => [29, 'VIEZA_NESVIZH_HORIZON'],
            'Atmosphere' => [30, 'VIEZA_NESVIZH_ATMOSPHERE'],
            'Landmarks' => [31, 'VIEZA_NESVIZH_LANDMARKS'],
            'NesvizhWalk' => [32, 'VIEZA_NESVIZH_WALK'],
            'NesvizhCity' => [33, 'VIEZA_NESVIZH_CITY'],
            'NesvizhBase' => [34, 'VIEZA_NESVIZH_BASE'],
            'NesvizhQuarter' => [35, 'VIEZA_NESVIZH_QUARTER'],
            'NesvizhQuarterParking' => [36, 'VIEZA_NESVIZH_QUARTER_PARKING'],
            'MirQuarter' => [37, 'VIEZA_MIR_QUARTER'],
            'NesvizhContext' => [38, 'VIEZA_NESVIZH_CONTEXT'],
            'SceneNavigation' => [39, 'VIEZA_SCENE_NAVIGATION'],
            'SceneRefinement' => [40, 'VIEZA_SCENE_REFINEMENT'],
            'SceneAtmosphere' => [41, 'VIEZA_SCENE_ATMOSPHERE'],
            'SceneRoutes' => [42, 'VIEZA_SCENE_ROUTES'],
            'SceneCourtyard' => [43, 'VIEZA_SCENE_COURTYARD'],
            'Lida' => [45, 'VIEZA_LIDA'],
            'LidaLighting' => [46, 'VIEZA_LIDA_LIGHT'],
            'LidaNight' => [47, 'VIEZA_LIDA_NIGHT'],
            'LidaWest' => [48, 'VIEZA_LIDA_WEST'],
            'LidaQuarter' => [49, 'VIEZA_LIDA_QUARTER'],
            'LidaConnections' => [50, 'VIEZA_LIDA_CONNECTIONS'],
            'LidaCourtyard' => [51, 'VIEZA_LIDA_COURTYARD'],
            'LidaCastleRevision' => [52, 'VIEZA_LIDA_CASTLE_REVISION'],
            'LidaCourtyardFinish' => [53, 'VIEZA_LIDA_COURTYARD_FINISH'],
            'LidaCastleStreet' => [54, 'VIEZA_LIDA_CASTLE_STREET'],
            'LidaChurchSquare' => [55, 'VIEZA_LIDA_CHURCH_SQUARE'],
            'LidaShoreRevision' => [56, 'VIEZA_LIDA_SHORE_REVISION'],
            'LidaCityBlocks' => [57, 'VIEZA_LIDA_CITY_BLOCKS'],
            'BelarusAtlas' => [58, 'VIEZA_BELARUS_ATLAS'],
            'AtlasMiniatures' => [59, 'VIEZA_ATLAS_MINIATURES'],
            'AtlasGeography' => [60, 'VIEZA_ATLAS_GEOGRAPHY'],
            'AtlasPlaces' => [61, 'VIEZA_ATLAS_PLACES'],
            'AtlasFortress' => [62, 'VIEZA_ATLAS_FORTRESS'],
            'AtlasBayonet' => [63, 'VIEZA_ATLAS_BAYONET'],
            'AtlasCourage' => [64, 'VIEZA_ATLAS_COURAGE'],
            'AtlasMinsk' => [65, 'VIEZA_ATLAS_MINSK'],
            'AtlasMinskCathedral' => [66, 'VIEZA_ATLAS_MINSK_CATHEDRAL']}
profiles.each_key do |name|
  p.add_build_configuration(name, :debug).build_settings.merge!(
    p.build_configurations.find { |c| c.name == 'Debug' }.build_settings
  )
end
p.targets.each do |target|
  debug = target.build_configurations.find { |c| c.name == 'Debug' }.build_settings
  conditions = ['$(inherited)', 'DEBUG']
  profiles.each do |name, (version, flag)|
    config = target.add_build_configuration(name, :debug)
    config.build_settings.merge!(debug)
    config.build_settings['CURRENT_PROJECT_VERSION'] = version.to_s
    conditions << flag
    config.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = conditions.join(' ')
    config.build_settings.delete('EXCLUDED_SOURCE_FILE_NAMES[sdk=iphoneos*]')
  end
end
app.build_configurations.each do |c|
  version = c.build_settings['CURRENT_PROJECT_VERSION'].to_i
  excluded = []
  excluded += %w[Mir-center-* Mir-cloud-* Mir-ambience-* mir.center.*] if version < 20
  excluded << 'Mir-streets-*' if version < 21
  excluded += %w[Mir-park.* Mir-park-*] if version < 22
  excluded << 'Mir-city-art-mobile.*' if version >= 22
  excluded << 'Mir-pond*' if version < 23
  excluded << 'Mir-horizon*' if version < 24
  excluded << 'mir.walk.*' if version < 27
  excluded << 'nesvizh.walk.08.*' if version < 32
  excluded << 'Nesvizh.09.footprints.*' if version < 33
  if version < 34
    excluded += %w[Nesvizh.10.* NesvizhLights.10.* nesvizh.walk.10.*]
  else
    excluded += %w[Nesvizh.07.usdz Nesvizh.07.sha256 NesvizhLights.07.* nesvizh.walk.08.*]
  end
  excluded << 'NesvizhYards.*' if version != 35
  excluded << 'NesvizhYardsParking.*' if version < 36
  excluded << 'Mir-square-37*' if version < 37
  excluded << 'Nesvizh-horizon.*' if version < 38
  excluded += %w[Mir-gate-39.* Nesvizh-gate-39.*] if version < 39
  excluded << 'mir.navigation-boundary.*' if version != 39
  excluded += %w[Mir-landscape-40.* Nesvizh-landscape-40.*] if version < 40
  excluded += %w[Mir-water-40.* Nesvizh-water-40.* Water-40 Refined-water-shader.txt] if version < 40
  excluded << 'Nesvizh-bridge-bank-40.*' if version < 40
  excluded += %w[Scene-shore.m4a Nesvizh-causeway-lights-41.*] if version < 41
  excluded << 'mir.walk.42.*' if version < 42
  excluded << 'mir.walk.43.*' if version < 43
  excluded += %w[LidaAtlas.* Destination-lida.jpg LakeColor.png LakeNormal.png LakeRoughness.png LakeExposure.png domains.json CastleReflection.bin Water.metal.txt] if version < 44
  excluded << 'LakeRenderer.swift' if version < 44
  excluded += %w[Lida-09-lights.* LidaWater.metal.txt] if version < 46
  excluded += %w[Lida-10-*] if version < 47
  excluded += %w[Lida-11-*] if version < 48
  excluded += %w[Lida-12-*] if version < 49
  excluded += %w[Lida-13-*] if version < 50
  excluded += %w[Lida-14-*] if version < 51
  excluded += %w[Lida-15-*] if version < 52
  excluded += %w[Lida-16-*] if version < 53
  excluded += %w[Lida-17-*] if version < 54
  excluded += %w[Lida-18-*] if version < 55
  excluded += %w[Lida-19-*] if version < 56
  excluded += %w[Lida-20-*] if version < 57
  excluded += %w[Belarus-01.* Belarus-01-*] if version < 58
  excluded += %w[Atlas-02-*] if version < 59
  excluded += %w[Atlas-03-*] if version < 60
  excluded += %w[Atlas-05-*] if version < 62
  excluded += %w[Atlas-06-*] if version < 63
  excluded += %w[Atlas-07-*] if version < 64
  excluded += %w[Atlas-08-*] if version < 65
  excluded += %w[Atlas-09-*] if version < 66
  excluded += %w[Atlas-08-town-hall-local.usdz Atlas-08-town-hall-local.sha256] if version >= 66
  excluded += %w[Atlas-06-fortress-local.usdz Atlas-06-fortress-local.sha256] if version >= 64
  excluded += %w[Atlas-05-fortress-local.usdz Atlas-05-fortress-local.sha256] if version >= 63
  excluded += %w[Lida-09-lights.* LidaWater.metal.txt] if version >= 47
  excluded += %w[Nesvizh.* nesvizh.center.review.* Destination-*.jpg] if version < 28
  if version < 29
    excluded += %w[Nesvizh.05.* Destination-nesvizh.05.jpg]
  else
    excluded += %w[Nesvizh.usdz Nesvizh.sha256 Destination-nesvizh.jpg]
  end
  if version < 30
    excluded += %w[Nesvizh.06.* NesvizhLights.06.* nesvizh.catalogue.06.*]
  else
    excluded += %w[Nesvizh.05.*]
  end
  if version < 31
    excluded += %w[Nesvizh.07.* NesvizhLights.07.* nesvizh.catalogue.07.*]
  else
    excluded += %w[Nesvizh.06.usdz Nesvizh.06.sha256 NesvizhLights.06.*]
  end
  if version >= 26
    c.build_settings['INFOPLIST_KEY_NSCameraUsageDescription'] =
      'Камера нужна, чтобы найти поверхность и поставить на неё миниатюру Мира.'
    c.build_settings['INFOPLIST_KEY_UIStatusBarHidden'] = 'YES'
  end
  c.build_settings['EXCLUDED_SOURCE_FILE_NAMES'] = excluded.join(' ') unless excluded.empty?
  if version < 19
    c.build_settings['EXCLUDED_SOURCE_FILE_NAMES[sdk=iphoneos*]'] += " Mir-night-* #{excluded.join(' ')}"
  end
end
p.save
s=Xcodeproj::XCScheme.new
s.add_build_target(app);s.add_test_target(test);s.add_test_target(ui);s.set_launch_target(app)
s.save_as('Vieza.xcodeproj','Vieza',true)
profiles.each_key do |name|
  s.launch_action.build_configuration = name
  s.test_action.build_configuration = name
  scheme = {'Park' => 'Vieža Park 22', 'Water' => 'Vieža Park 23',
            'Horizon' => 'Vieža Park 24', 'Fullscreen' => 'Vieža Park 25',
            'Tabletop' => 'Vieža Park'}.fetch(name, "Vieža #{name}")
  s.save_as('Vieza.xcodeproj', scheme, true)
end
