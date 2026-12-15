import Foundation
import SwiftUI

struct StreamRow: View {
    let scored: ScoredStream
    let p2pEnabled: Bool
    let tierColor: Color
    private var enabled: Bool { scored.playable || (p2pEnabled && scored.route == .p2p) }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(scored.tierLabel)
                .font(.system(size: 11, weight: .heavy))
                .frame(width: 44)
                .padding(.vertical, 5)
                .background(tierColor.opacity(0.25), in: RoundedRectangle(cornerRadius: 7))
                .foregroundColor(tierColor)

            VStack(alignment: .leading, spacing: 4) {
                Text(StreamScorer.cleanTitle(scored.raw.title ?? scored.raw.description ?? HarborLocalization.text("Stream")))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(2)

                HStack {
                    Text(HarborLocalization.text(scored.route.rawValue)).bold()
                    if let codec = scored.parsed.codec { Text(codec) }
                    if let language = scored.raw.behaviorHints?.language { Text(language).lineLimit(1) }
                    if let filename = scored.raw.behaviorHints?.filename { Text(filename).lineLimit(1) }
                }.font(.caption).foregroundStyle(.secondary)
                if !enabled, case .failure(let reason) = StreamPlaybackRequest.resolve(scored.raw) {
                    Text(reason.title)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }

                HStack(spacing: 6) {
                    Label(scored.raw.addonName ?? "", systemImage: "puzzlepiece.extension")
                        .lineLimit(1)

                    if let bytes = scored.raw.behaviorHints?.videoSize, bytes > 0 {
                        Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                    } else if let size = scored.parsed.sizeGB {
                        Text(HarborLocalization.text("%@ GB", size.formatted(.number.precision(.fractionLength(1)).locale(HarborLanguage.stored().locale))))
                    }

                    if let seeders = scored.parsed.seeders {
                        Label("\(seeders)", systemImage: "person.2")
                    }

                    if scored.parsed.hdr != .none {
                        Text(scored.parsed.hdr.rawValue)
                            .foregroundColor(.orange)
                    }

                    if scored.parsed.hasAtmos || scored.parsed.isLosslessAudio {
                        Image(systemName: "hifispeaker.2.fill")
                            .foregroundColor(.pink)
                    }
                }
                .font(.system(size: 10))
                .foregroundColor(Theme.textSecondary)
            }

            Spacer(minLength: 0)

            Image(systemName: enabled ? "play.circle.fill" : "link.circle")
                .font(.system(size: 24))
                .foregroundColor(enabled ? Theme.accent : Theme.textSecondary.opacity(0.6))
                .padding(.top, 2)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .stroke(enabled ? Theme.border : Theme.border.opacity(0.45), lineWidth: 1)
        )
        .opacity(enabled ? 1 : 0.65)
    }
}
