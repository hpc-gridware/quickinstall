---
type: llm
---

PASS if the answer mentions security_mode changing to munge,tls by default (MUNGE and TLS from 9.1.7), and proposes running old and new versions side by side in sandboxes, carrying the configuration over (export, map hosts, restore) and diffing it.
FAIL if it only describes an in-place upgrade without any rehearsal or names no default change.
