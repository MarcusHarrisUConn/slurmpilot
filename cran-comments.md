## R CMD check results

Tested locally on macOS (`aarch64-apple-darwin23`, R 4.6.1) and across 5
GitHub Actions platforms (`windows-latest`, `macos-latest`, `ubuntu-latest`
with R `devel`, `release`, and `oldrel-1`):

- `rcmdcheck::rcmdcheck()` (full check including PDF manual via TinyTeX
  `pdflatex` and all 5 vignettes):
  0 errors | 0 warnings | 0 notes
- `rcmdcheck::rcmdcheck(args = c("--no-manual", "--as-cran"), env = c("_R_CHECK_CRAN_INCOMING_REMOTE_" = "true", "_R_CHECK_LIMIT_CORES_" = "true"))`:
  0 errors | 0 warnings | only expected `New submission` note (plus local macOS
  host-only note for legacy `/usr/bin/tidy` and unavailable `V8`)
- `spelling::spell_check_package()`:
  0 spelling issues found.
- `urlchecker::url_check()`:
  0 URL issues found.

## Submission Notes

- Release `0.6.0` of `slurmpilot` adds non-blocking demo application
  construction (`run_demo_app(launch = FALSE)`), automated PDF Reference Manual
  and Field Guide publishing in the `pkgdown` workflow, package hex logo and
  ecosystem documentation polish, and CRAN title refinement on top of the
  v0.5.0 peer red-team security hardening release.
- Line coverage verified via `covr::package_coverage()` exceeds 93%.
- All examples, tests, and vignettes strictly respect `<= 2` worker processes,
  write exclusively to `tempdir()` with full cleanup, and leave global state
  (`options()`, `par()`, `Sys.setenv()`, `.Random.seed`, `showConnections()`)
  unchanged.
- All 5 vignettes use `VignetteBuilder: knitr` (`knitr::rmarkdown`) and execute
  fully offline without requiring a live SLURM cluster or Quarto CLI.
