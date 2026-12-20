import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct PurlBloomWidgets: WidgetBundle {
    var body: some Widget { PurlBloomLiveActivity() }
}

struct PurlBloomLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KnittingActivity.self) { context in
            let state = context.state
            let id = context.attributes.projectID
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    ActivityDeer(size: 32)
                    Text(state.projectName).font(.caption.bold()).lineLimit(1)
                    Spacer(minLength: 0)
                    ActivityTimer(state: state).font(.caption)
                }
                HStack(spacing: 6) {
                    Text(String(state.count)).font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Text(state.counterName).font(.caption).lineLimit(1)
                    Spacer(minLength: 0)
                    CounterButtons(projectID: id, state: state)
                }
                if let instruction = state.instruction {
                    Text(instruction).font(.system(size: 15, weight: .medium)).lineLimit(2).minimumScaleFactor(0.86)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.vertical, 5)
                        .background(ivory, in: RoundedRectangle(cornerRadius: 9)).overlay { FaunLace(small:true) }.layoutPriority(1)
                }
                HStack(spacing: 6) {
                    Button(intent: NextCounterIntent(projectID: id)) {
                        Image(systemName: "arrow.triangle.2.circlepath").frame(width: 32, height: 30)
                    }.accessibilityLabel("Next counter · \(state.counterPosition)").disabled(state.counterID.isEmpty)
                    if let reminder = state.reminder {
                        Text(reminder).font(.caption2).lineLimit(2)
                        Button(intent: DismissRowNotesIntent(projectID: id)) {
                            Image(systemName: "xmark.circle").frame(width: 26, height: 28)
                        }.accessibilityLabel("Dismiss row reminders")
                    } else {
                        ActivityLastTap(state: state)
                    }
                    Spacer(minLength: 0)
                    TimerButton(projectID: id, state: state).fixedSize()
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(colors: [rosePaper, mauvePaper], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .buttonStyle(.plain)
            .tint(plumInk)
            .activityBackgroundTint(rosePaper)
            .activitySystemActionForegroundColor(plumInk)
            .foregroundStyle(plumInk)
            .widgetURL(URL(string: "purlbloom://project/\(context.attributes.projectID)"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading) {
                        HStack {
                            ActivityDeer(size: 22)
                            Text(context.state.counterName).font(.caption).lineLimit(1)
                        }
                        Text("\(context.state.count)").font(.largeTitle.monospacedDigit())
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 6) {
                        ActivityTimer(state: context.state).font(.caption.monospacedDigit())
                        TimerButton(projectID: context.attributes.projectID, state: context.state)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let line = context.state.instruction {
                            Text(line).font(.subheadline).lineLimit(2).minimumScaleFactor(0.85)
                            .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,11).padding(.vertical,5)
                            .overlay { FaunLace(small:true) }
                        } else {
                            ActivityLastTap(state: context.state)
                        }
                        HStack {
                            Button(intent: NextCounterIntent(projectID: context.attributes.projectID)) {
                                Label("Next", systemImage: "arrow.triangle.2.circlepath")
                            }.disabled(context.state.counterID.isEmpty).tint(dustyRose)
                            Spacer()
                            CounterButtons(projectID: context.attributes.projectID, state: context.state)
                        }
                    }
                }
            } compactLeading: {
                ActivityDeer(size: 23)
            } compactTrailing: {
                Text("\(context.state.count)").monospacedDigit()
            } minimal: {
                Text("\(context.state.count)").monospacedDigit()
            }
            .widgetURL(URL(string: "purlbloom://project/\(context.attributes.projectID)"))
            .keylineTint(dustyRose)
        }
    }
}

private struct ActivityTimer: View {
    let state: KnittingActivity.ContentState
    var body: some View {
        Group {
            if state.simpleTimer == true {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(KnittingClock.formatted(state.snapshotElapsed ?? state.accumulated))
                    if state.isRunning { Text("Running · at last tap").font(.system(size: 9)) }
                }
            } else if let origin = state.timerOrigin {
                // A bounded range and fixed geometry avoid the expanding dynamic
                // Text layout that only appears when a running state is rendered.
                Text(
                    timerInterval: origin...origin.addingTimeInterval(631_152_000), countsDown: false, showsHours: true)
            } else {
                Text(KnittingClock.formatted(state.accumulated))
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        .frame(width: 100, height: 28, alignment: .trailing).clipped()
        .accessibilityLabel(state.isRunning ? "Total project knitting time" : "Paused project knitting time")
    }
}

private struct CounterButtons: View {
    let projectID: String
    let state: KnittingActivity.ContentState
    var body: some View {
        HStack(spacing: 10) {
            Button(intent: ChangeCountIntent(projectID: projectID, counterID: state.counterID, amount: -1)) {
                Image(systemName: "minus").frame(width: 46, height: 36).foregroundStyle(plumInk).background(
                    ivory, in: Capsule())
            }
            .accessibilityLabel("Decrease \(state.counterName)")
            .disabled(state.counterID.isEmpty || state.count == 0 || state.canUndo == false)
            Button(intent: ChangeCountIntent(projectID: projectID, counterID: state.counterID, amount: 1)) {
                Image(systemName: "plus").frame(width: 46, height: 36).foregroundStyle(plumInk).background(
                    ivory, in: Capsule())
            }
            .accessibilityLabel("Increase \(state.counterName)")
            .disabled(state.counterID.isEmpty || state.canAdvance == false)
        }
        .buttonStyle(.plain)
        .tint(plumInk)
    }
}

private struct TimerButton: View {
    let projectID: String
    let state: KnittingActivity.ContentState
    var body: some View {
        Button(intent: SetTimerIntent(projectID: projectID, running: !state.isRunning)) {
            Label(state.isRunning ? "Pause" : "Resume", systemImage: state.isRunning ? "pause.fill" : "play.fill")
                .font(.caption.weight(.semibold)).padding(.horizontal, 10).frame(height: 30).foregroundStyle(ivory)
                .background(plumInk, in: Capsule())
        }
        .buttonStyle(.plain)
        .tint(plumInk)
    }
}

/// System-rendered relative text keeps advancing while the app is suspended.
/// Keep its geometry bounded, just like the project timer above.
private struct ActivityLastTap: View {
    let state: KnittingActivity.ContentState

    var body: some View {
        Group {
            if let date = state.lastTapDate, let delta = state.lastTapDelta {
                Text("Last tapped \(delta > 0 ? "+" : "−") · \(date, style: .relative) ago")
            } else {
                Text("No counter taps recorded yet")
            }
        }
        .font(.caption2)
        .monospacedDigit()
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 16)
        .clipped()
    }
}

private let dustyRose = Color(red: 200 / 255, green: 144 / 255, blue: 156 / 255)
private let rosePaper = dustyRose
private let mauvePaper = Color(red: 167 / 255, green: 122 / 255, blue: 147 / 255)
private let ivory = Color(red: 0.995, green: 0.972, blue: 0.951)
private let plumInk = Color(red: 0.15, green: 0.065, blue: 0.13)

private struct ActivityDeer: View {
    let size: CGFloat
    var body: some View {
        FaunPortrait().frame(width: size, height: size)
            .background(ivory, in: Circle()).accessibilityLabel("Maison Faun")
    }
}
