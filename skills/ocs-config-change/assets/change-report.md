# Change report: <short title>

| | |
|---|---|
| Date | YYYY-MM-DD |
| Cluster | <production cluster name> |
| OCS version | <qstat -help \| head -1 on production and in the sandbox> |
| Rehearsed in | <sandbox: nodes, distro, version; baseline: default or production export> |
| Requested by | <name> |

## Change and reason

<What changes and why, two to five sentences.>

## Commands (apply on production)

```sh
# Run as an OCS manager on the master or an admin host.
<qconf commands in order>
```

## Configuration diff

<Summary lines of diff-config.sh, then the relevant part of the unified
diff. State explicitly that no other object changed.>

## Tests

| Test | Before | After | Expected |
|---|---|---|---|
| <job / check> | <result> | <result> | <yes/no> |

## Rollback

```sh
<explicit qconf commands that undo the change>
```

Rollback proof in the sandbox: `diff-config.sh before rolled-back` reported
no differences.

## Risks and open points

- Running and pending jobs: <effect, for example new limits apply to
  pending jobs only>
- Host-specific overrides: <checked / affected>
- Not testable in the sandbox: <load sensors, licenses, real users, scale>
- Timing: <suggested window, need to drain queues or not>
