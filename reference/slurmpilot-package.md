# slurmpilot: Auto-Profiling 'SLURM' Cluster Orchestration and 'shiny' Offload

Eliminates manual 'SLURM' scripting, blind memory and walltime guessing,
and 'shiny' server freezes for compute-heavy R workflows. Runs empirical
micro-pilot replications in isolated child processes to measure true
peak resident memory and runtime distributions, computes array chunking
using Longest Processing Time load balancing as in Graham (1969)
[doi:10.1137/0117039](https://doi.org/10.1137/0117039) and heavy-tailed
walltime bounds using the log-normal sum approximation of Fenton (1960)
[doi:10.1109/TCOM.1960.1097606](https://doi.org/10.1109/TCOM.1960.1097606)
, audits closures and globals before staging, and scans project
environments to emit reproducible 'Apptainer' container recipes and
batch scripts. Orchestrates single-stage and multi-stage dependent
directed acyclic job graphs over remote Secure Shell connections to
'SLURM' or local parallel mock 'SLURM' execution with atomic
cryptographic checksum checkpoints, independent parallel random-number
streams following L'Ecuyer, Simard, Chen, and Kelton (2002)
[doi:10.1287/opre.50.6.1073.358](https://doi.org/10.1287/opre.50.6.1073.358)
, adaptive surgical retries, cluster hardware profiles with cost and
carbon estimation, and post-mortem efficiency auditing. Provides
non-blocking 'bslib' and 'shiny' telemetry modules for interactive
dashboards.

## See also

Useful links:

- <https://github.com/MarcusHarrisUConn/slurmpilot>

- <https://marcusharrisphd.com/slurmpilot/>

- Report bugs at
  <https://github.com/MarcusHarrisUConn/slurmpilot/issues>

## Author

**Maintainer**: Marcus Harris <marcus.harris.uconn@gmail.com>
\[copyright holder\]

Authors:

- Marcus Harris <marcus.harris.uconn@gmail.com> \[copyright holder\]
