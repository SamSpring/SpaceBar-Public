import AppKit
import ServiceManagement
import SpacersCore
import SpaceBarUpdates

enum SettingsPage: Int, CaseIterable {
    case items, layouts, general

    var title: String {
        switch self {
        case .items: "Items"
        case .layouts: "Layouts"
        case .general: "General"
        }
    }
}

@MainActor
final class ManagementWindow: NSWindowController, NSWindowDelegate {
    weak var coordinator: AppDelegate?
    private let content = TopAlignedStackView()
    private let root = NSStackView()
    private let pages = NSTabView()
    private let navigation = NSSegmentedControl(labels: SettingsPage.allCases.map(\.title),
                                                 trackingMode: .selectOne, target: nil, action: nil)
    private let itemTools = NSStackView()
    private let general = NSStackView()
    private let dividerSection = NSStackView()
    private let spacerSection = NSStackView()
    private let flexSection = NSStackView()
    private var flexHeader: NSStackView?
    private let flexList = NSStackView()
    private var flexRows: [UUID: FlexSpacerRow] = [:]
    private let layouts: LayoutSection
    private let addSpacerButton = NSButton(title: "Add Spacer", target: nil, action: nil)
    private let addDividerButton = NSButton(title: "Add Divider", target: nil, action: nil)
    private let addFlex = NSButton(title: "Add Flex Spacer", target: nil, action: nil)
    private let dividerGrid = NSStackView()
    private let spacerList = NSStackView()
    private let syncSpacerSize = NSButton(checkboxWithTitle: "Sync spacer size", target: nil, action: nil)
    private var spacerRows: [UUID: SpacerRow] = [:]
    private var dividerTiles: [UUID: DividerTile] = [:]
    private var displayedIDs: [UUID] = []
    private let login = NSButton(checkboxWithTitle: "Launch at Login", target: nil, action: nil)
    private let approval = NSButton(title: "Open Login Items…", target: nil, action: nil)
    private let master = NSButton(title: "Show All", target: nil, action: nil)
    private let dividerHeight: MasterDividerControl
    private let dividerOpacity: MasterDividerControl
    private let saved = NSTextField(labelWithString: "")
    private let export = NSButton(title: "Export Settings…", target: nil, action: nil)
    private let automaticChecks = NSButton(checkboxWithTitle: "Automatically check for updates", target: nil, action: nil)
    private let updates = NSButton(title: "Check for Updates…", target: nil, action: nil)
    private let star = NSButton(title: SpaceBarSupport.starButtonTitle, target: nil, action: nil)
    private let coffee = NSButton(title: SpaceBarSupport.buttonTitle, target: nil, action: nil)
    private let scroll = NSScrollView()
    private var firstRefresh = true

    init(owner: AppDelegate) {
        coordinator = owner
        layouts = LayoutSection(owner: owner)
        dividerHeight = MasterDividerControl(dimension: .height, owner: owner)
        dividerOpacity = MasterDividerControl(dimension: .opacity, owner: owner)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = owner.isUITest ? "SpaceBar — Test" : "SpaceBar"
        window.minSize = NSSize(width: 620, height: 290)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.center()

        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        if let view = window.contentView {
            view.addSubview(root)
            NSLayoutConstraint.activate([
                root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
                root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22),
                root.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
                root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
            ])
        }
        let heading = NSTextField(labelWithString: "A little space in your menu bar.")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        navigation.selectedSegment = SettingsPage.items.rawValue
        navigation.target = self; navigation.action = #selector(changePage)
        navigation.setAccessibilityLabel("SpaceBar Settings pages")
        let header = NSStackView(views: [heading, NSView(), navigation])
        header.alignment = .centerY
        appendFullWidth(header, to: root)
        appendFullWidth(separator(), to: root)

        configureItems()
        configureGeneral()
        pages.tabViewType = .noTabsNoBorder
        let pageViews: [NSView] = [scroll, topAlignedPage(layouts), topAlignedPage(general)]
        for (page, view) in zip(SettingsPage.allCases, pageViews) {
            let tab = NSTabViewItem(identifier: page.rawValue)
            tab.label = page.title
            tab.view = view
            pages.addTabViewItem(tab)
        }
        pages.setContentHuggingPriority(.defaultLow, for: .vertical)
        pages.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        appendFullWidth(pages, to: root)
        pages.heightAnchor.constraint(greaterThanOrEqualToConstant: 145).isActive = true

        appendFullWidth(separator(), to: root)
        saved.font = .systemFont(ofSize: 12)
        saved.toolTip = "Item settings save automatically. macOS can hide spacers in a crowded menu bar. You can still edit or delete them in Settings."
        let footer = NSStackView(views: [saved, NSView(), NSButton(title: "Quit", target: self, action: #selector(quitApp))])
        footer.alignment = .centerY
        appendFullWidth(footer, to: root)
    }

    required init?(coder: NSCoder) { fatalError("Not implemented") }

    private func configureItems() {
        master.target = self
        master.action = #selector(toggleAll)
        master.bezelStyle = .rounded
        master.toolTip = "Temporarily show spacer numbers and outlines, and dividers at full opacity. Closing Settings turns this off."
        addSpacerButton.target = self; addSpacerButton.action = #selector(addSpacer)
        addDividerButton.target = self; addDividerButton.action = #selector(addDivider)
        addFlex.target = self; addFlex.action = #selector(addFlexSpacer)
        for button in [addSpacerButton, addDividerButton, addFlex] { button.bezelStyle = .rounded }
        let instructions = NSTextField(labelWithString: "Hold ⌘ and drag in the menu bar to arrange items.")
        instructions.font = .systemFont(ofSize: 12)
        instructions.textColor = .secondaryLabelColor
        itemTools.alignment = .centerY
        for view in [instructions, NSView(), master] { itemTools.addArrangedSubview(view) }

        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        content.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 4, right: 0)
        content.translatesAutoresizingMaskIntoConstraints = false
        configureSection(dividerSection, title: "Dividers", controls: [addDividerButton])
        for (title, control) in [("Height", dividerHeight), ("Opacity", dividerOpacity)] {
            appendFullWidth(masterRow(title: title, control: control), to: dividerSection)
        }
        dividerGrid.orientation = .vertical
        dividerGrid.alignment = .leading
        dividerGrid.spacing = 5
        appendFullWidth(dividerGrid, to: dividerSection)

        flexHeader = configureSection(flexSection, title: "Flex Spacer", controls: [addFlex])
        flexList.orientation = .vertical; flexList.alignment = .leading
        appendFullWidth(flexList, to: flexSection)

        syncSpacerSize.target = self
        syncSpacerSize.action = #selector(toggleSpacerSizeSync)
        syncSpacerSize.toolTip = "Match standard spacers to the first one listed. Any of their width sliders then resizes them together."
        configureSection(spacerSection, title: "Spacers", controls: [syncSpacerSize, addSpacerButton])
        spacerList.orientation = .vertical
        spacerList.alignment = .leading
        spacerList.spacing = 3
        appendFullWidth(spacerList, to: spacerSection)

        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.documentView = content
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
    }

    private func configureGeneral() {
        general.orientation = .vertical
        general.alignment = .leading
        general.spacing = 12
        login.target = self; login.action = #selector(toggleLogin)
        approval.target = self; approval.action = #selector(openLoginSettings)
        approval.bezelStyle = .rounded
        let loginRow = NSStackView(views: [login, approval])
        loginRow.spacing = 8; loginRow.alignment = .centerY
        export.target = self; export.action = #selector(exportSettings)
        export.bezelStyle = .rounded
        updates.target = self; updates.action = #selector(checkUpdates)
        updates.bezelStyle = .rounded
        updates.toolTip = coordinator?.updateCoordinator.updateDescription
        let maintenance = NSStackView(views: [export, updates])
        maintenance.spacing = 8
        let feedback = NSButton(title: "Send Feedback…", target: self, action: #selector(openFeedback))
        feedback.bezelStyle = .rounded
        feedback.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: nil)
        feedback.imagePosition = .imageLeading
        feedback.toolTip = "Report a problem or suggest an improvement on SpaceBar’s GitHub page."
        automaticChecks.target = self; automaticChecks.action = #selector(toggleAutomaticChecks)
        automaticChecks.toolTip = "Checks for new versions in the background and shows an alert. You choose when to download and install."
        let preferences = NSStackView(views: [loginRow, automaticChecks, maintenance, feedback])
        preferences.orientation = .vertical; preferences.alignment = .leading; preferences.spacing = 11

        coffee.target = self; coffee.action = #selector(openSupport)
        coffee.bezelStyle = .rounded
        coffee.toolTip = "Support SpaceBar on Ko-fi. Completely optional."
        let supportCopy = NSStackView(); supportCopy.orientation = .vertical; supportCopy.alignment = .leading; supportCopy.spacing = 3
        let supportTitle = NSTextField(labelWithString: "Enjoying SpaceBar?")
        supportTitle.font = .systemFont(ofSize: 13, weight: .medium)
        let supportNote = NSTextField(labelWithString: "A coffee helps keep it free.")
        supportNote.font = .systemFont(ofSize: 11); supportNote.textColor = .secondaryLabelColor
        supportCopy.addArrangedSubview(supportTitle); supportCopy.addArrangedSubview(supportNote)
        let supportHeading = NSStackView(views: [SupportArtwork.view(size: 36), supportCopy])
        supportHeading.spacing = 10; supportHeading.alignment = .centerY
        star.target = self; star.action = #selector(openGitHub)
        star.bezelStyle = .rounded
        star.image = NSImage(systemSymbolName: "star", accessibilityDescription: nil)
        star.imagePosition = .imageLeading
        star.toolTip = SpaceBarSupport.starMessage
        let supportActions = NSStackView(views: [star, coffee])
        supportActions.spacing = 8
        let support = NSStackView(views: [supportHeading, supportActions])
        support.orientation = .vertical; support.alignment = .trailing; support.spacing = 8
        let columns = NSStackView(views: [preferences, NSView(), support])
        columns.alignment = .top
        columns.spacing = 16
        appendFullWidth(columns, to: general)
    }

    @discardableResult
    private func configureSection(_ section: NSStackView, title: String, controls: [NSView]) -> NSStackView {
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 6
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        let header = NSStackView(views: [label, NSView()] + controls)
        header.spacing = 10; header.alignment = .centerY
        appendFullWidth(header, to: section)
        return header
    }

    private func separator() -> NSBox {
        let divider = NSBox()
        divider.boxType = .separator
        return divider
    }

    private func appendFullWidth(_ view: NSView, to stack: NSStackView) {
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func topAlignedPage(_ contents: NSView) -> NSView {
        let page = NSView()
        contents.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(contents)
        NSLayoutConstraint.activate([
            contents.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            contents.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            contents.topAnchor.constraint(equalTo: page.topAnchor)
        ])
        return page
    }

    func selectPage(_ page: SettingsPage) {
        navigation.selectedSegment = page.rawValue
        pages.selectTabViewItem(at: page.rawValue)
        fitPage()
    }

    @objc private func changePage() {
        if let page = SettingsPage(rawValue: navigation.selectedSegment) { selectPage(page) }
    }

    private func fitPage(onlyGrow: Bool = false) {
        guard let window, let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let page = SettingsPage(rawValue: navigation.selectedSegment) ?? .items
        let minimum: CGFloat
        let height: CGFloat
        switch page {
        case .items: height = content.fittingSize.height; minimum = 595
        case .layouts: height = layouts.fittingSize.height; minimum = 290
        case .general: height = general.fittingSize.height; minimum = 290
        }
        let chrome = window.frame.height - pages.frame.height
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame
        let limit = min(900, (visible?.height ?? 920) - 20)
        let desired = min(limit, max(minimum, ceil(height + chrome + 8)))
        guard abs(window.frame.height - desired) > 1, !onlyGrow || desired > window.frame.height else { return }
        var frame = window.frame
        let top = min(visible?.maxY ?? frame.maxY, frame.maxY)
        frame.origin.y = max(visible?.minY ?? 0, top - desired)
        frame.size.height = desired
        window.setFrame(frame, display: window.isVisible)
    }

    private func masterRow(title: String, control: MasterDividerControl) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let row = NSStackView(views: [label, control])
        row.distribution = .fill
        row.spacing = 12
        row.alignment = .centerY
        return row
    }

    func windowWillClose(_ notification: Notification) { coordinator?.managementWindowDidClose() }

    func refresh() {
        guard let owner = coordinator else { return }
        let ids = owner.configuration.items.map(\.id)
        let initial = firstRefresh
        let itemsChanged = initial || displayedIDs != ids
        // Group the presentation only; keep configuration order and native identities.
        // Keep live spacer sliders in place unless items have been added or removed.
        if itemsChanged {
            firstRefresh = false
            displayedIDs = ids
            rebuildSections(owner)
        }
        for item in owner.configuration.items {
            let number = owner.number(for: item.id)
            spacerRows[item.id]?.refresh(owner.controllers[item.id]?.configuration ?? item, number: number)
            flexRows[item.id]?.refresh(item, number: number)
            dividerTiles[item.id]?.refresh(item, number: number)
        }
        master.isEnabled = !ids.isEmpty && owner.startupError == nil && !owner.layoutManager.isBusy
        let canAdd = !owner.layoutManager.isBusy && owner.startupError == nil
        addSpacerButton.isEnabled = canAdd
        addDividerButton.isEnabled = canAdd
        let hasFlex = owner.configuration.items.contains { $0.kind == .flexSpacer }
        addFlex.isEnabled = canAdd && !hasFlex
        flexHeader?.isHidden = hasFlex
        syncSpacerSize.state = owner.configuration.syncSpacerSize ? .on : .off
        master.title = owner.allItemsHighlighted ? "Hide All" : "Show All"
        let status = SMAppService.mainApp.status
        login.state = status == .enabled ? .on : (status == .requiresApproval ? .mixed : .off)
        login.isEnabled = !owner.isUITest
        login.toolTip = owner.loginTitle
        approval.isHidden = status != .requiresApproval && status != .notFound
        dividerHeight.refresh()
        dividerOpacity.refresh()
        layouts.refresh()
        refreshSaveStatus()
        if itemsChanged && navigation.selectedSegment == SettingsPage.items.rawValue { fitPage(onlyGrow: !initial) }
    }

    private func rebuildSections(_ owner: AppDelegate) {
        for view in content.arrangedSubviews { content.removeArrangedSubview(view); view.removeFromSuperview() }
        for view in spacerList.arrangedSubviews { spacerList.removeArrangedSubview(view); view.removeFromSuperview() }
        for view in flexList.arrangedSubviews { flexList.removeArrangedSubview(view); view.removeFromSuperview() }
        // Detach tiles before discarding their old grid rows so they can be reused.
        for tile in dividerTiles.values { tile.removeFromSuperview() }
        for view in dividerGrid.arrangedSubviews { dividerGrid.removeArrangedSubview(view); view.removeFromSuperview() }
        let items = owner.configuration.items
        spacerRows = spacerRows.filter { key, _ in items.contains { $0.id == key && $0.kind == .spacer } }
        dividerTiles = dividerTiles.filter { key, _ in items.contains { $0.id == key && $0.kind == .divider } }
        flexRows = flexRows.filter { key, _ in items.contains { $0.id == key && $0.kind == .flexSpacer } }
        if let error = owner.startupError {
            let label = NSTextField(wrappingLabelWithString: error)
            label.textColor = .systemRed
            content.addArrangedSubview(label)
            label.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -12).isActive = true
            content.addArrangedSubview(NSButton(title: "Open Settings Folder", target: self, action: #selector(openSettings)))
            return
        }
        appendFullWidth(itemTools, to: content)
        for section in [dividerSection, flexSection, spacerSection] {
            appendFullWidth(separator(), to: content)
            appendFullWidth(section, to: content)
        }
        let flexible = items.filter { $0.kind == .flexSpacer }
        if flexible.isEmpty { flexList.addArrangedSubview(emptyLabel("Keep a gap centered as menu bar items change.")) }
        for item in flexible {
            let row = flexRows[item.id] ?? FlexSpacerRow(item: item, owner: owner)
            flexRows[item.id] = row
            flexList.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: flexList.widthAnchor).isActive = true
        }
        let dividers = items.filter { $0.kind == .divider }
        if dividers.isEmpty { dividerGrid.addArrangedSubview(emptyLabel("No dividers yet.")) }
        for start in stride(from: 0, to: dividers.count, by: 3) {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 12
            for column in 0..<3 {
                let index = start + column
                if index < dividers.count {
                    let item = dividers[index]
                    let tile = dividerTiles[item.id] ?? DividerTile(item: item, owner: owner)
                    dividerTiles[item.id] = tile
                    row.addArrangedSubview(tile)
                } else {
                    row.addArrangedSubview(NSView())
                }
            }
            dividerGrid.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: dividerGrid.widthAnchor).isActive = true
        }
        let spacers = items.filter { $0.kind == .spacer }
        if spacers.isEmpty { spacerList.addArrangedSubview(emptyLabel("No standard spacers yet.")) }
        for item in spacers {
            let row = spacerRows[item.id] ?? SpacerRow(item: item, owner: owner)
            spacerRows[item.id] = row
            spacerList.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: spacerList.widthAnchor).isActive = true
        }
    }

    private func emptyLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    func refreshSaveStatus() {
        guard let owner = coordinator else { return }
        let failed = owner.startupError != nil || owner.saveError != nil
        saved.stringValue = owner.updateCoordinator.waitingMessage ?? "\(failed ? "⚠" : (owner.isPreviewing ? "◌" : "✓"))  \(owner.saveStatus)"
        saved.textColor = failed ? .systemRed : (owner.isPreviewing ? .secondaryLabelColor : .systemGreen)
        export.isEnabled = !failed && !owner.isPreviewing
        syncSpacerSize.isEnabled = owner.startupError == nil && !owner.layoutManager.isBusy && !owner.isPreviewing
        updates.isEnabled = owner.updateCoordinator.canCheck
        automaticChecks.isEnabled = owner.updateCoordinator.canAutomaticallyCheck
        automaticChecks.state = owner.updateCoordinator.automaticallyChecksForUpdates ? .on : .off
        if owner.updateCoordinator.availability == .development {
            automaticChecks.toolTip = "Public updates are disabled in this development copy."
        }
    }

    func refreshSpacerWidths(_ items: [ItemConfiguration]) {
        for item in items { spacerRows[item.id]?.refreshWidth(item) }
    }

    func revealSpacer(_ id: UUID) {
        guard let row = spacerRows[id], let window, window.isVisible else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        row.scrollToVisible(row.bounds)
    }

    @objc private func addSpacer() { coordinator?.add(.spacer) }
    @objc private func addDivider() { coordinator?.add(.divider) }
    @objc private func addFlexSpacer() { coordinator?.add(.flexSpacer) }
    @objc private func toggleSpacerSizeSync() {
        guard let coordinator else { return }
        coordinator.setSpacerSizeSync(syncSpacerSize.state == .on)
        syncSpacerSize.state = coordinator.configuration.syncSpacerSize ? .on : .off
    }
    @objc private func toggleAll() { coordinator?.toggleAllHighlights() }
    @objc private func toggleLogin() { coordinator?.toggleLogin() }
    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func exportSettings() { coordinator?.exportSettings() }
    @objc private func toggleAutomaticChecks() {
        coordinator?.updateCoordinator.setAutomaticallyChecksForUpdates(automaticChecks.state == .on)
    }
    @objc private func checkUpdates() { coordinator?.updateCoordinator.check() }
    @objc private func openFeedback() { NSWorkspace.shared.open(SpaceBarSupport.feedbackURL) }
    @objc private func openGitHub() { NSWorkspace.shared.open(SpaceBarSupport.githubURL) }
    @objc private func openSupport() { NSWorkspace.shared.open(SpaceBarSupport.url) }
    @objc private func quitApp() { NSApp.terminate(nil) }
    @objc private func openSettings() {
        guard let owner = coordinator else { return }
        NSWorkspace.shared.open(owner.store.url.deletingLastPathComponent())
    }
}

@MainActor
private final class SpacerRow: NSStackView {
    private let id: UUID
    private weak var coordinator: AppDelegate?
    private let control: DimensionControl
    private let title = NSTextField(labelWithString: "")
    private let visibility = NSButton(title: "Show", target: nil, action: nil)
    private let clone = NSButton(title: "Clone", target: nil, action: nil)
    private let remove = NSButton()

    init(item: ItemConfiguration, owner: AppDelegate) {
        precondition(item.kind == .spacer)
        id = item.id
        coordinator = owner
        control = DimensionControl(item: item, dimension: .width, owner: owner)
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 12
        distribution = .fill
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.widthAnchor.constraint(equalToConstant: 82).isActive = true
        visibility.target = self
        visibility.action = #selector(toggleVisibility)
        visibility.bezelStyle = .rounded
        visibility.widthAnchor.constraint(equalToConstant: 64).isActive = true
        clone.target = self
        clone.action = #selector(cloneItem)
        clone.bezelStyle = .rounded
        remove.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Remove spacer")
        remove.bezelStyle = .rounded
        remove.target = self
        remove.action = #selector(removeItem)
        remove.widthAnchor.constraint(equalToConstant: 32).isActive = true
        for view in [title, control, visibility, clone, remove] { addArrangedSubview(view) }
        heightAnchor.constraint(equalToConstant: 31).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("Not implemented") }

    func refresh(_ item: ItemConfiguration, number: Int) {
        refreshWidth(item)
        title.stringValue = "Spacer \(number)"
        visibility.title = item.isHighlighted ? "Hide" : "Show"
        visibility.state = item.isHighlighted ? .on : .off
        visibility.toolTip = "\(visibility.title) spacer \(number) in the menu bar"
        visibility.setAccessibilityLabel("\(visibility.title) number for spacer \(number)")
        clone.isEnabled = coordinator?.layoutManager.isBusy != true
        remove.isEnabled = clone.isEnabled
        clone.toolTip = "Add a spacer of the same width as spacer \(number)."
        clone.setAccessibilityLabel("Clone spacer \(number)")
        remove.setAccessibilityLabel("Remove spacer \(number)")
    }

    func refreshWidth(_ item: ItemConfiguration) { control.refresh(item) }

    @objc private func toggleVisibility() { coordinator?.toggleHighlight(id) }
    @objc private func cloneItem() { coordinator?.cloneSpacer(id) }
    @objc private func removeItem() { coordinator?.remove(id) }
}

@MainActor
private final class DividerTile: NSStackView {
    private let id: UUID
    private weak var coordinator: AppDelegate?
    private let visibility = NSButton(title: "", target: nil, action: nil)
    private let remove = NSButton()

    init(item: ItemConfiguration, owner: AppDelegate) {
        id = item.id
        coordinator = owner
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        distribution = .fill
        spacing = 6
        visibility.target = self
        visibility.action = #selector(toggleVisibility)
        visibility.bezelStyle = .rounded
        visibility.setContentHuggingPriority(.defaultLow, for: .horizontal)
        remove.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Remove divider")
        remove.bezelStyle = .rounded
        remove.target = self
        remove.action = #selector(removeItem)
        remove.widthAnchor.constraint(equalToConstant: 32).isActive = true
        addArrangedSubview(visibility)
        addArrangedSubview(remove)
        heightAnchor.constraint(equalToConstant: 32).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("Not implemented") }

    func refresh(_ item: ItemConfiguration, number: Int) {
        visibility.title = "\(item.isHighlighted ? "Hide" : "Show") Divider \(number)"
        visibility.state = item.isHighlighted ? .on : .off
        visibility.setAccessibilityLabel("\(item.isHighlighted ? "Hide" : "Show") number for divider \(number)")
        visibility.toolTip = "Identify divider \(number) in the menu bar without changing its position"
        remove.setAccessibilityLabel("Remove divider \(number)")
        remove.toolTip = "Remove divider \(number)"
    }

    @objc private func toggleVisibility() { coordinator?.toggleHighlight(id) }
    @objc private func removeItem() { coordinator?.remove(id) }
}

@MainActor
private final class TopAlignedStackView: NSStackView {
    override var isFlipped: Bool { true }
}
