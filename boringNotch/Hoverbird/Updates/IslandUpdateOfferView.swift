//
//  IslandUpdateOfferView.swift
//  Hoverbird
//
//  "Hoverbird 1.2.0 is available" in the closed island for a few seconds (the pointer on it keeps
//  it). What's New opens the update window; Later hides it for three days (UpdateChecker.later).
//

import SwiftUI

struct IslandUpdateOfferView: View {
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            IslandCompactRow(sideWidth: 60) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } trailing: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 10, weight: .semibold))
                    Text("Update").font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Hoverbird \(updates.offer?.version ?? "") is available")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text("New features and fixes — see what's new")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .frame(width: 330, alignment: .leading)
            .padding(.horizontal, 4)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { updates.later() } label: {
                    Text("Later")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Reminds you again in three days; Settings › About › Updates has it any time")
                .accessibilityIdentifier("update.offer.later")
                Button { updates.openOffer() } label: {
                    Label("What's New", systemImage: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("The release notes, and Update Now")
                .accessibilityIdentifier("update.offer.open")
            }
            .frame(width: 330)
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .contentShape(Rectangle())
        .onHover { updates.holdOffer($0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("update.offer")
    }
}
