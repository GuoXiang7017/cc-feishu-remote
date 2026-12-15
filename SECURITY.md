# Security / 安全

This project lets a phone send text that gets **injected into a live Claude Code session as if typed on the keyboard**. That is the whole point, and it is also the whole risk. Read this before installing.

## Threat model / 威胁模型

**Trusted by design:** the machine owner (you), the local mailbox files, the daemon.

**Untrusted / to be constrained:**
- Anything that can write into the mailbox (the relay agent's CLI path is the only entry, and it validates sender identity `from == RC_OWNER_OPEN_ID` before claiming).
- The remote-controlled Claude session itself — it sees instructions that came from outside and runs with elevated permissions.
- Anyone who could edit `rc.env` (redirecting receipts = exfiltration vector) or the installed scripts.

## Honest risk statement / 如实说明

- **The target session is recommended to run with `bypassPermissions`.** Injection bypasses prompts by design — the injected text is identical to the owner typing it, and permission prompts would break automation. `bypassPermissions` skips *prompts*; **deny rules still hard-block**, because they are enforced below the prompt layer. So the safety of this system rests on deny rules, not on prompt-level friction.
- **Deny rules are the load-bearing wall.** Recommended minimum (in `~/.claude/settings.json` → `permissions.deny`):
  - `Read(~/.config/cc-remote/**)`, `Edit(~/.config/cc-remote/**)` — protects config incl. receipt routing
  - `Read(<RC_BIN>/**)`, `Edit(<RC_BIN>/**)` — protects the installed scripts
  - `Read(<RC_ROOT>/daemon/**)`, `Edit(<RC_ROOT>/**)` — protects daemon state and mailbox
- **Mailbox is plaintext.** Message text and results live as JSON files on disk. Do not send secrets through the relay.
- **`rc.env` is identity.** It decides where receipts go and who may post. Keep it mode 600, deny-protected, out of any repository.
- **Scripts are owner-installed (`chmod 700`).** Nothing auto-starts at boot; the daemon runs only while you launched it, and "stop remote" does not stop already-running Claude tasks.

## Remote task policy / 远程任务纪律

Tasks sent from the phone must refuse:
- reading credentials, API keys, or `~/.openclaw/credentials/**`
- changing file permissions or ACLs
- publishing/posting anything externally, `git push` to remotes
- modifying the remote-control system itself (scripts, config, mailbox, deny rules)

Enforce these in your own usage and, where possible, in the target session's `CLAUDE.md`.

## Operating rules / 运行纪律

- **One mailbox, one daemon, one target at a time.** Switching is serialized by a lock file; never run two daemons.
- **Fail-closed invariant:** every abnormal state (offline daemon, failed handshake, ambiguous sessions, unconfirmed backlog) stops the pipeline instead of guessing. If anything looks stuck, check `daemon.log` — every state transition is logged as JSON lines.
- The relay agent is deliberately scoped to *one command with fixed arguments*. It cannot read the mailbox, cannot push notifications, and cannot execute anything else.
