library(shiny)
library(bslib)
library(slurmpilot)

# Monte Carlo two-sample Welch power & CI coverage worker
mc_power_worker <- function(cfg) {
  set.seed(cfg$seed)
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
    mean_est = mean(ests),
    power = mean(rejects),
    coverage = mean(covers),
    inner_reps = reps
  )
}

dark_toggle <- if (exists("input_dark_mode", envir = asNamespace("bslib"), inherits = FALSE)) {
  nav_item(
    div(
      class = "d-inline-flex align-items-center gap-2 px-3 py-1 rounded-pill text-white",
      style = "font-size: 0.84rem; font-weight: 600; line-height: 1; background: rgba(255,255,255,0.16); border: 1px solid rgba(255,255,255,0.35);",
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
    "slurmpilot | Async Cluster Studio"
  ),
  window_title = "slurmpilot | Async HPC Offload Demo",
  theme = bs_theme(
    version = 5,
    bootswatch = "zephyr",
    primary = "#0d9488",
    secondary = "#6366f1",
    success = "#10b981",
    info = "#0ea5e9",
    warning = "#f59e0b",
    danger = "#f43f5e"
  ),
  fillable = FALSE,
  header = tags$head(tags$style(HTML(paste(
    "body { background: radial-gradient(circle at 8% 0%, rgba(13, 148, 136, 0.10), transparent 36%), radial-gradient(circle at 92% 8%, rgba(245, 158, 11, 0.11), transparent 36%), #f6f9fb; }",
    "[data-bs-theme='dark'] body { background: radial-gradient(circle at 8% 0%, rgba(20, 184, 166, 0.16), transparent 38%), radial-gradient(circle at 92% 8%, rgba(245, 158, 11, 0.14), transparent 36%), #0c1322; }",
    ".navbar { background: linear-gradient(120deg, #164e63 0%, #0d9488 55%, #f59e0b 100%) !important; box-shadow: 0 4px 18px rgba(13, 148, 136, 0.24); border-bottom: none !important; }",
    ".navbar .navbar-brand, .navbar .nav-link { color: rgba(255, 255, 255, 0.92) !important; font-weight: 600; }",
    ".navbar .nav-link.active { color: #ffffff !important; border-bottom: 3px solid #fef08a !important; }",
    ".bslib-sidebar-layout > .sidebar { background: rgba(255, 255, 255, 0.88); border-right: 1px solid rgba(13, 148, 136, 0.18); }",
    "[data-bs-theme='dark'] .bslib-sidebar-layout > .sidebar { background: rgba(16, 25, 42, 0.92); border-right: 1px solid rgba(20, 184, 166, 0.26); }",
    ".card { border-radius: 12px !important; border: 1px solid rgba(13, 148, 136, 0.18) !important; box-shadow: 0 4px 16px rgba(15, 23, 42, 0.06); overflow: hidden; }",
    "[data-bs-theme='dark'] .card { background-color: #141e33 !important; border: 1px solid rgba(20, 184, 166, 0.26) !important; box-shadow: 0 6px 22px rgba(0, 0, 0, 0.35); }",
    ".card > .card-header { background: linear-gradient(90deg, rgba(13, 148, 136, 0.11), rgba(245, 158, 11, 0.09)); border-bottom: 1px solid rgba(13, 148, 136, 0.16); font-weight: 600; }",
    "[data-bs-theme='dark'] .card > .card-header { background: linear-gradient(90deg, rgba(20, 184, 166, 0.18), rgba(245, 158, 11, 0.15)); border-bottom: 1px solid rgba(20, 184, 166, 0.25); color: #f1f5f9; }",
    ".bslib-value-box { border-radius: 11px !important; box-shadow: 0 3px 10px rgba(15, 23, 42, 0.06); }",
    ".sp-kpi-state { border-left: 4px solid #10b981 !important; }",
    ".sp-kpi-chunks { border-left: 4px solid #6366f1 !important; }",
    ".sp-kpi-rss { border-left: 4px solid #f59e0b !important; }",
    ".sp-kpi-wall { border-left: 4px solid #f43f5e !important; }",
    ".btn-primary { background: linear-gradient(135deg, #0d9488 0%, #0ea5e9 100%) !important; border: none !important; color: #ffffff !important; font-weight: 600; box-shadow: 0 3px 10px rgba(13, 148, 136, 0.28); }",
    ".btn-primary:hover { filter: brightness(1.06); transform: translateY(-1px); }",
    ".btn-warning { background: linear-gradient(135deg, #f59e0b 0%, #f97316 100%) !important; border: none !important; color: #ffffff !important; font-weight: 600; }",
    ".btn-success { background: linear-gradient(135deg, #10b981 0%, #14b8a6 100%) !important; border: none !important; color: #ffffff !important; font-weight: 600; }",
    ".irs--shiny .irs-bar { background: linear-gradient(90deg, #0d9488, #f59e0b) !important; border-color: #0d9488 !important; }",
    ".irs--shiny .irs-single, .irs--shiny .irs-from, .irs--shiny .irs-to { background: #0d9488 !important; color: #ffffff !important; font-weight: 600; }",
    "pre.shiny-text-output { background-color: var(--bs-tertiary-bg); color: var(--bs-body-color); border: 1px solid var(--bs-border-color); border-radius: 0.5rem; padding: 0.85rem; white-space: pre-wrap; word-break: break-word; overflow-x: auto; font-size: 0.82rem; }",
    "[data-bs-theme='dark'] pre.shiny-text-output { background-color: #0b1120 !important; color: #e2e8f0 !important; border-color: #27354f !important; }",
    "[data-bs-theme='dark'] .btn-outline-secondary { color: #e2e8f0; border-color: #64748b; }",
    "[data-bs-theme='dark'] .btn-outline-primary { color: #2dd4bf; border-color: #2dd4bf; }",
    "[data-bs-theme='dark'] .btn-outline-primary:hover { background-color: #0d9488; color: #ffffff; }",
    "[data-bs-theme='dark'] .text-primary { color: #2dd4bf !important; }",
    sep = "\n"
  )))),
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
    card(
      fill = FALSE,
      card_header("Aggregated Monte Carlo Power & Coverage"),
      card_body(
        fillable = FALSE,
        uiOutput("results_summary"),
        plotOutput("results_plot", height = "360px")
      )
    )
  ),
  nav_panel(
    title = "HPC Export (Apptainer & SLURM)",
    layout_column_wrap(
      width = 1 / 2,
      fill = FALSE,
      card(
        fill = FALSE,
        card_header("Generated SLURM sbatch Array Script"),
        card_body(fillable = FALSE, verbatimTextOutput("sbatch_preview"))
      ),
      card(
        fill = FALSE,
        card_header("Generated Apptainer .def Recipe"),
        card_body(fillable = FALSE, verbatimTextOutput("apptainer_preview"))
      )
    )
  ),
  nav_spacer(),
  dark_toggle
)

server <- function(input, output, session) {
  backend <- mock_slurm_backend(max_workers = 2L, queue_delay = 0.2)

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
        list(task_id = i, effect_size = d, n_per_group = n, inner_reps = reps, seed = 1000L + i)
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
    abline(v = input$effect_size, col = line_col, lwd = 2.8, lty = 2)
    legend("topright", legend = sprintf("True d = %.2f", input$effect_size), col = line_col, text.col = fg_col, lty = 2, lwd = 2.8, bty = "n")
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
  })

  output$apptainer_preview <- renderText({
    env <- scan_project_env(extra_packages = c("lme4", "Rcpp", "tibble"))
    def <- build_apptainer_def(env)
    def$text
  })
}

shinyApp(ui = ui, server = server)
