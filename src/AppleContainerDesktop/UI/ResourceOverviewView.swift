import AppKit

final class ResourceOverviewView: NSView {
    private let openURL: @MainActor (URL) -> Void

    init(
        overview: ResourceOverview,
        showsHeader: Bool = true,
        openURL: @escaping @MainActor (URL) -> Void = { _ = NSWorkspace.shared.open($0) }
    ) {
        self.openURL = openURL
        super.init(frame: .zero)
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = AppSpacing.xl
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        if showsHeader {
            let header = verticalStack(spacing: AppSpacing.xs)
            header.addFullWidthArrangedSubview(label(overview.title, font: AppFonts.heading))
            header.addFullWidthArrangedSubview(label(overview.subtitle, font: AppFonts.small, color: AppColors.muted))
            stack.addFullWidthArrangedSubview(header)
        }

        if let warning = overview.warning {
            stack.addFullWidthArrangedSubview(label(warning, font: AppFonts.body))
        }

        if showsHeader {
            for section in overview.sections {
                stack.addFullWidthArrangedSubview(compactSectionView(section))
            }
        } else {
            let cards = overview.sections.map { sectionCard($0, openURL: openURL) }
            var index = 0
            while index < cards.count {
                if index + 1 < cards.count {
                    let row = NSStackView()
                    row.orientation = .horizontal
                    row.alignment = .top
                    row.distribution = .fillEqually
                    row.spacing = AppSpacing.lg
                    row.addArrangedSubview(cards[index])
                    row.addArrangedSubview(cards[index + 1])
                    stack.addFullWidthArrangedSubview(row)
                    cards[index].heightAnchor.constraint(equalTo: cards[index + 1].heightAnchor).isActive = true
                    index += 2
                } else {
                    stack.addFullWidthArrangedSubview(cards[index])
                    index += 1
                }
            }
        }
        setAccessibilityLabel(overview.subtitle)
    }

    required init?(coder: NSCoder) { nil }

    private func compactSectionView(_ section: ResourceOverviewSection) -> NSView {
        let sectionStack = verticalStack(spacing: AppSpacing.md)
        let heading = label(section.title, font: .systemFont(ofSize: AppFonts.small.pointSize, weight: .semibold))
        sectionStack.addFullWidthArrangedSubview(heading)
        for field in section.fields {
            let row = verticalStack(spacing: AppSpacing.xs)
            row.addFullWidthArrangedSubview(label(field.label, font: AppFonts.small, color: AppColors.muted))
            let value = label(field.value, font: field.monospaced ? AppFonts.mono : AppFonts.body)
            value.toolTip = field.tooltip ?? field.value
            value.setAccessibilityLabel("\(field.label): \(field.value)")
            row.addFullWidthArrangedSubview(value)
            for link in field.links {
                let linkRow = NSStackView()
                linkRow.orientation = .horizontal
                linkRow.alignment = .centerY
                linkRow.spacing = 0
                let button = ResourceAccessLinkButton(link: link, openURL: openURL)
                button.setContentHuggingPriority(.required, for: .horizontal)
                linkRow.addArrangedSubview(button)
                linkRow.addArrangedSubview(NSView())
                row.addFullWidthArrangedSubview(linkRow)
            }
            sectionStack.addFullWidthArrangedSubview(row)
        }
        return sectionStack
    }

    private func sectionCard(
        _ section: ResourceOverviewSection,
        openURL: @escaping @MainActor (URL) -> Void
    ) -> NSView {
        let card = CardView(spacing: AppSpacing.md)
        let heading = label(section.title, font: AppFonts.heading)
        card.stack.addFullWidthArrangedSubview(heading)

        for field in section.fields {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .firstBaseline
            row.spacing = AppSpacing.md

            let keyLabel = label(field.label, font: AppFonts.small, color: AppColors.muted)
            keyLabel.translatesAutoresizingMaskIntoConstraints = false
            keyLabel.widthAnchor.constraint(equalToConstant: 128).isActive = true
            keyLabel.setContentHuggingPriority(.required, for: .horizontal)
            keyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

            let valueColumn = verticalStack(spacing: AppSpacing.xs)
            let value = label(field.value, font: field.monospaced ? AppFonts.mono : AppFonts.body)
            value.toolTip = field.tooltip ?? field.value
            value.setAccessibilityLabel("\(field.label): \(field.value)")
            valueColumn.addFullWidthArrangedSubview(value)

            for link in field.links {
                let linkRow = NSStackView()
                linkRow.orientation = .horizontal
                linkRow.alignment = .centerY
                linkRow.spacing = 0
                let button = ResourceAccessLinkButton(link: link, openURL: openURL)
                button.setContentHuggingPriority(.required, for: .horizontal)
                linkRow.addArrangedSubview(button)
                linkRow.addArrangedSubview(NSView())
                valueColumn.addFullWidthArrangedSubview(linkRow)
            }

            row.addArrangedSubview(keyLabel)
            row.addArrangedSubview(valueColumn)
            card.stack.addFullWidthArrangedSubview(row)
        }
        return card
    }

    private func verticalStack(spacing: CGFloat) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = spacing
        return stack
    }

    private func label(_ text: String, font: NSFont, color: NSColor = AppColors.ink) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = font
        label.textColor = color
        label.isSelectable = true
        label.maximumNumberOfLines = 0
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}
