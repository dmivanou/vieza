enum MapInteraction {
    static var focusesPlaces: Bool {
        #if VIEZA_SCENE_NAVIGATION
        true
        #else
        false
        #endif
    }

    static var allowsFreePan: Bool {
        #if VIEZA_SCENE_NAVIGATION && !VIEZA_SCENE_REFINEMENT
        true
        #else
        false
        #endif
    }
}
