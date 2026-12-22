import SwiftUI

/// Content for the two wings beside the notch, kept clear of the camera housing between them.
struct WingsLayout<Leading: View, Trailing: View>: View {
    var inset: CGFloat = IslandMetrics.bannerInset
    /// Clear space on each side of the camera housing.
    var clearance: CGFloat = 4
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing
    @Environment(IslandModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            // Stacks, because an empty side has to hold its half too: a bare EmptyView takes no frame,
            // and the other side would then run on underneath the camera.
            HStack(spacing: 0) { leading }.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: model.geometry.notchSize.width + clearance * 2)
            HStack(spacing: 0) { trailing }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, inset)
        .frame(height: model.geometry.notchSize.height)
    }
}

/// A banner beside the notch. Each side takes the width its content needs, and the island reaches
/// out just far enough for the wider one, so a long name isn't cut off and a short one doesn't
/// float in empty black. The camera stays centered, so both sides are always equally wide.
struct BannerWings<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing
    @Environment(IslandModel.self) private var model
    @Environment(\.bannerSubject) private var subject
    @State private var leadingWidth: CGFloat = 0
    @State private var trailingWidth: CGFloat = 0

    var body: some View {
        // A banner on its way out has no say in the width of the one replacing it.
        let isCurrent = subject != nil && model.banner?.subject == subject
        WingsLayout(clearance: IslandMetrics.notchClearance) {
            CappedWidth(limit: IslandModel.maxBannerContent) { leading }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { leadingWidth = $0 }
        } trailing: {
            CappedWidth(limit: IslandModel.maxBannerContent) { trailing }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { trailingWidth = $0 }
        }
        .onChange(of: isCurrent ? max(leadingWidth, trailingWidth) : 0) { _, content in
            guard content > 0 else { return }
            let wing = IslandModel.bannerWing(forContent: content)
            guard wing != model.bannerWing else { return }
            withAnimation(IslandMotion.open) { model.bannerWing = wing }
        }
    }
}

/// Gives its content the width it asks for, up to a limit, whatever space is on offer. What it
/// reports therefore never depends on how wide the island happens to be at that moment.
struct CappedWidth: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(.unspecified)
        return ideal.width <= limit ? ideal : content.sizeThatFits(ProposedViewSize(width: limit, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension EnvironmentValues {
    /// The banner a view belongs to; nil for the same content shown inside the open island.
    @Entry var bannerSubject: String?
}
