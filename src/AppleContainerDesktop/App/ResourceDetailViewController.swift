import AppKit

@MainActor
struct ResourceDetailAction {
    var title: String
    var isDestructive: Bool = false
    var isPrimary: Bool = false
    var run: () -> Void
}

final class ResourceTableView: NSTableView {
    var onReturn: (() -> Void)?
    var onToggleFocusedSelection: (() -> Void)?
    var onSelectAllVisible: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let actionModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        if event.modifierFlags.intersection(actionModifiers) == [.command],
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            onSelectAllVisible?()
            return
        }
        if event.modifierFlags.intersection(actionModifiers).isEmpty,
           event.charactersIgnoringModifiers == " " {
            onToggleFocusedSelection?()
            return
        }
        if event.modifierFlags.intersection(actionModifiers).isEmpty,
           (event.keyCode == 36 || event.keyCode == 76) {
            onReturn?()
            return
        }
        super.keyDown(with: event)
    }
}

final class ResourceDetailViewController: NSViewController {
    enum DetailTab: Int, CaseIterable {
        case overview = 0
        case logs = 1

        var title: String {
            switch self {
            case .overview: "Overview"
            case .logs: "Logs"
            }
        }
    }

    private let kind: ResourceKind
    private let openURL: @MainActor (URL) -> Void
    private let onBack: @MainActor () -> Void
    private let onRefresh: @MainActor () -> Void
    private let onSelectLogsTab: @MainActor () -> Void
    private let titleLabel = NSTextField.label("", font: AppFonts.title)
    private let subtitleLabel = NSTextField.label("", color: AppColors.muted)
    private let refreshStatusLabel = NSTextField.label("", font: AppFonts.small, color: AppColors.muted)
    private let actionRow = NSStackView()
    private let tabBar = DetailTabBarView(tabs: DetailTab.allCases.map(\.title))
    private let contentHost = NSView()
    private let detailHost = NSView()
    private let scrollView = NSScrollView()
    private let logsContainerView = NSView()
    private let logsStatusLabel = NSTextField.label("", font: AppFonts.small, color: AppColors.muted)
    private let logsCommandLabel = NSTextField.label("", font: AppFonts.mono, color: AppColors.muted)
    private let logsFrameView = NSView()
    private let logsScrollView = NSScrollView()
    private let logsTextView = NSTextView()
    private var copyLogsButton: NSButton?
    private var detailView: NSView?
    private(set) var representedItemID: String
    private(set) var selectedTab: DetailTab = .overview
    private(set) var backButton: NSButton!

    init(
        kind: ResourceKind,
        item: ResourceListItem,
        warning: String? = nil,
        actions: [ResourceDetailAction],
        openURL: @escaping @MainActor (URL) -> Void,
        onBack: @escaping @MainActor () -> Void,
        onRefresh: @escaping @MainActor () -> Void,
        onSelectLogsTab: @escaping @MainActor () -> Void = {}
    ) {
        self.kind = kind
        self.openURL = openURL
        self.onBack = onBack
        self.onRefresh = onRefresh
        self.onSelectLogsTab = onSelectLogsTab
        representedItemID = item.id
        super.init(nibName: nil, bundle: nil)
        loadViewIfNeeded()
        apply(item: item, warning: warning, actions: actions)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let rootView = ThemedContainerView(backgroundColor: AppColors.background)
        rootView.onAppearanceChange = { [weak self] in
            self?.applyLogsFrameColors()
        }
        view = rootView

        let page = NSStackView()
        page.orientation = .vertical
        page.alignment = .width
        page.spacing = AppSpacing.lg
        page.translatesAutoresizingMaskIntoConstraints = false

        let navigation = NSStackView()
        navigation.orientation = .horizontal
        navigation.alignment = .centerY
        navigation.spacing = AppSpacing.sm
        let back = ClosureButton(title: kind.rawValue) { [weak self] in self?.onBack() }
        back.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
        back.imagePosition = .imageLeading
        back.isBordered = false
        back.font = AppFonts.body
        back.setAccessibilityLabel("Back to \(kind.rawValue)")
        backButton = back
        let navigationSpacer = NSView()
        let refresh = ClosureButton(title: "Refresh") { [weak self] in self?.onRefresh() }
        refresh.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        refresh.imagePosition = .imageLeading
        refresh.bezelStyle = .rounded
        refresh.font = AppFonts.body
        refresh.setAccessibilityHelp("Refresh this \(kind.detailObjectName.lowercased()) without returning to the list.")
        navigation.addArrangedSubview(back)
        navigation.addArrangedSubview(navigationSpacer)
        refreshStatusLabel.isHidden = true
        navigation.addArrangedSubview(refreshStatusLabel)
        navigation.addArrangedSubview(refresh)

        let heading = NSStackView()
        heading.orientation = .vertical
        heading.alignment = .leading
        heading.spacing = AppSpacing.xs
        heading.addArrangedSubview(titleLabel)
        heading.addArrangedSubview(subtitleLabel)

        actionRow.orientation = .horizontal
        actionRow.alignment = .centerY
        actionRow.spacing = 6
        actionRow.setContentHuggingPriority(.required, for: .vertical)
        actionRow.setContentCompressionResistancePriority(.required, for: .vertical)

        page.addFullWidthArrangedSubview(navigation)
        page.addFullWidthArrangedSubview(heading)
        if kind != .containers {
            page.addFullWidthArrangedSubview(actionRow)
        }

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(page)
        let headerBottomConstraint: NSLayoutConstraint
        if kind == .containers {
            tabBar.translatesAutoresizingMaskIntoConstraints = false
            tabBar.onSelect = { [weak self] index in
                guard let self else { return }
                let next = DetailTab(rawValue: index) ?? .overview
                self.selectTab(next)
                if next == .logs {
                    self.onSelectLogsTab()
                }
            }
            let controlsBar = NSView()
            controlsBar.translatesAutoresizingMaskIntoConstraints = false
            actionRow.translatesAutoresizingMaskIntoConstraints = false
            controlsBar.addSubview(tabBar)
            controlsBar.addSubview(actionRow)
            header.addSubview(controlsBar)
            headerBottomConstraint = controlsBar.bottomAnchor.constraint(equalTo: header.bottomAnchor)
            NSLayoutConstraint.activate([
                page.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: AppSpacing.xxl),
                page.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -AppSpacing.xxl),
                page.topAnchor.constraint(equalTo: header.topAnchor, constant: AppSpacing.xl),
                controlsBar.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: AppSpacing.xxl),
                controlsBar.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -AppSpacing.xxl),
                controlsBar.topAnchor.constraint(equalTo: page.bottomAnchor, constant: AppSpacing.md),
                tabBar.leadingAnchor.constraint(equalTo: controlsBar.leadingAnchor),
                tabBar.topAnchor.constraint(equalTo: controlsBar.topAnchor),
                tabBar.bottomAnchor.constraint(equalTo: controlsBar.bottomAnchor),
                tabBar.trailingAnchor.constraint(lessThanOrEqualTo: actionRow.leadingAnchor, constant: -AppSpacing.lg),
                actionRow.trailingAnchor.constraint(equalTo: controlsBar.trailingAnchor),
                actionRow.bottomAnchor.constraint(equalTo: controlsBar.bottomAnchor, constant: -6),
                actionRow.topAnchor.constraint(greaterThanOrEqualTo: controlsBar.topAnchor),
                headerBottomConstraint
            ])
        } else {
            headerBottomConstraint = page.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -AppSpacing.lg)
            NSLayoutConstraint.activate([
                page.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: AppSpacing.xxl),
                page.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -AppSpacing.xxl),
                page.topAnchor.constraint(equalTo: header.topAnchor, constant: AppSpacing.xl),
                headerBottomConstraint
            ])
        }

        let document = FlippedDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        detailHost.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(detailHost)
        scrollView.documentView = document
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.setAccessibilityLabel("\(kind.detailObjectName) details")

        configureLogsView()

        contentHost.translatesAutoresizingMaskIntoConstraints = false
        contentHost.addSubview(scrollView)
        contentHost.addSubview(logsContainerView)

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
        view.addSubview(separator)
        view.addSubview(contentHost)

        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.topAnchor.constraint(equalTo: view.topAnchor),
            separator.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            separator.topAnchor.constraint(equalTo: header.bottomAnchor),
            contentHost.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentHost.topAnchor.constraint(equalTo: separator.bottomAnchor),
            contentHost.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: contentHost.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
            logsContainerView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            logsContainerView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            logsContainerView.topAnchor.constraint(equalTo: contentHost.topAnchor),
            logsContainerView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            detailHost.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: AppSpacing.xxl),
            detailHost.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -AppSpacing.xxl),
            detailHost.topAnchor.constraint(equalTo: document.topAnchor, constant: AppSpacing.xl),
            detailHost.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -AppSpacing.xxl)
        ])
        updateTabVisibility()
    }

    func apply(item: ResourceListItem, warning: String?, actions: [ResourceDetailAction]) {
        representedItemID = item.id
        titleLabel.stringValue = item.image?.reference.displayName ?? item.title
        titleLabel.toolTip = item.inspectIdentifier ?? item.title
        subtitleLabel.stringValue = detailSubtitle(for: item)
        subtitleLabel.setAccessibilityLabel("\(kind.detailObjectName) \(titleLabel.stringValue), \(subtitleLabel.stringValue)")
        rebuildActions(actions)
        guard let overview = ResourceOverview(item: item, warning: warning) else {
            showUnavailable("Details are not available for this resource.")
            return
        }
        replaceDetail(with: ResourceOverviewView(overview: overview, showsHeader: false, openURL: openURL))
    }

    func setRefreshing(_ refreshing: Bool) {
        refreshStatusLabel.stringValue = refreshing ? "Refreshing details..." : ""
        refreshStatusLabel.isHidden = !refreshing
    }

    func selectTab(_ tab: DetailTab) {
        let resolvedTab = kind == .containers ? tab : .overview
        selectedTab = resolvedTab
        tabBar.selectedIndex = resolvedTab.rawValue
        updateTabVisibility()
    }

    func applyLogs(status: String, command: String?, text: String, isError: Bool) {
        logsStatusLabel.stringValue = status
        logsStatusLabel.textColor = isError ? AppColors.danger : AppColors.muted
        logsCommandLabel.stringValue = command ?? ""
        logsCommandLabel.isHidden = command?.isEmpty ?? true

        let displayText = text.isEmpty && !isError && status != "Running..."
            ? "No logs available."
            : text
        logsTextView.string = displayText
        logsTextView.textColor = isError ? AppColors.danger : AppColors.ink
        copyLogsButton?.isEnabled = !text.isEmpty
    }

    var currentLogsText: String {
        logsTextView.string
    }

    func showUnavailable(_ message: String) {
        rebuildActions([])
        let state = NSStackView()
        state.orientation = .vertical
        state.alignment = .leading
        state.spacing = AppSpacing.sm
        state.addArrangedSubview(NSTextField.label("Details unavailable", font: AppFonts.heading))
        let label = NSTextField(wrappingLabelWithString: message)
        label.font = AppFonts.body
        label.textColor = AppColors.muted
        label.maximumNumberOfLines = 0
        state.addArrangedSubview(label)
        replaceDetail(with: state)
    }

    private func configureLogsView() {
        logsContainerView.translatesAutoresizingMaskIntoConstraints = false

        let copyButton = ClosureButton(title: "Copy") { [weak self] in
            self?.copyLogsToPasteboard()
        }
        copyButton.bezelStyle = .rounded
        copyButton.font = AppFonts.small
        copyButton.isEnabled = false
        copyButton.setAccessibilityLabel("Copy logs")
        copyLogsButton = copyButton

        logsCommandLabel.lineBreakMode = .byTruncatingMiddle
        logsCommandLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let toolbar = NSStackView()
        toolbar.orientation = .horizontal
        toolbar.alignment = .centerY
        toolbar.spacing = AppSpacing.md
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addArrangedSubview(logsStatusLabel)
        toolbar.addArrangedSubview(logsCommandLabel)
        toolbar.addArrangedSubview(NSView())
        toolbar.addArrangedSubview(copyButton)

        logsScrollView.hasVerticalScroller = true
        logsScrollView.hasHorizontalScroller = false
        logsScrollView.autohidesScrollers = true
        logsScrollView.borderType = .noBorder
        logsScrollView.drawsBackground = false
        logsScrollView.translatesAutoresizingMaskIntoConstraints = false

        logsFrameView.wantsLayer = true
        logsFrameView.layer?.borderWidth = 1
        logsFrameView.layer?.cornerRadius = 8
        logsFrameView.layer?.masksToBounds = true
        applyLogsFrameColors()
        logsFrameView.translatesAutoresizingMaskIntoConstraints = false
        logsFrameView.addSubview(logsScrollView)

        logsTextView.isEditable = false
        logsTextView.isSelectable = true
        logsTextView.isRichText = false
        logsTextView.importsGraphics = false
        logsTextView.font = AppFonts.mono
        logsTextView.textColor = AppColors.ink
        logsTextView.backgroundColor = AppColors.surface
        logsTextView.drawsBackground = true
        logsTextView.textContainerInset = NSSize(width: AppSpacing.md, height: AppSpacing.md)
        logsTextView.isVerticallyResizable = true
        logsTextView.isHorizontallyResizable = false
        logsTextView.autoresizingMask = [.width]
        logsTextView.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        logsTextView.textContainer?.widthTracksTextView = true
        logsTextView.setAccessibilityLabel("Container logs")
        logsScrollView.documentView = logsTextView

        logsContainerView.addSubview(toolbar)
        logsContainerView.addSubview(logsFrameView)
        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: logsContainerView.leadingAnchor, constant: AppSpacing.xxl),
            toolbar.trailingAnchor.constraint(equalTo: logsContainerView.trailingAnchor, constant: -AppSpacing.xxl),
            toolbar.topAnchor.constraint(equalTo: logsContainerView.topAnchor, constant: AppSpacing.lg),
            logsScrollView.leadingAnchor.constraint(equalTo: logsFrameView.leadingAnchor),
            logsScrollView.trailingAnchor.constraint(equalTo: logsFrameView.trailingAnchor),
            logsScrollView.topAnchor.constraint(equalTo: logsFrameView.topAnchor),
            logsScrollView.bottomAnchor.constraint(equalTo: logsFrameView.bottomAnchor),
            logsFrameView.leadingAnchor.constraint(equalTo: logsContainerView.leadingAnchor, constant: AppSpacing.xxl),
            logsFrameView.trailingAnchor.constraint(equalTo: logsContainerView.trailingAnchor, constant: -AppSpacing.xxl),
            logsFrameView.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: AppSpacing.sm),
            logsFrameView.bottomAnchor.constraint(equalTo: logsContainerView.bottomAnchor, constant: -AppSpacing.xxl)
        ])
    }

    private func applyLogsFrameColors() {
        logsFrameView.layer?.backgroundColor = view.resolvedCGColor(AppColors.surface)
        logsFrameView.layer?.borderColor = view.resolvedCGColor(AppColors.border)
    }

    private func updateTabVisibility() {
        let showsLogs = kind == .containers && selectedTab == .logs
        scrollView.isHidden = showsLogs
        logsContainerView.isHidden = !showsLogs
    }

    private func copyLogsToPasteboard() {
        let text = logsTextView.string
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func replaceDetail(with next: NSView) {
        detailView?.removeFromSuperview()
        detailView = next
        next.translatesAutoresizingMaskIntoConstraints = false
        detailHost.addSubview(next)
        NSLayoutConstraint.activate([
            next.leadingAnchor.constraint(equalTo: detailHost.leadingAnchor),
            next.trailingAnchor.constraint(equalTo: detailHost.trailingAnchor),
            next.topAnchor.constraint(equalTo: detailHost.topAnchor),
            next.bottomAnchor.constraint(equalTo: detailHost.bottomAnchor)
        ])
    }

    private func rebuildActions(_ actions: [ResourceDetailAction]) {
        actionRow.setViews([], in: .leading)
        let primary = actions.filter { $0.isPrimary && !$0.isDestructive }
        for action in primary {
            actionRow.addArrangedSubview(ToolbarActionButton(title: action.title) { _ in action.run() })
        }
        let secondary = actions.filter { action in
            action.isDestructive || !action.isPrimary
        }
        if !secondary.isEmpty {
            actionRow.addArrangedSubview(ToolbarActionButton(title: "More", showsMenuIndicator: true) { button in
                let menu = NSMenu()
                for action in secondary {
                    let item = ClosureMenuItem(title: action.title, action: action.run)
                    if action.isDestructive {
                        item.attributedTitle = NSAttributedString(
                            string: action.title,
                            attributes: [.foregroundColor: AppColors.danger]
                        )
                    }
                    menu.addItem(item)
                }
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + AppSpacing.xs), in: button)
            })
        }
        actionRow.isHidden = actionRow.arrangedSubviews.isEmpty
    }

    private func detailSubtitle(for item: ResourceListItem) -> String {
        switch kind {
        case .containers:
            item.container?.stateTitle ?? item.status
        case .images:
            item.image?.reference.tag.map { "Image tag \($0)" } ?? "Image details"
        case .volumes:
            item.volume?.isAnonymous == true ? "Anonymous volume" : "Named volume"
        case .networks, .registry, .machines:
            item.status
        }
    }
}

extension ResourceKind {
    var usesDedicatedDetail: Bool {
        self == .containers || self == .images || self == .volumes
    }

    var detailObjectName: String {
        switch self {
        case .containers: "Container"
        case .images: "Image"
        case .volumes: "Volume"
        case .networks: "Network"
        case .registry: "Registry"
        case .machines: "Machine"
        }
    }
}

final class DetailTabBarView: NSView {
    var onSelect: ((Int) -> Void)?
    var selectedIndex: Int = 0 {
        didSet { updateSelection() }
    }

    private var buttons: [DetailTabButton] = []

    init(tabs: [String]) {
        super.init(frame: .zero)
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .bottom
        stack.spacing = AppSpacing.xl
        stack.translatesAutoresizingMaskIntoConstraints = false

        for (index, title) in tabs.enumerated() {
            let button = DetailTabButton(title: title) { [weak self] in
                guard let self else { return }
                self.selectedIndex = index
                self.onSelect?(index)
            }
            buttons.append(button)
            stack.addArrangedSubview(button)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        stack.addArrangedSubview(spacer)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setAccessibilityElement(false)
        updateSelection()
    }

    required init?(coder: NSCoder) { nil }

    private func updateSelection() {
        for (index, button) in buttons.enumerated() {
            button.isSelectedTab = index == selectedIndex
        }
    }
}

private final class DetailTabButton: NSControl {
    private let titleLabel = NSTextField(labelWithString: "")
    private let indicator = NSView()
    private let onPress: () -> Void
    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    var isSelectedTab = false {
        didSet {
            applyAppearance()
            setAccessibilitySelected(isSelectedTab)
        }
    }

    init(title: String, onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        wantsLayer = true

        titleLabel.stringValue = title
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        indicator.wantsLayer = true
        indicator.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(indicator)

        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)

        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 32),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            indicator.leadingAnchor.constraint(equalTo: leadingAnchor),
            indicator.trailingAnchor.constraint(equalTo: trailingAnchor),
            indicator.bottomAnchor.constraint(equalTo: bottomAnchor),
            indicator.heightAnchor.constraint(equalToConstant: 2)
        ])
        applyAppearance()
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let next = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(next)
        trackingArea = next
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        applyAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        applyAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onPress()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.charactersIgnoringModifiers == " " {
            onPress()
            return
        }
        super.keyDown(with: event)
    }

    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    private func applyAppearance() {
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: isSelectedTab ? .semibold : .medium)
        titleLabel.textColor = isSelectedTab ? AppColors.ink : (isHovered ? AppColors.ink : AppColors.muted)
        indicator.layer?.backgroundColor = isSelectedTab
            ? resolvedCGColor(NSColor.controlAccentColor)
            : NSColor.clear.cgColor
    }
}
