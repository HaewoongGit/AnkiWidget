import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let state = AppState()
    private var panel: FloatingPanel?
    private var statusItem: NSStatusItem?
    private var hotKeyManager: HotKeyManager?
    private var localKeyMonitor: Any?
    private var appNapActivity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        appNapActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Keep AnkiWidget hotkeys responsive"
        )

        let contentView = ContentView(
            state: state,
            onHide: { [weak self] in
                self?.hidePanel()
            },
            onQuit: { [weak self] in
                self?.quitApp()
            }
        )
        let floatingPanel = FloatingPanel(contentView: contentView)
        self.panel = floatingPanel

        setupMenuBar()
        setupHotKey()
        setupLocalKeyMonitor()
        showPanel()
        state.startAutoSync(interval: 180)

        Task {
            await state.initialize()
        }
    }

    private var isTerminating = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isTerminating {
            return .terminateNow
        }
        isTerminating = true
        state.stopAutoSync()
        hotKeyManager?.unregisterAll()

        var replied = false
        let finishTermination: @MainActor () -> Void = {
            guard !replied else { return }
            replied = true
            NSApp.reply(toApplicationShouldTerminate: true)
        }

        // Hard 2s timeout so quit never hangs if AnkiConnect/sync stalls
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            finishTermination()
        }

        Task { @MainActor in
            await state.syncCollection()
            finishTermination()
        }
        return .terminateLater
    }

    private func setupHotKey() {
        let manager = HotKeyManager { [weak self] action in
            self?.handleHotKeyAction(action)
        }
        manager.registerBossHotKey()
        self.hotKeyManager = manager
    }

    private func setupLocalKeyMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let panel = self.panel,
                  panel.isVisible,
                  panel.isKeyWindow else {
                return event
            }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if modifiers == .command, event.keyCode == 6 { // Cmd+Z
                self.handleHotKeyAction(.undo)
                return nil
            }
            guard modifiers.isEmpty else { return event }

            switch event.keyCode {
            case 19, 84: // 2, Keypad 2
                self.handleHotKeyAction(.revealAnswer)
                return nil
            case 18, 83: // 1, Keypad 1
                self.handleHotKeyAction(.submitEase(1))
                return nil
            case 20, 85: // 3, Keypad 3
                self.handleHotKeyAction(.submitEase(3))
                return nil
            default:
                return event
            }
        }
    }

    private func handleHotKeyAction(_ action: StudyHotKeyAction) {
        switch action {
        case .toggleVisibility:
            togglePanel()
        case .revealAnswer:
            guard state.currentCard != nil,
                  !state.isShowingAnswer,
                  !state.isLoading else { return }
            Task { await state.revealAnswer() }
        case .submitEase(let ease):
            guard (ease == 1 || ease == 3),
                  let card = state.currentCard,
                  state.isShowingAnswer,
                  !state.isLoading,
                  card.buttons.contains(ease) else { return }
            Task { await state.submitAnswer(ease: ease) }
        case .undo:
            guard !state.isLoading else { return }
            Task { await state.undoLastReview() }
        }
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "rectangle.bottomhalf.inset.filled",
                accessibilityDescription: "AnkiWidget"
            )
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        NSApp.activate(ignoringOtherApps: true)
        menu.removeAllItems()

        let isVisible = panel?.isVisible ?? false
        let toggleTitle = isVisible ? "위젯 숨기기 (⌥Space)" : "위젯 표시 (⌥Space)"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(togglePanel), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let resetPosItem = NSMenuItem(title: "우측 하단 위치 초기화", action: #selector(resetPosition), keyEquivalent: "")
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        let syncNowItem = NSMenuItem(title: "지금 서버 동기화", action: #selector(syncNowAction), keyEquivalent: "")
        syncNowItem.target = self
        menu.addItem(syncNowItem)

        menu.addItem(.separator())

        // Deck submenu
        let deckMenuItem = NSMenuItem(title: "덱 선택", action: nil, keyEquivalent: "")
        let deckSubmenu = NSMenu()
        if state.decks.isEmpty {
            let emptyItem = NSMenuItem(title: "덱 없음 (Anki 확인)", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            deckSubmenu.addItem(emptyItem)
        } else {
            for deck in state.decks {
                let dItem = NSMenuItem(title: deck, action: #selector(selectDeckFromMenu(_:)), keyEquivalent: "")
                dItem.target = self
                dItem.representedObject = deck
                if state.selectedDeck == deck {
                    dItem.state = .on
                }
                deckSubmenu.addItem(dItem)
            }
        }
        deckSubmenu.addItem(.separator())
        let refreshDecksItem = NSMenuItem(title: "덱 목록 새로고침", action: #selector(refreshDecksAction), keyEquivalent: "")
        refreshDecksItem.target = self
        deckSubmenu.addItem(refreshDecksItem)
        deckMenuItem.submenu = deckSubmenu
        menu.addItem(deckMenuItem)

        // Opacity submenu
        let opacityMenuItem = NSMenuItem(title: "투명도", action: nil, keyEquivalent: "")
        let opacitySubmenu = NSMenu()
        for pct in [30, 50, 75, 85, 100] {
            let val = Double(pct) / 100.0
            let oItem = NSMenuItem(title: "\(pct)%", action: #selector(selectOpacity(_:)), keyEquivalent: "")
            oItem.target = self
            oItem.representedObject = val
            if abs(state.opacity - val) < 0.02 {
                oItem.state = .on
            }
            opacitySubmenu.addItem(oItem)
        }
        opacityMenuItem.submenu = opacitySubmenu
        menu.addItem(opacityMenuItem)

        // Stealth hover toggle
        let hoverItem = NSMenuItem(
            title: "마우스 올릴 때만 선명하게",
            action: #selector(toggleStealthHover),
            keyEquivalent: ""
        )
        hoverItem.target = self
        hoverItem.state = state.stealthHoverMode ? .on : .off
        menu.addItem(hoverItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "종료", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func showPanel() {
        panel?.orderFront(nil)
        hotKeyManager?.registerStudyHotKeys()
    }

    private func hidePanel() {
        panel?.orderOut(nil)
        hotKeyManager?.unregisterStudyHotKeys()
    }

    @objc private func togglePanel() {
        guard let panel else { return }
        if panel.isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    @objc private func resetPosition() {
        panel?.positionBottomRight()
        showPanel()
    }

    @objc private func selectDeckFromMenu(_ sender: NSMenuItem) {
        guard let deck = sender.representedObject as? String else { return }
        Task {
            await state.selectDeck(deck)
            showPanel()
        }
    }

    @objc private func refreshDecksAction() {
        Task {
            await state.refreshDecks()
        }
    }

    @objc private func selectOpacity(_ sender: NSMenuItem) {
        guard let val = sender.representedObject as? Double else { return }
        state.opacity = val
    }

    @objc private func toggleStealthHover() {
        state.stealthHoverMode.toggle()
    }

    @objc private func syncNowAction() {
        Task {
            await state.syncCollection(showFeedback: true)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
