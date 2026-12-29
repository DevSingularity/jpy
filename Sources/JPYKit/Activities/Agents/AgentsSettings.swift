import AppKit
import SwiftUI

struct AgentsSettings: View {
    let model: AgentsModel
    @State private var copied = false

    var body: some View {
        @Bindable var model = model
        Section("Tools") {
            ForEach(AgentTool.allCases, id: \.self) { tool in
                Toggle(tool == .claude ? "Claude Code" : tool.title, isOn: shown(tool))
                    .disabled(model.options.orderedTools == [tool])
            }
            if model.options.orderedTools.count > 1 {
                Picker("First tool", selection: firstTool) {
                    ForEach(model.options.orderedTools, id: \.self) { tool in
                        Text(tool.title).tag(tool)
                    }
                }
            }
        }
        Section {
            Picker("While closed", selection: $model.options.compact) {
                ForEach(AgentsOptions.Compact.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if let item = model.compact {
                LabeledContent("Now", value: [item.leading, item.text].compactMap { $0 }.joined(separator: " · "))
            }
        } footer: {
            SectionNote("Limit left is the first 5-hour reading. Tool and limit follows the working tool. Working sessions are those whose log still grows.")
        }
        Section {
            Toggle(isOn: $model.options.warnsAboutLimits) {
                Text("Warn about limits")
                Text("Once per window, when a limit may run out early or a week resets mostly unused.")
            }
            Toggle(isOn: $model.options.saysWhenDone) {
                Text("Say when a session is done")
                Text("Once, when it goes silent with an answer after a minute of work.")
            }
        } footer: {
            SectionNote("Both need Agents open or shown while closed, the first with a limit.")
        }
        Section {
            DisclosureGroup("Set up Claude Code limits") {
                Text("Save the command as `~/.claude/jpy-limits.sh`, then add this to your `statusLine` script:")
                Text(verbatim: #"""
                input=$(/bin/cat)
                printf '%s' "$input" | /bin/sh "$HOME/.claude/jpy-limits.sh"
                """#)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                Text("Give your own status line the same `$input`. If it already reads stdin, reuse its variable.")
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
        } footer: {
            SectionNote("Codex limits appear after you use Codex CLI, until their window resets.")
        }
        MoreSettings {
            Section {
                Picker("Lead with", selection: $model.options.hero) {
                    ForEach(AgentsOptions.Hero.allCases, id: \.self) { hero in
                        Text(hero.title).tag(hero)
                    }
                }
                Toggle("Show even pace mark", isOn: $model.options.showsPace)
                Toggle("Show project names", isOn: $model.options.showsProject)
                Picker("Turn limits orange at", selection: $model.options.lowLimitPercent) {
                    ForEach([0, 5, 10, 15, 20, 25, 30], id: \.self) { percent in
                        Text(percent == 0 ? "Never" : "\(percent)% left").tag(percent)
                    }
                }
            } footer: {
                SectionNote("jpy only reads local logs: usage, limits and activity. Claude's script saves just limit percentages and reset times. Tokens are input, output and cache writes, not cache reads. A log can't tell a question from a long command, so jpy says how long a session has been quiet.")
            }
        }
    }

    private func shown(_ tool: AgentTool) -> Binding<Bool> {
        Binding(get: { model.options.orderedTools.contains(tool) }, set: { model.options.setShown(tool, $0) })
    }

    private var firstTool: Binding<AgentTool> {
        Binding(get: { model.options.orderedTools[0] }, set: { model.options.moveFirst($0) })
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
