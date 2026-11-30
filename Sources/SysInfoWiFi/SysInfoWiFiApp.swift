import SwiftUI
import SysInfoWiFiCore

@main
struct SysInfoWiFiApp: App {
    private let appState = AppState()
    private let uiState = PopoverUIState()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(state: appState, uiState: uiState)
        } label: {
            MenuBarLabelView(
                snapshot: appState.snapshot,
                mode: appState.menuBarMode
            )
        }
        .menuBarExtraStyle(.window)
    }
}
