import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.1, *)
struct SITLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SITWindowAttributes.self) { context in
            SITLiveActivityView(window: context.state.window, stage: stage(context), lang: context.attributes.lang)
                .activityBackgroundTint(Color.black.opacity(0.72))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = stage(context)
            let w = context.state.window
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    SITIsland.ExpandedLeading(window: w, stage: s, lang: context.attributes.lang)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SITIsland.ExpandedTrailing(window: w, stage: s)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SITIsland.ExpandedBottom(window: w, stage: s, lang: context.attributes.lang)
                }
            } compactLeading: {
                SITIsland.CompactLeading(stage: s)
            } compactTrailing: {
                SITIsland.CompactTrailing(window: w, stage: s)
            } minimal: {
                SITIsland.Minimal(window: w, stage: s)
            }
            .keylineTint(s.color)
        }
    }

    /// Sin la app abierta nadie actualiza la etapa: al vencer (staleDate) se muestra como vencida
    private func stage(_ context: ActivityViewContext<SITWindowAttributes>) -> SITStage {
        if #available(iOS 16.2, *), context.isStale { return .expired }
        return context.state.stage
    }
}
