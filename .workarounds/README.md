# Workarounds

This directory tracks every temporary misfire workaround applied in this
repository so it can be audited and cleanly replaced with its proper
implementation once the upstream/tracking issue is resolved.

## Layout

Each workaround lives in its own subdirectory:

```text
.workarounds/<slug>/
├── workaround.md   # canonical record (why, what, issue link, proper plan, exit criteria)
├── assessment.md   # revert readiness assessment
├── spec.md         # synthesized TDD spec (TDD mode)
├── tdd/            # test-list.md, cycle-log.md, verification.md (TDD mode)
├── revert.md       # removal & proper implementation report
├── verify.md       # cold-context verification report
└── pr.md           # pull request record
```

Every workaround site in code MUST carry an inline comment — the token `WORKAROUND` followed by the issue slug wrapped in parentheses directly after it, then a colon, the issue link, an em dash, and the workaround record path. For example, a real record comment is: `WORKAROUND` immediately followed by an opening parenthesis, the slug, and a closing parenthesis, then `: <issue-url> — .workarounds/<slug>/workaround.md`.

## Commands

- `/skill:speckit-workaround-record` — record a newly applied workaround
- `/skill:speckit-workaround-list` — list active workarounds, surface `READY TO REVERT` items, and audit markers
- `/skill:workaround-whole <slug>` — assess → revert (TDD-driven) → verify → open PR
