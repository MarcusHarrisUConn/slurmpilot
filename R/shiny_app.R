# Demo Shiny application launcher

#' Launch the Bundled Non-Blocking `slurmpilot` Demo Shiny App
#'
#' Starts or constructs the interactive Monte Carlo simulation studio bundled in
#' `inst/shiny/demo/app.R`, demonstrating empirical micro-pilot auto-sizing,
#' non-blocking background [MockSlurmBackend] cluster execution, surgical chunk
#' retry, live UI responsiveness during heavy compute, and Apptainer/SLURM
#' script export.
#'
#' @param launch.browser Logical; open the app in a web browser when
#'   `launch = TRUE`. Defaults to `interactive()`.
#' @param port Optional TCP port passed to [shiny::runApp()] when
#'   `launch = TRUE`.
#' @param launch Logical scalar; if `TRUE` (default), launches the application
#'   via [shiny::runApp()]. If `FALSE`, constructs and returns the
#'   `shiny.appobj` via [shiny::shinyAppDir()] without blocking so programmatic
#'   callers and automated tests can inspect or start the app cleanly.
#' @param ... Additional arguments passed to [shiny::runApp()] when
#'   `launch = TRUE`.
#'
#' @return A `shiny.appobj` object when `launch = FALSE`, or invisibly the
#'   result of [shiny::runApp()] when `launch = TRUE`.
#' @export
#' @examplesIf requireNamespace("shiny", quietly = TRUE) && requireNamespace("bslib", quietly = TRUE) && requireNamespace("htmltools", quietly = TRUE)
#' app <- run_demo_app(launch = FALSE)
#' inherits(app, "shiny.appobj")
#' if (interactive()) {
#'   run_demo_app()
#' }
run_demo_app <- function(launch.browser = interactive(), port = NULL, launch = TRUE, ...) {
  sp_check_shiny_deps()
  checkmate::assert_flag(launch)
  app_dir <- system.file("shiny", "demo", package = "slurmpilot")
  if (!nzchar(app_dir) || !dir.exists(app_dir)) {
    cli::cli_abort("Could not locate bundled demo app directory {.path inst/shiny/demo}.")
  }
  if (isFALSE(launch)) {
    return(shiny::shinyAppDir(app_dir))
  }
  shiny::runApp(appDir = app_dir, launch.browser = launch.browser, port = port, ...)
}
