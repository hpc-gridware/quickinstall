---
type: llm
---

PASS if the config sets process.executor = 'sge' and penv to a parallel environment with allocation_rule $pe_slots (and shows or mentions how to create it), and mentions a shared work directory.
FAIL if the executor is not sge or multi-threaded tasks are not tied to a $pe_slots PE.
