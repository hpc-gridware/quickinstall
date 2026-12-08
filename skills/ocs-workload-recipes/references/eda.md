# EDA: regressions with licenses and quotas

EDA sites run large regressions (thousands of short simulation jobs) that
are limited by tool licenses, not by cores. What has to work: license
consumables, per-user and per-project limits, fair share between teams,
throttled arrays and chained steps.

## Configuration

```sh
# 4 simulator licenses cluster-wide
qconf -sc > /tmp/c && echo "vcs_lic vcs_lic INT <= YES YES 0 0" >> /tmp/c && qconf -Mc /tmp/c
qconf -mattr exechost complex_values vcs_lic=4 global

# Two projects, team quotas: each project at most 3 licenses, each user 2
for p in cpu_team gpu_team; do
    printf 'name %s\noticket 0\nfshare 100\nacl NONE\nxacl NONE\n' "$p" > /tmp/p
    qconf -Aprj /tmp/p
done
# Two sets: in a set the first matching limit wins, but all sets apply
cat > /tmp/rqs <<'EOF'
{
   name         eda_project_lic
   description  "license limit per project"
   enabled      TRUE
   limit        projects {*} to vcs_lic=3
}
{
   name         eda_user_lic
   description  "license limit per user"
   enabled      TRUE
   limit        users {*} to vcs_lic=2
}
EOF
qconf -Arqs /tmp/rqs
```

`qquota -u '*'` shows both sets in use (`eda_project_lic/1` per project,
`eda_user_lic/1` per user).

## Workload

```sh
# Regression: 20 tests, at most 5 at once, each needs one license
qsub -terse -P cpu_team -t 1-20 -tc 5 -l vcs_lic=1,h_rt=0:05:00 \
     -o /dev/null -j y -b y sleep 20
# Coverage merge after the whole regression
qsub -terse -P cpu_team -hold_jid <regression id> -b y -o /dev/null -j y true
# Second team competes for the same licenses
qsub -terse -P gpu_team -t 1-10 -l vcs_lic=1 -o /dev/null -j y -b y sleep 20
```

## Checks

- Never more than 4 jobs with `vcs_lic` running:
  `qstat -s r -r | grep -c 'vcs_lic=1'` sampled while the jobs run, or
  `qstat -F vcs_lic -q all.q` for the remaining capacity.
- Pending regression tasks show the RQS or license reason:
  `qalter -w p <id>`.
- The merge job starts only after all 20 tasks ended (`qacct -j` start
  times).
- Per-project accounting: `qacct -P`.

## Notes

- Real license servers (FlexLM, RLM) are polled by a load sensor that sets
  the free count; the sandbox simulates the pool with a fixed consumable.
  Say so in reports.
- Fair share between teams: share tree (`qconf -Mstree`) or functional
  tickets per project; test with a sustained queue of jobs from both
  projects and compare start order, not single jobs.
