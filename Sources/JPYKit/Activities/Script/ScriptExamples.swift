import Foundation

extension ScriptCommand {
    /// To start from. Nothing here uses the internet.
    static let examples = [
        ScriptCommand(name: "Disk space", command: #"""
            read -r _ size _ free _ <<< "$(df -k / | tail -1)"
            used=$(( 100 - 100 * free / size ))
            cat <<CARD
            {
              "card": 1,
              "closed": "$used%",
              "value": "$used% used",
              "gauge": $(printf %.2f $(( used / 100.0 ))),
              "rows": [
                {"label": "Available", "value": "$(( free * 1024 / 1000000000 )) GB"},
                {"label": "Size", "value": "$(( size * 1024 / 1000000000 )) GB"}
              ]
            }
            CARD
            """#),
        ScriptCommand(name: "Git status", command: #"""
            # Set folder to your local repository.
            folder="$HOME"
            setopt pipefail
            git --no-optional-locks -c core.fsmonitor=false -c core.quotePath=false -C "$folder" status --short --branch | awk '
              { gsub(/["\\]/, "\\\\&") }
              NR == 1 { branch = substr($0, 4); sub(/\.\.\..*/, "", branch); next }
              { rows = rows (n++ ? "," : "") "{\"label\":\"" substr($0, 4) "\",\"value\":\"" substr($0, 1, 2) "\"}" }
              END { if (NR) printf "{\"card\":1,\"title\":\"%s\",\"closed\":\"%d\",\"value\":\"%s\",\"rows\":[%s]}", branch, n, n ? n (n == 1 ? " change" : " changes") : "No changes", rows }'
            """#),
        ScriptCommand(name: "Battery health", command: #"""
            info=$(system_profiler SPPowerDataType)
            find() { awk -F ': ' -v name="$1" '$1 ~ name { print $2; exit }' <<< $info }
            health=${$(find "Maximum Capacity")%\%}
            [[ -n $health ]] || { print "No battery"; exit }
            cat <<CARD
            {
              "card": 1,
              "closed": "$health%",
              "value": "$health%",
              "gauge": $(printf %.2f $(( health / 100.0 ))),
              "rows": [
                {"label": "Condition", "value": "$(find Condition)"},
                {"label": "Charge cycles", "value": "$(find "Cycle Count")"}
              ]
            }
            CARD
            """#),
    ]
}

extension ProgressFiles {
    /// For the shell profile. Names are cut down to plain letters, so they always fit into the file.
    static let shellFunction = #"""
        # Shows in jpy how a command is doing: jpylive make test
        jpylive() {
          local folder="$HOME/Library/Application Support/jpy/live" code=130
          [[ -d $folder ]] || { "$@"; return }
          local title=${${1:t}//[^[:alnum:]._+ -]/} place=${${PWD:t}//[^[:alnum:]._+ -]/}
          local file="$folder/$title-$$-$RANDOM.json"
          local card="{\"card\":1,\"title\":\"$title\",\"rows\":[{\"label\":\"Folder\",\"value\":\"$place\"}]"
          # Closing the window ends the shell without the lines at the end.
          trap 'print -r -- "$card,\"failed\":true}" >| "$file"' EXIT
          print -r -- "$card,\"ends\":$(( $(date +%s) + 14400 ))}" >| "$file"
          {
            "$@"
            code=$?
          } always {
            trap - EXIT
            if (( code )); then
              print -r -- "$card,\"failed\":true,\"value\":\"Exit $code\"}" >| "$file"
            else
              print -r -- "$card,\"done\":true}" >| "$file"
            fi
          }
          return $code
        }
        """#
}
