import Foundation

/// Option for `EffectLabeledMenuRow` (Type / Grid expandable menus).
protocol EffectMenuOption: Hashable, Identifiable {
    var label: String { get }
}
