# Construct an Explicit SLURM Resource Specification

Creates a validated `slurmpilot_resources` object directly from
user-chosen chunk size, memory, walltime, and scheduler flags (without
requiring a micro-pilot run).

## Usage

``` r
resource_spec(
  n_tasks,
  chunk_size = 1L,
  mem_mb = 1024,
  time_minutes = 15,
  cpus_per_task = 1L,
  partition = NULL,
  account = NULL,
  qos = NULL,
  max_concurrent = NULL,
  gpus_per_task = 0L,
  gres = NULL,
  profile = NULL,
  strategy = c("contiguous", "round_robin", "lpt"),
  task_weights = NULL
)
```

## Arguments

- n_tasks:

  Positive integer total number of tasks.

- chunk_size:

  Positive integer number of tasks grouped into each SLURM array chunk.
  Default `1L`.

- mem_mb:

  Numeric memory limit per array task in MB. Default `1024`.

- time_minutes:

  Numeric walltime limit per array task in minutes. Default `15`.

- cpus_per_task:

  Positive integer CPU cores per array task. Default `1L`.

- partition:

  Optional SLURM `--partition`.

- account:

  Optional SLURM `--account`.

- qos:

  Optional SLURM `--qos`.

- max_concurrent:

  Optional positive integer array concurrency cap.

- gpus_per_task:

  Non-negative integer GPUs requested per array task. Default `0L` (or
  inherited from `profile` when `profile` specifies GPU `gres`).

- gres:

  Optional explicit SLURM `--gres` resource request (e.g.
  `"gpu:a100:1"`). Validated against shell/option injection.

- profile:

  Optional
  [`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md)
  object or built-in profile name (e.g. `"generic_cpu"`, `"gpu_a100"`,
  `"gpu_h100"`, `"high_mem"`, `"short_dev"`). Supplies default
  `partition` and `gres` and enforces cluster ceilings.

- strategy:

  Chunk assignment strategy: `"contiguous"` (default), `"round_robin"`,
  or `"lpt"`.

- task_weights:

  Optional positive numeric vector of length `n_tasks` required when
  `strategy = "lpt"`.

## Value

An S3 object of class `"slurmpilot_resources"`.

## See also

[`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md),
[`plan_chunks()`](https://marcusharrisphd.com/slurmpilot/reference/plan_chunks.md),
[`as_slurm_flags()`](https://marcusharrisphd.com/slurmpilot/reference/as_slurm_flags.md),
[`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md),
[`slurm_cost_estimate()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_cost_estimate.md)

## Examples

``` r
spec <- resource_spec(n_tasks = 100, chunk_size = 10, mem_mb = 2048, time_minutes = 30)
as_slurm_flags(spec)
#> [1] "--array=1-10"      "--cpus-per-task=1" "--mem=2G"         
#> [4] "--time=00:30:00"  
gpu_spec <- resource_spec(n_tasks = 8, chunk_size = 2, mem_mb = 8192, profile = "gpu_a100")
as_slurm_flags(gpu_spec)
#> [1] "--array=1-4"       "--cpus-per-task=1" "--mem=8G"         
#> [4] "--time=00:15:00"   "--partition=gpu"   "--gres=gpu:a100:1"
```
