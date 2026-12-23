## R CMD check results

Tested locally on macOS (`aarch64-apple-darwin23`, R 4.6.1) and across 5
GitHub Actions platforms (`windows-latest`, `macos-latest`, `ubuntu-latest`
with R `devel`, `release`, and `oldrel-1`):

- `_R_CHECK_FORCE_SUGGESTS_=false _R_CHECK_LIMIT_CORES_=true R CMD check --as-cran`
  (including PDF manual via TinyTeX `pdflatex`, `README.md`/`NEWS.md` check via
  `pandoc`, and all 5 vignettes):
  0 errors | 0 warnings | only expected `New submission` note (plus local macOS
  host-only note for legacy `/usr/bin/tidy` and unavailable `V8`).
- `testthat::test_local()`: 0 failures | 0 warnings | 0 skips.
- `spelling::spell_check_package(".")`: 0 spelling issues found.
- `urlchecker::url_check(".")`: 0 URL issues found (all URLs and DOIs verified).

## Method References

Methodological references for the Longest Processing Time first load balancing
algorithm (Graham, 1969, `<doi:10.1137/0117039>`), log-normal runtime sum
approximation (Fenton, 1960, `<doi:10.1109/TCOM.1960.1097606>`), and
independent parallel random-number streams (L'Ecuyer, Simard, Chen, and Kelton,
2002, `<doi:10.1287/opre.50.6.1073.358>`) are included in the `Description`
field in CRAN format.

## Submission Notes

- Release `0.7.0` of `slurmpilot` adds built-in cluster hardware profiles and
  GPU/GRES resource planning (`cluster_profile()`, `list_cluster_profiles()`),
  compute cost and carbon estimation (`slurm_cost_estimate()`), topological DAG
  visualization (`plot.slurmpilot_pipeline()`), shell DAG orchestrator emission
  (`emit_pipeline_submit_script()`), zero-dependency `targets` / `crew.cluster`
  handoff (`as_targets_resources()`), a compact bundled telemetry dataset
  (`hpc_pilot_example`), and a fourth interactive `"DAG Pipeline & Efficiency"` tab
  in the bundled `bslib`/Shiny demo studio.
- Line coverage verified via `covr::package_coverage()` exceeds 93%.
- All examples, tests, and vignettes strictly respect `<= 2` worker processes,
  write exclusively to `tempdir()` with full cleanup, and leave global state
  (`options()`, `par()`, `Sys.setenv()`, `.Random.seed`, `showConnections()`)
  unchanged.
- All 5 vignettes use `VignetteBuilder: knitr` (`knitr::rmarkdown`) and execute
  fully offline without requiring a live SLURM cluster or Quarto CLI.
