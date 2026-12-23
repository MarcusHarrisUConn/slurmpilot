# Export a `slurmpilot` Resource Plan for `targets` and `crew.cluster`

Translates a validated
[`resource_spec()`](https://marcusharrisphd.com/slurmpilot/reference/resource_spec.md)
or
[`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md)
object (and optional
[`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md))
into a structured list ready for `crew.cluster::crew_controller_slurm()`
and `targets::tar_option_set()`, with zero hard dependency on `targets`
or `crew.cluster`.

## Usage

``` r
as_targets_resources(
  resources,
  profile = NULL,
  controller_name = "slurm",
  workers = NULL,
  seconds_idle = 120
)
```

## Arguments

- resources:

  A `slurmpilot_resources` object.

- profile:

  Optional
  [`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md)
  object or built-in profile name used to supply default partition/GRES
  settings and enforce cluster limits.

- controller_name:

  Safe identifier for the `crew` controller name. Default `"slurm"`.

- workers:

  Optional positive integer worker ceiling for the `crew` controller.
  Defaults to `resources$n_chunks`.

- seconds_idle:

  Positive numeric idle timeout in seconds before SLURM workers shut
  down automatically. Default `120`.

## Value

An S3 list of class `"slurmpilot_targets_resources"` containing:

- `controller_args`: named list of arguments for
  `crew.cluster::crew_controller_slurm()`.

- `tar_resources`: named list for
  `targets::tar_target(..., resources = ...)`.

- `slurm_flags`: canonical SLURM CLI flags from
  [`as_slurm_flags()`](https://marcusharrisphd.com/slurmpilot/reference/as_slurm_flags.md).

- `profile`: resolved profile name (or `NULL`).

- `snippet`: ready-to-paste `_targets.R` setup code.

## See also

[`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md),
[`resource_spec()`](https://marcusharrisphd.com/slurmpilot/reference/resource_spec.md),
[`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md)

## Examples

``` r
res <- resource_spec(
  n_tasks = 40L, chunk_size = 10L, mem_mb = 4096,
  time_minutes = 30, profile = "gpu_a100"
)
tr <- as_targets_resources(res)
print(tr)
#> 
#> ── slurmpilot targets / crew.cluster SLURM Handoff 
#> • Controller: "slurm" | Workers: 4 | Idle timeout: 120s
#> • Per-worker allocation: 1 CPU(s), 4 GB RAM, 30 min (partition: gpu)
#> • SLURM flags: --array=1-4 --cpus-per-task=1 --mem=4G --time=00:30:00
#>   --partition=gpu --gres=gpu:a100:1
tr$controller_args
#> $name
#> [1] "slurm"
#> 
#> $workers
#> [1] 4
#> 
#> $seconds_idle
#> [1] 120
#> 
#> $slurm_cpus_per_task
#> [1] 1
#> 
#> $slurm_memory_gigabytes_required
#> [1] 4
#> 
#> $slurm_time_minutes
#> [1] 30
#> 
#> $slurm_log_output
#> [1] "logs/crew_%A_%a.out"
#> 
#> $slurm_log_error
#> [1] "logs/crew_%A_%a.err"
#> 
#> $slurm_partition
#> [1] "gpu"
#> 
#> $script_lines
#> [1] "#SBATCH --gres=gpu:a100:1"
#> 
```
