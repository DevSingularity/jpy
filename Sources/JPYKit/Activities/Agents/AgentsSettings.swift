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
        AgentLiveSettings(model: model)
        Section("Tile") {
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
        }
        Section {
            Toggle("Warn about limits", isOn: $model.options.warnsAboutLimits)
        } footer: {
            SectionNote("Once per window: when a limit is likely to run out early, or a week is about to reset mostly unused. Needs Agents open, or shown while closed with a limit.")
        }
        Section {
            Picker("Show", selection: $model.options.compact) {
                ForEach(AgentsOptions.Compact.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if let item = model.compact {
                LabeledContent("Current display") {
                    Text([item.leading, item.text].compactMap { $0 }.joined(separator: " · "))
                }
            }
        } header: {
            Text("Closed display")
        } footer: {
            SectionNote("Limit left uses the first available 5-hour reading. Tool and limit follows the working tool when one is active.")
        }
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
            Text("Live sessions keep the project folder and what a tool asks for in memory only. Prompts and replies are thrown away at once.")
            Text("Usage counts input, output, and cache writes, excluding cache reads.")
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
