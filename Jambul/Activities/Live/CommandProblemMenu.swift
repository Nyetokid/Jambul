import AppKit

/// Only present while there are failures or disconnects to review, even after the last command has gone.
@MainActor
final class CommandProblemMenu: NSObject {
    let item = NSMenuItem(title: String(localized: "Command Issues"), action: nil, keyEquivalent: "")
    private weak var activity: CommandActivity?

    override init() {
        super.init()
        item.isHidden = true
    }

    func update(_ activity: CommandActivity?) {
        self.activity = activity
        guard let activity, !activity.problems.isEmpty else {
            item.isHidden = true
            item.submenu = nil
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Click an issue to dismiss it"), action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        for problem in activity.problems {
            let row = menu.addItem(withTitle: "\(problem.reason) · \(problem.name)", action: #selector(dismiss),
                                   keyEquivalent: "")
            row.target = self
            row.representedObject = problem.id
        }
        item.submenu = menu
        item.isHidden = false
    }

    @objc private func dismiss(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        activity?.dismissProblem(id: id)
    }
}
