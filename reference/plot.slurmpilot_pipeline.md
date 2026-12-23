# Plot a Topological Stage-Dependency DAG for a `slurmpilot` Pipeline

Visualizes the topological stage layout and dependency edges of a
[`slurm_pipeline()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_pipeline.md)
object using base R graphics (default) or optional `ggplot2`. Supports
adaptive Light/Dark color palettes and optional live per-stage execution
states (`stage_states`).

## Usage

``` r
# S3 method for class 'slurmpilot_pipeline'
plot(x, engine = c("base", "ggplot2"), dark = FALSE, stage_states = NULL, ...)
```

## Arguments

- x:

  A `slurmpilot_pipeline` object returned by
  [`slurm_pipeline()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_pipeline.md).

- engine:

  Rendering engine: `"base"` (default, zero extra dependencies) or
  `"ggplot2"` (requires suggested `ggplot2`).

- dark:

  Logical; if `TRUE`, uses a dark-mode canvas and high-contrast
  foreground palette. Default `FALSE`.

- stage_states:

  Optional named character vector mapping stage names to execution
  states (e.g. `"PENDING"`, `"RUNNING"`, `"COMPLETED"`, `"FAILED"`,
  `"SKIPPED"`).

- ...:

  Additional arguments (currently unused).

## Value

Invisibly returns `x` when `engine = "base"`, or a `ggplot` object when
`engine = "ggplot2"`.

## See also

[`slurm_pipeline()`](https://marcusharrisphd.com/slurmpilot/reference/slurm_pipeline.md),
[`emit_pipeline_submit_script()`](https://marcusharrisphd.com/slurmpilot/reference/emit_pipeline_submit_script.md)

## Examples

``` r
s1 <- slurm_stage("simulate", fun = function(x) x^2, args_list = as.list(1:4))
s2 <- slurm_stage("summarize", fun = function(up) mean(up$simulate), depends_on = "simulate")
s3 <- slurm_stage("report", fun = function(up) up$summarize, depends_on = "summarize")
pipe <- slurm_pipeline(s1, s2, s3, name = "three_stage_dag")
plot(pipe)
```
