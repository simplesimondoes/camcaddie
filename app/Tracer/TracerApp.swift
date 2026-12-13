import CamTraceKit
import SwiftUI
import UIKit

@main
struct TracerApp: App {
    init() {
        TraceModel.sweepTemporary()
        // Inter Tight for the app's own text, then for the bars UIKit draws.
        registerBrandFonts()
        let title = UIFont.sonna(17, "Bold"), large = UIFont.sonna(32, "ExtraBold")
        UINavigationBar.appearance().titleTextAttributes = [.font: title]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: large]
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: UIFont.sonna(17, "SemiBold")], for: .normal)
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: UIFont.sonna(17, "SemiBold")], for: .highlighted)
        // Segmented pickers are UIKit controls and take their font from here, not from SwiftUI.
        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont.sonna(13, "Medium")], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont.sonna(13, "SemiBold")], for: .selected)
    }

    var body: some Scene {
        WindowGroup {
            // Anything not given a font of its own, such as rows in a form, is in Inter Tight too.
            ContentView().font(.sonna(17))
        }
    }
}
