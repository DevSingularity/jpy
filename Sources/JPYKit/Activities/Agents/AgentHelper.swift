import Darwin
import Foundation

/// jpy's private folder with the socket and the small script the hooks call.
struct AgentHelper: Sendable {
    let folder: URL

    static let standard = Self(folder: NoteStore.defaultDirectory.appending(path: "agents", directoryHint: .isDirectory))

    var socket: URL { folder.appending(path: "jpy.sock") }
    var script: URL { folder.appending(path: "hook.pl") }

    /// A tool must never stumble over jpy: a missing or failing script still ends well and says nothing.
    func command(for tool: AgentTool) -> String {
        let path = script.path.replacingOccurrences(of: "'", with: #"'\''"#)
        return "/usr/bin/perl '\(path)' \(tool.rawValue) 2>/dev/null || :"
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

    static let source = #"""
    # Part of jpy. Tells the app what a coding session is doing and brings back an answer.
    # Every problem ends quietly without an answer, so the terminal asks as usual.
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

    sub reply {
        my $line = '';
        while (sysread($app, my $byte, 1)) {
            return $line if $byte eq "\n";
            $line .= $byte;
            last if length $line > 16;
        }
        exit 0;
    }

    alarm 2;
    exit 0 unless reply() =~ /\Ahold ([1-9][0-9]?)\z/;
    alarm $1 + 2;
    my $answer = reply();
    my $decision = $answer eq 'allow' ? '{"behavior":"allow"}'
        : $answer eq 'deny' ? '{"behavior":"deny","message":"The user denied this in jpy."}'
        : exit 0;
    print '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":', $decision, '}}';

    """#
}
