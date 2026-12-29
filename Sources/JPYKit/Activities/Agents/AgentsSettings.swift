import AppKit
import SwiftUI

struct AgentsSettings: View {
    let model: AgentsModel
    @State private var copied = false

    var body: some View {
        Section("Claude Code limits") {
            Text("Save the command as `~/.claude/jpy-limits.sh`. Add this to your Claude Code `statusLine` script.")
            Text(verbatim: #"""
            input=$(/bin/cat)
            printf '%s' "$input" | /bin/sh "$HOME/.claude/jpy-limits.sh"
            """#)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
            Text("Give your existing status line the same `$input`. If it already reads stdin, reuse its variable.")
            Button(copied ? "Copied" : "Copy command") {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(Self.claudeCommand, forType: .string)
            }
            DisclosureGroup("View command") {
                Text(verbatim: Self.claudeCommand)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        Section("Codex limits") {
            Text("Use Codex CLI to generate a local limit reading. Each window is shown until its reset time.")
        }
        Section("Privacy") {
            Text("jpy reads local usage, limits, and activity metadata. Claude’s script saves only limit percentages and reset times.")
            Text("Usage counts input, output, and cache writes, excluding cache reads.")
        }
    }

    static let claudeCommand = #"""
    (
      umask 077
      dir="$HOME/Library/Application Support/jpy"
      /bin/mkdir -p "$dir" || exit
      tmp=$(/usr/bin/mktemp "$dir/.claude-limits.XXXXXX") || exit
      trap '/bin/rm -f "$tmp"' EXIT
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
      ' >"$tmp" && /bin/mv -f "$tmp" "$dir/claude-limits.json"
    ) >/dev/null 2>&1 || :
    """#
}
