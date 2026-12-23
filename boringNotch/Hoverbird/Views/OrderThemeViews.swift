//
//  OrderThemeViews.swift
//  Hoverbird
//
//  Order updates in the app's own colours, kept plain: a disc in the brand colour with the step's
//  symbol, the ETA in the brand colour, one line for the step, the app's words under it and a thin
//  progress bar — on the black island, like Swiggy's iPhone Live Activity (orange on black).
//  Only order updates look like this; an app's other notifications (offers…) stay ordinary.
//

import SwiftUI

/// The app's colour with the step's symbol: the island's left side, the bubble, the card.
struct OrderDisc: View {
    let order: OrderActivity
    let size: CGFloat

    var body: some View {
        let theme = OrderTheme.theme(for: order)
        Image(systemName: order.shownStep.symbol(kind: order.kind))
            .font(.system(size: max(7, size * 0.5), weight: .bold))
            .foregroundStyle(theme.onAccentColor)
            .frame(width: size, height: size)
            .background(Circle().fill(theme.accentColor))
            .accessibilityLabel(Text("\(order.appName): \(order.shownStep.label(kind: order.kind, appName: order.appName))"))
    }
}

/// "12 min", "Delivered": the island's right side, in the app's colour.
struct OrderETAText: View {
    let order: OrderActivity
    var size: CGFloat = 12

    var body: some View {
        // Redrawn when the text changes: each whole minute before the ETA ("12 min" → "11 min").
        TimelineView(.explicit(OrderTracker.compactTextChanges(for: order, now: Date()))) { context in
            Text(OrderTracker.compactText(for: order, now: context.date))
                .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(OrderTheme.theme(for: order).textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// How far along it is, in the app's colours.
struct OrderProgressBar: View {
    let order: OrderActivity
    var height: CGFloat = 4

    var body: some View {
        let theme = OrderTheme.theme(for: order)
        TimelineView(.periodic(from: Date(), by: 60)) { context in
            let progress = order.shownStep.progress(kind: order.kind, eta: order.eta, now: context.date)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(LinearGradient(colors: theme.progressColors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(height, geo.size.width * progress))
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}

/// What an order banner says under the island: the app, the step, the app's own words, the bar.
struct OrderBannerContent: View {
    let order: OrderActivity
    let banner: IslandBanner

    /// The banner's main line: the arrival alert's "Arriving in about 4 min", or the step.
    var mainLine: String {
        if banner.title.lowercased().hasPrefix(order.appName.lowercased() + ":") {
            return OrderTheme.headline(banner.title, appName: order.appName)
        }
        return order.shownStep.label(kind: order.kind, appName: order.appName)
    }

    /// The app's own words under the step, never its ad. A notification's: its title, unless it only
    /// names the step ("Arrived at Restaurant") or says nothing ("Order update"), then its body; they may
    /// carry the OTP or the partner's name. A Live Activity's step: its line that says more than the
    /// step (the time, the car: "Arriving in 22 mins", "KA 01 AB 1234 · White Swift").
    var detailLine: String? {
        if banner.notificationID != nil {
            var parts: [String] = []
            let title = banner.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.says(title, more: mainLine, order: order),
               !(OrderStep.detect(title.lowercased(), kind: order.kind) == order.shownStep && !title.contains(where: \.isNumber)) {
                parts.append(title)
            }
            let body = banner.body.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.says(body, more: mainLine, order: order), !parts.contains(where: { Self.similar($0, body) }) {
                parts.append(body)
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        // A Live Activity's parts ("Delivery partner is at the restaurant · Arriving in 22 mins"): the ones
        // that say more than the step.
        for line in [banner.body, order.headline, order.detail] {
            let kept = line.components(separatedBy: CharacterSet(charactersIn: "·•|\n"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { Self.says($0, more: mainLine, order: order)
                    && OrderStep.detect($0.lowercased(), kind: order.kind) != order.shownStep }
            if !kept.isEmpty { return kept.joined(separator: " · ") }
        }
        return nil
    }

    /// Pure: `words` say something besides `line`: not empty, not the same words, not just "Order
    /// update" or the app's name, not an ad.
    static func says(_ words: String, more line: String, order: OrderActivity) -> Bool {
        !words.isEmpty && !similar(words, line) && !similar(words, order.appName) && !isFiller(words)
            && !OrderTracker.isPromo(words.lowercased())
    }

    /// Pure (tested): a title that only says it's about an order ("Order update", "Your ride").
    static func isFiller(_ text: String) -> Bool {
        let filler: Set<Substring> = ["order", "orders", "update", "updates", "status", "delivery", "ride", "trip", "your",
                                      "on", "about", "new", "an", "a", "the", "is", "here", "alert", "track", "tracking"]
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return !words.isEmpty && words.allSatisfy { filler.contains($0) }
    }

    /// Pure (tested): what an order's card says under its step: the app's latest words, never its ad.
    static func cardWords(for order: OrderActivity) -> String? {
        let step = order.shownStep.label(kind: order.kind, appName: order.appName)
        return [order.detail, order.headline].lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { says($0, more: step, order: order) }
    }

    /// Pure (tested): the same words, give or take the small ones ("Delivery partner is at the
    /// restaurant", "On trip" and "On your trip").
    static func similar(_ a: String, _ b: String) -> Bool {
        let small: Set<Substring> = ["is", "the", "a", "an", "your", "has", "have", "been", "order", "now", "our", "you"]
        func words(_ text: String) -> [Substring] {
            text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { !small.contains($0) }
        }
        return words(a) == words(b)
    }

    var body: some View {
        let theme = OrderTheme.theme(for: order)
        VStack(alignment: .leading, spacing: 3) {
            Text(order.appName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.textColor)
                .lineLimit(1)
            Text(mainLine)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let detailLine {
                Text(detailLine)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            OrderProgressBar(order: order)
                .padding(.top, 5)
        }
    }
}

/// An order in the Notifications tab: the same look as its banner, with a close button.
struct OrderThemedCard: View {
    let order: OrderActivity
    var onDismiss: () -> Void

    var body: some View {
        let theme = OrderTheme.theme(for: order)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                OrderDisc(order: order, size: 22)
                Text(order.appName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                OrderETAText(order: order)
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Dismiss"))
            }
            Text(order.shownStep.label(kind: order.kind, appName: order.appName))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            OrderProgressBar(order: order, height: 5)
            if let words = OrderBannerContent.cardWords(for: order) {
                Text(words)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 210, alignment: .topLeading)
        .frame(minHeight: 124, maxHeight: 124, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accentColor.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.accentColor.opacity(0.30), lineWidth: 1))
    }
}
