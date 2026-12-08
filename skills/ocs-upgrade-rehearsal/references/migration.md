# Migration notes

## Contents

- Observed differences between versions
- In-place upgrade and other sources

## Observed differences between versions

Observed from 9.0.12 to 9.1.8 (tested): `security_mode` default `none` ->
`munge,tls`, new bootstrap key `communication_params`, new built-in
complex `devices`, exec hosts get `complex_values slots=<cores>`
automatically, `qsub -sync y` deprecated in favor of `-sync x`, CPU binding
options changed from `-binding` to `-btype/-bunit/-bamount/...`,
`save_sge_config.sh` renamed to `save_config.sh`. Re-check these on other
version pairs instead of assuming them.

## In-place upgrade and other sources

- The OCS packages ship the upstream tooling for an in-place upgrade:
  `$SGE_ROOT/util/upgrade_modules/save_config.sh <dir>` (9.0:
  `save_sge_config.sh`) saves the configuration, and `inst_sge -upd`
  with `load_config.sh` loads it into a new installation. This skill does
  not rehearse that procedure in containers; point the user to the OCS
  installation guide for it and use the side-by-side result as the
  acceptance test after the in-place upgrade.
- Sun Grid Engine, Son of Grid Engine, Univa/Altair Grid Engine: these
  ship a `save_sge_config.sh` of the same origin (verified only for OCS
  9.0 and 9.1). Check that its output has the directory layout of
  `export-config.sh` (`centry`, `cqueues/`, `pe/`, ...), then load it with
  `map-hosts.sh` and `restore-config.sh` into a sandbox and treat every
  rejected object or attribute as a migration item.
- Slurm, PBS, LSF: no configuration import. Translate partitions, QOS and
  limits by hand (`ocs-cluster-admin`, `references/slurm-to-ocs.md`); test
  job scripts unchanged through slurm-shim (`sbatch` in the sandbox) and
  translated to `qsub`.
