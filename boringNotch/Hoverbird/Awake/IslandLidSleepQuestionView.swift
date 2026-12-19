//
//  IslandLidSleepQuestionView.swift
//  Hoverbird
//
//  Hoverbird started with lid-close sleep still off from an earlier run (lid-closed mode was on
//  when it quit, was updated or crashed). Asked in the closed island, never in a dialog box: Awake
//  has already carried on, so nothing waits for the answer.
//

import SwiftUI

struct IslandLidSleepQuestionView: View {
    @ObservedObject private var awake = AwakeManager.shared

    nonisolated static let headline = "Your Mac still stays awake with the lid closed"
    nonisolated static let explanation =
        "Lid-closed mode was on when Hoverbird last quit, so lid-close sleep is still off. Restore Sleep asks for your administrator password; Keep It Off won't ask again."

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            IslandCompactRow(sideWidth: 60) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.orange)
            } trailing: {
                Text("Awake")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.headline)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(Self.explanation)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 330, alignment: .leading)
            .padding(.horizontal, 4)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { awake.keepLidSleepOff() } label: {
                    Text("Keep It Off")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("The Mac keeps running with the lid shut; turning Awake off switches it back")
                .accessibilityIdentifier("awake.lid.keep")
                Button { awake.restoreLidSleep() } label: {
                    Label("Restore Sleep", systemImage: "moon.zzz.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Closing the lid puts the Mac to sleep again (asks for your administrator password)")
                .accessibilityIdentifier("awake.lid.restore")
            }
            .frame(width: 330)
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .contentShape(Rectangle())
        .onHover { awake.holdLidSleepQuestion($0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("awake.lid.question")
    }
}
