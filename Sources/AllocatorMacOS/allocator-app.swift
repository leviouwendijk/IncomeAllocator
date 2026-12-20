import AppKit
import Income
import SwiftUI

@main
struct AllocatorApp: App {
    /// The model, or why plans.frame could not be read.
    private let model: Result<AllocatorModel, any Error>

    init() {
        model = Result { AllocatorModel(plans: try AllocationPlans.load()) }
        NSWindow.allowsAutomaticWindowTabbing = false
        // Run from a terminal as a bare executable, so ask for a Dock icon and focus.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    var body: some Scene {
        Window("Income Allocator", id: "allocator") {
            Group {
                switch model {
                case .success(let model):
                    AllocatorView(model: model)
                case .failure(let error):
                    ScrollView {
                        Text(error.localizedDescription)
                            .monospaced()
                            .textSelection(.enabled)
                            .padding(40)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(minWidth: 1040, minHeight: 720)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .pasteboard) {
                Button("Copy Report") {
                    if case .success(let model) = model { model.copyReport() }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            }
        }
    }
}
