import Darwin
import Foundation

/// jpy's private folder with the socket and the small script the hooks call.
struct AgentHelper: Sendable {
    let folder: URL

    static let standard = Self(folder: NoteStore.defaultDirectory.appending(path: "agents", directoryHint: .isDirectory))

    var socket: URL { folder.appending(path: "jpy.sock") }
    var script: URL { folder.appending(path: "hook.pl") }

    /// A tool must never stumble over jpy: a missing or failing script still ends well, and whatever it prints goes nowhere.
    func command(for tool: AgentTool) -> String {
        let path = script.path.replacingOccurrences(of: "'", with: #"'\''"#)
        return "/usr/bin/perl '\(path)' \(tool.rawValue) >/dev/null 2>&1 || :"
    }

    func prepareFolder() throws {
        try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        if mkdir(folder.path, 0o700) != 0, errno != EEXIST { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(),
              chmod(folder.path, 0o700) == 0 else { throw POSIXError(.EPERM) }
    }

    func install() throws {
        try prepareFolder()
        let data = Data(Self.source.utf8)
        if (try? Data(contentsOf: script)) != data { try data.write(to: script, options: .atomic) }
        guard chmod(script.path, 0o600) == 0 else { throw POSIXError(.EPERM) }
    }

    func file(of source: AgentSource, in paths: AgentPaths = .standard, hearsInterrupts: Bool = false) -> AgentHookFile {
        AgentHookFile(url: paths.hookFile(source), hooks: AgentHooks(tool: source.tool, command: command(for: source.tool), hearsInterrupts: hearsInterrupts))
    }

    /// Every settings file that can have jpy's lines: where each tool usually is, and in the folders people added.
    func files(with accounts: [AgentAccount], in paths: AgentPaths = .standard) -> [AgentHookFile] {
        let sources = Set(AgentTool.allCases.map { AgentSource(tool: $0) } + accounts.map(\.source))
        return sources.map { file(of: $0, in: paths) }.sorted { $0.url.path < $1.url.path }
    }

    /// Takes jpy's lines out and returns the files that still have some.
    func removeLines(from files: [AgentHookFile]) -> [URL] {
        files.filter { file in
            _ = try? file.remove()
            do { return try file.mentionsScript() } catch {
                // jpy cannot take such a file apart, but it can tell whether its script is in there.
                return (try? Data(contentsOf: file.url))?.range(of: Data("hook.pl".utf8)) != nil
            }
        }.map(\.url)
    }

    /// Takes away the script and the folder once no settings file calls the script. Keeps them when one cannot be read.
    func removeIfUnused(by files: [AgentHookFile]) {
        let isUnused = files.allSatisfy { file in
            do { return try !file.mentionsScript() } catch { return error as? AgentHookFile.Problem == .noTool }
        }
        guard isUnused else { return }
        unlink(script.path)
        // Fails when something else is in it, which then stays.
        rmdir(folder.path)
    }

    static let source = #"""
    # Part of jpy. Tells the app what a coding session is doing.
    # It prints nothing, so it can neither allow nor deny anything. Every problem ends quietly.
    use strict;
    use warnings;
    use Socket;

    $SIG{ALRM} = $SIG{PIPE} = sub { exit 0 };
    alarm 3;

    my $tool = shift // '';
    exit 0 unless $tool =~ /\A(?:claude|codex)\z/;

    my $limit = 4 * 1024 * 1024;
    my $input = '';
    binmode STDIN;
    while (read(STDIN, my $part, 65536)) { $input .= $part if length($input) <= $limit }
    exit 0 if !length($input) || length($input) > $limit;

    # Only a private folder of the same person can hold the real socket.
    (my $folder = $0) =~ s{/[^/]*\z}{};
    my @folder = lstat $folder;
    exit 0 unless @folder && -d _ && $folder[4] == $< && !($folder[2] & 077);
    my @socket = lstat "$folder/jpy.sock";
    exit 0 unless @socket && -S _ && $socket[4] == $<;

    socket(my $app, PF_UNIX, SOCK_STREAM, 0) or exit 0;
    connect($app, pack_sockaddr_un("$folder/jpy.sock")) or exit 0;

    sub word { my ($text, $shape) = @_; defined $text && $text =~ /\A$shape\z/ ? $text : '-' }
    my $iterm = word($ENV{TMUX} ? undef : $ENV{ITERM_SESSION_ID}, qr/[\w:-]{1,80}/a);
    my $bundle = word($ENV{__CFBundleIdentifier}, qr/[\w.-]{1,128}/a);
    my $message = join(' ', 'jpy1', $tool, length($input), $iterm, $bundle) . "\n" . $input;
    for (my $sent = 0; $sent < length $message;) {
        $sent += syswrite($app, $message, 65536, $sent) || exit 0;
    }

    # The tools wait for these two, so nothing here may take time.
    exit 0 if $input =~ /"hook_event_name"\s*:\s*"(?:SessionEnd|Interrupt)"/;

    # Stays until jpy hangs up, so jpy can see which terminal this runs in.
    sysread($app, my $nothing, 1);

    """#
}
