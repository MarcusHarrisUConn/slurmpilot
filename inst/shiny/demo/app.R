library(shiny)
library(bslib)
library(slurmpilot)

# Monte Carlo two-sample Welch power & CI coverage worker
# Uses slurmpilot's built-in independent L'Ecuyer-CMRG parallel RNG streams.
mc_power_worker <- function(cfg) {
  n <- cfg$n_per_group
  delta <- cfg$effect_size
  reps <- cfg$inner_reps
  rejects <- logical(reps)
  ests <- numeric(reps)
  covers <- logical(reps)

  for (r in seq_len(reps)) {
    x <- rnorm(n, mean = 0, sd = 1)
    y <- rnorm(n, mean = delta, sd = 1)
    tt <- t.test(y, x)
    ests[[r]] <- as.numeric(diff(rev(tt$estimate)))
    rejects[[r]] <- tt$p.value < 0.05
    covers[[r]] <- (tt$conf.int[[1L]] <= delta) && (delta <= tt$conf.int[[2L]])
  }

  data.frame(
    task_id = cfg$task_id,
    true_effect = delta,
    mean_est = mean(ests),
    power = mean(rejects),
    coverage = mean(covers),
    inner_reps = reps
  )
}

# Three-stage demo DAG blueprint: Simulate -> Summarize -> Meta-Aggregate
dag_simulate_worker <- function(cfg) {
  n <- cfg$n_per_group
  delta <- cfg$effect_size
  reps <- cfg$inner_reps
  p_vals <- numeric(reps)
  ests <- numeric(reps)
  for (r in seq_len(reps)) {
    x <- rnorm(n)
    y <- rnorm(n, mean = delta)
    tt <- t.test(y, x)
    p_vals[[r]] <- tt$p.value
    ests[[r]] <- as.numeric(diff(rev(tt$estimate)))
  }
  data.frame(
    shard = cfg$shard,
    true_effect = delta,
    mean_est = mean(ests),
    power = mean(p_vals < 0.05),
    n_reps = reps
  )
}

dag_summarize_worker <- function(shard_df) {
  data.frame(
    group = shard_df$group[[1L]],
    mean_est = mean(shard_df$mean_est),
    power = mean(shard_df$power),
    total_reps = sum(shard_df$n_reps)
  )
}

dag_meta_worker <- function(up) {
  df <- if (is.data.frame(up$Summarize)) up$Summarize else do.call(rbind, up$Summarize)
  data.frame(
    overall_power = mean(df$power),
    overall_mean_est = mean(df$mean_est),
    total_reps = sum(df$total_reps),
    n_groups = nrow(df)
  )
}

build_demo_dag_pipeline <- function(effect_size = 0.35, n_per_group = 60L, inner_reps = 40L) {
  sim_args <- lapply(seq_len(6L), function(i) {
    list(shard = i, effect_size = effect_size, n_per_group = n_per_group, inner_reps = inner_reps)
  })
  s1 <- slurm_stage(
    name = "Simulate",
    fun = dag_simulate_worker,
    args_list = sim_args,
    resources = resource_spec(n_tasks = 6L, chunk_size = 2L, mem_mb = 1024, time_minutes = 15)
  )
  s2 <- slurm_stage(
    name = "Summarize",
    fun = dag_summarize_worker,
    args_from_upstream = function(up) {
      df <- up$Simulate
      df$group <- ifelse(df$shard <= 3L, "Batch_A", "Batch_B")
      split(df, df$group)
    },
    depends_on = "Simulate",
    resources = resource_spec(n_tasks = 2L, chunk_size = 1L, mem_mb = 512, time_minutes = 10)
  )
  s3 <- slurm_stage(
    name = "Meta-Aggregate",
    fun = dag_meta_worker,
    depends_on = "Summarize",
    resources = resource_spec(n_tasks = 1L, chunk_size = 1L, mem_mb = 512, time_minutes = 5)
  )
  slurm_pipeline(s1, s2, s3, name = "demo_study_dag")
}

# Precompute static Apptainer recipe and example bundle once at app startup
static_apptainer_preview <- local({
  env <- scan_project_env(extra_packages = c("lme4", "Rcpp", "tibble"))
  build_apptainer_def(env)$text
})

example_bundle <- local({
  e <- new.env(parent = emptyenv())
  utils::data("hpc_pilot_example", package = "slurmpilot", envir = e)
  e$hpc_pilot_example
})

app_theme <- bs_theme(
  version = 5,
  preset = "zephyr",
  primary = "#0d9488",
  secondary = "#6366f1",
  success = "#10b981",
  info = "#0ea5e9",
  warning = "#f59e0b",
  danger = "#f43f5e",
  "card-border-radius" = "0.75rem"
) |>
  bs_add_rules(paste(
    ":root, [data-bs-theme='light'] {",
    "  --sp-card-border: rgba(13, 148, 136, 0.18);",
    "  --sp-card-header-bg: linear-gradient(90deg, rgba(13, 148, 136, 0.11), rgba(245, 158, 11, 0.09));",
    "  --sp-sidebar-bg: rgba(255, 255, 255, 0.88);",
    "}",
    "[data-bs-theme='dark'] {",
    "  --sp-card-border: rgba(20, 184, 166, 0.26);",
    "  --sp-card-header-bg: linear-gradient(90deg, rgba(20, 184, 166, 0.18), rgba(245, 158, 11, 0.15));",
    "  --sp-sidebar-bg: rgba(16, 25, 42, 0.92);",
    "}",
    ".navbar { background: linear-gradient(120deg, #164e63 0%, #0d9488 55%, #f59e0b 100%) !important; box-shadow: 0 4px 18px rgba(13, 148, 136, 0.24); border-bottom: none !important; max-width: 100%; overflow-x: hidden; }",
    ".navbar .navbar-brand { flex-shrink: 1; white-space: nowrap; font-size: 1.0rem; }",
    ".navbar .navbar-nav { flex-wrap: nowrap; align-items: center; }",
    ".navbar .nav-link { padding-left: 0.55rem; padding-right: 0.55rem; font-size: 0.88rem; white-space: nowrap; }",
    ".navbar .navbar-brand, .navbar .nav-link { color: rgba(255, 255, 255, 0.92) !important; font-weight: 600; }",
    ".navbar .nav-link.active { color: #ffffff !important; border-bottom: 3px solid #fef08a !important; }",
    ".bslib-sidebar-layout > .sidebar { background: var(--sp-sidebar-bg); border-right: 1px solid var(--sp-card-border); }",
    ".card { border: 1px solid var(--sp-card-border); box-shadow: 0 4px 16px rgba(15, 23, 42, 0.06); }",
    ".card > .card-header { background: var(--sp-card-header-bg); border-bottom: 1px solid var(--sp-card-border); font-weight: 600; }",
    ".bslib-value-box { border-radius: 11px; box-shadow: 0 3px 10px rgba(15, 23, 42, 0.06); }",
    ".sp-kpi-state { border-left: 4px solid #10b981 !important; }",
    ".sp-kpi-chunks { border-left: 4px solid #6366f1 !important; }",
    ".sp-kpi-rss { border-left: 4px solid #f59e0b !important; }",
    ".sp-kpi-wall { border-left: 4px solid #f43f5e !important; }",
    "pre.shiny-text-output { background-color: var(--bs-tertiary-bg); color: var(--bs-body-color); border: 1px solid var(--bs-border-color); border-radius: 0.5rem; padding: 0.85rem; white-space: pre-wrap; word-break: break-word; overflow-x: auto; font-size: 0.82rem; }",
    sep = "\n"
  ))

dark_toggle <- if (exists("input_dark_mode", envir = asNamespace("bslib"), inherits = FALSE)) {
  nav_item(
    div(
      class = "d-inline-flex align-items-center gap-2 px-3 py-1 rounded-pill text-white",
      style = "font-size: 0.84rem; font-weight: 600; line-height: 1; background: rgba(255,255,255,0.16); border: 1px solid rgba(255,255,255,0.35); white-space: nowrap;",
      span("Light / Dark"),
      bslib::input_dark_mode(id = "color_mode", mode = "light")
    )
  )
} else {
  NULL
}

ui <- page_navbar(
  title = span(
    class = "fw-bold d-inline-flex align-items-center gap-2",
    span(
      class = "badge rounded-pill",
      style = "background: rgba(255,255,255,0.22); color: #ffffff; font-size: 0.72rem; letter-spacing: 0.04em;",
      "HPC"
    ),
    "slurmpilot Studio"
  ),
  window_title = "slurmpilot | Async Cluster Offload Demo",
  theme = app_theme,
  fillable = FALSE,
  sidebar = sidebar(
    title = "Simulation Design",
    sliderInput("effect_size", "True Effect Size (Cohen's d)", min = 0.0, max = 1.0, value = 0.35, step = 0.05),
    numericInput("n_per_group", "Sample Size / Group (n)", value = 60L, min = 10L, max = 500L, step = 10L),
    numericInput("inner_reps", "Replications / Task", value = 80L, min = 10L, max = 500L, step = 10L),
    tags$hr(),
    h6("UI Responsiveness Check"),
    p(class = "small text-muted", "Move this slider or click while a cluster job runs to verify zero UI blocking:"),
    sliderInput("ui_probe", "Instant Slider", min = 1L, max = 100L, value = 42L),
    actionButton("ping_btn", "Ping Main Thread", class = "btn-outline-secondary btn-sm w-100"),
    div(class = "small mt-2 text-primary fw-semibold", textOutput("ping_status"))
  ),
  nav_panel(
    title = "Cluster Offload",
    class = "bslib-page-dashboard",
    mod_hpc_submit_ui(
      id = "submit",
      title = "1. Micro-Pilot & Array Submission (Mock SLURM)",
      default_n_tasks = 16L,
      default_n_pilot = 3L,
      default_chunk_size = 4L,
      default_job_name = "mc_power_study",
      show_fault_toggle = TRUE
    ),
    mod_hpc_monitor_ui(
      id = "monitor",
      title = "2. Live Cluster Telemetry & Surgical Recovery"
    )
  ),
  nav_panel(
    title = "Collected Results",
    class = "bslib-page-dashboard",
    card(
      fill = FALSE,
      full_screen = TRUE,
      card_header("Aggregated Monte Carlo Power & Coverage"),
      card_body(
        fillable = FALSE,
        uiOutput("results_summary"),
        plotOutput("results_plot", height = "360px")
      )
    )
  ),
  nav_panel(
    title = "HPC Export",
    class = "bslib-page-dashboard",
    layout_column_wrap(
      width = 1 / 2,
      fill = FALSE,
      card(
        fill = FALSE,
        full_screen = TRUE,
        card_header("Generated SLURM sbatch Array Script"),
        card_body(fillable = FALSE, verbatimTextOutput("sbatch_preview"))
      ),
      card(
        fill = FALSE,
        full_screen = TRUE,
        card_header("Generated Apptainer .def Recipe"),
        card_body(fillable = FALSE, verbatimTextOutput("apptainer_preview"))
      )
    )
  ),
  nav_panel(
    title = "DAG Pipeline & Efficiency",
    class = "bslib-page-dashboard",
    card(
      fill = FALSE,
      card_header(
        div(
          class = "d-flex flex-wrap justify-content-between align-items-center gap-2",
          span("3-Stage Dependent Cluster DAG (Simulate -> Summarize -> Meta-Aggregate)"),
          uiOutput("dag_stage_badges", inline = TRUE)
        )
      ),
      card_body(
        fillable = FALSE,
        div(
          class = "d-flex flex-wrap align-items-end gap-3 mb-3",
          actionButton(
            "run_demo_dag",
            "Run 3-Stage Demo DAG",
            class = "btn-primary fw-semibold"
          ),
          div(
            style = "min-width: 240px;",
            selectInput(
              "dag_profile",
              "Cluster Profile (Cost & Carbon)",
              choices = c(
                "Generic CPU (general)" = "generic_cpu",
                "NVIDIA A100 GPU (gpu)" = "gpu_a100",
                "NVIDIA H100 GPU (gpu-h100)" = "gpu_h100",
                "High-Memory Node (highmem)" = "high_mem",
                "Short Dev Partition (dev)" = "short_dev"
              ),
              selected = "generic_cpu"
            )
          ),
          uiOutput("dag_status_note")
        ),
        layout_column_wrap(
          width = 1 / 2,
          fill = FALSE,
          card(
            fill = FALSE,
            full_screen = TRUE,
            card_header("Topological DAG Execution Graph"),
            card_body(
              fillable = FALSE,
              plotOutput("dag_plot", height = "310px")
            )
          ),
          card(
            fill = FALSE,
            full_screen = TRUE,
            card_header("Efficiency Audit & Cost / Carbon Estimate"),
            card_body(
              fillable = FALSE,
              uiOutput("efficiency_cost_panel")
            )
          )
        )
      )
    ),
    layout_column_wrap(
      width = 1 / 2,
      fill = FALSE,
      card(
        fill = FALSE,
        full_screen = TRUE,
        card_header("Cluster Shell Orchestrator (submit_pipeline.sh)"),
        card_body(fillable = FALSE, verbatimTextOutput("dag_script_preview"))
      ),
      card(
        fill = FALSE,
        full_screen = TRUE,
        card_header("targets / crew.cluster SLURM Handoff"),
        card_body(fillable = FALSE, verbatimTextOutput("targets_handoff_preview"))
      )
    )
  ),
  nav_spacer(),
  dark_toggle
)

server <- function(input, output, session) {
  backend <- mock_slurm_backend(max_workers = 2L, queue_delay = 0.2)
  dag_backend <- mock_slurm_backend(max_workers = 2L, queue_delay = 0.15)
  session$onSessionEnded(function() {
    backend$shutdown()
    unlink(backend$root_dir, recursive = TRUE, force = TRUE)
    dag_backend$shutdown()
    unlink(dag_backend$root_dir, recursive = TRUE, force = TRUE)
  })

  pings <- reactiveVal(0L)
  observeEvent(input$ping_btn, {
    pings(pings() + 1L)
  })
  output$ping_status <- renderText({
    sprintf("Slider = %d | Main-thread pings = %d (%s)", input$ui_probe, pings(), format(Sys.time(), "%H:%M:%S"))
  })

  args_builder <- reactive({
    d <- input$effect_size
    n <- input$n_per_group
    reps <- input$inner_reps
    function(n_tasks) {
      lapply(seq_len(n_tasks), function(i) {
        list(task_id = i, effect_size = d, n_per_group = n, inner_reps = reps)
      })
    }
  })

  submit_mod <- mod_hpc_submit_server(
    id = "submit",
    backend = backend,
    fun = mc_power_worker,
    args_builder = args_builder,
    poll_ms = 150L
  )

  monitor_mod <- mod_hpc_monitor_server(
    id = "monitor",
    job = submit_mod$job,
    poll_ms = 300L,
    auto_collect = TRUE,
    simplify = TRUE
  )

  output$results_summary <- renderUI({
    df <- monitor_mod$results()
    if (is.null(df) || !is.data.frame(df) || nrow(df) == 0L) {
      return(p(class = "text-muted", "Complete a cluster job on the first tab to view aggregated Monte Carlo estimates."))
    }
    total_reps <- sum(df$inner_reps)
    layout_column_wrap(
      width = 1 / 4,
      fill = FALSE,
      value_box("Total Replications", format(total_reps, big.mark = ","), theme = "secondary", fill = FALSE),
      value_box("Empirical Power", sprintf("%.1f%%", 100 * mean(df$power)), theme = "primary", fill = FALSE),
      value_box("Mean Effect Est.", sprintf("%.3f", mean(df$mean_est)), theme = "warning", fill = FALSE),
      value_box("95% CI Coverage", sprintf("%.1f%%", 100 * mean(df$coverage)), theme = "success", fill = FALSE)
    )
  })

  output$results_plot <- renderPlot({
    df <- monitor_mod$results()
    validate(need(!is.null(df) && is.data.frame(df) && nrow(df) > 0L, "Waiting for completed cluster results..."))
    true_d <- if ("true_effect" %in% names(df)) df$true_effect[[1L]] else isolate(input$effect_size)
    is_dark <- identical(input$color_mode, "dark")
    bg_col <- if (is_dark) "#141e33" else "#ffffff"
    fg_col <- if (is_dark) "#e2e8f0" else "#1e293b"
    grid_col <- if (is_dark) "#27354f" else "#e2e8f0"
    bar_col <- if (is_dark) "#2dd4bf" else "#0ea5e9"
    bar_border <- if (is_dark) "#141e33" else "#ffffff"
    line_col <- if (is_dark) "#fbbf24" else "#f43f5e"
    op <- graphics::par(bg = bg_col, fg = fg_col, col.axis = fg_col, col.lab = fg_col, col.main = fg_col)
    on.exit(graphics::par(op), add = TRUE)
    h <- hist(df$mean_est, plot = FALSE)
    hist(
      df$mean_est,
      col = bar_col,
      border = bar_border,
      ylim = c(0, max(1, max(h$counts)) * 1.28),
      main = "Distribution of Task-Level Effect Estimates Across Cluster Chunks",
      xlab = "Estimated Mean Difference (d)",
      ylab = "Tasks"
    )
    graphics::grid(nx = NA, ny = NULL, col = grid_col, lty = "dotted")
    hist(df$mean_est, col = bar_col, border = bar_border, add = TRUE)
    abline(v = true_d, col = line_col, lwd = 2.8, lty = 2)
    legend("topright", legend = sprintf("True d = %.2f", true_d), col = line_col, text.col = fg_col, lty = 2, lwd = 2.8, bty = "n")
  })

  output$sbatch_preview <- renderText({
    res <- submit_mod$resources()
    if (is.null(res)) {
      res <- resource_spec(n_tasks = 16L, chunk_size = 4L, mem_mb = 1024L, time_minutes = 15)
    }
    sb <- render_sbatch_script(
      job_name = "mc_power_study",
      resources = res,
      work_dir = "/scratch/researcher/mc_power_study",
      container_sif = "/scratch/containers/slurmpilot_env.sif"
    )
    sb$text
  }) |>
    bindCache(submit_mod$resources())

  output$apptainer_preview <- renderText({
    static_apptainer_preview
  })

  # ---- Tab 4: Non-Blocking 3-Stage DAG Pipeline, Efficiency & Cost/Carbon ----
  dag_pipeline_rv <- reactiveVal(build_demo_dag_pipeline())
  dag_states_rv <- reactiveVal(c(Simulate = "PLANNED", Summarize = "PLANNED", `Meta-Aggregate` = "PLANNED"))
  dag_meta_result_rv <- reactiveVal(NULL)
  dag_live_eff_rv <- reactiveVal(NULL)
  dag_note_rv <- reactiveVal("Showing built-in hpc_pilot_example telemetry. Click Run 3-Stage Demo DAG for live async execution.")

  dag_machine <- new.env(parent = emptyenv())
  dag_machine$active <- FALSE
  dag_machine$stage_idx <- 0L
  dag_machine$current_job <- NULL
  dag_machine$jobs <- list()
  dag_machine$results <- list()
  dag_machine$pipeline <- NULL

  submit_dag_stage <- function(idx) {
    pipe <- dag_machine$pipeline
    st_name <- pipe$order[[idx]]
    st <- pipe$stages[[st_name]]
    states <- dag_states_rv()

    if (idx == 1L) {
      stage_args <- st$args_list
    } else if (idx == 2L) {
      stage_args <- st$args_from_upstream(list(Simulate = dag_machine$results[["Simulate"]]))
    } else {
      stage_args <- list(list(Summarize = dag_machine$results[["Summarize"]]))
    }

    spec <- slurm_job_spec(
      fun = st$fun,
      args_list = stage_args,
      resources = st$resources,
      name = paste0("dag_", tolower(gsub("[^A-Za-z0-9]", "_", st_name))),
      seed = 2026L + idx
    )
    job <- slurm_submit(dag_backend, spec)
    dag_machine$stage_idx <- idx
    dag_machine$current_job <- job
    dag_machine$jobs[[st_name]] <- job
    states[[st_name]] <- "RUNNING"
    dag_states_rv(states)
    dag_note_rv(sprintf("Running stage %d/3 (%s) asynchronously on MockSlurmBackend...", idx, st_name))
  }

  observeEvent(input$run_demo_dag, {
    if (isTRUE(dag_machine$active)) return()
    pipe <- build_demo_dag_pipeline(
      effect_size = input$effect_size,
      n_per_group = input$n_per_group,
      inner_reps = max(20L, min(80L, as.integer(input$inner_reps)))
    )
    dag_pipeline_rv(pipe)
    dag_meta_result_rv(NULL)
    dag_machine$pipeline <- pipe
    dag_machine$jobs <- list()
    dag_machine$results <- list()
    dag_machine$active <- TRUE
    dag_states_rv(c(Simulate = "PENDING", Summarize = "PENDING", `Meta-Aggregate` = "PENDING"))
    submit_dag_stage(1L)
  })

  dag_timer <- reactiveTimer(200L, session)
  observe({
    dag_timer()
    if (!isTRUE(dag_machine$active) || is.null(dag_machine$current_job)) return()
    st_now <- slurm_status(dag_machine$current_job)
    if (!isTRUE(st_now$is_terminal)) return()

    pipe <- dag_machine$pipeline
    idx <- dag_machine$stage_idx
    st_name <- pipe$order[[idx]]
    states <- dag_states_rv()
    states[[st_name]] <- st_now$state
    dag_states_rv(states)

    if (!identical(st_now$state, "COMPLETED")) {
      dag_machine$active <- FALSE
      dag_machine$current_job <- NULL
      dag_note_rv(sprintf("Stage %s ended with state %s.", st_name, st_now$state))
      return()
    }

    dag_machine$results[[st_name]] <- slurm_collect(
      dag_machine$current_job,
      simplify = (idx < 2L)
    )

    if (idx < length(pipe$order)) {
      submit_dag_stage(idx + 1L)
    } else {
      dag_machine$active <- FALSE
      dag_machine$current_job <- NULL
      meta_df <- dag_machine$results[["Meta-Aggregate"]][[1L]]
      dag_meta_result_rv(meta_df)
      sim_status <- slurm_status(dag_machine$jobs[["Simulate"]])
      live_eff <- slurm_efficiency_report(
        sim_status,
        resources = dag_machine$jobs[["Simulate"]]$resources
      )
      dag_live_eff_rv(live_eff)
      dag_note_rv(sprintf(
        "Live 3-stage DAG completed: overall power = %.1f%%, mean est = %.3f (%d total reps).",
        100 * meta_df$overall_power, meta_df$overall_mean_est, meta_df$total_reps
      ))
    }
  })

  output$dag_stage_badges <- renderUI({
    states <- dag_states_rv()
    badge_cls <- function(s) {
      switch(
        s,
        COMPLETED = "text-bg-success",
        RUNNING = "text-bg-info",
        PENDING = "text-bg-secondary",
        FAILED = "text-bg-danger",
        "text-bg-primary"
      )
    }
    tags$div(
      class = "d-inline-flex flex-wrap gap-2",
      lapply(names(states), function(nm) {
        tags$span(
          class = paste("badge rounded-pill", badge_cls(states[[nm]])),
          sprintf("%s: %s", nm, states[[nm]])
        )
      })
    )
  })

  output$dag_status_note <- renderUI({
    tags$div(class = "small text-muted pb-2", dag_note_rv())
  })

  output$dag_plot <- renderPlot({
    pipe <- dag_pipeline_rv()
    states <- dag_states_rv()
    is_dark <- identical(input$color_mode, "dark")
    plot(pipe, engine = "base", dark = is_dark, stage_states = states)
  })

  active_efficiency_and_cost <- reactive({
    prof_name <- if (is.null(input$dag_profile)) "generic_cpu" else input$dag_profile
    prof <- cluster_profile(prof_name)
    live_eff <- dag_live_eff_rv()
    if (!is.null(live_eff)) {
      eff <- live_eff
      src_label <- "Live Simulate Stage Telemetry"
      res_for_cost <- eff$requested_resources
    } else {
      eff <- slurm_efficiency_report(
        example_bundle$sacct_telemetry,
        resources = example_bundle$resources
      )
      src_label <- "Built-in hpc_pilot_example Telemetry (400 tasks)"
      res_for_cost <- eff$requested_resources
    }
    cost_plan <- resource_spec(
      n_tasks = res_for_cost$n_tasks,
      chunk_size = res_for_cost$chunk_size,
      mem_mb = min(res_for_cost$mem_mb, prof$max_mem_mb),
      time_minutes = min(res_for_cost$time_sec / 60, prof$max_time_minutes),
      cpus_per_task = min(res_for_cost$cpus_per_task, prof$max_cpus),
      profile = prof
    )
    cost <- slurm_cost_estimate(cost_plan, profile = prof)
    list(eff = eff, cost = cost, profile = prof, source = src_label, cost_plan = cost_plan)
  })

  output$efficiency_cost_panel <- renderUI({
    info <- active_efficiency_and_cost()
    eff <- info$eff
    cost <- info$cost
    m <- eff$metrics
    mem_util_str <- if (is.na(m$mem_utilization_pct)) "n/a" else sprintf("%.1f%%", m$mem_utilization_pct)
    slack_str <- if (is.na(m$time_slack_pct)) "n/a" else sprintf("%.1f%%", m$time_slack_pct)

    tagList(
      div(class = "small fw-semibold text-primary mb-2", info$source),
      layout_column_wrap(
        width = 1 / 2,
        fill = FALSE,
        value_box(
          title = span(style = "white-space: nowrap;", "Memory Util."),
          value = span(style = "font-size: 1.35rem; white-space: nowrap;", mem_util_str),
          theme = "primary",
          fill = FALSE
        ),
        value_box(
          title = span(style = "white-space: nowrap;", "Time Slack"),
          value = span(style = "font-size: 1.35rem; white-space: nowrap;", slack_str),
          theme = "warning",
          fill = FALSE
        ),
        value_box(
          title = span(style = "white-space: nowrap;", "Est. Cost"),
          value = span(style = "font-size: 1.35rem; white-space: nowrap;", sprintf("$%.2f", cost$estimated_usd)),
          theme = "secondary",
          fill = FALSE
        ),
        value_box(
          title = span(style = "white-space: nowrap;", "Est. Carbon"),
          value = span(style = "font-size: 1.35rem; white-space: nowrap;", sprintf("%.1f g CO2e", cost$co2e_grams)),
          theme = "success",
          fill = FALSE
        )
      ),
      div(
        class = "small mt-2",
        tags$strong("Audit Classification: "),
        tags$span(class = "badge text-bg-warning", eff$classification),
        tags$div(
          class = "mt-1",
          tags$strong("Tightened Next Flags: "),
          tags$code(paste(eff$recommended_resources$slurm_flags, collapse = " "))
        ),
        tags$ul(
          class = "mt-2 mb-0 ps-3",
          lapply(eff$recommendations, function(rec) tags$li(rec))
        )
      )
    )
  })

  output$dag_script_preview <- renderText({
    pipe <- dag_pipeline_rv()
    emit_pipeline_submit_script(pipe, work_dir = "/scratch/researcher/demo_study_dag")$text
  })

  output$targets_handoff_preview <- renderText({
    info <- active_efficiency_and_cost()
    as_targets_resources(info$cost_plan, profile = info$profile)$snippet
  })
}

shinyApp(ui = ui, server = server)
