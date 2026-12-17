import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct LittleBibiWidgetBundle: WidgetBundle {
    var body: some Widget {
        NursingLiveActivity()
    }
}

private let lilac = Color(red: 0.80, green: 0.72, blue: 0.96)
private let peach = Color(red: 1.0, green: 0.80, blue: 0.70)
private let openURL = URL(string: "littlebibi://nursing")

struct NursingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NursingAttributes.self) { context in
            LockScreenView(state: context.state, attributes: context.attributes)
                .activityBackgroundTint(Color(red: 0.15, green: 0.11, blue: 0.23))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(openURL)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.remoteAuthor.map { "\($0.uppercased(with: Locale(identifier: "tr_TR"))) EMZİRİYOR" } ?? "EMZİRME")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        Text(s.sideTitle).font(.title2.bold()).foregroundStyle(lilac)
                    }
                    .padding(.leading, 8)
                    .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RunningClock(state: s)
                        .font(.title.bold())
                        .foregroundStyle(.white)
                        .frame(maxWidth: 120, alignment: .trailing)
                        .padding(.trailing, 8)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HStack {
                            Text(s.isPaused ? "Duraklatıldı" : "Devam ediyor")
                            Spacer()
                            if s.otherAccum > 0 {
                                Text("\(s.otherTitle) \(clockText(s.otherAccum))")
                            }
                        }
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        if !context.attributes.isRemote {
                            ControlRow(state: s)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                Text(s.sideTitle).font(.caption.bold()).foregroundStyle(lilac)
            } compactTrailing: {
                RunningClock(state: s)
                    .font(.caption.bold())
                    .foregroundStyle(peach)
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "heart.fill").foregroundStyle(lilac)
            }
            .widgetURL(openURL)
        }
    }
}

/// Çalışıyorsa kendi kendine ilerleyen, duraklatıldıysa sabit süre.
struct RunningClock: View {
    let state: NursingAttributes.ContentState

    var body: some View {
        if let origin = state.timerOrigin {
            Text(origin, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        } else {
            Text(clockText(state.currentAccum))
                .monospacedDigit()
        }
    }
}

/// Duraklat/devam, meme değiştir, bitir.
struct ControlRow: View {
    let state: NursingAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: NursingControlIntent(action: "toggle")) {
                Label(state.isPaused ? "Devam" : "Duraklat", systemImage: state.isPaused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(lilac)
            Button(intent: NursingControlIntent(action: "switch")) {
                Label("\(state.otherTitle)a geç", systemImage: "arrow.left.arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .tint(peach)
            Button(intent: NursingControlIntent(action: "finish")) {
                Label("Bitir", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(.white)
        }
        .font(.footnote.weight(.semibold))
        .labelStyle(.titleAndIcon)
        .buttonStyle(.bordered)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

struct LockScreenView: View {
    let state: NursingAttributes.ContentState
    let attributes: NursingAttributes

    private var heading: String {
        if let who = attributes.remoteAuthor {
            return attributes.babyName.isEmpty ? "\(who) emziriyor" : "\(attributes.babyName) · \(who) emziriyor"
        }
        return attributes.babyName.isEmpty ? "Emzirme" : "\(attributes.babyName) · Emzirme"
    }

    var body: some View {
        VStack(spacing: 10) {
            info
            if !attributes.isRemote {
                ControlRow(state: state)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var info: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(heading)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                Text("\(state.sideTitle) meme")
                    .font(.title2.bold())
                    .foregroundStyle(lilac)
                Group {
                    if state.isPaused {
                        Text("Duraklatıldı")
                    } else if state.otherAccum > 0 {
                        Text("\(state.otherTitle) \(clockText(state.otherAccum))")
                    } else {
                        Text("Devam ediyor")
                    }
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            RunningClock(state: state)
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: 170, alignment: .trailing)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
    }
}
