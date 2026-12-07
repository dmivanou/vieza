import XCTest

extension XCUIApplication {
    func launchInDestinationList() {
        #if VIEZA_BELARUS_ATLAS
        if !launchArguments.contains("--destination-list") { launchArguments.append("--destination-list") }
        #endif
        launch()
    }
}
