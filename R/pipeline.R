# Multi-stage dependent HPC Job DAGs (fan-in, diamond DAGs, SLURM --dependency)

#' Define a Stage in a Multi-Stage SLURM Pipeline DAG
#'
#' Declares one executable node of a dependent HPC workflow assembled with
#' [slurm_pipeline()] and executed with [slurm_pipeline_run()]. Upstream stage
#' outputs are passed into downstream stages either via `args_from_upstream`
#' (a function mapping the named list of upstream results to a new `args_list`)
#' or automatically as a single fan-in task `fun(upstream_results)` when both
#' `args_list` and `args_from_upstream` are `NULL`.
#'
#' @param name Unique stage identifier (letters, digits, `_`, `-`).
#' @param fun Worker function `fun(arg)` executed for each task in this stage.
#' @param args_list Optional list (or vector coercible to list) of task inputs
#'   for this stage. Required for root stages (stages with empty `depends_on`).
#' @param args_from_upstream Optional function `function(upstream_results)`
#'   returning an `args_list` built dynamically from collected upstream stage
#'   outputs (named by upstream stage name).
#' @param depends_on Character vector of upstream stage names that must finish
#'   before this stage runs. Default `character()`.
#' @param resources Optional `slurmpilot_resources` object (from
#'   [resource_spec()] or [estimate_resources()]). If `NULL`, a sensible default
#'   spec is constructed automatically at runtime from `length(stage_args)`.
#' @param packages Character vector of worker packages to attach.
#' @param globals Named list of helper objects/functions bound to `fun`.
#' @param seed Optional integer base seed for independent `L'Ecuyer-CMRG`
#'   parallel RNG streams.
#' @param container_sif Optional path to Apptainer `.sif` image.
#' @param container_binds Optional character vector of Apptainer `--bind` mounts.
#' @param modules Optional character vector of HPC modules to load.
#' @param env_vars Optional named list/vector of extra environment variables.
#' @param dependency_type SLURM dependency condition: `"afterok"` (default),
#'   `"afterany"`, or `"afternotok"`.
#' @param simplify_upstream Logical; passed to [slurm_collect()] when collecting
#'   upstream stage results for this stage. Default `TRUE`.
#'
#' @return An S3 object of class `"slurmpilot_stage"`.
#' @seealso [slurm_pipeline()], [slurm_pipeline_run()], [slurm_pipeline_status()],
#'   [slurm_pipeline_collect()]
#' @export
#' @examples
#' s1 <- slurm_stage("simulate", fun = function(x) x^2, args_list = as.list(1:4))
#' s2 <- slurm_stage("summarize", fun = function(up) sum(up$simulate), depends_on = "simulate")
#' print(s1)
slurm_stage <- function(
  name,
  fun,
  args_list = NULL,
  args_from_upstream = NULL,
  depends_on = character(),
  resources = NULL,
  packages = character(),
  globals = list(),
  seed = NULL,
  container_sif = NULL,
  container_binds = character(),
  modules = character(),
  env_vars = list(),
  dependency_type = c("afterok", "afterany", "afternotok"),
  simplify_upstream = TRUE
) {
  sp_assert_safe_id(name, arg = "name")
  checkmate::assert_function(fun)
  if (!is.null(args_list) && !is.list(args_list)) {
    args_list <- as.list(args_list)
  }
  if (!is.null(args_list)) {
    checkmate::assert_list(args_list, min.len = 1L)
  }
  if (!is.null(args_from_upstream)) {
    checkmate::assert_function(args_from_upstream)
  }
  checkmate::assert_character(depends_on, any.missing = FALSE)
  depends_on <- unique(depends_on)
  for (dep in depends_on) {
    sp_assert_safe_id(dep, arg = "depends_on")
  }
  if (length(depends_on) == 0L && is.null(args_list)) {
    cli::cli_abort("Root stage {.val {name}} (no {.arg depends_on}) must supply {.arg args_list}.")
  }
  if (!is.null(resources)) {
    checkmate::assert_class(resources, "slurmpilot_resources")
  }
  checkmate::assert_character(packages, any.missing = FALSE)
  if (length(packages) > 0L) sp_assert_safe_r_package(packages, arg = "packages")
  checkmate::assert_list(globals)
  if (length(globals) > 0L) checkmate::assert_named(globals, type = "unique")
  if (!is.null(seed)) checkmate::assert_int(seed)
  if (!is.null(container_sif)) {
    sp_assert_safe_path(container_sif, arg = "container_sif", allow_tilde = FALSE, allow_relative = FALSE)
  }
  sp_assert_safe_apptainer_bind(container_binds, arg = "container_binds")
  sp_assert_safe_module_name(modules, arg = "modules")
  dependency_type <- match.arg(dependency_type)
  checkmate::assert_flag(simplify_upstream)

  structure(
    list(
      name = name,
      fun = fun,
      args_list = args_list,
      args_from_upstream = args_from_upstream,
      depends_on = depends_on,
      resources = resources,
      packages = packages,
      globals = globals,
      seed = seed,
      container_sif = container_sif,
      container_binds = container_binds,
      modules = modules,
      env_vars = env_vars,
      dependency_type = dependency_type,
      simplify_upstream = simplify_upstream
    ),
    class = "slurmpilot_stage"
  )
}

#' @export
print.slurmpilot_stage <- function(x, ...) {
  deps <- if (length(x$depends_on) > 0L) {
    paste0(x$dependency_type, ":", paste(x$depends_on, collapse = ","))
  } else {
    "none (root)"
  }
  tasks_str <- if (!is.null(x$args_list)) {
    as.character(length(x$args_list))
  } else if (!is.null(x$args_from_upstream)) {
    "dynamic (from upstream)"
  } else {
    "1 (fan-in aggregation)"
  }
  cli::cli_inform(
    "<{.cls slurmpilot_stage}> {.val {x$name}} | tasks={tasks_str} | deps={deps}"
  )
  invisible(x)
}

sp_topo_sort_stages <- function(stage_list) {
  stage_names <- names(stage_list)
  n <- length(stage_names)

  # Build in-degree and outgoing adjacency list
  in_deg <- stats::setNames(integer(n), stage_names)
  outgoing <- stats::setNames(vector("list", n), stage_names)

  for (nm in stage_names) {
    deps <- stage_list[[nm]]$depends_on
    in_deg[[nm]] <- length(deps)
    for (d in deps) {
      outgoing[[d]] <- c(outgoing[[d]], nm)
    }
  }

  # Kahn's topological sort with deterministic level assignment
  ready <- stage_names[in_deg == 0L]
  order_vec <- character(0L)
  levels <- stats::setNames(rep(1L, n), stage_names)

  while (length(ready) > 0L) {
    cur <- ready[[1L]]
    ready <- ready[-1L]
    order_vec <- c(order_vec, cur)
    for (nxt in outgoing[[cur]]) {
      levels[[nxt]] <- max(levels[[nxt]], levels[[cur]] + 1L)
      in_deg[[nxt]] <- in_deg[[nxt]] - 1L
      if (in_deg[[nxt]] == 0L) {
        ready <- c(ready, nxt)
      }
    }
  }

  if (length(order_vec) != n) {
    cyc_nodes <- setdiff(stage_names, order_vec)
    cli::cli_abort(c(
      "Cycle detected in SLURM pipeline DAG.",
      "x" = "Cyclic or mutually dependent stages: {paste(cyc_nodes, collapse = ', ')}."
    ))
  }

  sinks <- stage_names[vapply(outgoing, length, integer(1L)) == 0L]
  roots <- stage_names[vapply(stage_list, function(s) length(s$depends_on) == 0L, logical(1L))]

  list(
    order = order_vec,
    levels = levels[order_vec],
    roots = roots,
    sinks = sinks,
    outgoing = outgoing
  )
}

#' Construct a Validated Multi-Stage SLURM Pipeline DAG
#'
#' Assembles two or more (or single) [slurm_stage()] definitions into a directed
#' acyclic graph (DAG), verifying unique stage names, valid upstream references,
#' and acyclicity via Kahn's topological sort. Supports linear chains, fan-out,
#' fan-in, and diamond DAGs.
#'
#' @param ... One or more `slurmpilot_stage` objects created by [slurm_stage()].
#' @param stages Optional list of `slurmpilot_stage` objects (alternative to
#'   passing stages via `...`).
#' @param name Character pipeline name (sanitized for SLURM job prefixes).
#'   Default `"slurmpilot_pipeline"`.
#'
#' @return An S3 object of class `"slurmpilot_pipeline"` containing `name`,
#'   `stages`, `order` (topological execution order), `levels` (DAG depth per
#'   stage), `roots`, `sinks`, and `edges` (tibble of `from -> to` edges).
#' @seealso [slurm_stage()], [slurm_pipeline_run()], [slurm_pipeline_status()],
#'   [slurm_pipeline_collect()]
#' @export
#' @examples
#' s1 <- slurm_stage("branch_a", fun = function(x) x + 1, args_list = list(1, 2))
#' s2 <- slurm_stage("branch_b", fun = function(x) x * 10, args_list = list(1, 2))
#' s3 <- slurm_stage(
#'   "combine",
#'   fun = function(up) sum(up$branch_a) + sum(up$branch_b),
#'   depends_on = c("branch_a", "branch_b")
#' )
#' pipe <- slurm_pipeline(s1, s2, s3, name = "diamond_demo")
#' print(pipe)
slurm_pipeline <- function(..., stages = NULL, name = "slurmpilot_pipeline") {
  stage_list <- if (!is.null(stages)) stages else list(...)
  checkmate::assert_list(stage_list, min.len = 1L)
  for (i in seq_along(stage_list)) {
    if (!inherits(stage_list[[i]], "slurmpilot_stage")) {
      cli::cli_abort("All pipeline elements must be {.cls slurmpilot_stage} objects (element {i} is {.cls {class(stage_list[[i]])[[1L]]}}).")
    }
  }
  checkmate::assert_string(name, min.chars = 1L)
  sp_assert_no_control_chars(name, arg = "name")
  if (sp_has_shell_metachars(name)) {
    cli::cli_abort("Unsafe shell metacharacter in pipeline {.arg name}: {.val {name}}.")
  }

  stage_names <- vapply(stage_list, function(s) s$name, character(1L))
  if (any(duplicated(stage_names))) {
    dups <- unique(stage_names[duplicated(stage_names)])
    cli::cli_abort("Duplicate stage name(s) in pipeline: {paste(dups, collapse = ', ')}.")
  }
  names(stage_list) <- stage_names

  # Validate upstream references & self-loops
  edge_rows <- list()
  for (nm in stage_names) {
    deps <- stage_list[[nm]]$depends_on
    if (nm %in% deps) {
      cli::cli_abort("Self-dependency detected in stage {.val {nm}}.")
    }
    unknown <- setdiff(deps, stage_names)
    if (length(unknown) > 0L) {
      cli::cli_abort(
        "Stage {.val {nm}} depends on unknown stage(s): {paste(unknown, collapse = ', ')}."
      )
    }
    for (d in deps) {
      edge_rows[[length(edge_rows) + 1L]] <- tibble::tibble(
        from = d,
        to = nm,
        type = stage_list[[nm]]$dependency_type
      )
    }
  }

  edges <- if (length(edge_rows) > 0L) {
    do.call(rbind, edge_rows)
  } else {
    tibble::tibble(from = character(), to = character(), type = character())
  }

  topo <- sp_topo_sort_stages(stage_list)

  structure(
    list(
      name = sp_sanitize_name(name, default = "slurmpilot_pipeline"),
      stages = stage_list,
      order = topo$order,
      levels = topo$levels,
      roots = topo$roots,
      sinks = topo$sinks,
      edges = edges
    ),
    class = "slurmpilot_pipeline"
  )
}

#' @export
print.slurmpilot_pipeline <- function(x, ...) {
  cli::cli_h3("slurmpilot Pipeline DAG: {x$name}")
  cli::cli_bullets(c(
    "*" = "Stages: {length(x$stages)} | Edges: {nrow(x$edges)} | Roots: {paste(x$roots, collapse = ', ')} | Sinks: {paste(x$sinks, collapse = ', ')}",
    "*" = "Topological order: {paste(x$order, collapse = ' -> ')}"
  ))
  invisible(x)
}

sp_dependency_satisfied <- function(dep_type, upstream_states, stop_on_failure = TRUE) {
  if (length(upstream_states) == 0L) return(TRUE)
  terminal_failed <- c("FAILED", "PARTIAL_FAILURE", "CANCELLED", "OUT_OF_MEMORY", "TIMEOUT")
  switch(
    dep_type,
    afterok = if (isTRUE(stop_on_failure)) {
      all(upstream_states == "COMPLETED")
    } else {
      all(upstream_states %in% c("COMPLETED", "PARTIAL_FAILURE", "FAILED"))
    },
    afternotok = any(upstream_states %in% c(terminal_failed, "SKIPPED")),
    afterany = all(upstream_states %in% c("COMPLETED", terminal_failed, "SKIPPED")),
    FALSE
  )
}

#' Execute a Multi-Stage SLURM Pipeline DAG
#'
#' Runs a validated [slurm_pipeline()] in topological order on any
#' [SlurmBackend].
#' - On [MockSlurmBackend] (or any backend with `wait = TRUE`), each stage runs
#'   after its upstream dependencies satisfy `dependency_type`, collects
#'   upstream results cleanly, and forwards them to downstream stages via
#'   `args_from_upstream` or fan-in aggregation.
#' - On [SlurmSshBackend] with `wait = FALSE`, stages are submitted directly to
#'   SLURM with genuine `#SBATCH --dependency=afterok:<jobid1>:<jobid2>` flags
#'   so the HPC scheduler enforces DAG ordering cluster-side.
#'
#' @param pipeline A `slurmpilot_pipeline` object from [slurm_pipeline()].
#' @param backend A [SlurmBackend] object ([MockSlurmBackend] or
#'   [SlurmSshBackend]).
#' @param wait Logical; wait for each stage to finish and pass results
#'   downstream (`TRUE`, default), or submit the full DAG asynchronously using
#'   SLURM `--dependency` flags (`FALSE`, supported for static-argument stages
#'   on [SlurmSshBackend]).
#' @param poll_interval Polling interval in seconds passed to [slurm_wait()].
#'   Default `0.08`.
#' @param timeout Per-stage timeout in seconds passed to [slurm_wait()].
#'   Default `Inf`.
#' @param auto_retry Non-negative integer adaptive retry rounds per stage when
#'   `wait = TRUE`. Default `0L`.
#' @param stop_on_failure Logical; when `TRUE` (default), skips downstream
#'   `afterok` stages if an upstream stage fails instead of aborting.
#' @param progress Logical; emit stage progress messages via `cli`.
#'   Default `FALSE`.
#'
#' @return An S3 object of class `"slurmpilot_pipeline_run"` containing
#'   `pipeline`, `backend`, `jobs`, `stage_states`, `results`,
#'   `dependencies_submitted`, `started_at`, and `finished_at`.
#' @seealso [slurm_pipeline()], [slurm_pipeline_status()],
#'   [slurm_pipeline_collect()]
#' @export
#' @examples
#' s1 <- slurm_stage("sim", fun = function(x) x^2, args_list = as.list(1:4))
#' s2 <- slurm_stage("agg", fun = function(up) sum(up$sim), depends_on = "sim")
#' pipe <- slurm_pipeline(s1, s2, name = "two_stage")
#' be <- mock_slurm_backend(max_workers = 2L)
#' run <- slurm_pipeline_run(pipe, be, poll_interval = 0.05)
#' slurm_pipeline_collect(run)
#' unlink(be$root_dir, recursive = TRUE)
slurm_pipeline_run <- function(
  pipeline,
  backend,
  wait = TRUE,
  poll_interval = 0.08,
  timeout = Inf,
  auto_retry = 0L,
  stop_on_failure = TRUE,
  progress = FALSE
) {
  checkmate::assert_class(pipeline, "slurmpilot_pipeline")
  checkmate::assert_class(backend, "SlurmBackend")
  checkmate::assert_flag(wait)
  checkmate::assert_number(poll_interval, lower = 0.01, finite = TRUE)
  checkmate::assert_number(timeout, lower = 0)
  checkmate::assert_int(auto_retry, lower = 0L)
  checkmate::assert_flag(stop_on_failure)
  checkmate::assert_flag(progress)

  if (!isTRUE(wait) && nrow(pipeline$edges) > 0L && inherits(backend, "MockSlurmBackend")) {
    cli::cli_abort(c(
      "{.code wait = FALSE} with stage dependencies is not supported on {.cls MockSlurmBackend} because local mock execution does not run a cluster-side SLURM dependency queue.",
      "i" = "Run with {.code wait = TRUE} on {.cls MockSlurmBackend}, or submit asynchronously with {.cls SlurmSshBackend}."
    ))
  }

  started_at <- sp_timestamp()
  jobs <- list()
  stage_states <- stats::setNames(rep("PENDING", length(pipeline$order)), pipeline$order)
  stage_results <- list()
  deps_submitted <- stats::setNames(rep(NA_character_, length(pipeline$order)), pipeline$order)

  for (st_name in pipeline$order) {
    stage <- pipeline$stages[[st_name]]
    deps <- stage$depends_on

    if (isTRUE(wait) && length(deps) > 0L) {
      up_states <- unname(stage_states[deps])
      if (!sp_dependency_satisfied(stage$dependency_type, up_states, stop_on_failure = stop_on_failure)) {
        stage_states[[st_name]] <- "SKIPPED"
        if (isTRUE(progress)) {
          cli::cli_inform("Stage {.val {st_name}}: skipped (upstream {stage$dependency_type} condition unmet).")
        }
        next
      }
    }

    # Build SLURM --dependency string from upstream scheduler IDs (SSH/SLURM DAGs)
    dep_str <- NULL
    if (length(deps) > 0L) {
      up_ids <- unlist(lapply(deps, function(d) {
        j_up <- jobs[[d]]
        if (!is.null(j_up) && length(j_up$scheduler_ids) > 0L) {
          utils::tail(j_up$scheduler_ids, 1L)
        } else {
          character(0L)
        }
      }), use.names = FALSE)
      # Only attach numeric/DRY_RUN SLURM job IDs (not mock_* IDs)
      valid_slurm_ids <- up_ids[grepl("^([0-9]{1,20}|DRY_RUN(_R[0-9]+)?)$", up_ids)]
      if (length(valid_slurm_ids) > 0L) {
        dep_str <- paste0(stage$dependency_type, ":", paste(unique(valid_slurm_ids), collapse = ":"))
        deps_submitted[[st_name]] <- dep_str
      }
    }

    # Assemble stage args_list and globals from upstream outputs when wait = TRUE
    stage_globals <- stage$globals
    if (length(deps) > 0L && isTRUE(wait)) {
      up_payload <- stats::setNames(
        lapply(deps, function(d) stage_results[[d]]),
        deps
      )
      if (!is.null(stage$args_from_upstream)) {
        stage_args <- stage$args_from_upstream(up_payload)
        if (!is.list(stage_args)) stage_args <- as.list(stage_args)
      } else if (!is.null(stage$args_list)) {
        stage_args <- stage$args_list
        if (!(".upstream" %in% names(stage_globals))) {
          stage_globals$.upstream <- up_payload
        }
      } else {
        stage_args <- list(up_payload)
      }
    } else {
      if (is.null(stage$args_list)) {
        if (!is.null(stage$args_from_upstream) || length(deps) > 0L) {
          cli::cli_abort(c(
            "Stage {.val {st_name}} requires dynamic upstream results, which cannot be resolved when {.code wait = FALSE}.",
            "i" = "Provide static {.arg args_list} for queued cluster-side DAG submission, or run with {.code wait = TRUE}."
          ))
        }
      }
      stage_args <- stage$args_list
    }

    # Reconcile resource spec with resolved n_tasks (handle 0-task dynamic stages cleanly)
    n_t <- length(stage_args)
    if (n_t == 0L) {
      stage_states[[st_name]] <- "SKIPPED"
      stage_results[[st_name]] <- list()
      if (isTRUE(progress)) {
        cli::cli_inform("Stage {.val {st_name}}: skipped (0 tasks returned by upstream generator).")
      }
      next
    }
    stage_res <- stage$resources
    if (is.null(stage_res)) {
      stage_res <- resource_spec(n_tasks = n_t, chunk_size = max(1L, min(n_t, 4L)))
    } else if (stage_res$n_tasks != n_t) {
      stage_res <- resource_spec(
        n_tasks = n_t,
        chunk_size = min(stage_res$chunk_size, n_t),
        mem_mb = stage_res$mem_mb,
        time_minutes = stage_res$time_sec / 60,
        cpus_per_task = stage_res$cpus_per_task,
        partition = stage_res$partition,
        account = stage_res$account,
        qos = stage_res$qos,
        max_concurrent = stage_res$max_concurrent
      )
    }

    job_spec <- slurm_job_spec(
      fun = stage$fun,
      args_list = stage_args,
      resources = stage_res,
      name = paste0(pipeline$name, "_", st_name),
      packages = stage$packages,
      globals = stage_globals,
      seed = stage$seed,
      container_sif = stage$container_sif,
      container_binds = stage$container_binds,
      modules = stage$modules,
      env_vars = stage$env_vars,
      dependency = dep_str
    )

    if (isTRUE(progress)) {
      cli::cli_inform("Submitting pipeline stage {.val {st_name}} ({n_t} task{?s})...")
    }

    job <- slurm_submit(backend, job_spec)
    jobs[[st_name]] <- job

    if (isTRUE(wait)) {
      st <- slurm_wait(job, timeout = timeout, poll_interval = poll_interval, progress = progress)
      retries_left <- auto_retry
      while (retries_left > 0L && st$state %in% c("PARTIAL_FAILURE", "FAILED") && st$n_retryable > 0L) {
        job <- slurm_retry(job, adaptive = TRUE)
        jobs[[st_name]] <- job
        st <- slurm_wait(job, timeout = timeout, poll_interval = poll_interval, progress = progress)
        retries_left <- retries_left - 1L
      }
      stage_states[[st_name]] <- st$state
      if (identical(st$state, "COMPLETED")) {
        stage_results[[st_name]] <- slurm_collect(job, simplify = stage$simplify_upstream)
      } else if (!isTRUE(stop_on_failure)) {
        stage_results[[st_name]] <- tryCatch(
          slurm_collect(job, simplify = FALSE, allow_partial = TRUE),
          error = function(e) NULL
        )
      }
    } else {
      stage_states[[st_name]] <- slurm_status(job)$state
    }
  }

  structure(
    list(
      pipeline = pipeline,
      backend = backend,
      jobs = jobs,
      stage_states = stage_states,
      results = stage_results,
      dependencies_submitted = deps_submitted,
      started_at = started_at,
      finished_at = sp_timestamp()
    ),
    class = "slurmpilot_pipeline_run"
  )
}

#' Inspect Status Across All Stages of a SLURM Pipeline Run
#'
#' Refreshes live scheduler telemetry for every submitted stage in a
#' `slurmpilot_pipeline_run` and returns a tidy per-stage and aggregate status
#' summary.
#'
#' @param run A `slurmpilot_pipeline_run` object returned by
#'   [slurm_pipeline_run()].
#'
#' @return An S3 object of class `"slurmpilot_pipeline_status"` with
#'   `pipeline_name`, `state`, stage counts, `progress`, and `stages` tibble.
#' @seealso [slurm_pipeline_run()], [slurm_pipeline_collect()]
#' @export
#' @examples
#' s1 <- slurm_stage("step1", fun = function(x) x + 1, args_list = list(1, 2))
#' pipe <- slurm_pipeline(s1, name = "status_demo")
#' be <- mock_slurm_backend(max_workers = 1L)
#' run <- slurm_pipeline_run(pipe, be, poll_interval = 0.05)
#' slurm_pipeline_status(run)
#' unlink(be$root_dir, recursive = TRUE)
slurm_pipeline_status <- function(run) {
  checkmate::assert_class(run, "slurmpilot_pipeline_run")
  order_vec <- run$pipeline$order

  rows <- lapply(order_vec, function(nm) {
    j <- run$jobs[[nm]]
    if (!is.null(j)) {
      st <- slurm_status(j)
      tibble::tibble(
        stage = nm,
        level = as.integer(run$pipeline$levels[[nm]]),
        state = st$state,
        n_chunks = st$n_chunks,
        n_completed = st$n_completed,
        progress = st$progress,
        dependency = as.character(run$dependencies_submitted[[nm]]),
        job_id = j$job_id
      )
    } else {
      st_str <- run$stage_states[[nm]] %||% "PENDING"
      tibble::tibble(
        stage = nm,
        level = as.integer(run$pipeline$levels[[nm]]),
        state = st_str,
        n_chunks = 0L,
        n_completed = 0L,
        progress = 0,
        dependency = as.character(run$dependencies_submitted[[nm]]),
        job_id = NA_character_
      )
    }
  })
  stages_tbl <- do.call(rbind, rows)

  states <- stages_tbl$state
  agg_state <- if (any(states == "RUNNING")) {
    "RUNNING"
  } else if (any(states == "PENDING")) {
    "PENDING"
  } else if (all(states == "COMPLETED")) {
    "COMPLETED"
  } else if (any(states == "COMPLETED") && any(states %in% c("FAILED", "PARTIAL_FAILURE", "SKIPPED", "CANCELLED"))) {
    "PARTIAL_FAILURE"
  } else {
    "FAILED"
  }

  structure(
    list(
      pipeline_name = run$pipeline$name,
      state = agg_state,
      n_stages = nrow(stages_tbl),
      n_completed = sum(states == "COMPLETED"),
      n_running = sum(states == "RUNNING"),
      n_pending = sum(states == "PENDING"),
      n_failed = sum(states %in% c("FAILED", "PARTIAL_FAILURE")),
      n_skipped = sum(states == "SKIPPED"),
      progress = mean(states == "COMPLETED"),
      stages = stages_tbl
    ),
    class = "slurmpilot_pipeline_status"
  )
}

#' Collect Results from a Completed SLURM Pipeline Run
#'
#' Retrieves collected outputs from a named stage or automatically from the
#' terminal sink stage(s) of a [slurm_pipeline_run()].
#'
#' @param run A `slurmpilot_pipeline_run` object.
#' @param stage Optional character stage name to collect. When `NULL` (default),
#'   collects the single sink stage directly (or returns a named list if the DAG
#'   has multiple sink stages).
#' @param simplify Logical; simplify results when fetching freshly from a stage
#'   job. Default `FALSE`.
#' @param allow_partial Logical; allow collecting incomplete stage results.
#'   Default `FALSE`.
#'
#' @return Collected results for the requested stage (or named list across
#'   multiple sink stages).
#' @seealso [slurm_pipeline_run()], [slurm_pipeline_status()]
#' @export
#' @examples
#' s1 <- slurm_stage("a", fun = function(x) x * 2, args_list = as.list(1:3))
#' s2 <- slurm_stage("b", fun = function(up) sum(up$a), depends_on = "a")
#' pipe <- slurm_pipeline(s1, s2, name = "collect_demo")
#' be <- mock_slurm_backend(max_workers = 1L)
#' run <- slurm_pipeline_run(pipe, be, poll_interval = 0.05)
#' slurm_pipeline_collect(run, simplify = TRUE)
#' unlink(be$root_dir, recursive = TRUE)
slurm_pipeline_collect <- function(run, stage = NULL, simplify = FALSE, allow_partial = FALSE) {
  checkmate::assert_class(run, "slurmpilot_pipeline_run")
  valid_stages <- names(run$pipeline$stages)

  collect_one <- function(nm) {
    if (!(nm %in% valid_stages)) {
      cli::cli_abort("Unknown pipeline stage {.val {nm}}. Available stages: {paste(valid_stages, collapse = ', ')}.")
    }
    j <- run$jobs[[nm]]
    if (is.null(j)) {
      cli::cli_abort("Stage {.val {nm}} was never submitted (state = {.val {run$stage_states[[nm]]}}).")
    }
    slurm_collect(j, simplify = simplify, allow_partial = allow_partial)
  }

  if (!is.null(stage)) {
    checkmate::assert_string(stage, min.chars = 1L)
    return(collect_one(stage))
  }

  sinks <- run$pipeline$sinks
  if (length(sinks) == 1L) {
    return(collect_one(sinks[[1L]]))
  }
  stats::setNames(lapply(sinks, collect_one), sinks)
}

#' @export
print.slurmpilot_pipeline_run <- function(x, ...) {
  st <- slurm_pipeline_status(x)
  print(st)
  invisible(x)
}

#' @export
print.slurmpilot_pipeline_status <- function(x, ...) {
  cli::cli_h3("slurmpilot Pipeline Status: {x$pipeline_name} [{x$state}]")
  cli::cli_bullets(c(
    "*" = "Stages completed: {x$n_completed}/{x$n_stages} (running={x$n_running}, pending={x$n_pending}, failed={x$n_failed}, skipped={x$n_skipped})"
  ))
  invisible(x)
}

sp_pipeline_layout <- function(pipeline, stage_states = NULL) {
  ord <- pipeline$order
  lvls <- as.integer(pipeline$levels[ord])
  uniq_lvls <- sort(unique(lvls))
  nodes <- vector("list", length(ord))

  for (i in seq_along(ord)) {
    nm <- ord[[i]]
    st <- pipeline$stages[[nm]]
    lvl <- lvls[[i]]
    siblings <- ord[lvls == lvl]
    pos_in_lvl <- match(nm, siblings)
    n_sib <- length(siblings)
    y_val <- if (n_sib == 1L) 0 else seq(1, -1, length.out = n_sib)[[pos_in_lvl]]

    task_lbl <- if (!is.null(st$args_list)) {
      sprintf("%d task%s", length(st$args_list), if (length(st$args_list) == 1L) "" else "s")
    } else if (!is.null(st$args_from_upstream)) {
      "dynamic"
    } else {
      "fan-in"
    }
    state_val <- if (!is.null(stage_states) && nm %in% names(stage_states)) {
      as.character(stage_states[[nm]])
    } else {
      "PLANNED"
    }

    nodes[[i]] <- tibble::tibble(
      stage = nm,
      level = lvl,
      x = as.numeric(lvl),
      y = as.numeric(y_val),
      task_label = task_lbl,
      state = state_val
    )
  }
  nodes_df <- do.call(rbind, nodes)

  edges_df <- pipeline$edges
  if (nrow(edges_df) > 0L) {
    idx_from <- match(edges_df$from, nodes_df$stage)
    idx_to <- match(edges_df$to, nodes_df$stage)
    edges_df$x_from <- nodes_df$x[idx_from]
    edges_df$y_from <- nodes_df$y[idx_from]
    edges_df$x_to <- nodes_df$x[idx_to]
    edges_df$y_to <- nodes_df$y[idx_to]
  } else {
    edges_df$x_from <- numeric(0L)
    edges_df$y_from <- numeric(0L)
    edges_df$x_to <- numeric(0L)
    edges_df$y_to <- numeric(0L)
  }

  list(nodes = nodes_df, edges = edges_df, max_level = max(uniq_lvls))
}

sp_stage_state_palette <- function(dark = FALSE) {
  if (isTRUE(dark)) {
    c(
      PLANNED = "#14b8a6",
      PENDING = "#64748b",
      RUNNING = "#38bdf8",
      COMPLETED = "#10b981",
      PARTIAL_FAILURE = "#f59e0b",
      FAILED = "#fb7185",
      OUT_OF_MEMORY = "#fb7185",
      TIMEOUT = "#fb7185",
      CANCELLED = "#94a3b8",
      SKIPPED = "#fbbf24"
    )
  } else {
    c(
      PLANNED = "#0d9488",
      PENDING = "#64748b",
      RUNNING = "#0ea5e9",
      COMPLETED = "#10b981",
      PARTIAL_FAILURE = "#f59e0b",
      FAILED = "#f43f5e",
      OUT_OF_MEMORY = "#f43f5e",
      TIMEOUT = "#f43f5e",
      CANCELLED = "#64748b",
      SKIPPED = "#d97706"
    )
  }
}

#' Plot a Topological Stage-Dependency DAG for a `slurmpilot` Pipeline
#'
#' Visualizes the topological stage layout and dependency edges of a
#' [slurm_pipeline()] object using base R graphics (default) or optional
#' `ggplot2`. Supports adaptive Light/Dark color palettes and optional live
#' per-stage execution states (`stage_states`).
#'
#' @param x A `slurmpilot_pipeline` object returned by [slurm_pipeline()].
#' @param engine Rendering engine: `"base"` (default, zero extra dependencies)
#'   or `"ggplot2"` (requires suggested `ggplot2`).
#' @param dark Logical; if `TRUE`, uses a dark-mode canvas and high-contrast
#'   foreground palette. Default `FALSE`.
#' @param stage_states Optional named character vector mapping stage names to
#'   execution states (e.g. `"PENDING"`, `"RUNNING"`, `"COMPLETED"`, `"FAILED"`,
#'   `"SKIPPED"`).
#' @param ... Additional arguments (currently unused).
#'
#' @return Invisibly returns `x` when `engine = "base"`, or a `ggplot` object
#'   when `engine = "ggplot2"`.
#' @seealso [slurm_pipeline()], [emit_pipeline_submit_script()]
#' @export
#' @examples
#' s1 <- slurm_stage("simulate", fun = function(x) x^2, args_list = as.list(1:4))
#' s2 <- slurm_stage("summarize", fun = function(up) mean(up$simulate), depends_on = "simulate")
#' s3 <- slurm_stage("report", fun = function(up) up$summarize, depends_on = "summarize")
#' pipe <- slurm_pipeline(s1, s2, s3, name = "three_stage_dag")
#' plot(pipe)
plot.slurmpilot_pipeline <- function(
  x,
  engine = c("base", "ggplot2"),
  dark = FALSE,
  stage_states = NULL,
  ...
) {
  checkmate::assert_class(x, "slurmpilot_pipeline")
  engine <- match.arg(engine)
  checkmate::assert_flag(dark)

  lay <- sp_pipeline_layout(x, stage_states = stage_states)
  nodes <- lay$nodes
  edges <- lay$edges
  pal <- sp_stage_state_palette(dark = dark)
  node_cols <- unname(pal[nodes$state])
  node_cols[is.na(node_cols)] <- pal[["PLANNED"]]
  nodes$fill <- node_cols
  nodes$label <- ifelse(
    nodes$state == "PLANNED",
    paste0(nodes$stage, "\n(", nodes$task_label, ")"),
    paste0(nodes$stage, "\n[", nodes$state, "]")
  )

  bg_col <- if (isTRUE(dark)) "#141e33" else "#ffffff"
  fg_col <- if (isTRUE(dark)) "#e2e8f0" else "#0f172a"
  edge_col <- if (isTRUE(dark)) "#94a3b8" else "#475569"
  sub_col <- if (isTRUE(dark)) "#cbd5e1" else "#475569"

  if (engine == "ggplot2") {
    rlang::check_installed("ggplot2", reason = "for engine = 'ggplot2' in plot.slurmpilot_pipeline()")
    pad_x <- max(0.65, 0.28 * (lay$max_level + 1))
    p <- ggplot2::ggplot()
    if (nrow(edges) > 0L) {
      p <- p + ggplot2::geom_segment(
        data = edges,
        ggplot2::aes(
          x = .data$x_from + 0.24,
          y = .data$y_from,
          xend = .data$x_to - 0.24,
          yend = .data$y_to
        ),
        color = edge_col,
        linewidth = 0.9,
        arrow = ggplot2::arrow(length = ggplot2::unit(0.18, "inches"), type = "closed")
      )
    }
    p <- p +
      ggplot2::geom_label(
        data = nodes,
        ggplot2::aes(x = .data$x, y = .data$y, label = .data$label),
        fill = nodes$fill,
        color = "#ffffff",
        fontface = "bold",
        size = 3.6,
        label.padding = ggplot2::unit(0.45, "lines")
      ) +
      ggplot2::coord_cartesian(
        xlim = c(-pad_x, lay$max_level + pad_x),
        ylim = c(min(nodes$y) - 0.85, max(nodes$y) + 0.85)
      ) +
      ggplot2::labs(
        title = sprintf("SLURM Pipeline DAG: %s", x$name),
        subtitle = sprintf("%d stage(s) | %d dependency edge(s)", nrow(nodes), nrow(edges))
      ) +
      ggplot2::theme_void() +
      ggplot2::theme(
        plot.background = ggplot2::element_rect(fill = bg_col, color = NA),
        panel.background = ggplot2::element_rect(fill = bg_col, color = NA),
        plot.title = ggplot2::element_text(color = fg_col, face = "bold", size = 13, margin = ggplot2::margin(8, 8, 2, 8)),
        plot.subtitle = ggplot2::element_text(color = sub_col, size = 10, margin = ggplot2::margin(0, 8, 8, 8))
      )
    return(p)
  }

  op <- graphics::par(
    mar = c(1.2, 1.0, 3.0, 1.0),
    bg = bg_col,
    fg = fg_col,
    col.main = fg_col
  )
  on.exit(graphics::par(op), add = TRUE)

  x_span <- max(1, lay$max_level)
  box_hw <- min(0.30, 0.26 * (x_span / max(1, lay$max_level)))
  box_hh <- 0.28
  xlim <- c(-0.55, lay$max_level + 0.55)
  y_min <- min(nodes$y)
  y_max <- max(nodes$y)
  ylim <- c(y_min - 0.75, y_max + 0.75)

  graphics::plot.new()
  graphics::plot.window(xlim = xlim, ylim = ylim)
  graphics::title(
    main = sprintf("SLURM Pipeline DAG: %s", x$name),
    cex.main = 1.15,
    font.main = 2
  )
  graphics::mtext(
    sprintf("%d stage(s) | %d dependency edge(s)", nrow(nodes), nrow(edges)),
    side = 3, line = 0.25, cex = 0.88, col = sub_col
  )

  if (nrow(edges) > 0L) {
    for (i in seq_len(nrow(edges))) {
      x0 <- edges$x_from[[i]] + box_hw
      y0 <- edges$y_from[[i]]
      x1 <- edges$x_to[[i]] - box_hw - 0.02
      y1 <- edges$y_to[[i]]
      graphics::arrows(
        x0 = x0, y0 = y0, x1 = x1, y1 = y1,
        col = edge_col, lwd = 2.0, length = 0.11, angle = 22
      )
      mx <- (x0 + x1) / 2
      my <- (y0 + y1) / 2 + 0.10
      graphics::text(mx, my, labels = edges$type[[i]], cex = 0.72, col = sub_col, font = 3)
    }
  }

  border_col <- if (isTRUE(dark)) "#f8fafc" else "#0f172a"
  for (i in seq_len(nrow(nodes))) {
    cx <- nodes$x[[i]]
    cy <- nodes$y[[i]]
    graphics::rect(
      xleft = cx - box_hw, ybottom = cy - box_hh,
      xright = cx + box_hw, ytop = cy + box_hh,
      col = nodes$fill[[i]], border = border_col, lwd = 1.4
    )
    graphics::text(
      x = cx, y = cy,
      labels = nodes$label[[i]],
      col = "#ffffff", cex = 0.86, font = 2
    )
  }

  invisible(x)
}

#' Emit an Executable Shell Orchestrator (`submit_pipeline.sh`) for a SLURM DAG
#'
#' Generates a standalone, shell-hardened `bash` submission script
#' (`set -euo pipefail`, `sbatch --parsable`, `--dependency=afterok:${STAGE_ID}`,
#' strict POSIX quoting) that submits every stage of a [slurm_pipeline()] in
#' topological order on a university or institutional SLURM cluster.
#'
#' @param pipeline A `slurmpilot_pipeline` object returned by
#'   [slurm_pipeline()].
#' @param work_dir Cluster base directory containing per-stage subdirectories
#'   (e.g. `"/scratch/user/study_dag"` or `"~/slurmpilot_jobs/study_dag"`).
#' @param path Optional file path to write the executable `submit_pipeline.sh`
#'   script (written atomically with `0700` permissions).
#' @param script_name Relative `.sbatch` filename inside each stage directory.
#'   Default `"submit.sbatch"`.
#'
#' @return An S3 object of class `"slurmpilot_pipeline_script"` containing
#'   `script` (character vector of lines), `text` (single string), `path`,
#'   `pipeline_name`, and `stages`.
#' @seealso [slurm_pipeline()], [render_sbatch_script()],
#'   [plot.slurmpilot_pipeline()]
#' @export
#' @examples
#' s1 <- slurm_stage("simulate", fun = function(x) x^2, args_list = as.list(1:4))
#' s2 <- slurm_stage("aggregate", fun = function(up) sum(up$simulate), depends_on = "simulate")
#' pipe <- slurm_pipeline(s1, s2, name = "study_dag")
#' sh <- emit_pipeline_submit_script(pipe, work_dir = "/scratch/user/study_dag")
#' cat(sh$text)
emit_pipeline_submit_script <- function(
  pipeline,
  work_dir,
  path = NULL,
  script_name = "submit.sbatch"
) {
  checkmate::assert_class(pipeline, "slurmpilot_pipeline")
  sp_assert_safe_path(work_dir, arg = "work_dir", allow_tilde = TRUE, allow_relative = FALSE)
  sp_assert_safe_relpath(script_name, arg = "script_name")
  if (!is.null(path)) {
    checkmate::assert_string(path, min.chars = 1L)
    sp_assert_no_control_chars(path, arg = "path")
  }

  # Deterministic, collision-free POSIX uppercase shell identifiers per stage
  var_map <- stats::setNames(character(length(pipeline$order)), pipeline$order)
  used_vars <- character(0L)
  for (i in seq_along(pipeline$order)) {
    nm <- pipeline$order[[i]]
    base_v <- paste0("STAGE_ID_", gsub("[^A-Za-z0-9]", "_", toupper(nm)))
    cand_v <- base_v
    if (cand_v %in% used_vars) {
      cand_v <- paste0(base_v, "_", i)
    }
    var_map[[nm]] <- cand_v
    used_vars <- c(used_vars, cand_v)
  }

  lines <- c(
    "#!/usr/bin/env bash",
    sprintf("# Auto-generated by slurmpilot: SLURM DAG orchestrator (%s)", pipeline$name),
    sprintf("# Stages (%d): %s", length(pipeline$order), paste(pipeline$order, collapse = " -> ")),
    "",
    "set -euo pipefail",
    "",
    paste0("ROOT_DIR=", sp_sh_quote_path(work_dir)),
    paste0("SBATCH_FILE=", sp_sh_quote(script_name)),
    ""
  )

  for (nm in pipeline$order) {
    st <- pipeline$stages[[nm]]
    var_nm <- var_map[[nm]]
    lines <- c(
      lines,
      sprintf("# Stage: %s", nm),
      paste0("STAGE_SUBDIR=", sp_sh_quote(nm)),
      "STAGE_DIR=\"${ROOT_DIR}/${STAGE_SUBDIR}\"",
      "STAGE_SCRIPT=\"${STAGE_DIR}/${SBATCH_FILE}\""
    )
    if (length(st$depends_on) > 0L) {
      up_refs <- paste(sprintf("${%s}", var_map[st$depends_on]), collapse = ":")
      dep_expr <- sprintf("%s:%s", st$dependency_type, up_refs)
      lines <- c(
        lines,
        sprintf("DEP_SPEC=\"%s\"", dep_expr),
        sprintf("%s=$(sbatch --parsable --dependency=\"${DEP_SPEC}\" \"${STAGE_SCRIPT}\" | cut -d';' -f1)", var_nm)
      )
    } else {
      lines <- c(
        lines,
        sprintf("%s=$(sbatch --parsable \"${STAGE_SCRIPT}\" | cut -d';' -f1)", var_nm)
      )
    }
    lines <- c(
      lines,
      sprintf("echo \"[slurmpilot] Submitted stage '%s' -> SLURM job ${%s}\"", nm, var_nm),
      ""
    )
  }

  summary_pairs <- paste(sprintf("%s=${%s}", pipeline$order, var_map[pipeline$order]), collapse = " ")
  lines <- c(
    lines,
    sprintf("echo \"[slurmpilot] Pipeline '%s' submitted: %s\"", pipeline$name, summary_pairs)
  )

  if (!is.null(path)) {
    sp_write_lines_atomic(lines, path)
    try(Sys.chmod(path, mode = "0700"), silent = TRUE)
  }

  structure(
    list(
      script = lines,
      text = paste(lines, collapse = "\n"),
      path = path,
      pipeline_name = pipeline$name,
      stages = pipeline$order,
      stage_vars = var_map
    ),
    class = "slurmpilot_pipeline_script"
  )
}

#' @export
as.character.slurmpilot_pipeline_script <- function(x, ...) {
  x$text
}

#' @export
print.slurmpilot_pipeline_script <- function(x, ...) {
  cli::cli_h3("slurmpilot Pipeline Shell Orchestrator ({x$pipeline_name})")
  cli::cli_bullets(c(
    "*" = "Stages ({length(x$stages)}): {paste(x$stages, collapse = ' -> ')}",
    "*" = "Lines: {length(x$script)}"
  ))
  if (!is.null(x$path)) {
    cli::cli_bullets(c("v" = "Written to: {.path {x$path}}"))
  }
  invisible(x)
}

#' Export a `slurmpilot` Resource Plan for `targets` and `crew.cluster`
#'
#' Translates a validated [resource_spec()] or [estimate_resources()] object
#' (and optional [cluster_profile()]) into a structured list ready for
#' `crew.cluster::crew_controller_slurm()` and `targets::tar_option_set()`,
#' with zero hard dependency on `targets` or `crew.cluster`.
#'
#' @param resources A `slurmpilot_resources` object.
#' @param profile Optional [cluster_profile()] object or built-in profile name
#'   used to supply default partition/GRES settings and enforce cluster limits.
#' @param controller_name Safe identifier for the `crew` controller name.
#'   Default `"slurm"`.
#' @param workers Optional positive integer worker ceiling for the `crew`
#'   controller. Defaults to `resources$n_chunks`.
#' @param seconds_idle Positive numeric idle timeout in seconds before SLURM
#'   workers shut down automatically. Default `120`.
#'
#' @return An S3 list of class `"slurmpilot_targets_resources"` containing:
#'   - `controller_args`: named list of arguments for
#'     `crew.cluster::crew_controller_slurm()`.
#'   - `tar_resources`: named list for `targets::tar_target(..., resources = ...)`.
#'   - `slurm_flags`: canonical SLURM CLI flags from [as_slurm_flags()].
#'   - `profile`: resolved profile name (or `NULL`).
#'   - `snippet`: ready-to-paste `_targets.R` setup code.
#' @seealso [estimate_resources()], [resource_spec()], [cluster_profile()]
#' @export
#' @examples
#' res <- resource_spec(
#'   n_tasks = 40L, chunk_size = 10L, mem_mb = 4096,
#'   time_minutes = 30, profile = "gpu_a100"
#' )
#' tr <- as_targets_resources(res)
#' print(tr)
#' tr$controller_args
as_targets_resources <- function(
  resources,
  profile = NULL,
  controller_name = "slurm",
  workers = NULL,
  seconds_idle = 120
) {
  checkmate::assert_class(resources, "slurmpilot_resources")
  prof <- sp_resolve_cluster_profile(profile)
  sp_assert_safe_id(controller_name, arg = "controller_name")
  if (is.null(workers)) {
    workers <- resources$max_concurrent %||% resources$n_chunks
  }
  checkmate::assert_int(workers, lower = 1L)
  checkmate::assert_number(seconds_idle, lower = 1, finite = TRUE)

  if (!is.null(prof)) {
    sp_validate_against_profile(resources, prof)
  }

  eff_partition <- resources$partition %||% if (!is.null(prof)) prof$partition else NULL
  eff_gres <- resources$gres %||% if (!is.null(prof)) prof$gres else NULL
  if (!is.null(eff_partition)) sp_assert_safe_slurm_token(eff_partition, arg = "partition")
  if (!is.null(eff_gres)) sp_assert_safe_slurm_gres(eff_gres, arg = "gres")
  if (!is.null(resources$account)) sp_assert_safe_slurm_token(resources$account, arg = "account")
  if (!is.null(resources$qos)) sp_assert_safe_slurm_token(resources$qos, arg = "qos")

  script_lines <- character(0L)
  if (!is.null(eff_gres)) {
    script_lines <- c(script_lines, paste0("#SBATCH --gres=", eff_gres))
  }
  if (!is.null(resources$account)) {
    script_lines <- c(script_lines, paste0("#SBATCH --account=", resources$account))
  }
  if (!is.null(resources$qos)) {
    script_lines <- c(script_lines, paste0("#SBATCH --qos=", resources$qos))
  }

  mem_gb <- round(resources$mem_mb / 1024, 3)
  time_min <- as.integer(ceiling(resources$time_sec / 60))

  ctrl_args <- list(
    name = controller_name,
    workers = as.integer(workers),
    seconds_idle = as.numeric(seconds_idle),
    slurm_cpus_per_task = as.integer(resources$cpus_per_task),
    slurm_memory_gigabytes_required = mem_gb,
    slurm_time_minutes = time_min,
    slurm_log_output = "logs/crew_%A_%a.out",
    slurm_log_error = "logs/crew_%A_%a.err"
  )
  if (!is.null(eff_partition)) {
    ctrl_args$slurm_partition <- eff_partition
  }
  if (length(script_lines) > 0L) {
    ctrl_args$script_lines <- script_lines
  }

  part_snippet <- if (!is.null(eff_partition)) {
    sprintf(",\n  slurm_partition = \"%s\"", eff_partition)
  } else {
    ""
  }
  lines_snippet <- if (length(script_lines) > 0L) {
    sprintf(",\n  script_lines = c(%s)", paste(sprintf("\"%s\"", script_lines), collapse = ", "))
  } else {
    ""
  }
  snippet <- paste0(
    "# _targets.R handoff generated by slurmpilot::as_targets_resources()\n",
    "controller <- crew.cluster::crew_controller_slurm(\n",
    sprintf("  name = \"%s\",\n", controller_name),
    sprintf("  workers = %dL,\n", as.integer(workers)),
    sprintf("  seconds_idle = %g,\n", as.numeric(seconds_idle)),
    sprintf("  slurm_cpus_per_task = %dL,\n", as.integer(resources$cpus_per_task)),
    sprintf("  slurm_memory_gigabytes_required = %g,\n", mem_gb),
    sprintf("  slurm_time_minutes = %dL%s%s\n", time_min, part_snippet, lines_snippet),
    ")\n",
    "targets::tar_option_set(controller = controller)\n"
  )

  structure(
    list(
      controller_args = ctrl_args,
      tar_resources = list(crew = list(controller = controller_name)),
      slurm_flags = as_slurm_flags(resources),
      profile = if (!is.null(prof)) prof$name else resources$profile,
      snippet = snippet
    ),
    class = c("slurmpilot_targets_resources", "list")
  )
}

#' @export
print.slurmpilot_targets_resources <- function(x, ...) {
  ca <- x$controller_args
  cli::cli_h3("slurmpilot targets / crew.cluster SLURM Handoff")
  cli::cli_bullets(c(
    "*" = "Controller: {.val {ca$name}} | Workers: {ca$workers} | Idle timeout: {ca$seconds_idle}s",
    "*" = "Per-worker allocation: {ca$slurm_cpus_per_task} CPU(s), {ca$slurm_memory_gigabytes_required} GB RAM, {ca$slurm_time_minutes} min{if (!is.null(ca$slurm_partition)) paste0(' (partition: ', ca$slurm_partition, ')') else ''}",
    "*" = "SLURM flags: {paste(x$slurm_flags, collapse = ' ')}"
  ))
  invisible(x)
}
