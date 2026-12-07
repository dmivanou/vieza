import SwiftUI

@main struct ViezaApp: App {
    var body: some Scene {
        WindowGroup {
            #if VIEZA_DESTINATIONS
            DestinationPicker()
            #else
            ExploreView()
            #endif
        }
    }
}
