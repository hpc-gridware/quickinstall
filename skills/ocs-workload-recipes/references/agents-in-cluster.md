# AI agents in and on the cluster

Two patterns: an agent runs as a job (long-running, inside the cluster),
or an agent submits and watches jobs (from a submit host or from inside a
job). Both need limits so that a misbehaving agent cannot flood the
cluster, and accounting so its use can be audited.

## Configuration

```sh
# One project per agent (or per agent team), for accounting and limits
printf 'name agents\noticket 0\nfshare 10\nacl NONE\nxacl NONE\n' > /tmp/p && qconf -Aprj /tmp/p

# Limits: running slots and jobs per agent project
cat > /tmp/rqs <<'EOF'
{
   name         agent_limits
   description  "keep agents small"
   enabled      TRUE
   limit        projects agents to slots=4
}
EOF
qconf -Arqs /tmp/rqs

# Cap pending plus running jobs per user (global configuration)
qconf -sconf > /tmp/global && sed -i 's/^max_u_jobs .*/max_u_jobs 200/' /tmp/global && qconf -Mconf /tmp/global
```

Run agents as a dedicated non-manager user (`gridware` in the sandbox is a
normal OCS user; root is a manager and must not be used for agents).

## Agent as a job

```sh
qsub -terse -P agents -N agent -l h_rt=02:00:00 -r y -o agent.log -j y agent.sh
```

- `h_rt` bounds runtime and cost; `-r y` reschedules after a host failure.
- Checkpoint state to the shared file system so a restarted job resumes.
- Headless Claude Code as a job (if installed in the image and allowed by
  policy):

  ```sh
  claude -p "task" --bare --plugin-dir /path/to/plugin \
         --permission-mode dontAsk --allowedTools "Bash(qstat *),Bash(qsub *),Read"
  ```

  `Bash(qsub *)` is arbitrary command execution as the job user
  (`qsub -b y <any command>`), so treat it like `Bash(*)` for that user.
  The sandbox compose nodes run privileged: use this only in a disposable
  sandbox, not on a production cluster.
  Give it the minimum tools; never mount the Docker socket into job
  containers (that is host root). Pass secrets (API keys) through a file
  readable only by the job user, not on the command line (visible in
  `qstat -j`).

## Agent submitting jobs

Rules to put into the agent's instructions:

- Submit with `qsub -terse -P <project>`, keep the job ids.
- Wait with `qsub -sync y` inside `timeout`, or poll `qstat -j <id>` with
  a bounded loop (for example every 15 s, at most N times), never a tight
  loop: each `qstat` is a qmaster request.
- Treat `Eqw` as failed; read `qstat -j <id>` `error reason`.
- Read results from `qacct -j <id>` (the record appears within about
  20 s; retry for up to 60 s) and the job output files.
- Clean up: `qdel` own jobs on abort.

## Checks

- Limits: with 10 single-slot jobs in project `agents`, at most 4 run
  (`qstat -s r -u gridware`), the rest show the RQS reason
  (`qalter -w p <id>`).
- Accounting: `qacct -P agents` sums the agent's usage.
- Least privilege: `qconf -sm` and `qconf -so` do not list the agent user.
- Restart: `qmod -rj <id>` (or a worker restart in the 3-node sandbox)
  restarts the agent job; it resumes from its checkpoint.
