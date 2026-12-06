import SwiftUI

/// Design tokens for AtelierStudio's dark charcoal creative workspace.
public enum StudioTheme {
    // MARK: - Surface Palette
    public static let canvasBackdrop = Color(red: 0.067, green: 0.071, blue: 0.078)     // #111214 near-black
    public static let panelPrimary   = Color(red: 0.110, green: 0.114, blue: 0.129)     // #1C1D21 dark charcoal
    public static let panelSecondary = Color(red: 0.145, green: 0.153, blue: 0.173)     // #25272C elevated panel
    public static let panelElevated  = Color(red: 0.188, green: 0.196, blue: 0.220)     // #303238 floating HUD
    public static let borderSubtle   = Color.white.opacity(0.08)
    public static let borderActive   = Color.white.opacity(0.22)

    // MARK: - Ink & Accents
    public static let textPrimary    = Color(red: 0.945, green: 0.953, blue: 0.969)     // #F1F3F7
    public static let textSecondary  = Color(red: 0.631, green: 0.655, blue: 0.702)     // #A1A7B3
    public static let textMuted      = Color(red: 0.431, green: 0.451, blue: 0.494)     // #6E737E
    public static let accentBlue     = Color(red: 0.239, green: 0.522, blue: 0.961)     // #3D85F5
    public static let accentAmber    = Color(red: 0.961, green: 0.651, blue: 0.137)     // #F5A623
    public static let dangerRed      = Color(red: 0.898, green: 0.282, blue: 0.302)     // #E5484D
    public static let successGreen   = Color(red: 0.196, green: 0.745, blue: 0.467)     // #32BE77

    // MARK: - Geometry
    public static let panelCornerRadius: CGFloat = 14
    public static let controlCornerRadius: CGFloat = 9
    public static let toolbarHeight: CGFloat = 52
    public static let sidebarWidth: CGFloat = 310
}
