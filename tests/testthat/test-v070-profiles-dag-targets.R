# Unit, integration, and security tests for v0.7.0 features:
# - cluster_profile(), list_cluster_profiles(), GPU/GRES support, slurm_cost_estimate()
# - plot.slurmpilot_pipeline(), emit_pipeline_submit_script(), as_targets_resources()
# - hpc_pilot_example dataset & 4th interactive Shiny DAG & Efficiency tab

test_that("cluster_profile and list_cluster_profiles expose validated built-in presets and overrides", {
  tbl <- list_cluster_profiles()
  expect_s3_class(tbl, "tbl_df")
  expect_equal(nrow(tbl), 5L)
  expect_setequal(tbl$name, c("generic_cpu", "gpu_a100", "gpu_h100", "high_mem", "short_dev"))

  for (nm in tbl$name) {
    p <- cluster_profile(nm)
    expect_s3_class(p, "slurmpilot_cluster_profile")
    expect_equal(p$name, nm)
    expect_invisible(print(p))
  }

  a100 <- cluster_profile("gpu_a100")
  expect_equal(a100$partition, "gpu")
  expect_equal(a100$gres, "gpu:a100:1")
  expect_equal(a100$max_gpus, 4L)
  expect_gt(a100$cost_per_gpu_hour, 0)

  # Custom overrides including clearing gres and setting custom rates/carbon
  custom <- cluster_profile(
    "gpu_a100",
    partition = "stat_gpu",
    max_mem_mb = 65536,
    max_time_minutes = 120,
    max_cpus = 16L,
    max_array_size = 64L,
    max_gpus = 2L,
    gres = "gpu:v100:3",
    cost_per_cpu_hour = 0.02,
    cost_per_gpu_hour = 0.90,
    co2_grams_per_kwh = 50,
    cpu_watts = 8,
    gpu_watts = 250,
    pue = 1.1
  )
  expect_equal(custom$partition, "stat_gpu")
  expect_equal(custom$gres, "gpu:v100:3")
  expect_equal(custom$max_gpus, 3L)
  expect_equal(custom$co2_grams_per_kwh, 50)

  cleared <- cluster_profile("gpu_a100", gres = "")
  expect_null(cleared$gres)

  # Security guards against injection in gres/partition and invalid profile types
  expect_error(cluster_profile("gpu_a100", gres = "gpu:1;id"), "Unsafe|Invalid", ignore.case = TRUE)
  expect_error(cluster_profile("gpu_a100", gres = "--wrap=id"), "Unsafe|Invalid", ignore.case = TRUE)
  expect_error(cluster_profile("gpu_a100", gres = "gpu:a100:1 $(id)"), "Unsafe|Invalid", ignore.case = TRUE)
  expect_error(cluster_profile("gpu_a100", gres = "gpu:1\n#SBATCH --wrap=id"), "control|newline", ignore.case = TRUE)
  expect_error(cluster_profile("generic_cpu", partition = "gen;id"), "Unsafe", ignore.case = TRUE)
  expect_error(resource_spec(4L, profile = 123L), "slurmpilot_cluster_profile")
})

test_that("resource_spec, estimate_resources, as_slurm_flags, and render_sbatch_script support profiles and GPU/GRES", {
  # Profile inherits partition and default GPU GRES
  r_gpu <- resource_spec(
    n_tasks = 8L,
    chunk_size = 2L,
    mem_mb = 16384,
    time_minutes = 60,
    cpus_per_task = 4L,
    profile = "gpu_a100"
  )
  expect_equal(r_gpu$partition, "gpu")
  expect_equal(r_gpu$gpus_per_task, 1L)
  expect_equal(r_gpu$gres, "gpu:a100:1")
  expect_equal(r_gpu$profile, "gpu_a100")
  expect_true("--gres=gpu:a100:1" %in% as_slurm_flags(r_gpu))
  expect_true("--partition=gpu" %in% as_slurm_flags(r_gpu))

  sb <- render_sbatch_script("gpu_study", r_gpu, work_dir = "/scratch/user/gpu_study")
  expect_true(any(grepl("^#SBATCH --gres=gpu:a100:1$", sb$script)))

  # Scaling GPU count on a GPU profile updates the trailing count
  r_gpu2 <- resource_spec(
    n_tasks = 4L,
    chunk_size = 2L,
    mem_mb = 8192,
    gpus_per_task = 2L,
    profile = "gpu_a100"
  )
  expect_equal(r_gpu2$gres, "gpu:a100:2")
  expect_equal(r_gpu2$gpus_per_task, 2L)

  # Explicit gpus_per_task without profile emits generic gpu:N
  r_plain_gpu <- resource_spec(n_tasks = 4L, chunk_size = 2L, gpus_per_task = 2L)
  expect_equal(r_plain_gpu$gres, "gpu:2")
  expect_equal(r_plain_gpu$gpus_per_task, 2L)

  # Multi-resource GRES parses GPU count accurately
  r_multi <- resource_spec(n_tasks = 4L, chunk_size = 2L, gres = "gpu:v100:2,tmp:50G")
  expect_equal(r_multi$gpus_per_task, 2L)
  expect_true("--gres=gpu:v100:2,tmp:50G" %in% r_multi$slurm_flags)

  # scale_resources preserves gres, gpus_per_task, and profile
  r_scaled <- scale_resources(r_gpu2, mem_multiplier = 1.5)
  expect_equal(r_scaled$gres, "gpu:a100:2")
  expect_equal(r_scaled$gpus_per_task, 2L)
  expect_equal(r_scaled$profile, "gpu_a100")

  # Profile ceiling enforcement (memory, time, CPUs, array size, GPUs)
  expect_error(
    resource_spec(n_tasks = 4L, mem_mb = 65536, profile = "short_dev"),
    "exceeds profile 'short_dev' ceiling",
    fixed = TRUE
  )
  expect_error(
    resource_spec(n_tasks = 4L, time_minutes = 240, profile = "short_dev"),
    "walltime",
    ignore.case = TRUE
  )
  expect_error(
    resource_spec(n_tasks = 4L, cpus_per_task = 16L, profile = "short_dev"),
    "cpus_per_task",
    fixed = TRUE
  )
  expect_error(
    resource_spec(n_tasks = 200L, chunk_size = 1L, profile = "short_dev"),
    "MaxArraySize",
    fixed = TRUE
  )
  expect_error(
    resource_spec(n_tasks = 4L, gpus_per_task = 1L, profile = "generic_cpu"),
    "GPUs per task",
    fixed = TRUE
  )

  # Tampered gres rejected by render_sbatch_script()
  r_bad <- r_gpu
  r_bad$gres <- "gpu:1;rm -rf /"
  expect_error(
    render_sbatch_script("bad_gres", r_bad, work_dir = "/scratch/work"),
    "Unsafe|Invalid",
    ignore.case = TRUE
  )

  # estimate_resources inherits profile max_array_size, partition, and gres
  data("hpc_pilot_example", package = "slurmpilot", envir = environment())
  est_gpu <- estimate_resources(
    hpc_pilot_example$pilot,
    n_tasks = 400L,
    target_chunk_minutes = 5,
    profile = "gpu_a100"
  )
  expect_equal(est_gpu$partition, "gpu")
  expect_equal(est_gpu$gres, "gpu:a100:1")
  expect_lte(est_gpu$n_chunks, cluster_profile("gpu_a100")$max_array_size)
})

test_that("slurm_cost_estimate computes CPU-hours, GPU-hours, USD cost, wallclock waves, and CO2e", {
  # Manual CPU job: 8 chunks x 2 CPUs x 0.5 hr = 8 CPU-hours
  res_cpu <- resource_spec(
    n_tasks = 80L,
    chunk_size = 10L,
    mem_mb = 4096,
    time_minutes = 30,
    cpus_per_task = 2L,
    max_concurrent = 4L
  )
  prof_cpu <- cluster_profile("generic_cpu")
  c_cpu <- slurm_cost_estimate(res_cpu, profile = prof_cpu)
  expect_s3_class(c_cpu, "slurmpilot_cost_estimate")
  expect_equal(c_cpu$expected_cpu_hours, 8.0)
  expect_equal(c_cpu$expected_gpu_hours, 0.0)
  expect_equal(c_cpu$wallclock_footprint_hours, 1.0) # 8 chunks / 4 concurrent = 2 waves * 0.5 hr
  expect_equal(c_cpu$estimated_usd, 8.0 * prof_cpu$cost_per_cpu_hour)
  expect_gt(c_cpu$co2e_grams, 0)
  expect_invisible(print(c_cpu))

  # GPU job on A100: 4 chunks x 4 CPUs x 1 hr = 16 CPU-hr, 4 GPU-hr
  res_gpu <- resource_spec(
    n_tasks = 16L,
    chunk_size = 4L,
    mem_mb = 16384,
    time_minutes = 60,
    cpus_per_task = 4L,
    profile = "gpu_a100"
  )
  prof_gpu <- cluster_profile("gpu_a100")
  c_gpu <- slurm_cost_estimate(res_gpu, profile = "gpu_a100")
  expect_equal(c_gpu$expected_cpu_hours, 16.0)
  expect_equal(c_gpu$expected_gpu_hours, 4.0)
  expect_equal(
    c_gpu$estimated_usd,
    16.0 * prof_gpu$cost_per_cpu_hour + 4.0 * prof_gpu$cost_per_gpu_hour
  )
  expect_gt(c_gpu$co2e_grams, c_cpu$co2e_grams)
  expect_invisible(print(c_gpu))

  # Pilot-derived expected cost is <= ceiling cost
  data("hpc_pilot_example", package = "slurmpilot", envir = environment())
  est <- estimate_resources(hpc_pilot_example$pilot, n_tasks = 400L, profile = "generic_cpu")
  c_est <- slurm_cost_estimate(est, profile = "generic_cpu")
  expect_lte(c_est$expected_cpu_hours, c_est$max_cpu_hours)
  expect_lte(c_est$estimated_usd, c_est$max_usd)
  expect_lte(c_est$co2e_grams, c_est$max_co2e_grams)

  # Zero-carbon hydro/nuclear grid yields 0 g CO2e
  prof_green <- cluster_profile("generic_cpu", co2_grams_per_kwh = 0)
  expect_equal(slurm_cost_estimate(res_cpu, profile = prof_green)$co2e_grams, 0)
})

test_that("plot.slurmpilot_pipeline renders single, linear, and diamond DAGs in light and dark modes", {
  s_only <- slurm_stage("solo", fun = function(x) x, args_list = list(1))
  p_solo <- slurm_pipeline(s_only, name = "solo_dag")

  s1 <- slurm_stage("simulate", fun = function(x) x^2, args_list = as.list(1:4))
  s2a <- slurm_stage("branch_a", fun = function(up) mean(up$simulate), depends_on = "simulate")
  s2b <- slurm_stage("branch_b", fun = function(up) sum(up$simulate), depends_on = "simulate", dependency_type = "afterany")
  s3 <- slurm_stage("aggregate", fun = function(up) c(up$branch_a, up$branch_b), depends_on = c("branch_a", "branch_b"))
  p_diam <- slurm_pipeline(s1, s2a, s2b, s3, name = "diamond_plot_dag")

  tmp_pdf <- withr::local_tempfile(fileext = ".pdf")
  grDevices::pdf(tmp_pdf)
  on.exit(grDevices::dev.off(), add = TRUE)

  expect_invisible(plot(p_solo, engine = "base", dark = FALSE))
  expect_invisible(plot(p_diam, engine = "base", dark = FALSE))
  expect_invisible(plot(
    p_diam,
    engine = "base",
    dark = TRUE,
    stage_states = c(simulate = "COMPLETED", branch_a = "RUNNING", branch_b = "FAILED", aggregate = "PENDING")
  ))

  if (requireNamespace("ggplot2", quietly = TRUE)) {
    gp_light <- plot(p_diam, engine = "ggplot2", dark = FALSE)
    expect_s3_class(gp_light, "ggplot")
    gp_dark <- plot(
      p_diam,
      engine = "ggplot2",
      dark = TRUE,
      stage_states = c(simulate = "COMPLETED", branch_a = "COMPLETED", branch_b = "SKIPPED", aggregate = "PENDING")
    )
    expect_s3_class(gp_dark, "ggplot")
  }
})

test_that("emit_pipeline_submit_script generates hardened bash DAG orchestrators", {
  s1 <- slurm_stage("sim-step", fun = function(x) x, args_list = as.list(1:4))
  s2 <- slurm_stage("sim_step", fun = function(up) up, depends_on = "sim-step", dependency_type = "afterok")
  s3 <- slurm_stage("cleanup", fun = function(up) up, depends_on = c("sim-step", "sim_step"), dependency_type = "afterany")
  pipe <- slurm_pipeline(s1, s2, s3, name = "bash_dag")

  out_sh <- withr::local_tempfile(fileext = ".sh")
  sh <- emit_pipeline_submit_script(pipe, work_dir = "/scratch/user/bash_dag", path = out_sh)
  expect_s3_class(sh, "slurmpilot_pipeline_script")
  expect_true(file.exists(out_sh))
  expect_equal(as.character(sh), sh$text)
  expect_invisible(print(sh))

  txt <- sh$text
  expect_match(txt, "#!/usr/bin/env bash", fixed = TRUE)
  expect_match(txt, "set -euo pipefail", fixed = TRUE)
  expect_match(txt, "ROOT_DIR='/scratch/user/bash_dag'", fixed = TRUE)
  expect_match(txt, "sbatch --parsable", fixed = TRUE)
  expect_match(txt, "afterok:${STAGE_ID_SIM_STEP}", fixed = TRUE)
  # Colliding shell var names (sim-step vs sim_step) must be deduplicated cleanly
  expect_equal(length(unique(unname(sh$stage_vars))), 3L)
  expect_match(txt, "afterany:${STAGE_ID_SIM_STEP}:${STAGE_ID_SIM_STEP_2}", fixed = TRUE)

  if (.Platform$OS.type == "unix") {
    mode_oct <- as.integer(file.info(out_sh)$mode)
    # Owner executable (0100 = 64) and no group/other bits (077 = 63)
    expect_true(bitwAnd(mode_oct, 64L) > 0L)
    expect_equal(bitwAnd(mode_oct, 63L), 0L)
  }

  # Tilde expansion uses "$HOME"/ rather than literal single-quoted tilde
  sh_tilde <- emit_pipeline_submit_script(pipe, work_dir = "~/slurmpilot_jobs/bash_dag")
  expect_match(sh_tilde$text, 'ROOT_DIR="$HOME"/\'slurmpilot_jobs/bash_dag\'', fixed = TRUE)

  # Unsafe paths/script names rejected
  expect_error(emit_pipeline_submit_script(pipe, work_dir = "/tmp/bad;id"), "Unsafe|metacharacter", ignore.case = TRUE)
  expect_error(emit_pipeline_submit_script(pipe, work_dir = "/tmp/my dir"), "whitespace", ignore.case = TRUE)
  expect_error(emit_pipeline_submit_script(pipe, work_dir = "/scratch/ok", script_name = "../evil.sbatch"), "traversal", ignore.case = TRUE)
})

test_that("as_targets_resources produces valid crew.cluster/targets handoff and enforces profile limits", {
  res <- resource_spec(
    n_tasks = 40L,
    chunk_size = 10L,
    mem_mb = 8192,
    time_minutes = 45,
    cpus_per_task = 4L,
    account = "quant_lab",
    qos = "priority",
    profile = "gpu_a100"
  )
  tr <- as_targets_resources(res, controller_name = "gpu_slurm", seconds_idle = 180)
  expect_s3_class(tr, "slurmpilot_targets_resources")
  expect_invisible(print(tr))

  ca <- tr$controller_args
  expect_equal(ca$name, "gpu_slurm")
  expect_equal(ca$workers, 4L)
  expect_equal(ca$seconds_idle, 180)
  expect_equal(ca$slurm_cpus_per_task, 4L)
  expect_equal(ca$slurm_memory_gigabytes_required, 8)
  expect_equal(ca$slurm_time_minutes, 45L)
  expect_equal(ca$slurm_partition, "gpu")
  expect_true("#SBATCH --gres=gpu:a100:1" %in% ca$script_lines)
  expect_true("#SBATCH --account=quant_lab" %in% ca$script_lines)
  expect_true("#SBATCH --qos=priority" %in% ca$script_lines)
  expect_equal(tr$tar_resources$crew$controller, "gpu_slurm")
  expect_no_error(parse(text = tr$snippet))

  # Profile enforcement on handoff rejects incompatible resources
  res_huge <- resource_spec(n_tasks = 4L, mem_mb = 65536)
  expect_error(
    as_targets_resources(res_huge, profile = "short_dev"),
    "exceeds profile 'short_dev' ceiling",
    fixed = TRUE
  )
})

test_that("hpc_pilot_example dataset and 4th Shiny DAG & Efficiency tab work cleanly end-to-end", {
  e <- new.env(parent = emptyenv())
  utils::data("hpc_pilot_example", package = "slurmpilot", envir = e)
  ex <- e$hpc_pilot_example

  expect_true(is.list(ex))
  expect_s3_class(ex$pilot, "slurmpilot_pilot")
  expect_s3_class(ex$resources, "slurmpilot_resources")
  expect_s3_class(ex$sacct_telemetry, "tbl_df")
  expect_equal(nrow(ex$pilot$trials), 8L)
  expect_equal(nrow(ex$sacct_telemetry), 20L)

  eff <- slurm_efficiency_report(ex$sacct_telemetry, resources = ex$resources)
  expect_s3_class(eff, "slurmpilot_efficiency")
  expect_equal(eff$classification, "imbalanced")
  expect_lt(eff$recommended_resources$mem_mb, ex$resources$mem_mb)

  # Verify 4th Shiny tab presence & 3-stage demo DAG blueprint executes on MockSlurmBackend
  app_path <- system.file("shiny", "demo", "app.R", package = "slurmpilot")
  app_src <- paste(readLines(app_path, warn = FALSE), collapse = "\n")
  expect_match(app_src, "DAG Pipeline & Efficiency", fixed = TRUE)
  expect_match(app_src, "Run 3-Stage Demo DAG", fixed = TRUE)
  expect_match(app_src, "emit_pipeline_submit_script", fixed = TRUE)
  expect_match(app_src, "as_targets_resources", fixed = TRUE)

  # Execute the 3-stage DAG blueprint end-to-end on MockSlurmBackend
  sim_args <- lapply(seq_len(4L), function(i) list(shard = i, effect_size = 0.4, n_per_group = 25L, inner_reps = 15L))
  s1 <- slurm_stage(
    "Simulate",
    fun = function(cfg) {
      p <- replicate(cfg$inner_reps, stats::t.test(stats::rnorm(cfg$n_per_group, cfg$effect_size), stats::rnorm(cfg$n_per_group))$p.value)
      data.frame(shard = cfg$shard, power = mean(p < 0.05), n_reps = cfg$inner_reps)
    },
    args_list = sim_args,
    resources = resource_spec(4L, chunk_size = 2L)
  )
  s2 <- slurm_stage(
    "Summarize",
    fun = function(df) data.frame(power = mean(df$power), total_reps = sum(df$n_reps)),
    args_from_upstream = function(up) {
      d <- up$Simulate
      split(d, ifelse(d$shard <= 2L, "A", "B"))
    },
    depends_on = "Simulate"
  )
  s3 <- slurm_stage(
    "Meta-Aggregate",
    fun = function(up) {
      d <- if (is.data.frame(up$Summarize)) up$Summarize else do.call(rbind, up$Summarize)
      data.frame(overall_power = mean(d$power), total_reps = sum(d$total_reps))
    },
    depends_on = "Summarize"
  )
  pipe <- slurm_pipeline(s1, s2, s3, name = "shiny_demo_dag_test")
  be <- mock_slurm_backend(max_workers = 2L)
  withr::defer({
    be$shutdown()
    unlink(be$root_dir, recursive = TRUE, force = TRUE)
  })
  run <- slurm_pipeline_run(pipe, be, wait = TRUE, poll_interval = 0.05)
  expect_equal(unname(run$stage_states), c("COMPLETED", "COMPLETED", "COMPLETED"))
  final_df <- slurm_pipeline_collect(run, simplify = TRUE)
  expect_equal(final_df$total_reps, 60L)
})
