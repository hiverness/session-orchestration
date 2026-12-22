# approvals.jq: the approval answers clicked in the coordinator pane, and the coordinator's relays of them, for
# session-status --approvals and --relay. Input (jq -Rn): rows of a coordinator's transcript and its predecessors' that
# name a pane answer or a relay, in any order (a row of held answers gives one per line). Output: one object per distinct answer, newest first,
# {key, ts, quote, relays: [{to, action, ts}]}: quote is the answer as verify-approval.sh matches it, relays the
# SendMessage relays of that quote sent since it (one sent before a later click of the same answer doesn't count).
# An answer clicked later on a card in the hivemind app (interfaces/app.md, Queued asks) stands over a key's pane answers:
# they are left out. Its line is the first of a prompt the app submitted (no origin).
# quotes, trim and typed are verify-approval.sh's, so a quote round-trips.
def quotes: gsub("\\\\\""; "\"") | gsub("[“”„]"; "\"") | gsub("[‘’]"; "'");
def trim: gsub("^\\s+|\\s+$"; "");
def typed: gsub("\\s*<system-reminder>[\\s\\S]*?</system-reminder>\\s*"; "\n") | trim;
def pane($o): $o.kind == "plugin" and $o.name == "session-orchestration";
def epoch: try (sub("\\.[0-9]+Z$"; "Z") | fromdate) catch 0;
[inputs | fromjson? | objects] as $rows
| [$rows[] | select(.type == "assistant") | (.timestamp | epoch) as $ts
   | .message.content[]? | select(.type == "tool_use" and .name == "SendMessage") | .input
   | (.message? | strings | capture("APPROVAL relayed from the user\nQuote: (?<q>[\\s\\S]*?)\nAction: (?<a>[^\n]*)")) as $m
   | {to: (.to | tostring), action: $m.a, ts: $ts, q: ($m.q | quotes | typed)}] as $relays
| (reduce ($rows[] | (.timestamp | epoch) as $ts
   | if .type == "user" and .origin == null then
       .message.content | if type == "string" then . else ([.[]? | .text? // empty] | join(" ")) end
     elif .type == "attachment" and .attachment.type == "queued_command" and .attachment.origin == null then
       .attachment.prompt | tostring
     else empty end
   | capture("^Answer to your ask (?<k>[^\\s]+) \\(id [^)\n]+\\), clicked in the app: ") | {k, $ts}) as $a
   ({}; .[$a.k] = ([.[$a.k] // 0, $a.ts] | max))) as $app
| [$rows[] | (.timestamp | epoch) as $ts
   | if .type == "user" and pane(.origin) then
       .message.content | if type == "string" then . else ([.[]? | .text? // empty] | join(" ")) end
     elif .type == "attachment" and .attachment.type == "queued_command" and pane(.attachment.origin) then
       .attachment.prompt | tostring
     else empty end
   | typed | select(startswith("Approval pane answer for "))
   # held answers the pane sent as one prompt: one answer per line, as verify-approval.sh takes them
   # (n: the line's place, so a later click in the same prompt is the newer). A line followed by the note that it went
   # to a nested project's coordinator is that coordinator's to act on, not this one's (register.tsx nestedNote); one
   # a nested pane took from an ancestor's ages from the click its next line names (verify-approval.sh clicked_at).
   | [splits("\n")] as $ls
   | [range($ls | length) | select(($ls[.] | startswith("Approval pane answer for "))
       and (($ls[. + 1] // "") | startswith("Coordinator pane: that answer went to ") | not))
      | {q: $ls[.], c: ((($ls[. + 1] // "") | capture("^Coordinator pane: the answer above was clicked at (?<t>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z) ").t | try fromdate catch null) // null)}]
   | to_entries[]
   | {key: (.value.q | capture("^Approval pane answer for (?<k>[^:]+): ").k), ts: ([$ts, (.value.c // $ts)] | min), n: .key, quote: .value.q}
   | select(.ts > ($app[.key] // 0))]
| group_by(.quote) | map(max_by([.ts, .n]))
| map((.quote | quotes | typed) as $qn | .ts as $at | .relays = [$relays[] | select(.q == $qn and .ts >= $at) | del(.q)])
| sort_by([-.ts, -.n])[] | del(.n)
