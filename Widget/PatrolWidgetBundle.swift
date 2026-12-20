// PatrolWidgetBundle.swift (WP7). Widget extension entry point.
import SwiftUI
import WidgetKit

@main
struct PatrolWidgetBundle: WidgetBundle {
    var body: some Widget {
        PatrolLiveActivity()
        LastReadingsWidget()
    }
}
