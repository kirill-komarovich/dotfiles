# Issue tracker: pile

Issues, specs and wayfinder maps for this repo are notes in a pile vault at the project desk,
`pile.desks/project.md`. Run every `pile` below against that vault: `env PILE_VAULT=<vault> pile …`.

_(Setup: replace `<vault>` with the repo's vault, usually `.scratch`, and delete this line.)_

## Conventions

- **Reference**: `<effort>/<NN>`, `NN` the ticket's `id`; in markdown `[[tickets/<effort>/<NN>-<slug>]]`.
  In prose, name a ticket by its title.
- **Create**: `pile project.new <effort>/<slug> --type <type> --title "…" --check "…"`, which numbers
  it and says the name it filed. `type` is `task`, `research`, `prototype` or `grilling`. Write the
  body after, with `pile insert <note> "…"` or in an editor. A new ticket is `needs-triage`.
- **Check**: the `check` property, one line saying what to run and the result that proves the ticket
  done, failing today: `check: "scenario dash_through_enemy passes: a dash deals no damage"`. Every
  `task` that is `ready-for-agent` has one, and its claim is refused without; `research`, `prototype`
  and `grilling` end in an answer and need none. "Tests pass" is a check only where behaviour stays
  as it is. The acceptance criteria stay in the body. When a skill has the user approve a breakdown,
  show each ticket's check beside its title. A ticket no agent can check is `ready-for-human`.
- **Read**: the file `tickets/<effort>/<NN>-<slug>.md`, frontmatter and body.
- **List**: `pile project.frontier [<effort>]` for what is claimable, `pile project.untriaged` for
  what needs triage, `pile @project` for the board.
- **Comment**: `pile project.comment <effort>/<NN> --text "…"`.
- **Triage**: `pile project.triage <effort>/<NN> <state>`, a role from `triage-labels.md`,
  `--category bug` or `enhancement` beside it. `wontfix` also closes it.
- **Blocking**: `pile project.block <effort>/<NN> <blocker>`, and `project.unblock` to take it off.
- **Claim**: `pile project.claim <effort>/<NN> <branch>` before any work.
- **Close**: run the check, then `pile project.close <effort>/<NN> <sha> --answer "…"` with the
  check's result in the answer, once `<sha>` is on the main branch. One with no commit: its answer
  under `## Answer`, then `pile set tickets/<effort>/<NN>-<slug> stage done`.

## Pull requests as a triage surface

**PRs as a request surface: no.**

## When a skill says "publish to the issue tracker"

File a ticket with `pile project.new` under `tickets/<effort>/`. A spec is `efforts/<effort>/spec.md`.

## When a skill says "fetch the relevant ticket"

Read the ticket's file.

## Wayfinding operations

- **Map**: `efforts/<effort>/map.md`, frontmatter `label: "wayfinder:map"`, its body Destination,
  Notes, Decisions so far, Not yet specified and Out of scope.
- **Child ticket**: a ticket under `tickets/<effort>/` with the question in its body.
- **Blocking**, **Claim**: as above.
- **Frontier**: `pile project.frontier <effort>`; lowest number wins.
- **Resolve**: close it, then append `- [[tickets/…|<title>]]: <gist>` to the map's Decisions so far.
