import SwiftUI

/// Row of filters pinned to the top of a page's content.
///
/// macOS 26 wraps every toolbar item in a glass capsule, which clips text labels,
/// segmented pickers and checkboxes. Toolbars therefore only hold icon buttons;
/// pickers and toggles live here instead.
struct FilterBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) { content() }
                .controlSize(.regular)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
        .background(.bar)
    }
}

/// Icon-only toolbar button with a tooltip; never renders text in the toolbar.
struct ToolbarIconButton: View {
    let title: String
    let systemImage: String
    var action: () -> Void

    var body: some View {
        Button(action: action) { Label(title, systemImage: systemImage) }
            .labelStyle(.iconOnly)
            .help(title)
    }
}

/// Lays out children left to right and wraps to a new line when the row is full.
/// Each child keeps its ideal size, so pickers and checkboxes are never squeezed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 10
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                y += lineHeight + lineSpacing
                x = 0; lineHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        // Precompute line heights so items in a line are vertically centred.
        var lines: [[(LayoutSubview, CGSize)]] = [[]]
        var lineWidth: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if lineWidth > 0 && lineWidth + size.width > bounds.width {
                lines.append([]); lineWidth = 0
            }
            lines[lines.count - 1].append((view, size))
            lineWidth += size.width + spacing
        }
        for line in lines {
            lineHeight = line.map(\.1.height).max() ?? 0
            x = bounds.minX
            for (view, size) in line {
                view.place(at: CGPoint(x: x, y: y + (lineHeight - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += lineHeight + lineSpacing
        }
    }
}

/// Filter bar whose controls wrap onto extra lines instead of overflowing.
struct WrappingFilterBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            FlowLayout { content() }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
        .background(.bar)
    }
}

/// Segmented control whose segments all have the same fixed width, so switching options
/// (or labels that change length, like 往台積館 / 往南大校區) never resizes or moves it.
struct FixedSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    var segmentWidth: CGFloat = 96
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(.callout.weight(on ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: segmentWidth, height: 24)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background(on ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.secondary.opacity(scheme == .dark ? 0.25 : 0.12), in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
    }
}
