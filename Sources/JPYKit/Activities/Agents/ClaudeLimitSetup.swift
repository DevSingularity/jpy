import Foundation

/// Claude Code hands its limits only to a status line. jpy never edits Claude Code's files, so it writes a script
/// in its own folder, and the person runs it.
enum ClaudeLimitSetup {
    static let undo = " undo"
    /// In a chosen folder. The usual one saves its limits in jpy's.
    static let limitsName = "jpy-limits.json"

    /// nil when no terminal should get the name of the folder.
    static func command(for script: URL, account folder: String? = nil, home: String = NSHomeDirectory()) -> String? {
        let path = script.path
        let shown = path.hasPrefix(home + "/") ? "$HOME" + path.dropFirst(home.count) : path
        let command = "/bin/sh \"\(shown)\""
        guard let folder else { return command }
        return AgentRun.quoted(folder).map { "CLAUDE_CONFIG_DIR=\($0) \(command)" }
    }

    /// Returns where the script is, once it is there.
    static func write(to folder: URL = NoteStore.defaultDirectory) throws -> URL {
        let url = folder.appending(path: "claude-limits-setup.sh")
        try Data(script.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url
    }

    /// The status line goes on without jpy, but the way to undo it is in jpy's folder.
    static func isInUse(by options: AgentsOptions, paths: AgentPaths = .standard) -> Bool {
        Set(options.sources(of: .claude) + [.claude]).contains {
            FileManager.default.fileExists(atPath: paths[$0].deletingLastPathComponent().appending(path: "jpy-statusline.sh").path)
        }
    }

    static let script = #"""
    #!/bin/sh
    # Shows your Claude Code limits in jpy. Run it with "undo" to take everything back.
    #
    # Claude Code gives its limits only to a status line command. This puts a small command in front of yours.
    # It saves the limits for jpy, then runs your own status line with the same input.
    # Changed: only "statusLine" in Claude Code's settings.json.
    # Added next to it: jpy-statusline.sh and jpy-statusline-before.json, which remembers what you had.
    # In a folder other than ~/.claude, jpy-limits.json too, so two accounts never mix.
    set -eu
    umask 077
    say() { printf '%s\n' "$1"; }
    fail() { say "$1" >&2; exit 1; }

    mode=${1:-on}
    case $mode in on|undo) ;; *) fail 'Use it without anything, or with "undo".' ;; esac
    folder=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
    [ -d "$folder" ] || fail "There is no $folder yet. Start Claude Code once, then run this again. Nothing was changed."
    folder=$(cd "$folder" && pwd)
    limits=$folder/jpy-limits.json
    if [ "$(cd "$folder" && pwd -P)" = "$(cd "$HOME/.claude" 2>/dev/null && pwd -P)" ]; then limits=; fi
    settings=$folder/settings.json
    # Settings kept elsewhere stay there, and the link to them stays a link.
    if [ -L "$settings" ]; then
      settings=$(/bin/realpath "$settings" 2>/dev/null) || fail "settings.json links to a file that is not there. Nothing was changed."
    fi
    work=$(/usr/bin/mktemp -d "$folder/.jpy-setup.XXXXXX")
    new=
    trap '/bin/rm -rf "$work"; [ -z "$new" ] || /bin/rm -f "$new"' EXIT

    /bin/cat >"$work/edit.js" <<'JS'
    ObjC.import("Foundation");
    function has(path) { return $.NSFileManager.defaultManager.fileExistsAtPath(path); }
    function read(path) {
      const text = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
      if (text.isNil()) throw new Error("unreadable");
      return text.js;
    }
    function write(path, text) {
      if (!$(text).writeToFileAtomicallyEncodingError(path, false, $.NSUTF8StringEncoding, null)) throw new Error("unwritable");
    }
    function quoted(text) { return "'" + text.replace(/'/g, "'\\''") + "'"; }
    function isObject(value) { return value !== null && typeof value === "object" && !Array.isArray(value); }

    function run([mode, settingsPath, folder, work, limits]) {
      const script = folder + "/jpy-statusline.sh", kept = folder + "/jpy-statusline-before.json";
      const existed = has(settingsPath), text = existed ? read(settingsPath) : "";
      let settings;
      try { settings = text.trim() ? JSON.parse(text) : {}; } catch (error) { return "unreadable"; }
      if (!isObject(settings)) return "unreadable";

      const now = settings.statusLine, command = "/bin/sh " + quoted(script);
      // Also ours: the line of a home folder that has moved since.
      const other = isObject(now) && typeof now.command === "string" ? now.command.match(/^\/bin\/sh '((?:[^']|'\\'')*\/jpy-statusline\.sh)'$/) : null;
      const isOurs = isObject(now) && now.command === command || other !== null && has(kept) && !has(other[1].replace(/'\\''/g, "'"));
      let before = null;
      if (isOurs && has(kept)) {
        try { before = JSON.parse(read(kept)); } catch (error) { return "lost"; }
      }

      if (mode === "undo") {
        if (!isOurs) return has(script) ? "changed" : "nothing";
        if (!before) return "lost";
        if (before.statusLine === undefined) delete settings.statusLine; else settings.statusLine = before.statusLine;
        if (!before.existed && Object.keys(settings).length === 0) return "remove";
      } else {
        if (isOurs && !before) return "lost";
        if (!isOurs && isObject(now) && typeof now.command === "string" && now.command.includes("jpy-statusline.sh")) return "called";
        if (!isOurs) before = { existed: existed, statusLine: now };
        const own = isObject(before.statusLine) && typeof before.statusLine.command === "string" ? before.statusLine.command : "";
        write(work + "/own", "own=" + quoted(own) + "\nlimits=" + quoted(limits) + "\n");
        write(work + "/before", JSON.stringify(before, null, 2) + "\n");
        settings.statusLine = Object.assign({}, isObject(now) ? now : {}, { type: "command", command: command });
      }
      const indent = (text.match(/^\s*\{[ \t]*\r?\n([ \t]+)"/) || [])[1] || "  ";
      write(work + "/settings", JSON.stringify(settings, null, indent) + (!text || text.endsWith("\n") ? "\n" : ""));
      return "ready";
    }
    JS
    result=$(/usr/bin/osascript -l JavaScript "$work/edit.js" "$mode" "$settings" "$folder" "$work" "$limits" 2>/dev/null) || fail "Claude Code's settings could not be read. Nothing was changed."

    case $result in
      ready|remove) ;;
      unreadable) fail "$settings is not plain JSON, so nothing was changed. Fix it first, then run this again." ;;
      lost) fail "jpy-statusline-before.json is missing or damaged, so nothing was changed. Set statusLine in $settings by hand." ;;
      called) say "Your status line already calls jpy-statusline.sh. Nothing was changed."; exit 0 ;;
      changed) say "Your status line was changed after this was set up, so it was left alone. If nothing uses them, you can delete jpy-statusline.sh and jpy-statusline-before.json in $folder."; exit 0 ;;
      nothing) say "Nothing to undo."; exit 0 ;;
      *) fail "Something went wrong. Nothing was changed." ;;
    esac

    # New text next to the old, with the file's permissions. It goes in place in one step, after everything else.
    prepare() {
      new=$(/usr/bin/mktemp "$(/usr/bin/dirname "$settings")/.settings.XXXXXX" 2>/dev/null) &&
        { [ ! -e "$settings" ] || /bin/cp -p "$settings" "$new"; } && { /bin/cat "$work/settings" >"$new"; } 2>/dev/null ||
        fail "$settings cannot be written. Nothing was changed."
    }
    replace() { /bin/mv -f "$new" "$settings"; new=; }
    [ "$result" = remove ] || prepare

    if [ "$mode" = undo ]; then
      if [ "$result" = remove ]; then /bin/rm -f "$settings"; else replace; fi
      /bin/rm -f "$folder/jpy-statusline.sh" "$folder/jpy-statusline-before.json" "$folder/jpy-limits.json"
      say "Undone. Your status line is as it was, and jpy gets no new Claude limits."
      exit 0
    fi

    {
      say '#!/bin/sh'
      say '# Saves the Claude Code limits for jpy, then runs your own status line. To undo, use the second command in jpy.'
      /bin/cat "$work/own"
      /bin/cat <<'LINE'
    input=$(/bin/cat; printf x)
    input=${input%x}

    # Beside the status line, so that never has to wait.
    printf '%s' "$input" | (
      umask 077
      limits=${limits:-$HOME/Library/Application Support/jpy/claude-limits.json}
      folder=$(/usr/bin/dirname "$limits")
      [ -d "$folder" ] || exit
      new=$(/usr/bin/mktemp "$folder/.claude-limits.XXXXXX") || exit
      trap '/bin/rm -f "$new"' EXIT
      /usr/bin/perl -MJSON::PP -MScalar::Util=looks_like_number -0777 -e '
        my $x = decode_json(<STDIN>)->{rate_limits};
        exit 1 unless ref($x) eq "HASH";
        my %out;
        for my $k (qw(five_hour seven_day)) {
          next unless ref($x->{$k}) eq "HASH";
          my ($p, $r) = @{$x->{$k}}{qw(used_percentage resets_at)};
          next unless looks_like_number($p) && $p >= 0 && $p <= 100;
          next unless looks_like_number($r) && $r > 0 && $r < 253402300800;
          $out{$k} = {used_percentage => 0+$p, resets_at => 0+$r};
        }
        print encode_json(\%out);
      ' >"$new" && /bin/mv -f "$new" "$limits"
    ) >/dev/null 2>&1 &

    [ -n "$own" ] || exit 0
    printf '%s' "$input" | /bin/sh -c "$own"
    LINE
    } >"$work/script"

    # The settings come last. Until then nothing uses the new files.
    /bin/mv -f "$work/before" "$folder/jpy-statusline-before.json"
    /bin/mv -f "$work/script" "$folder/jpy-statusline.sh"
    replace
    say "Done. The limits appear in jpy after the next answer from Claude Code."
    """#
}
