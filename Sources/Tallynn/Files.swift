import Foundation

/// A file's name without its release's version, so "App-1.2.0-x64.zip" and "App-1.3.0-x64.zip" are one: "App-x64.zip".
// ponytail: a build number after the version stays, so files named by build aren't joined.
nonisolated func seriesName(_ name: String, tag: String) -> String {
    let version = versionNumber(tag)
    let base = String(version.prefix { $0.isNumber || $0 == "." })
    var rest = name
    for version in [version, base] where !version.isEmpty && rest == name {
        // A bare "64" could be the end of "win64".
        let before = version.contains(".") ? "(?<![0-9])(?<![0-9]\\.)" : "(?<![0-9A-Za-z])(?<![0-9]\\.)"
        rest = rest.replacing("\(before)[vV]?\(NSRegularExpression.escapedPattern(for: version))(?![0-9]|\\.[0-9])", with: "")
    }
    guard rest != name else { return name }
    rest = rest.replacing("[-_.+]+([-_.+])", with: "$1").replacing("^[-_+]+|[-_.+]+$", with: "")
    return rest.hasPrefix(".") ? "*\(rest)" : rest
}

/// What each of a release's files is across versions. Two that would be one, like "App.zip" next to "App-1.2.0.zip", keep
/// their own names.
nonisolated func seriesNames(_ names: [String], tag: String) -> [String: String] {
    let short = Dictionary(names.map { ($0, seriesName($0, tag: tag)) }, uniquingKeysWith: { name, _ in name })
    let files = Dictionary(grouping: short.keys) { short[$0] }
    return Dictionary(uniqueKeysWithValues: short.map { ($0, files[$1]?.count == 1 && (short[$1] == nil || $0 == $1) ? $1 : $0) })
}

/// "1.2.0" for a release tagged "v1.2.0" or "app@1.2.0".
nonisolated func versionNumber(_ tag: String) -> String { String(tag.drop { !$0.isNumber }) }

/// What a file is for, as far as its name says. The extension alone doesn't decide: a ZIP is for any system, and a name
/// that only mentions another system than its extension's is left unknown.
nonisolated struct FileKind: Equatable {
    enum Role { case installer, package, other }
    let platform: String?
    let role: Role
    let format: String?

    init(_ name: String) {
        let name = name.lowercased()
        let end = name.range(of: "\\.(pkg\\.tar\\.[a-z0-9]+|tar\\.[a-z0-9]+|[a-z0-9]+)$", options: .regularExpression)
        let suffix = end.map { String(name[$0].dropFirst()) } ?? ""
        let words = name[..<(end?.lowerBound ?? name.endIndex)].split { !$0.isLetter && !$0.isNumber }.map(String.init)

        var systems: Set<String> = []
        for word in words {
            if word == "mac" || word == "apple" || ["macos", "mac6", "osx", "darwin"].contains(where: word.hasPrefix) { systems.insert("macOS") }
            if word == "win" || ["windows", "win3", "win6", "winarm"].contains(where: word.hasPrefix) { systems.insert("Windows") }
            if ["linux", "ubuntu", "debian", "fedora", "alpine", "musl"].contains(where: word.hasPrefix) { systems.insert("Linux") }
            if word.hasPrefix("freebsd") { systems.insert("FreeBSD") }
            if word.hasPrefix("android") { systems.insert("Android") }
        }
        let own: (platform: String, role: Role)? =
            switch suffix {
            case "dmg", "pkg", "mpkg": ("macOS", .installer)
            case "msi", "msix", "msixbundle", "appx": ("Windows", .installer)
            case "exe": ("Windows", words.contains { $0.hasPrefix("setup") || $0.hasPrefix("install") } ? .installer : .other)
            case "deb", "rpm", "appimage", "flatpak", "snap": ("Linux", .package)
            case let archive where archive.hasPrefix("pkg.tar."): ("Linux", .package)
            case "apk": ("Android", .package)
            default: nil
            }
        if let own, systems.isEmpty || systems.contains(own.platform) {
            (platform, role) = own
        } else {
            (platform, role) = (own == nil && systems.count == 1 ? systems.first : nil, .other)
        }
        let archives = ["zip", "7z", "rar", "gz", "bz2", "xz", "zst", "tgz", "txz", "jar", "iso", "img", "bin", "whl", "vsix", "nupkg"]
        format =
            suffix == "appimage"
            ? "AppImage" : own != nil || suffix.hasPrefix("tar.") || archives.contains(suffix) ? suffix.uppercased() : nil
    }

    /// "macOS installer · DMG", "Windows · ZIP", or "ZIP · Platform unknown".
    func label(in language: Language = .current) -> String {
        guard let platform else { return [format, tr("kind_unknown", in: language)].compactMap { $0 }.joined(separator: " · ") }
        let what =
            switch role {
            case .installer: tr("kind_installer", ["platform": platform], in: language)
            case .package: tr("kind_package", ["platform": platform], in: language)
            case .other: platform
            }
        return [what, format].compactMap { $0 }.joined(separator: " · ")
    }
}

extension String {
    nonisolated fileprivate func replacing(_ pattern: String, with text: String) -> String {
        replacingOccurrences(of: pattern, with: text, options: .regularExpression)
    }
}
