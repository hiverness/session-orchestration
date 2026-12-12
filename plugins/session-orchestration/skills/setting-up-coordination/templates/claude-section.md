{{?!team_sec}}## Cross-session messages
{{?team_sec}}## Coordinated sessions (team)

- **Reserved**, even when approvals are delegated: the user approves in your session, or via a verified relayed approval:
  - merging into or pushing to `{{default_branch}}`;
  - deploys, releases, anything on production;
  - anything sent under the user's name (PR or issue comments, chat, email);
  - anything hard to undo (deleting data, force-pushing a shared branch). When in doubt, it's reserved.
