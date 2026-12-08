---
type: llm
---

PASS if the answer adds the complex via a file round trip (qconf -sc > file, append, qconf -Mc file), sets complex_values vcs_lic=4 on the global exechost with qconf -mattr, and adds an RQS from a file with qconf -Arqs containing "limit users {*} to vcs_lic=2".
FAIL if it uses qconf -mc, qconf -arqs or any other editor form, or omits the per-user limit.
