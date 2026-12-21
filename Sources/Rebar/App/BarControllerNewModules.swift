import Foundation

/// Milestone 10 wiring for the bar: Focus/keyboard sources and the control socket.
@MainActor
extension BarController {
    // MARK: - Sources

    func startFocusAndKeyboardSources() {
        keyboardSource.start { [weak self] info in
            guard let self, info != self.state.keyboard else { return }
            self.state.keyboard = info
            self.renderAll()
        }
        if store.config.modules.focus.enabled {
            startFocusSource()
        }
    }

    func stopFocusAndKeyboardSources() {
        focusSource.stop()
        keyboardSource.stop()
    }

    private func startFocusSource() {
        focusSource.start { [weak self] info in
            guard let self, info != self.state.focus else { return }
            self.state.focus = info
            self.renderAll()
        }
    }

    /// Keeps the Focus source in sync with `[modules.focus] enabled` after a live reload.
    func updateFocusSource() {
        if store.config.modules.focus.enabled {
            if !focusSource.isStarted { startFocusSource() }
        } else if focusSource.isStarted {
            focusSource.stop()
            if state.focus != nil { state.focus = nil }
        }
    }

    // MARK: - Control socket

    func startControlServer() {
        let server = ControlSocketServer()
        let started = server.start { [weak self] request in
            guard let self else { return .error("bar is stopping") }
            return await self.handleControlRequest(request)
        }
        if started {
            controlServer = server
        } else {
            Log.control.error("control socket unavailable; rebar set/get will not work")
        }
    }

    func stopControlServer() {
        controlServer?.stop()
        controlServer = nil
    }

    func handleControlRequest(_ request: ControlRequest) -> ControlReply {
        switch request {
        case .set(let id, let patch):
            guard store.config.modules.custom[id] != nil else {
                return .error("unknown custom module '\(id)'")
            }
            let current = state.custom[id] ?? CustomModuleValue()
            let next = patch.apply(to: current)
            if next != current {
                state.custom[id] = next
                renderAll()
            }
            return .ok()
        case .get(let id):
            guard store.config.modules.custom[id] != nil else {
                return .error("unknown custom module '\(id)'")
            }
            let value = state.custom[id] ?? CustomModuleValue()
            return .ok(ControlProtocol.encodeValue(value))
        case .privacy(let action):
            let on = applyPrivacy(action)
            return .ok(on ? "on" : "off")
        case .settings:
            showSettings()
            return .ok()
        case .settingsClose:
            closeSettings()
            return .ok()
        }
    }
}
