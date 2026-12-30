import Testing
@testable import Tallynn

@Test(arguments: [
    ("Tallynn-0.8.3.dmg", "v0.8.3", "Tallynn.dmg"),
    ("Wrecktangle-0.11.1-x64-setup.exe", "v0.11.1", "Wrecktangle-x64-setup.exe"),
    ("Wrecktangle-0.11.1-x86_64-linux.tar.gz", "v0.11.1", "Wrecktangle-x86_64-linux.tar.gz"),
    ("gh_2.108.0_linux_386.deb", "v2.108.0", "gh_linux_386.deb"),
    ("TheeJ-3.0.0-knobs-beta.2.dmg", "v3.0.0-knobs-beta.2", "TheeJ.dmg"),
    ("TheeJ-3.0.0.dmg", "v3.0.0-rc.1", "TheeJ.dmg"),
    ("Appv1.2.dmg", "v1.2", "App.dmg"),
    ("My.App.1.2.dmg", "1.2", "My.App.dmg"),
    ("app-1.2.3-ubuntu-22.04.deb", "v1.2.3", "app-ubuntu-22.04.deb"),
    ("tool-v1.0-linux-arm64", "v1.0", "tool-linux-arm64"),
    ("tool-linux-v1.0", "v1.0", "tool-linux"),
    ("Browser-64-win64.exe", "v64", "Browser-win64.exe"),
    ("app-1.10.0.zip", "v1.1", "app-1.10.0.zip"),  // another version than the tag's
    ("app-ubuntu-22.04.deb", "v3", "app-ubuntu-22.04.deb"),  // a system's
    ("1.0.zip", "v1.0", "*.zip"),
    ("app-python3.11.zip", "nightly", "app-python3.11.zip"),
    ("app-x86_64.zip", "nightly", "app-x86_64.zip"),
])
func theSameFileOfEachReleaseIsOne(_ name: String, _ tag: String, _ expected: String) {
    #expect(seriesName(name, tag: tag) == expected)
}

@Test(arguments: [
    (["app-ubuntu-20.04.deb", "app-ubuntu-22.04.deb"], "v1.2.0"),
    (["app-1.2.0-macos-13.0.zip", "app-1.2.0-macos-14.0.zip"], "v1.2.0"),
    (["app-python-3.11.whl", "app-python-3.12.whl"], "v3.11"),
    (["App.zip", "App-1.2.0.zip", "App-v1.2.0.zip"], "v1.2.0"),
])
func twoFilesOfAReleaseAreNeverOne(_ names: [String], _ tag: String) {
    #expect(Set(seriesNames(names, tag: tag).values).count == names.count)
}

@Test(arguments: [
    ("Tallynn-0.8.3.dmg", "macOS installer · DMG"),
    ("gh_2.108.0_macOS_universal.pkg", "macOS installer · PKG"),
    ("gh_2.108.0_windows_386.msi", "Windows installer · MSI"),
    ("WeeJ-3.1.3-x64-setup.exe", "Windows installer · EXE"),
    ("WeeJ-3.1.3-x64.exe", "Windows · EXE"),
    ("Wrecktangle-0.11.1-amd64.deb", "Linux package · DEB"),
    ("Wrecktangle-0.11.1-x86_64.AppImage", "Linux package · AppImage"),
    ("yay-12-x86_64.pkg.tar.zst", "Linux package · PKG.TAR.ZST"),
    ("gh_2.108.0_macOS_arm64.zip", "macOS · ZIP"),
    ("app-1.0-linux.tar.gz", "Linux · TAR.GZ"),
    ("rg-x86_64-apple-darwin.tar.gz", "macOS · TAR.GZ"),  // "darwin" isn't "win"
    ("app-win64.zip", "Windows · ZIP"),
    ("app-v1.0-linux-arm64", "Linux"),
    ("Wrecktangle-0.11.1-x64.zip", "ZIP · Platform unknown"),
    ("sync-mac-windows.zip", "ZIP · Platform unknown"),
    ("tool-freebsd.pkg", "PKG · Platform unknown"),  // not macOS's .pkg
    ("windowmanager.zip", "ZIP · Platform unknown"),
    ("firmware", "Platform unknown"),
])
func aFileIsWhatItsNameSays(_ name: String, _ label: String) {
    #expect(FileKind(name).label(in: .en) == label)
}
