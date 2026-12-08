import SwiftUI

@main
struct TracerApp: App {
    init() { TraceModel.sweepTemporary() }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
