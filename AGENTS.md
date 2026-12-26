## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues, via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default triage labels: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Suggesting skills

When a skill in `.claude/skills/` fits what the user is doing, say so in the conversation: name the skill and give one line on why it fits. Many of these skills are user-invoked only (`disable-model-invocation: true`), so the user has to type `/skill-name` themselves; they asked to be reminded (2026-12-26). Suggest at natural points (start of a task, a change of phase such as planning to implementation), not in every message.
