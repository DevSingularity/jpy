import Foundation

/// Files that can do more than show their contents once opened. Search shows them in Finder instead.
enum RiskyFile {
    private static let kinds: Set<String> = [
        // Scripts and programs
        "command", "tool", "terminal", "sh", "zsh", "bash", "csh", "tcsh", "ksh", "fish", "py", "pyw", "rb", "pl", "php", "jar", "jnlp", "app",
        "workflow", "wflow", "action", "shortcut", "scpt", "scptd", "applescript", "bat", "exe", "vbs",
        // Installers, disks and settings
        "pkg", "mpkg", "dmg", "iso", "sparseimage", "sparsebundle", "mobileconfig", "prefpane", "saver", "service", "kext",
        // Point somewhere else
        "inetloc", "fileloc", "webloc", "ftploc", "afploc", "url",
    ]

    /// Asks only for attributes, never for contents.
    static func isRisky(_ path: String) -> Bool {
        if kinds.contains((path as NSString).pathExtension.lowercased()) { return true }
        // The name of an alias says nothing about what it opens.
        if (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true { return true }
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_mode & 0o111 != 0
    }
}
