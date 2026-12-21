import Foundation

extension BarController {
    /// Opens, moves or closes the single popup for a clicked module pill (SPEC §14.5).
    func handlePopupClick(display: DisplayInfo, region: BarHitRegion) {
        guard case .module(let names) = region.kind else {
            popupHost.close()
            return
        }
        let module = names.first { name in
            if case .popup = ClickActionResolver.action(for: name, config: store.config) { return true }
            return false
        }
        guard let module, let kind = PopupKind(rawValue: module),
              let hit = renderer.pillHit(display: display, region: region, module: module)
        else {
            popupHost.close()
            return
        }
        popupHost.configure(resolved: store.resolved, appearance: resolvedAppearance(), privacy: state.privacyMode)
        let anchor = PopupAnchor(
            moduleRect: hit.moduleRect,
            barRect: hit.barRect,
            screenFrame: hit.screenFrame
        )
        popupHost.toggle(module: module, kind: kind, anchor: anchor, scale: hit.scale)
        ticker.wake()
    }
}
