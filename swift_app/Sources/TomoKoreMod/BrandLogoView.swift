import AppKit
import SwiftUI

struct BrandLogoView: View {
    enum LogoSize {
        case small
        case sidebar
        case header
        case custom(length: CGFloat, cornerRadius: CGFloat)

        var length: CGFloat {
            switch self {
            case .small: return 22
            case .sidebar: return 48
            case .header: return 54
            case .custom(let length, _): return length
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .small: return 6
            case .sidebar: return 12
            case .header: return 14
            case .custom(_, let cornerRadius): return cornerRadius
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    let size: LogoSize

    init(size: LogoSize = .sidebar) {
        self.size = size
    }

    init(size: CGFloat, cornerRadius: CGFloat = 8) {
        self.size = .custom(length: size, cornerRadius: cornerRadius)
    }

    var body: some View {
        logoContent
            .frame(width: size.length, height: size.length)
            .clipShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
            .shadow(color: shadowColor, radius: 2, x: 0, y: 1)
            .accessibilityLabel("TomoKoreMod logo")
    }

    @ViewBuilder private var logoContent: some View {
        if let nsImage = logoImage {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else {
            RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                .fill(Color.blue.opacity(0.92))
                .overlay {
                    Text("!")
                        .font(.system(size: max(12, size.length * 0.48), weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
        }
    }

    private var logoImage: NSImage? {
        Self.cachedLogoImage
    }

    private static let cachedLogoImage: NSImage? = {
        for url in Self.logoCandidates() where FileManager.default.fileExists(atPath: url.path) {
            if let image = NSImage(contentsOf: url) {
                return image
            }
        }
        LaunchLog.append("TomoKoreModLogo.png was not found in bundled or development resources.")
        return nil
    }()

    private static func logoCandidates() -> [URL] {
        var candidates: [URL] = []
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("TomoKoreMod_TomoKoreMod.bundle/Resources/TomoKoreModLogo.png"))
            candidates.append(resourceURL.appendingPathComponent("TomoKoreModLogo.png"))
        }

        candidates.append(Bundle.main.bundleURL.appendingPathComponent("TomoKoreMod_TomoKoreMod.bundle/Resources/TomoKoreModLogo.png"))

        if let executableDirectory = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(executableDirectory.appendingPathComponent("TomoKoreMod_TomoKoreMod.bundle/Resources/TomoKoreModLogo.png"))
        }

        let workingDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        candidates.append(workingDirectory.appendingPathComponent("Sources/TomoKoreMod/Resources/TomoKoreModLogo.png"))
        candidates.append(workingDirectory.appendingPathComponent("swift_app/Sources/TomoKoreMod/Resources/TomoKoreModLogo.png"))

        var seen = Set<String>()
        return candidates.filter { seen.insert($0.path).inserted }
    }

    private var shadowColor: Color {
        colorScheme == .dark ? .white.opacity(0.06) : .black.opacity(0.08)
    }
}
