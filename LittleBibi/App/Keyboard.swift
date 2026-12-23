import SwiftUI
import UIKit

enum Keyboard {
    static func hide() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

extension View {
    /// Klavyenin üstüne "Kapat" koyar; sayfa kaydırılınca da klavye kapanır.
    func keyboardDismissable() -> some View {
        scrollDismissesKeyboard(.immediately)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        Keyboard.hide()
                    } label: {
                        Label("Kapat", systemImage: "keyboard.chevron.compact.down")
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
    }
}
