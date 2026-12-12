// The widget extension's entry point. Not compiled yet: see `docs/superpowers/plans/ios-deferred.md`, I6.

import SwiftUI
import WidgetKit

@main
struct IrisUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        IrisUsageWidget()
    }
}
