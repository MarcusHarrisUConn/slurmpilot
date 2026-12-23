# List Built-In SLURM Cluster Profiles

Returns a summary tibble of all built-in cluster hardware profiles
supported by
[`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md).

## Usage

``` r
list_cluster_profiles()
```

## Value

A
[`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
with one row per built-in profile.

## See also

[`cluster_profile()`](https://marcusharrisphd.com/slurmpilot/reference/cluster_profile.md),
[`slurm_cost_estimate()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_cost_estimate.md)

## Examples

``` r
list_cluster_profiles()
#> # A tibble: 5 × 12
#>   name       label partition max_mem_mb max_time_minutes max_cpus max_array_size
#> * <chr>      <chr> <chr>          <int>            <dbl>    <int>          <int>
#> 1 generic_c… Gene… general       262144             4320       64           1000
#> 2 gpu_a100   NVID… gpu           524288             2880       32            256
#> 3 gpu_h100   NVID… gpu-h100     1048576             1440       64            128
#> 4 high_mem   High… highmem      1572864            10080       64            200
#> 5 short_dev  Shor… dev            32768              120        8            100
#> # ℹ 5 more variables: max_gpus <int>, gres <chr>, cost_per_cpu_hour <dbl>,
#> #   cost_per_gpu_hour <dbl>, co2_grams_per_kwh <dbl>
```
