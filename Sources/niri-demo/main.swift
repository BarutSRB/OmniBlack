import AppKit
import CoreGraphics
import Foundation
import OmniBridge
import OmniCore

@MainActor
final class NiriDemoApp: NSObject, NSApplicationDelegate {
    private var windows: [NSPanel] = []
    private var windowIDs: [UInt32] = []
    private var engine: NiriLayoutEngine!
    private var physics: HyprlandPhysicsEngine!
    private var timer: Timer?
    private var displayArea: CGRect = .zero
    private var currentColumnIndex: Int = 0
    private var lastTime: CFTimeInterval = 0
    private var startTime: CFTimeInterval = 0
    private var currentPhysicalFrames: [UInt32: CGRect] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)

        guard let screen = NSScreen.main else {
            print("[-] Error: No screen available")
            exit(1)
        }

        let screenFrame = screen.frame
        displayArea = CGRect(
            x: 80,
            y: 90,
            width: screenFrame.width - 160,
            height: screenFrame.height - 180
        )

        print("[+] Screen visible bounds: \(displayArea)")

        // Configure Niri Layout Engine
        let settings = NiriSettings(
            gap: 28.0,
            defaultWidth: .proportion(0.55), // Each column takes 55% of viewport
            centerMode: .always,
            windowInset: 0.0
        )
        engine = NiriLayoutEngine(settings: settings)
        engine.setDisplayArea(displayArea, for: 0)

        physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)

        let rib = engine.ribbon(for: 0)
        rib.centerMode = .always

        // Define 3 demo columns
        let colConfigs: [(title: String, subtitle: String, color: NSColor, accent: NSColor)] = [
            (
                "Column 0 • Neovim (Swift 6 Strict)",
                """
                // Sources/OmniCore/WindowVisualTransform.swift
                // 120Hz ProMotion Hardware Matrix Compositor
                
                let transform = WindowVisualTransform.screenTransform(
                    forPresentedRect: visualRect,
                    physicalRect: realRect,
                    semantics: .relativeToFrame
                )
                
                // SLSTransactionSetWindowTransform(cid, wid, transform)
                // Resting Invariant: CGAffineTransform.identity
                """,
                NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.16, alpha: 0.98),
                NSColor(calibratedRed: 0.35, green: 0.65, blue: 1.0, alpha: 1.0)
            ),
            (
                "Column 1 • Niri Ribbon Architecture",
                """
                Niri Horizontal Infinite Column Ribbon Engine
                
                • Infinite horizontal scrolling column track
                • Smooth critically-damped spring physics
                • Hardware trackpad gesture navigation
                • Active column centering: CenterFocusedColumn.always
                • Direct WindowServer GPU composite at 120Hz
                """,
                NSColor(calibratedRed: 0.06, green: 0.16, blue: 0.12, alpha: 0.98),
                NSColor(calibratedRed: 0.25, green: 0.90, blue: 0.60, alpha: 1.0)
            ),
            (
                "Column 2 • Terminal & Compositor Logs",
                """
                Live Compositor & IPC Event Stream
                
                $ omniblackd msg focus-col right
                [+] Column focused: 2
                [+] Active spring step: dt=0.0083s (120 FPS)
                [+] Atomic SLSTransaction committed
                [+] Memory: 0 dropped frames | Latency: 0.2ms
                """,
                NSColor(calibratedRed: 0.15, green: 0.10, blue: 0.22, alpha: 0.98),
                NSColor(calibratedRed: 0.85, green: 0.45, blue: 1.0, alpha: 1.0)
            )
        ]

        for (idx, cfg) in colConfigs.enumerated() {
            let wid = UInt32(1001 + idx)
            windowIDs.append(wid)

            let panel = createDemoPanel(index: idx, config: cfg)
            windows.append(panel)

            let col = NiriColumn(width: .proportion(0.55), windows: [NiriWindowNode(id: wid)])
            rib.appendColumn(col)
        }

        // Focus Column 0 initially
        rib.focusColumn(index: 0)
        currentColumnIndex = 0

        let initialSolved = engine.solve(workspaceID: 0, displayID: 0)
        for (wid, target) in initialSolved {
            currentPhysicalFrames[wid] = target
            if let idx = windowIDs.firstIndex(of: wid) {
                let p = windows[idx]
                p.setFrame(target, display: true)
                p.orderFrontRegardless()
            }
        }

        startTime = CACurrentMediaTime()
        lastTime = startTime

        print("[+] Spawning 120Hz Animation RunLoop...")
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }

        // Schedule navigation sequence:
        // t=1.8s -> Focus Right (Col 1)
        // t=4.5s -> Focus Right (Col 2)
        // t=7.2s -> Focus Left  (Col 1)
        // t=9.8s -> Focus Left  (Col 0)
        // t=12.5s -> Exit
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            print("[*] -> Navigating Right to Column 1...")
            self?.navigateToColumn(1)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in
            print("[*] -> Navigating Right to Column 2...")
            self?.navigateToColumn(2)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 7.2) { [weak self] in
            print("[*] <- Navigating Left to Column 1...")
            self?.navigateToColumn(1)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 9.8) { [weak self] in
            print("[*] <- Navigating Left to Column 0...")
            self?.navigateToColumn(0)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 12.5) { [weak self] in
            print("[+] Navigation demo complete. Exiting...")
            self?.cleanup()
            exit(0)
        }
    }

    private func createDemoPanel(
        index: Int,
        config: (title: String, subtitle: String, color: NSColor, accent: NSColor)
    ) -> NSPanel {
        let initialRect = CGRect(x: 100 + CGFloat(index) * 400, y: 200, width: 750, height: 620)
        let panel = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true

        let container = NSView(frame: NSRect(origin: .zero, size: initialRect.size))
        container.wantsLayer = true
        container.autoresizingMask = [.width, .height]
        container.layer?.backgroundColor = config.color.cgColor
        container.layer?.cornerRadius = 18.0
        container.layer?.borderWidth = (index == 0) ? 3.5 : 1.5
        container.layer?.borderColor = (index == 0) ? config.accent.cgColor : NSColor(white: 0.35, alpha: 0.5).cgColor

        // Header View
        let header = NSView(frame: NSRect(x: 0, y: initialRect.height - 58, width: initialRect.width, height: 58))
        header.autoresizingMask = [.width, .minYMargin]
        header.wantsLayer = true
        header.layer?.backgroundColor = NSColor(white: 0.0, alpha: 0.35).cgColor

        // Window buttons (red, yellow, green dots)
        for (i, dotColor) in [NSColor.systemRed, NSColor.systemYellow, NSColor.systemGreen].enumerated() {
            let dot = NSView(frame: NSRect(x: 20 + CGFloat(i) * 22, y: 22, width: 13, height: 13))
            dot.wantsLayer = true
            dot.layer?.backgroundColor = dotColor.cgColor
            dot.layer?.cornerRadius = 6.5
            header.addSubview(dot)
        }

        // Title Label
        let titleLabel = NSTextField(labelWithString: config.title)
        titleLabel.frame = NSRect(x: 96, y: 17, width: initialRect.width - 110, height: 26)
        titleLabel.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        titleLabel.textColor = config.accent
        header.addSubview(titleLabel)
        container.addSubview(header)

        // Body Text Label
        let bodyLabel = NSTextField(wrappingLabelWithString: config.subtitle)
        bodyLabel.frame = NSRect(x: 32, y: 35, width: initialRect.width - 64, height: initialRect.height - 120)
        bodyLabel.font = NSFont.monospacedSystemFont(ofSize: 15, weight: .medium)
        bodyLabel.textColor = NSColor(white: 0.90, alpha: 1.0)
        bodyLabel.autoresizingMask = [.width, .height]
        container.addSubview(bodyLabel)

        panel.contentView = container
        return panel
    }

    private func navigateToColumn(_ targetIndex: Int) {
        currentColumnIndex = targetIndex
        let rib = engine.ribbon(for: 0)
        rib.focusColumn(index: targetIndex)

        // Update border highlights
        for (idx, panel) in windows.enumerated() {
            if let c = panel.contentView?.layer {
                if idx == targetIndex {
                    c.borderWidth = 4.0
                    c.borderColor = NSColor.systemMint.cgColor
                } else {
                    c.borderWidth = 1.5
                    c.borderColor = NSColor(white: 0.35, alpha: 0.5).cgColor
                }
            }
        }

        let newSolved = engine.solve(workspaceID: 0, displayID: 0)
        for (wid, targetRect) in newSolved {
            let currentVisual = physics.presentedRect(for: wid) ?? currentPhysicalFrames[wid] ?? targetRect
            physics.animateWindow(
                wid: wid,
                from: currentVisual,
                to: targetRect
            )
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = max(0.001, min(0.05, now - lastTime))
        lastTime = now

        _ = physics.step(dt: dt)

        let cid = OmniBridge_GetConnectionID()

        for (idx, wid) in windowIDs.enumerated() {
            guard let visualRect = physics.presentedRect(for: wid),
                  let physicalRect = currentPhysicalFrames[wid] else { continue }

            let panel = windows[idx]
            let realWID = UInt32(panel.windowNumber)

            // 1. Commit WindowServer GPU affine transform directly to live window surface!
            if cid > 0 && realWID > 0 {
                var tx = WindowVisualTransform.screenTransform(
                    forPresentedRect: visualRect,
                    physicalRect: physicalRect,
                    semantics: .relativeToFrame
                )
                withUnsafePointer(to: &tx) { ptr in
                    _ = OmniBridge_SetWindowTransform(cid, realWID, ptr)
                }
            } else {
                panel.setFrame(visualRect, display: true)
            }

            // When spring settles, commit final physical bounds and reset transform to .identity
            if physics.isSettled(wid: wid) {
                currentPhysicalFrames[wid] = visualRect
                panel.setFrame(visualRect, display: true)
                if cid > 0 && realWID > 0 {
                    var idTx = CGAffineTransform.identity
                    withUnsafePointer(to: &idTx) { ptr in
                        _ = OmniBridge_SetWindowTransform(cid, realWID, ptr)
                    }
                    _ = OmniBridge_MoveWindow(cid, realWID, visualRect.origin)
                }
            }
        }
    }

    private func cleanup() {
        timer?.invalidate()
        for p in windows {
            p.close()
        }
    }
}

let app = NSApplication.shared
let delegate = NiriDemoApp()
app.delegate = delegate
app.run()
