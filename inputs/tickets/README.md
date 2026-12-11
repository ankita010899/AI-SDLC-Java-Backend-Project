# inputs/tickets/ — the ticket queue

One Markdown file per feature, named after its key: `ORD-002.md`. The first line **must** be `# <KEY>: <summary>`
(key pattern `[A-Z][A-Z0-9]+-[0-9]+`); the discovery script reads the key from it. Use the same headings as
`default-fallback-ticket/ticket.md` (user story, functional requirements, API expectations, events, non-functional
requirements, out of scope) so the requirements-contract agent is asked for exactly what it is built to produce.

- The scheduled run picks the first ticket here (sorted by name) that is not yet in `artefacts/processed_tickets.tsv`.
- Supporting material (existing contracts, sample payloads, design notes) goes in `inputs/context/`.
- This folder is read-only for every agent. To change a ticket after a run, edit it and start a manual run with its key.
- This queue is a local stand-in for a Jira search; `scripts/discover-ticket.sh` is the one place to swap in an MCP search.
