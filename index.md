# slurmpilot

> **Auto-profiling SLURM cluster orchestration, Apptainer packaging, and
> non-blocking Shiny compute offloading for compute-heavy R workflows.**

`slurmpilot` eliminates manual SLURM scripting, blind `--mem`/`--time`
guessing, fragile container builds, correlated parallel RNG streams, and
frozen Shiny servers for computational statistics workflows (Monte Carlo
power studies, Bayesian MCMC, mixed-effects/DSEM models, and large-scale
bootstraps).

## Four Core Pillars

1.  **Empirical Micro-Pilot Auto-Profiler, Cluster Profiles & Load
    Balancer
    ([`pilot_run()`](https://marcusharrisphd.com/slurmpilot/reference/pilot_run.md),
    [`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md),
    [`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md),
    [`slurm_cost_estimate()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_cost_estimate.md),
    [`plan_chunks()`](https://marcusharrisphd.com/slurmpilot/reference/plan_chunks.md),
    [`inspect_job_globals()`](https://marcusharrisphd.com/slurmpilot/reference/inspect_job_globals.md)):**
    Runs a controlled sample slice in isolated child R processes
    (`callr`) while continuously sampling OS-level process-tree Resident
    Set Size (RSS) via `ps`. Separates cold startup overhead from
    marginal per-task runtime, fits a heavy-tail-safe walltime envelope
    (normal CLT + Fenton-Wilkinson log-normal sum + nonparametric tail
    guard), enforces CPU/GPU hardware profile ceilings (`generic_cpu`,
    `gpu_a100`, `gpu_h100`, `high_mem`, `short_dev`), projects USD cost
    and CO2e emissions, supports Longest Processing Time (`"lpt"`) load
    balancing, and ships with a ready-to-explore `hpc_pilot_example`
    telemetry dataset.
2.  **HPC Environment, Apptainer & `targets` Packager
    ([`scan_project_env()`](https://marcusharrisphd.com/slurmpilot/reference/scan_project_env.md),
    [`build_apptainer_def()`](https://marcusharrisphd.com/slurmpilot/reference/build_apptainer_def.md),
    [`render_sbatch_script()`](https://marcusharrisphd.com/slurmpilot/reference/render_sbatch_script.md),
    [`render_worker_script()`](https://marcusharrisphd.com/slurmpilot/reference/render_worker_script.md),
    [`emit_pipeline_submit_script()`](https://marcusharrisphd.com/slurmpilot/reference/emit_pipeline_submit_script.md),
    [`as_targets_resources()`](https://marcusharrisphd.com/slurmpilot/reference/as_targets_resources.md)):**
    Scans `renv.lock`, `DESCRIPTION`, and R/Rmd/Quarto scripts, detects
    compiled toolchains (`Rcpp`, `cmdstanr`, `RTMB`, `TMB`, `rstan`,
    `JAGS`, `sf`, `lme4`, `arrow`), and emits hardened
    Apptainer/Singularity `.def` recipes, self-contained SLURM array
    `sbatch` scripts (with GPU `--gres` support), executable multi-stage
    `submit_pipeline.sh` DAG orchestrators, `crew.cluster` / `targets`
    controller specs, and a zero-dependency base-R `worker.R` runner
    with independent `L'Ecuyer-CMRG` parallel RNG streams
    ([`slurmpilot_rng_stream()`](https://marcusharrisphd.com/slurmpilot/reference/slurmpilot_rng_stream.md)).
3.  **Pluggable Scheduler Backend + Local Mock SLURM
    (`MockSlurmBackend`, `SlurmSshBackend`):** Develop and test the
    entire cluster lifecycle locally via `MockSlurmBackend` (real
    parallel background R workers via `processx`, queue slot throttling,
    live RSS/timeout enforcement, atomic SHA-256 checkpoints verified by
    [`verify_checkpoint()`](https://marcusharrisphd.com/slurmpilot/reference/verify_checkpoint.md),
    fault injection, and adaptive OOM/timeout retry escalation via
    [`slurm_retry()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_retry.md) +
    [`slurm_retry_history()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_retry_history.md)),
    then switch to `SlurmSshBackend` (firewall-safe SSH/SCP with bounded
    exponential backoff and strict CLI injection defenses) with zero
    workflow changes.
4.  **Non-Blocking Shiny Offload Modules (`mod_hpc_submit_*`,
    `mod_hpc_monitor_*`,
    [`run_demo_app()`](https://marcusharrisphd.com/slurmpilot/reference/run_demo_app.md)):**
    Drop-in `bslib`/Shiny modules executing micro-piloting and cluster
    submission asynchronously without freezing the Shiny session, with
    XSS-safe rendering, live KPI value boxes, multi-segment chunk
    progress bars, adaptive retry buttons, cancellation controls, and
    chunk logs.

## Installation

``` r

# Install from CRAN (once published)
install.packages("slurmpilot")

# Or install the development version from GitHub
# install.packages("remotes")
remotes::install_github("MarcusHarrisUConn/slurmpilot")
```

## Quick Start: Laptop Micro-Pilot to Cluster Execution

``` r

library(slurmpilot)

# 1. Define a compute workload and audit globals/closures
args <- lapply(1:16, function(i) list(task_id = i, n = 60, delta = 0.35, reps = 60))
worker <- function(cfg) {
  rejects <- replicate(cfg$reps, {
    stats::t.test(stats::rnorm(cfg$n, cfg$delta), stats::rnorm(cfg$n, 0))$p.value < 0.05
  })
  data.frame(task_id = cfg$task_id, power = mean(rejects))
}
inspect_job_globals(worker, args_list = args)

# 2. Empirically profile 3 replications in isolated child processes
pilot <- pilot_run(worker, args, n_pilot = 3L, sample_method = "stratified", seed = 42L)

# 3. Auto-size optimal SLURM array chunking, --mem, and --time
resources <- estimate_resources(pilot, n_tasks = length(args), max_chunk_size = 4L)

# 4. Run locally on MockSlurmBackend (or switch to slurm_ssh_backend() for HPC)
backend <- mock_slurm_backend(max_workers = 2L)
job <- slurm_submit(backend, worker, args, resources = resources, name = "mc_power", seed = 42L)
status <- slurm_wait(job, progress = TRUE)
results <- slurm_collect(job, simplify = TRUE)
```

Or run the entire pipeline (including automatic adaptive retries on
OOM/timeout chunks) in a single call:

``` r

run <- slurm_autopilot(
  fun = worker,
  args_list = args,
  backend = mock_slurm_backend(max_workers = 2L),
  n_pilot = 3L,
  max_chunk_size = 4L,
  auto_retry = 1L,
  simplify = TRUE
)
```

## Documentation & Vignettes

- Website: <https://marcusharrisphd.com/slurmpilot/>
- [`vignette("getting-started", package = "slurmpilot")`](https://marcusharrisphd.com/slurmpilot/articles/getting-started.md)
- [`vignette("pilot-to-cluster", package = "slurmpilot")`](https://marcusharrisphd.com/slurmpilot/articles/pilot-to-cluster.md)
- [`vignette("apptainer-ssh-shiny", package = "slurmpilot")`](https://marcusharrisphd.com/slurmpilot/articles/apptainer-ssh-shiny.md)
- [`vignette("troubleshooting-and-retries", package = "slurmpilot")`](https://marcusharrisphd.com/slurmpilot/articles/troubleshooting-and-retries.md)
- [`vignette("pipelines-and-efficiency", package = "slurmpilot")`](https://marcusharrisphd.com/slurmpilot/articles/pipelines-and-efficiency.md)
- Architecture & security audit: see
  [Architecture](https://marcusharrisphd.com/slurmpilot/ARCHITECTURE.html)
  and [Security](https://marcusharrisphd.com/slurmpilot/SECURITY.html)

## Quantitative Research Suite

`slurmpilot` is part of an interoperable six-package suite for
reproducible quantitative research:

| Package | Focus |
|----|----|
| [specshiny](https://marcusharrisphd.com/specshiny/) | Natural-language simulation study specification, interactive preview, and R/Quarto code compilation |
| [airgapllm](https://marcusharrisphd.com/airgapllm/) | Verifiably offline local LLM workflows, PII redaction, k-anonymity auditing, and IRB compliance packets |
| [llmmetric](https://marcusharrisphd.com/llmmetric/) | Psychometric validation, prediction-powered inference (PPI), and reliability auditing for LLM measurement |
| [statci](https://marcusharrisphd.com/statci/) | Statistical verification, simulation calibration, multiverse auditing, and static code linting for CI |
| **[slurmpilot](https://marcusharrisphd.com/slurmpilot/)** | Auto-profiling SLURM cluster orchestration, Apptainer packaging, and non-blocking Shiny offloading |
| [rcapsule](https://marcusharrisphd.com/rcapsule/) | Reproducible research capsule manifests, Docker/Apptainer compilation, SBOMs, and sandbox verification |

## License

MIT (c) 2026 Marcus Harris
