# Construct a Validated SLURM Cluster Hardware Profile

Creates a `slurmpilot_cluster_profile` object describing partition
defaults, hardware ceilings (`max_mem_mb`, `max_time_minutes`,
`max_cpus`, `max_array_size`, `max_gpus`), default generic resource
requests (`gres`, e.g. `"gpu:a100:1"`), hourly compute pricing, and
electrical carbon intensity (`co2_grams_per_kwh`). Pass a profile to
[`resource_spec()`](https://marcusharrisphd.com/slurmpilot/reference/resource_spec.md),
[`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md),
[`slurm_cost_estimate()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_cost_estimate.md),
or
[`as_targets_resources()`](https://marcusharrisphd.com/slurmpilot/reference/as_targets_resources.md)
to inherit partition/GPU defaults and enforce cluster ceilings
automatically.

## Usage

``` r
cluster_profile(
  name = c("generic_cpu", "gpu_a100", "gpu_h100", "high_mem", "short_dev"),
  partition = NULL,
  max_mem_mb = NULL,
  max_time_minutes = NULL,
  max_cpus = NULL,
  max_array_size = NULL,
  max_gpus = NULL,
  gres = NULL,
  cost_per_cpu_hour = NULL,
  cost_per_gpu_hour = NULL,
  co2_grams_per_kwh = NULL,
  cpu_watts = NULL,
  gpu_watts = NULL,
  pue = NULL
)
```

## Arguments

- name:

  Built-in profile preset: `"generic_cpu"` (default), `"gpu_a100"`,
  `"gpu_h100"`, `"high_mem"`, or `"short_dev"`.

- partition:

  Optional override for SLURM `--partition`.

- max_mem_mb:

  Optional positive integer ceiling on per-task memory in MB.

- max_time_minutes:

  Optional positive numeric ceiling on per-task walltime in minutes.

- max_cpus:

  Optional positive integer ceiling on `--cpus-per-task`.

- max_array_size:

  Optional positive integer ceiling on SLURM array indices
  (`MaxArraySize`).

- max_gpus:

  Optional non-negative integer ceiling on GPUs per task.

- gres:

  Optional SLURM `--gres` string (e.g. `"gpu:a100:1"`). Pass `""` to
  clear a preset default `gres`.

- cost_per_cpu_hour:

  Optional non-negative numeric USD rate per CPU-hour.

- cost_per_gpu_hour:

  Optional non-negative numeric USD rate per GPU-hour.

- co2_grams_per_kwh:

  Optional non-negative numeric grid carbon intensity in grams of CO2e
  per kWh (default `380`).

- cpu_watts:

  Optional non-negative numeric power draw in watts per CPU core.

- gpu_watts:

  Optional non-negative numeric power draw in watts per GPU.

- pue:

  Optional numeric data center Power Usage Effectiveness multiplier
  (`>= 1.0`, default `1.2`).

## Value

An S3 object of class `"slurmpilot_cluster_profile"`.

## See also

[`list_cluster_profiles()`](https://marcusharrisphd.com/slurmpilot/reference/list_cluster_profiles.md),
[`slurm_cost_estimate()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_cost_estimate.md),
[`resource_spec()`](https://marcusharrisphd.com/slurmpilot/reference/resource_spec.md),
[`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md)

## Examples

``` r
prof <- cluster_profile("gpu_a100")
print(prof)
#> 
#> ── slurmpilot Cluster Profile: gpu_a100 (NVIDIA A100 80GB GPU Node) 
#> • Partition: gpu | Max array: 256 | Default GRES: gpu:a100:1
#> • Ceilings: 512G RAM, 2880 min walltime, 32 CPUs, 4 GPUs
#> • Rates: $0.050/CPU-hr, $1.60/GPU-hr | Grid carbon: 380 gCO2e/kWh
custom <- cluster_profile("generic_cpu", partition = "stat_lab", co2_grams_per_kwh = 120)
custom$partition
#> [1] "stat_lab"
```
