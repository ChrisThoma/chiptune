import SwiftUI

/// How much sound fits across the editor's oscilloscopes: the same as the
/// video's, a few cycles over a column and more across the screen.
enum ScopeWindow {
    static let strip = ScopeTrace.Window(cycles: 3, shortest: 0.004, longest: 0.012)
    static let lane = ScopeTrace.Window(cycles: 8, shortest: 0.008, longest: 0.030)
}

/// One redraw. Carries the moment so every trace in it is picked afresh.
struct ScopeRedraw {
    fileprivate let studio: Studio
    fileprivate let date: Date

    func trace(_ track: Track, at index: Int, window: ScopeTrace.Window, lineWidth: CGFloat) -> some View {
        TraceLine(points: studio.scopes.points(track: index, id: track.id, window: window,
                                               pitched: track.kind != .noise),
                  lineWidth: lineWidth,
                  color: track.muted ? Theme.dim : Theme.color(for: track.kind))
    }
}

/// Redraws its content 60 times a second while anything is sounding, and not
/// at all once the traces have gone flat.
struct LiveTraces<Content: View>: View {
    let studio: Studio
    var paused = false
    @ViewBuilder let content: (ScopeRedraw) -> Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused || studio.scopes.resting)) { timeline in
            content(ScopeRedraw(studio: studio, date: timeline.date))
        }
        .task(id: studio.scopes.resting) {
            while !studio.scopes.resting, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                studio.scopes.settle(isPlaying: studio.isPlaying)
            }
        }
    }
}

/// One wave, centred on the middle of its frame.
private struct TraceLine: View {
    let points: [Float]
    let lineWidth: CGFloat
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard points.count > 1 else { return }
            let reach = (size.height - lineWidth) / 2
            let step = size.width / CGFloat(points.count - 1)
            var path = Path()
            path.addLines(points.enumerated().map { index, height in
                CGPoint(x: CGFloat(index) * step, y: size.height / 2 - CGFloat(height) * reach)
            })
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
    }
}

/// Every track's oscilloscope, stacked, in place of the grid and the keys.
/// Tapping anywhere goes back.
struct ScopeLanes: View {
    let studio: Studio

    var body: some View {
        // Laid out unseen in every row, so the names share one width and the
        // traces start together at any text size.
        let widestName = TrackNameWidth.widest(in: studio.song, fontSize: 13).name
        Button {
            // A name being typed above the lanes is finished with.
            HardwareKeyCapture.reclaimNow()
            withAnimation(.easeOut(duration: 0.2)) { studio.scopes.setFillsScreen(false) }
        } label: {
            LiveTraces(studio: studio) { redraw in
                VStack(spacing: 0) {
                    ForEach(Array(studio.song.tracks.enumerated()), id: \.element.id) { index, track in
                        if index > 0 {
                            Rectangle().fill(Theme.grid.opacity(0.5)).frame(height: 1)
                        }
                        HStack(spacing: 10) {
                            ZStack(alignment: .leading) {
                                Text(widestName).hidden()
                                Text(studio.song.label(for: index))
                                    .foregroundStyle(track.muted ? Theme.dim : Theme.color(for: track.kind))
                            }
                            .chipFont(13, weight: .bold)
                            .lineLimit(1)
                            .frame(minWidth: 52, alignment: .leading)
                            redraw.trace(track, at: index, window: ScopeWindow.lane, lineWidth: 2)
                                .padding(.vertical, 10)
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
            .background(Theme.background)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...ChromeTypeCap.limit)
        .accessibilityLabel("Oscilloscopes")
        .accessibilityHint("Goes back to the grid")
    }
}

extension View {
    /// Puts the full-screen oscilloscopes over an editor, below its chrome.
    func scopeLanes(studio: Studio, chromeHeight: CGFloat, leading: CGFloat = 0) -> some View {
        overlay {
            if studio.scopes.fillsScreen {
                ScopeLanes(studio: studio)
                    .padding(.top, chromeHeight)
                    .padding(.leading, leading)
                    .transition(.opacity)
            }
        }
    }

    /// What the full-screen oscilloscopes cover: kept in the tree so nothing
    /// in it loses its state, but not seen, tapped or read out.
    func coveredByScopes(_ studio: Studio) -> some View {
        opacity(studio.scopes.fillsScreen ? 0 : 1)
            .allowsHitTesting(!studio.scopes.fillsScreen)
            .accessibilityHidden(studio.scopes.fillsScreen)
    }
}
