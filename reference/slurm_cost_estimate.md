# Estimate Compute Footprint, USD Cost, and Carbon Emissions for a SLURM Plan

Projects total CPU-hours, GPU-hours, wallclock queue footprint, dollar
cost, energy consumption (kWh), and greenhouse-gas emissions (grams of
CO2e) for a `slurmpilot_resources` plan under a specified
[`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md).
When `resources` originates from
[`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md),
expected cost and carbon use the empirical micro-pilot expected chunk
runtime while also reporting upper-bound ceiling values if every chunk
runs until `--time`.

## Usage

``` r
slurm_cost_estimate(
  resources,
  profile = cluster_profile("generic_cpu"),
  utilization = 1
)
```

## Arguments

- resources:

  A `slurmpilot_resources` object from
  [`resource_spec()`](https://marcusharrisphd.com/slurmpilot/reference/resource_spec.md)
  or
  [`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md).

- profile:

  A `slurmpilot_cluster_profile` object or profile preset name string.
  Default `cluster_profile("generic_cpu")`.

- utilization:

  Numeric fraction in `(0, 1]` representing expected fraction of
  `--time` consumed when `resources` is manual (without pilot runtime
  estimates). Default `1.0`.

## Value

An S3 object of class `"slurmpilot_cost_estimate"` containing `profile`,
`n_chunks`, `cpus_per_task`, `gpus_per_task`, `gres`,
`expected_cpu_hours`, `max_cpu_hours`, `expected_gpu_hours`,
`max_gpu_hours`, `wallclock_footprint_hours`, `estimated_usd`,
`max_usd`, `energy_kwh`, `max_energy_kwh`, `co2e_grams`, and
`max_co2e_grams`.

## See also

[`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md),
[`list_cluster_profiles()`](https://marcusharrisphd.com/slurmpilot/reference/list_cluster_profiles.md),
[`estimate_resources()`](https://marcusharrisphd.com/slurmpilot/reference/estimate_resources.md),
[`resource_spec()`](https://marcusharrisphd.com/slurmpilot/reference/resource_spec.md)

## Examples

``` r
res <- resource_spec(
  n_tasks = 80L, chunk_size = 10L, mem_mb = 4096,
  time_minutes = 30, cpus_per_task = 2L
)
slurm_cost_estimate(res, profile = cluster_profile("generic_cpu"))
#> 
#> ── slurmpilot Compute Cost & Carbon Estimate [generic_cpu] 
#> • Footprint: 8 chunk(s) x 2 CPU(s) | Wallclock waves: 0.50 hr
#> • Compute: 8.00 expected (8.00 max) CPU-hours | 0 GPU-hours (CPU only)
#> • Estimated cost: $0.32 USD (ceiling $0.32)
#> • Estimated emissions: 36.5 g CO2e (0.096 kWh @ 380 g/kWh; ceiling 36.5 g)
gpu_res <- resource_spec(
  n_tasks = 16L, chunk_size = 4L, mem_mb = 16384,
  time_minutes = 60, profile = "gpu_a100"
)
slurm_cost_estimate(gpu_res, profile = "gpu_a100")
#> 
#> ── slurmpilot Compute Cost & Carbon Estimate [gpu_a100] 
#> • Footprint: 4 chunk(s) x 1 CPU(s) | Wallclock waves: 1.00 hr
#> • Compute: 4.00 expected (4.00 max) CPU-hours | 4.00 expected (4.00 max)
#>   GPU-hours [gpu:a100:1]
#> • Estimated cost: $6.60 USD (ceiling $6.60)
#> • Estimated emissions: 747.8 g CO2e (1.968 kWh @ 380 g/kWh; ceiling 747.8 g)
```
