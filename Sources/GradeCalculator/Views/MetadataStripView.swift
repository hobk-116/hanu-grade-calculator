import SwiftUI

private struct MetadataItem: Identifiable {
    var id: String { label }
    let label: String
    let value: String
}

struct MetadataStrip: View {
    let items: [(label: String, value: String)]

    var body: some View {
        MetadataFlowLayout(horizontalSpacing: DesignTokens.spaceM, verticalSpacing: DesignTokens.spaceXS) {
            ForEach(items.map { MetadataItem(label: $0.label, value: $0.value) }) { item in
                HStack(spacing: DesignTokens.spaceXS) {
                    Text(item.label)
                        .foregroundStyle(.secondary)
                    Text(item.value)
                        .foregroundStyle(.primary)
                }
                .font(.callout)
            }
        }
    }
}

private struct MetadataFlowLayout: Layout {
    var horizontalSpacing: CGFloat = DesignTokens.spaceM
    var verticalSpacing: CGFloat = DesignTokens.spaceXS

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            totalWidth = max(totalWidth, currentX + size.width)
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: totalWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
