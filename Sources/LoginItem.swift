import AppKit
import ServiceManagement

let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Lyra"

protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginService {}

struct LoginItem {
    let service: LoginService
    init(service: LoginService = SMAppService.mainApp) { self.service = service }

    // Always use macOS as the source of truth, including changes made outside the app.
    var checked: Bool { service.status == .enabled }
    var title: String {
        service.status == .requiresApproval ? "登录时自动启动（需系统允许）…" : "登录时自动启动"
    }

    enum Result: Equatable { case updated, needsApproval, unavailable }
    func toggle() throws -> Result {
        let turnOn = !checked
        if service.status == .requiresApproval { return .needsApproval }
        do {
            if turnOn { try service.register() }
            else { try service.unregister() }
        } catch {
            if turnOn && service.status == .requiresApproval { return .needsApproval }
            if turnOn ? checked : service.status == .notRegistered { return .updated }
            throw error
        }
        if turnOn && service.status == .requiresApproval { return .needsApproval }
        return checked == turnOn ? .updated : .unavailable
    }

    func handleSelection() {
        let alert = NSAlert()
        do {
            switch try toggle() {
            case .updated: return
            case .needsApproval:
                alert.messageText = "需要允许 \(productName) 在登录时启动"
                alert.informativeText = "请在系统设置的「登录项」中允许 \(productName)。"
            case .unavailable:
                alert.messageText = "登录项状态未更新"
                alert.informativeText = "请在系统设置中检查 \(productName) 的登录项。"
            }
        } catch {
            alert.messageText = "无法更改 \(productName) 的登录项"
            alert.informativeText = error.localizedDescription
        }
        alert.addButton(withTitle: "打开登录项设置")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
    }
}
