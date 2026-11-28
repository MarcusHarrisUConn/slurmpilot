# Launch the Bundled Non-Blocking `slurmpilot` Demo Shiny App

Starts or constructs the interactive Monte Carlo simulation studio
bundled in `inst/shiny/demo/app.R`, demonstrating empirical micro-pilot
auto-sizing, non-blocking background
[MockSlurmBackend](https://marcusharrisphd.com/slurmpilot/reference/MockSlurmBackend.md)
cluster execution, surgical chunk retry, live UI responsiveness during
heavy compute, and Apptainer/SLURM script export.

## Usage

``` r
run_demo_app(launch.browser = interactive(), port = NULL, launch = TRUE, ...)
```

## Arguments

- launch.browser:

  Logical; open the app in a web browser when `launch = TRUE`. Defaults
  to [`interactive()`](https://rdrr.io/r/base/interactive.html).

- port:

  Optional TCP port passed to
  [`shiny::runApp()`](https://rdrr.io/pkg/shiny/man/runApp.html) when
  `launch = TRUE`.

- launch:

  Logical scalar; if `TRUE` (default), launches the application via
  [`shiny::runApp()`](https://rdrr.io/pkg/shiny/man/runApp.html). If
  `FALSE`, constructs and returns the `shiny.appobj` via
  [`shiny::shinyAppDir()`](https://rdrr.io/pkg/shiny/man/shinyApp.html)
  without blocking so programmatic callers and automated tests can
  inspect or start the app cleanly.

- ...:

  Additional arguments passed to
  [`shiny::runApp()`](https://rdrr.io/pkg/shiny/man/runApp.html) when
  `launch = TRUE`.

## Value

A `shiny.appobj` object when `launch = FALSE`, or invisibly the result
of [`shiny::runApp()`](https://rdrr.io/pkg/shiny/man/runApp.html) when
`launch = TRUE`.

## Examples

``` r
if (requireNamespace("shiny", quietly = TRUE) &&
    requireNamespace("bslib", quietly = TRUE)) {
  app <- run_demo_app(launch = FALSE)
  inherits(app, "shiny.appobj")
}
#> Loading required package: shiny
#> 
#> Attaching package: ‘bslib’
#> The following object is masked from ‘package:utils’:
#> 
#>     page
#> [1] TRUE
# \donttest{
if (interactive()) {
  run_demo_app()
}
# }
```
