# Real SSH/SLURM scheduler backend + pure command builders & output parsers

#' Build Safe Non-Interactive SSH Command Arguments
#'
#' Constructs an argument vector suitable for `processx::run("ssh", args)` with
#' `BatchMode=yes`, explicit port/key handling, and safe remote command passing.
#'
#' @param host Remote cluster hostname or IP address.
#' @param user Optional SSH username.
#' @param port SSH port integer. Default `22L`.
#' @param ssh_key Optional path to private SSH key (`-i`).
#' @param ssh_options Optional character vector of extra `ssh` options.
#' @param remote_cmd Remote shell command string to execute.
#'
#' @return Character vector of CLI arguments for `ssh`.
#' @export
#' @examples
#' build_ssh_args("hpc.univ.edu", user = "mharris", remote_cmd = "squeue -u mharris")
build_ssh_args <- function(
  host,
  user = NULL,
  port = 22L,
  ssh_key = NULL,
  ssh_options = character(),
  remote_cmd
) {
  sp_assert_safe_ssh_host(host, arg = "host")
  if (!is.null(user)) sp_assert_safe_ssh_user(user, arg = "user")
  checkmate::assert_int(port, lower = 1L, upper = 65535L)
  if (!is.null(ssh_key)) {
    sp_assert_safe_path(ssh_key, arg = "ssh_key", allow_tilde = TRUE, allow_relative = TRUE, allow_spaces = TRUE)
  }
  sp_assert_safe_ssh_options(ssh_options, arg = "ssh_options")
  checkmate::assert_string(remote_cmd, min.chars = 1L)
  sp_assert_no_control_chars(remote_cmd, arg = "remote_cmd")

  target <- if (!is.null(user)) paste0(user, "@", host) else host
  args <- c(
    "-o", "BatchMode=yes",
    "-o", "StrictHostKeyChecking=accept-new",
    "-p", as.character(port)
  )
  if (!is.null(ssh_key)) {
    args <- c(args, "-i", ssh_key)
  }
  if (length(ssh_options) > 0L) {
    args <- c(args, ssh_options)
  }
  c(args, "--", target, remote_cmd)
}

#' Build Safe Non-Interactive SCP Command Arguments
#'
#' Constructs an argument vector suitable for `processx::run("scp", args)` to
#' stage local job bundles to a SLURM cluster or retrieve remote checkpoint
#' artifacts.
#'
#' @param src Character vector of one or more source paths.
#' @param dest Character scalar destination path.
#' @param port SSH port integer (`-P`). Default `22L`.
#' @param ssh_key Optional path to private SSH key (`-i`).
#' @param ssh_options Optional character vector of extra SSH/SCP options.
#' @param recursive Logical; pass `-r` for recursive directory copy.
#'
#' @return Character vector of CLI arguments for `scp`.
#' @export
#' @examples
#' build_scp_args("submit.sbatch", "mharris@hpc.univ.edu:/scratch/job1/")
build_scp_args <- function(
  src,
  dest,
  port = 22L,
  ssh_key = NULL,
  ssh_options = character(),
  recursive = FALSE
) {
  checkmate::assert_character(src, min.len = 1L, any.missing = FALSE)
  sp_assert_no_control_chars(src, arg = "src")
  for (s in src) {
    if (startsWith(s, "-")) {
      cli::cli_abort("SCP source {.arg src} must not start with '-' (option injection guard): {.val {s}}.")
    }
    if (grepl("(^|[/\\\\])\\.\\.([/\\\\]|$)", s)) {
      cli::cli_abort("Path traversal ('..') is forbidden in SCP {.arg src}: {.val {s}}.")
    }
    if (grepl("[[:space:]]", s) || sp_has_shell_metachars(s)) {
      cli::cli_abort("Unsafe shell metacharacter or whitespace in SCP {.arg src}: {.val {s}}.")
    }
  }
  checkmate::assert_string(dest, min.chars = 1L)
  sp_assert_no_control_chars(dest, arg = "dest")
  if (startsWith(dest, "-")) {
    cli::cli_abort("SCP destination {.arg dest} must not start with '-' (option injection guard): {.val {dest}}.")
  }
  if (grepl("(^|[/\\\\])\\.\\.([/\\\\]|$)", dest)) {
    cli::cli_abort("Path traversal ('..') is forbidden in SCP {.arg dest}: {.val {dest}}.")
  }
  if (grepl("[[:space:]]", dest) || sp_has_shell_metachars(dest)) {
    cli::cli_abort("Unsafe shell metacharacter or whitespace in SCP {.arg dest}: {.val {dest}}.")
  }
  checkmate::assert_int(port, lower = 1L, upper = 65535L)
  if (!is.null(ssh_key)) {
    sp_assert_safe_path(ssh_key, arg = "ssh_key", allow_tilde = TRUE, allow_relative = TRUE, allow_spaces = TRUE)
  }
  sp_assert_safe_ssh_options(ssh_options, arg = "ssh_options")
  checkmate::assert_flag(recursive)

  args <- c(
    "-o", "BatchMode=yes",
    "-o", "StrictHostKeyChecking=accept-new",
    "-P", as.character(port)
  )
  if (isTRUE(recursive)) {
    args <- c(args, "-r")
  }
  if (!is.null(ssh_key)) {
    args <- c(args, "-i", ssh_key)
  }
  if (length(ssh_options) > 0L) {
    args <- c(args, ssh_options)
  }
  c(args, "--", src, dest)
}

#' Parse SLURM `sbatch` Output to Extract Job ID
#'
#' Parses both standard (`"Submitted batch job 123456"`) and `--parsable`
#' (`"123456"` or `"123456;cluster_name"`) output from `sbatch`.
#'
#' @param stdout Character scalar or vector captured from `sbatch` stdout.
#'
#' @return Character scalar SLURM job ID.
#' @export
#' @examples
#' parse_sbatch_output("Submitted batch job 482910\n")
#' parse_sbatch_output("482910;hpc_prod")
parse_sbatch_output <- function(stdout) {
  txt <- trimws(paste(as.character(stdout), collapse = "\n"))
  if (!nzchar(txt)) {
    cli::cli_abort("Empty stdout from {.code sbatch}; could not parse SLURM job ID.")
  }
  # Match "Submitted batch job 123456"
  m_std <- regexec("Submitted batch job\\s+([0-9]+)", txt)
  hit_std <- regmatches(txt, m_std)[[1L]]
  if (length(hit_std) == 2L) {
    return(hit_std[[2L]])
  }
  # Match --parsable output "123456" or "123456;cluster"
  lines <- trimws(strsplit(txt, "\n", fixed = TRUE)[[1L]])
  lines <- lines[nzchar(lines)]
  last_line <- lines[[length(lines)]]
  m_parse <- regexec("^([0-9]+)(?:;.*)?$", last_line)
  hit_parse <- regmatches(last_line, m_parse)[[1L]]
  if (length(hit_parse) == 2L) {
    return(hit_parse[[2L]])
  }
  cli::cli_abort("Unable to parse SLURM job ID from {.code sbatch} output: {.val {txt}}")
}

#' Parse Pipe-Delimited SLURM `squeue` Output
#'
#' Parses `squeue -h -o "%i|%T|%M|%N|%r"` output into a tidy tibble, expanding
#' compressed array task ranges (such as `12345_[3-6,9]`) into individual chunk
#' rows with normalized SLURM states.
#'
#' @param stdout Character scalar or vector captured from `squeue`.
#'
#' @return A [tibble::tibble()] with columns `slurm_job_id`, `chunk_id`,
#'   `state`, `elapsed_sec`, `node`, and `reason`.
#' @export
#' @examples
#' parse_squeue_output("12345_1|RUNNING|02:15|node01|None\n12345_[2-4]|PENDING|0:00||(Priority)")
parse_squeue_output <- function(stdout) {
  empty <- tibble::tibble(
    slurm_job_id = character(),
    chunk_id = integer(),
    state = character(),
    elapsed_sec = numeric(),
    node = character(),
    reason = character()
  )
  txt <- paste(as.character(stdout), collapse = "\n")
  lines <- trimws(strsplit(txt, "\n", fixed = TRUE)[[1L]])
  lines <- lines[nzchar(lines)]
  if (length(lines) == 0L) {
    return(empty)
  }

  job_ids_list <- list()
  chunk_ids_list <- list()
  states_list <- list()
  elapsed_list <- list()
  nodes_list <- list()
  reasons_list <- list()
  n_rows <- 0L
  max_total_rows <- 100000L

  for (ln in lines) {
    fields <- strsplit(ln, "|", fixed = TRUE)[[1L]]
    if (length(fields) < 2L) next
    raw_id <- trimws(fields[[1L]])
    state <- sp_normalize_slurm_state(fields[[2L]])
    elapsed_sec <- if (length(fields) >= 3L) parse_slurm_time(fields[[3L]]) else NA_real_
    node <- if (length(fields) >= 4L && nzchar(trimws(fields[[4L]]))) trimws(fields[[4L]]) else NA_character_
    reason <- if (length(fields) >= 5L && nzchar(trimws(fields[[5L]]))) trimws(fields[[5L]]) else NA_character_

    if (grepl("_", raw_id, fixed = TRUE)) {
      parts <- strsplit(raw_id, "_", fixed = TRUE)[[1L]]
      base_id <- parts[[1L]]
      if (!grepl("^[0-9]+$", base_id)) next
      cids <- sp_expand_slurm_array_expr(parts[[2L]], max_indices = max_total_rows)
    } else {
      base_id <- raw_id
      if (!grepl("^[0-9]+$", base_id)) next
      cids <- 1L
    }

    k <- length(cids)
    if (k == 0L) next
    n_rows <- n_rows + k
    if (n_rows > max_total_rows) {
      cli::cli_abort(
        "Expanded {.code squeue} array rows ({n_rows}) exceed safety limit ({max_total_rows})."
      )
    }
    idx <- length(job_ids_list) + 1L
    job_ids_list[[idx]] <- rep(base_id, k)
    chunk_ids_list[[idx]] <- as.integer(cids)
    states_list[[idx]] <- rep(state, k)
    elapsed_list[[idx]] <- rep(elapsed_sec, k)
    nodes_list[[idx]] <- rep(node, k)
    reasons_list[[idx]] <- rep(reason, k)
  }

  if (length(job_ids_list) == 0L) return(empty)
  tibble::tibble(
    slurm_job_id = unlist(job_ids_list, use.names = FALSE),
    chunk_id = unlist(chunk_ids_list, use.names = FALSE),
    state = unlist(states_list, use.names = FALSE),
    elapsed_sec = unlist(elapsed_list, use.names = FALSE),
    node = unlist(nodes_list, use.names = FALSE),
    reason = unlist(reasons_list, use.names = FALSE)
  )
}

#' Parse Pipe-Delimited SLURM `sacct` Accounting Output
#'
#' Parses `sacct -n -P --format=JobID,State,Elapsed,MaxRSS,ExitCode` output into
#' a tidy per-chunk tibble. Automatically consolidates `.batch` sub-step
#' `MaxRSS` onto the parent array task row (e.g. `12345_2.batch` merged into
#' `12345_2`) and ignores `.extern` overhead steps.
#'
#' @param stdout Character scalar or vector captured from `sacct`.
#'
#' @return A [tibble::tibble()] with columns `slurm_job_id`, `chunk_id`,
#'   `state`, `elapsed_sec`, `peak_rss_mb`, and `exit_code`.
#' @export
#' @examples
#' sample_out <- paste(
#'   "12345_1|COMPLETED|00:04:12||0:0",
#'   "12345_1.batch|COMPLETED|00:04:12|512000K|0:0",
#'   "12345_2|OUT_OF_MEMORY|00:01:05||0:125",
#'   sep = "\n"
#' )
#' parse_sacct_output(sample_out)
parse_sacct_output <- function(stdout) {
  empty <- tibble::tibble(
    slurm_job_id = character(),
    chunk_id = integer(),
    state = character(),
    elapsed_sec = numeric(),
    peak_rss_mb = numeric(),
    exit_code = integer()
  )
  txt <- paste(as.character(stdout), collapse = "\n")
  lines <- trimws(strsplit(txt, "\n", fixed = TRUE)[[1L]])
  lines <- lines[nzchar(lines)]
  if (length(lines) == 0L) {
    return(empty)
  }

  records <- list()
  for (ln in lines) {
    fields <- strsplit(ln, "|", fixed = TRUE)[[1L]]
    if (length(fields) < 2L) next
    raw_id <- trimws(fields[[1L]])
    if (!nzchar(raw_id)) next

    # Skip .extern and .interactive overhead steps; fold .batch / .0 sub-step MaxRSS onto parent
    if (grepl("\\.(extern|interactive)$", raw_id)) next

    is_substep <- grepl("\\.(batch|[0-9]+)$", raw_id)
    clean_id <- sub("\\..*$", "", raw_id)

    # Ignore unexpanded array meta-rows like 12345_[1-4] in sacct
    if (grepl("\\[", clean_id)) next

    if (grepl("_", clean_id, fixed = TRUE)) {
      parts <- strsplit(clean_id, "_", fixed = TRUE)[[1L]]
      base_id <- parts[[1L]]
      cid <- suppressWarnings(as.integer(parts[[2L]]))
      if (is.na(cid)) next
    } else {
      base_id <- clean_id
      cid <- 1L
    }
    if (!grepl("^[0-9]+$", base_id)) next

    state <- sp_normalize_slurm_state(fields[[2L]])
    elapsed_sec <- if (length(fields) >= 3L) parse_slurm_time(fields[[3L]]) else NA_real_
    rss_mb <- if (length(fields) >= 4L) parse_slurm_mem(fields[[4L]]) else NA_real_
    exit_code <- NA_integer_
    if (length(fields) >= 5L && nzchar(trimws(fields[[5L]]))) {
      ec_parts <- strsplit(trimws(fields[[5L]]), ":", fixed = TRUE)[[1L]]
      ec_main <- suppressWarnings(as.integer(ec_parts[[1L]]))
      ec_sig <- if (length(ec_parts) >= 2L) suppressWarnings(as.integer(ec_parts[[2L]])) else NA_integer_
      exit_code <- if (!is.na(ec_sig) && ec_sig > 0L && (is.na(ec_main) || ec_main == 0L)) {
        as.integer(128L + ec_sig)
      } else {
        ec_main
      }
    }

    key <- paste0(base_id, "_", cid)
    if (is.null(records[[key]])) {
      records[[key]] <- list(
        slurm_job_id = base_id,
        chunk_id = cid,
        state = state,
        elapsed_sec = elapsed_sec,
        peak_rss_mb = rss_mb,
        exit_code = exit_code
      )
    } else {
      cur <- records[[key]]
      if (is_substep) {
        if (!is.na(rss_mb)) {
          cur$peak_rss_mb <- if (is.na(cur$peak_rss_mb)) rss_mb else max(cur$peak_rss_mb, rss_mb)
        }
        if (is.na(cur$elapsed_sec) && !is.na(elapsed_sec)) {
          cur$elapsed_sec <- elapsed_sec
        }
      } else {
        cur$state <- state
        if (!is.na(elapsed_sec)) cur$elapsed_sec <- elapsed_sec
        if (!is.na(rss_mb)) {
          cur$peak_rss_mb <- if (is.na(cur$peak_rss_mb)) rss_mb else max(cur$peak_rss_mb, rss_mb)
        }
        if (!is.na(exit_code)) cur$exit_code <- exit_code
      }
      records[[key]] <- cur
    }
  }

  if (length(records) == 0L) return(empty)
  rows <- lapply(records, function(r) {
    tibble::tibble(
      slurm_job_id = r$slurm_job_id,
      chunk_id = as.integer(r$chunk_id),
      state = r$state,
      elapsed_sec = as.numeric(r$elapsed_sec),
      peak_rss_mb = as.numeric(r$peak_rss_mb),
      exit_code = as.integer(r$exit_code)
    )
  })
  out <- do.call(rbind, rows)
  out[order(out$slurm_job_id, out$chunk_id), , drop = FALSE]
}

#' Build a SLURM `scancel` Command String
#'
#' Constructs a `scancel` command targeting either an entire SLURM job or
#' specific array task indices (`<job_id>_<chunk_id>`).
#'
#' @param slurm_job_id Character or integer SLURM job ID.
#' @param chunks Optional integer vector of specific array task indices to
#'   cancel.
#'
#' @return Character scalar `scancel` command.
#' @export
#' @examples
#' build_scancel_command("482910")
#' build_scancel_command("482910", chunks = c(2, 5))
build_scancel_command <- function(slurm_job_id, chunks = NULL) {
  jid <- sp_assert_safe_slurm_job_id(slurm_job_id, arg = "slurm_job_id", allow_dry_run = FALSE)
  if (is.null(chunks)) {
    return(paste("scancel", jid))
  }
  checkmate::assert_integerish(chunks, lower = 1L, min.len = 1L)
  targets <- paste0(jid, "_", sort(unique(as.integer(chunks))))
  paste("scancel", paste(targets, collapse = " "))
}

#' Production SSH/SLURM Scheduler Backend
#'
#' Orchestrates remote SLURM array jobs over SSH/SCP with zero dependency on
#' ZeroMQ or open worker ports. Stages self-contained bundles (`payload.rds`,
#' `chunks.rds`, standalone `worker.R`, and `submit.sbatch`), submits array jobs
#' with `sbatch --parsable`, reconciles live `squeue` and `sacct` telemetry,
#' performs surgical retries of failed array indices with optional `--mem` /
#' `--time` scaling, and retrieves completed checkpoints via `scp`.
#'
#' Accepts an injectable `command_runner` callback (defaulting to
#' `processx::run`) and `dry_run = TRUE` mode so every SSH/SLURM workflow can be
#' verified offline in contract and snapshot tests.
#'
#' @export
#' @examples
#' ssh <- SlurmSshBackend$new(host = "hpc.example.edu", user = "researcher", dry_run = TRUE)
#' print(ssh)
#' unlink(ssh$local_stage_dir, recursive = TRUE)
SlurmSshBackend <- R6::R6Class(
  classname = "SlurmSshBackend",
  inherit = SlurmBackend,
  public = list(
    #' @field name Backend identifier (`"slurm_ssh"`).
    name = "slurm_ssh",
    #' @field host Remote SLURM login node hostname.
    host = NULL,
    #' @field user Optional SSH username.
    user = NULL,
    #' @field remote_dir Base directory on the remote cluster for job workspaces.
    remote_dir = NULL,
    #' @field local_stage_dir Local staging directory for job bundles and retrieved artifacts.
    local_stage_dir = NULL,
    #' @field port SSH port (default `22L`).
    port = 22L,
    #' @field ssh_key Optional SSH private key path.
    ssh_key = NULL,
    #' @field ssh_options Optional extra SSH/SCP flags.
    ssh_options = character(),
    #' @field partition Optional default SLURM partition.
    partition = NULL,
    #' @field account Optional default SLURM account.
    account = NULL,
    #' @field qos Optional default SLURM QOS.
    qos = NULL,
    #' @field container_sif Optional default remote Apptainer `.sif` path.
    container_sif = NULL,
    #' @field container_binds Optional Apptainer `--bind` mounts.
    container_binds = character(),
    #' @field modules Optional HPC environment modules loaded in `sbatch`.
    modules = character(),
    #' @field dry_run Logical; if `TRUE`, stages bundles locally and records commands without executing SSH/SCP.
    dry_run = FALSE,
    #' @field ssh_max_retries Non-negative integer transient SSH/SCP retry limit (default `2L`).
    ssh_max_retries = 2L,
    #' @field ssh_retry_base_sec Base delay in seconds for bounded exponential SSH backoff (default `0.5`).
    ssh_retry_base_sec = 0.5,
    #' @field ssh_retry_max_sec Maximum backoff delay cap in seconds (default `8.0`).
    ssh_retry_max_sec = 8.0,
    #' @field command_runner Function `(cmd, args)` returning `list(status, stdout, stderr)`.
    command_runner = NULL,

    #' @description Create a new `SlurmSshBackend`.
    #' @param host Remote SLURM cluster hostname.
    #' @param user Optional SSH username.
    #' @param remote_dir Base remote workspace directory. Default `"~/slurmpilot_jobs"`.
    #' @param local_stage_dir Local staging directory. Defaults to a temporary directory.
    #' @param port SSH port integer. Default `22L`.
    #' @param ssh_key Optional private SSH key path.
    #' @param ssh_options Optional extra SSH options.
    #' @param partition Optional default SLURM `--partition`.
    #' @param account Optional default SLURM `--account`.
    #' @param qos Optional default SLURM `--qos`.
    #' @param container_sif Optional remote path to Apptainer `.sif` image.
    #' @param container_binds Optional character vector of Apptainer bind mounts.
    #' @param modules Optional character vector of HPC modules to load.
    #' @param dry_run Logical; record commands without making network calls. Default `FALSE`.
    #' @param ssh_max_retries Non-negative integer retries on transient SSH/SCP transport errors. Default `2L`.
    #' @param ssh_retry_base_sec Base backoff delay in seconds. Default `0.5`.
    #' @param ssh_retry_max_sec Maximum backoff delay cap in seconds. Default `8.0`.
    #' @param command_runner Optional runner `function(cmd, args)` overriding `processx::run`.
    #' @return Invisibly returns the initialized `SlurmSshBackend` object.
    initialize = function(
      host,
      user = NULL,
      remote_dir = "~/slurmpilot_jobs",
      local_stage_dir = NULL,
      port = 22L,
      ssh_key = NULL,
      ssh_options = character(),
      partition = NULL,
      account = NULL,
      qos = NULL,
      container_sif = NULL,
      container_binds = character(),
      modules = character(),
      dry_run = FALSE,
      ssh_max_retries = 2L,
      ssh_retry_base_sec = 0.5,
      ssh_retry_max_sec = 8.0,
      command_runner = NULL
    ) {
      sp_assert_safe_ssh_host(host, arg = "host")
      if (!is.null(user)) sp_assert_safe_ssh_user(user, arg = "user")
      sp_assert_safe_path(remote_dir, arg = "remote_dir", allow_tilde = TRUE, allow_relative = FALSE)
      checkmate::assert_int(port, lower = 1L, upper = 65535L)
      if (!is.null(ssh_key)) {
        sp_assert_safe_path(ssh_key, arg = "ssh_key", allow_tilde = TRUE, allow_relative = TRUE, allow_spaces = TRUE)
      }
      sp_assert_safe_ssh_options(ssh_options, arg = "ssh_options")
      if (!is.null(partition)) sp_assert_safe_slurm_token(partition, arg = "partition")
      if (!is.null(account)) sp_assert_safe_slurm_token(account, arg = "account")
      if (!is.null(qos)) sp_assert_safe_slurm_token(qos, arg = "qos")
      if (!is.null(container_sif)) {
        sp_assert_safe_path(container_sif, arg = "container_sif", allow_tilde = FALSE, allow_relative = FALSE)
      }
      sp_assert_safe_apptainer_bind(container_binds, arg = "container_binds")
      sp_assert_safe_module_name(modules, arg = "modules")
      checkmate::assert_flag(dry_run)
      checkmate::assert_int(ssh_max_retries, lower = 0L, upper = 10L)
      checkmate::assert_number(ssh_retry_base_sec, lower = 0, finite = TRUE)
      checkmate::assert_number(ssh_retry_max_sec, lower = 0, finite = TRUE)
      if (!is.null(command_runner)) checkmate::assert_function(command_runner)

      self$host <- host
      self$user <- user
      self$remote_dir <- sub("/+$", "", remote_dir)
      if (is.null(local_stage_dir)) {
        local_stage_dir <- tempfile("slurmpilot_ssh_")
      }
      dir.create(local_stage_dir, recursive = TRUE, showWarnings = FALSE)
      self$local_stage_dir <- normalizePath(local_stage_dir, winslash = "/", mustWork = FALSE)
      self$port <- as.integer(port)
      self$ssh_key <- ssh_key
      self$ssh_options <- ssh_options
      self$partition <- partition
      self$account <- account
      self$qos <- qos
      self$container_sif <- container_sif
      self$container_binds <- container_binds
      self$modules <- modules
      self$dry_run <- dry_run
      self$ssh_max_retries <- as.integer(ssh_max_retries)
      self$ssh_retry_base_sec <- ssh_retry_base_sec
      self$ssh_retry_max_sec <- ssh_retry_max_sec
      self$command_runner <- command_runner %||% function(cmd, args) {
        processx::run(command = cmd, args = args, error_on_status = FALSE)
      }
      invisible(self)
    },

    #' @description Stage and submit a SLURM array job over SSH/SCP.
    #' @param job_spec A `slurmpilot_job_spec` object.
    #' @param dependency Optional SLURM `--dependency` string (e.g. `"afterok:12345"`).
    #' @param ... Unused.
    #' @return A `slurmpilot_job` handle.
    submit = function(job_spec, dependency = NULL, ...) {
      checkmate::assert_class(job_spec, "slurmpilot_job_spec")
      effective_dep <- if (!is.null(dependency)) dependency else job_spec$dependency
      if (!is.null(effective_dep)) {
        sp_assert_safe_slurm_dependency(effective_dep, arg = "dependency", allow_dry_run = isTRUE(self$dry_run))
        job_spec$dependency <- effective_dep
      }

      # Apply backend defaults for partition/account/qos if unset on resources
      res <- job_spec$resources
      if (is.null(res$partition) && !is.null(self$partition)) res$partition <- self$partition
      if (is.null(res$account) && !is.null(self$account)) res$account <- self$account
      if (is.null(res$qos) && !is.null(self$qos)) res$qos <- self$qos
      res$slurm_flags <- as_slurm_flags(res)
      job_spec$resources <- res

      job_id <- sp_generate_id("slurm")
      local_job_dir <- file.path(self$local_stage_dir, job_id)
      remote_job_dir <- paste0(self$remote_dir, "/", job_id)

      staged <- sp_stage_job_bundle(
        local_job_dir = local_job_dir,
        job_spec = job_spec,
        sbatch_work_dir = remote_job_dir,
        container_sif = self$container_sif,
        container_binds = self$container_binds,
        modules = self$modules
      )

      mkdir_cmd <- sprintf(
        "mkdir -p %s %s %s",
        sp_sh_quote_path(paste0(remote_job_dir, "/logs")),
        sp_sh_quote_path(paste0(remote_job_dir, "/results")),
        sp_sh_quote_path(paste0(remote_job_dir, "/status"))
      )
      stage_files <- c(
        staged$payload_path,
        staged$chunks_rds_path,
        staged$chunks_json_path,
        staged$worker_path,
        staged$sbatch_path
      )
      sbatch_cmd <- sprintf("sbatch --parsable %s", sp_sh_quote_path(paste0(remote_job_dir, "/submit.sbatch")))

      if (isTRUE(self$dry_run)) {
        dry_cmds <- list(
          mkdir = list(cmd = "ssh", args = private$ssh_args(mkdir_cmd)),
          scp = list(cmd = "scp", args = private$scp_args(stage_files, paste0(private$target(), ":", remote_job_dir, "/"))),
          sbatch = list(cmd = "ssh", args = private$ssh_args(sbatch_cmd))
        )
        slurm_id <- "DRY_RUN"
      } else {
        private$exec_ssh(mkdir_cmd)
        private$exec_scp(stage_files, paste0(private$target(), ":", remote_job_dir, "/"))
        sb_res <- private$exec_ssh(sbatch_cmd)
        slurm_id <- parse_sbatch_output(sb_res$stdout)
        dry_cmds <- NULL
      }

      n_chunks <- res$n_chunks
      chunk_map <- tibble::tibble(
        chunk_id = seq_len(n_chunks),
        n_tasks = res$chunks$n_tasks,
        slurm_job_id = rep(slurm_id, n_chunks),
        attempt = rep(1L, n_chunks)
      )

      private$jobs[[job_id]] <- list(
        job_id = job_id,
        job_name = job_spec$name,
        local_dir = local_job_dir,
        remote_dir = remote_job_dir,
        resources = res,
        job_spec = job_spec,
        slurm_ids = slurm_id,
        chunk_map = chunk_map,
        dry_run_commands = dry_cmds
      )

      job <- new_slurmpilot_job(
        job_id = job_id,
        job_name = job_spec$name,
        backend = self,
        resources = res,
        local_dir = local_job_dir,
        remote_dir = remote_job_dir,
        scheduler_ids = slurm_id,
        spec = job_spec,
        meta = list(dry_run_commands = dry_cmds)
      )
      job
    },

    #' @description Query `squeue` and `sacct` over SSH and reconcile chunk states.
    #' @param job A `slurmpilot_job` handle.
    #' @return A `slurmpilot_status` object.
    status = function(job) {
      checkmate::assert_class(job, "slurmpilot_job")
      rec <- private$get_job_record(job$job_id)

      if (isTRUE(self$dry_run)) {
        cm <- rec$chunk_map
        chunks_tbl <- tibble::tibble(
          chunk_id = cm$chunk_id,
          n_tasks = cm$n_tasks,
          state = rep("PENDING", nrow(cm)),
          attempt = cm$attempt,
          worker_id = paste0(cm$slurm_job_id, "_", cm$chunk_id),
          started_at = NA_character_,
          finished_at = NA_character_,
          wall_sec = NA_real_,
          peak_rss_mb = NA_real_,
          exit_code = NA_integer_,
          error_message = NA_character_,
          checkpoint_exists = FALSE
        )
        return(sp_build_status(rec$job_id, rec$job_name, self$name, chunks_tbl))
      }

      safe_ids <- vapply(
        unique(rec$slurm_ids),
        sp_assert_safe_slurm_job_id,
        character(1L),
        arg = "slurm_ids",
        USE.NAMES = FALSE
      )
      id_csv <- paste(safe_ids, collapse = ",")
      sq_cmd <- sprintf("squeue -j %s -h -o '%%i|%%T|%%M|%%N|%%r'", id_csv)
      sa_cmd <- sprintf("sacct -j %s -n -P --format=JobID,State,Elapsed,MaxRSS,ExitCode", id_csv)

      sq_res <- private$exec_ssh(sq_cmd, allow_error = TRUE)
      sa_res <- private$exec_ssh(sa_cmd, allow_error = TRUE)

      sq_tbl <- if (identical(sq_res$status, 0L)) parse_squeue_output(sq_res$stdout) else parse_squeue_output("")
      sa_tbl <- if (identical(sa_res$status, 0L)) parse_sacct_output(sa_res$stdout) else parse_sacct_output("")

      cm <- rec$chunk_map
      rows <- lapply(seq_len(nrow(cm)), function(i) {
        cid <- cm$chunk_id[[i]]
        sjid <- cm$slurm_job_id[[i]]

        sq_hit <- sq_tbl[sq_tbl$slurm_job_id == sjid & sq_tbl$chunk_id == cid, , drop = FALSE]
        sa_hit <- sa_tbl[sa_tbl$slurm_job_id == sjid & sa_tbl$chunk_id == cid, , drop = FALSE]

        state <- "PENDING"
        wall_sec <- NA_real_
        peak_rss <- NA_real_
        exit_code <- NA_integer_
        err_msg <- NA_character_

        if (nrow(sq_hit) > 0L) {
          state <- sq_hit$state[[1L]]
          wall_sec <- sq_hit$elapsed_sec[[1L]]
          if (!is.na(sq_hit$reason[[1L]]) && !(sq_hit$reason[[1L]] %in% c("None", ""))) {
            err_msg <- sq_hit$reason[[1L]]
          }
        } else if (nrow(sa_hit) > 0L) {
          state <- sa_hit$state[[1L]]
          wall_sec <- sa_hit$elapsed_sec[[1L]]
          peak_rss <- sa_hit$peak_rss_mb[[1L]]
          exit_code <- sa_hit$exit_code[[1L]]
          if (state %in% sp_retryable_states()) {
            err_msg <- sprintf("SLURM state %s (exit %s)", state, if (is.na(exit_code)) "?" else exit_code)
          }
        }

        tibble::tibble(
          chunk_id = as.integer(cid),
          n_tasks = as.integer(cm$n_tasks[[i]]),
          state = state,
          attempt = as.integer(cm$attempt[[i]]),
          worker_id = paste0(sjid, "_", cid),
          started_at = NA_character_,
          finished_at = NA_character_,
          wall_sec = wall_sec,
          peak_rss_mb = peak_rss,
          exit_code = exit_code,
          error_message = err_msg,
          checkpoint_exists = (state == "COMPLETED")
        )
      })

      chunks_tbl <- do.call(rbind, rows)
      sp_build_status(
        job_id = rec$job_id,
        job_name = rec$job_name,
        backend_name = self$name,
        chunks_tbl = chunks_tbl,
        extra = list(slurm_ids = rec$slurm_ids)
      )
    },

    #' @description Surgically resubmit only failed/OOM/timeout/cancelled array indices.
    #' @param job A `slurmpilot_job` handle.
    #' @param chunks Optional integer vector of array indices to retry.
    #' @param resources Optional updated `slurmpilot_resources` spec.
    #' @return Updated `slurmpilot_job` handle.
    retry = function(job, chunks = NULL, resources = NULL) {
      checkmate::assert_class(job, "slurmpilot_job")
      rec <- private$get_job_record(job$job_id)

      if (!is.null(resources)) {
        checkmate::assert_class(resources, "slurmpilot_resources")
        rec$resources <- resources
        job$resources <- resources
      }

      if (is.null(chunks)) {
        st <- self$status(job)
        chunks <- st$chunks$chunk_id[st$chunks$state %in% sp_retryable_states()]
      } else {
        checkmate::assert_integerish(chunks, lower = 1L, upper = rec$resources$n_chunks, min.len = 1L)
        chunks <- sort(unique(as.integer(chunks)))
      }

      if (length(chunks) == 0L) {
        cli::cli_inform("Job {job$job_id}: no retryable chunks found.")
        return(job)
      }

      next_attempt <- max(rec$chunk_map$attempt[rec$chunk_map$chunk_id %in% chunks]) + 1L
      retry_filename <- sprintf("retry_%d.sbatch", next_attempt)
      local_retry_path <- file.path(rec$local_dir, retry_filename)
      remote_retry_path <- paste0(rec$remote_dir, "/", retry_filename)

      effective_sif <- rec$job_spec$container_sif %||% self$container_sif
      effective_binds <- unique(c(self$container_binds, rec$job_spec$container_binds %||% character()))
      effective_modules <- unique(c(self$modules, rec$job_spec$modules))
      render_sbatch_script(
        job_name = paste0(rec$job_name, "_r", next_attempt),
        resources = rec$resources,
        work_dir = rec$remote_dir,
        worker_script = "worker.R",
        array_indices = chunks,
        attempt = next_attempt,
        container_sif = effective_sif,
        container_binds = effective_binds,
        modules = effective_modules,
        env_vars = rec$job_spec$env_vars,
        output_path = local_retry_path
      )

      sbatch_cmd <- sprintf("sbatch --parsable %s", sp_sh_quote_path(remote_retry_path))

      if (isTRUE(self$dry_run)) {
        new_slurm_id <- paste0("DRY_RUN_R", next_attempt)
      } else {
        private$exec_scp(local_retry_path, paste0(private$target(), ":", remote_retry_path))
        sb_res <- private$exec_ssh(sbatch_cmd)
        new_slurm_id <- parse_sbatch_output(sb_res$stdout)
      }

      idx_rows <- rec$chunk_map$chunk_id %in% chunks
      rec$chunk_map$slurm_job_id[idx_rows] <- new_slurm_id
      rec$chunk_map$attempt[idx_rows] <- as.integer(rec$chunk_map$attempt[idx_rows] + 1L)
      rec$slurm_ids <- unique(c(rec$slurm_ids, new_slurm_id))

      private$jobs[[job$job_id]] <- rec
      job$scheduler_ids <- rec$slurm_ids
      job
    },

    #' @description Cancel active SLURM array job(s) or targeted chunk indices via `scancel`.
    #' @param job A `slurmpilot_job` handle.
    #' @param chunks Optional integer vector of chunk IDs to cancel.
    #' @return Latest `slurmpilot_status` invisibly.
    cancel = function(job, chunks = NULL) {
      checkmate::assert_class(job, "slurmpilot_job")
      rec <- private$get_job_record(job$job_id)

      if (isTRUE(self$dry_run)) {
        return(invisible(self$status(job)))
      }

      if (is.null(chunks)) {
        for (sjid in unique(rec$slurm_ids)) {
          cmd <- build_scancel_command(sjid)
          private$exec_ssh(cmd)
        }
      } else {
        checkmate::assert_integerish(chunks, lower = 1L, upper = rec$resources$n_chunks, min.len = 1L)
        sub_map <- rec$chunk_map[rec$chunk_map$chunk_id %in% chunks, , drop = FALSE]
        for (sjid in unique(sub_map$slurm_job_id)) {
          cids <- sub_map$chunk_id[sub_map$slurm_job_id == sjid]
          cmd <- build_scancel_command(sjid, chunks = cids)
          private$exec_ssh(cmd)
        }
      }

      invisible(self$status(job))
    },

    #' @description Retrieve remote stdout/stderr logs via SSH.
    #' @param job A `slurmpilot_job` handle.
    #' @param chunk_id Optional integer chunk ID.
    #' @return Named list of log records (`chunk_id`, `stdout`, `stderr`).
    logs = function(job, chunk_id = NULL) {
      checkmate::assert_class(job, "slurmpilot_job")
      rec <- private$get_job_record(job$job_id)
      cids <- if (is.null(chunk_id)) {
        seq_len(rec$resources$n_chunks)
      } else {
        checkmate::assert_int(chunk_id, lower = 1L, upper = rec$resources$n_chunks)
        as.integer(chunk_id)
      }

      out <- lapply(cids, function(cid) {
        if (isTRUE(self$dry_run)) {
          return(list(chunk_id = cid, stdout = "", stderr = ""))
        }
        out_p <- paste0(rec$remote_dir, "/logs/chunk_", cid, ".out")
        err_p <- paste0(rec$remote_dir, "/logs/chunk_", cid, ".err")
        o_res <- private$exec_ssh(sprintf("cat %s 2>/dev/null || true", sp_sh_quote_path(out_p)), allow_error = TRUE)
        e_res <- private$exec_ssh(sprintf("cat %s 2>/dev/null || true", sp_sh_quote_path(err_p)), allow_error = TRUE)
        list(chunk_id = cid, stdout = o_res$stdout %||% "", stderr = e_res$stdout %||% "")
      })
      names(out) <- paste0("chunk_", cids)
      out
    },

    #' @description Retrieve remote chunk checkpoints via SCP and collect ordered task results.
    #' @param job A `slurmpilot_job` handle.
    #' @param simplify Logical; simplify homogeneous scalar or data-frame results.
    #' @param allow_partial Logical; allow collecting incomplete results.
    #' @return Ordered list (or simplified vector/tibble) of task results.
    collect = function(job, simplify = FALSE, allow_partial = FALSE) {
      checkmate::assert_class(job, "slurmpilot_job")
      rec <- private$get_job_record(job$job_id)

      if (!isTRUE(self$dry_run)) {
        remote_results <- paste0(private$target(), ":", rec$remote_dir, "/results/.")
        local_results_dir <- file.path(rec$local_dir, "results")
        dir.create(local_results_dir, recursive = TRUE, showWarnings = FALSE)
        private$exec_scp(remote_results, local_results_dir, recursive = TRUE)
      }

      sp_collect_checkpoints(
        work_dir = rec$local_dir,
        resources = rec$resources,
        simplify = simplify,
        allow_partial = allow_partial
      )
    },

    #' @description Print concise summary of the SSH/SLURM backend.
    #' @return Invisibly returns `self`.
    print = function() {
      cli::cli_inform(
        "<{.cls SlurmSshBackend}> target={private$target()}, remote_dir={.path {self$remote_dir}}, dry_run={self$dry_run}"
      )
      invisible(self)
    }
  ),
  private = list(
    jobs = list(),

    target = function() {
      if (!is.null(self$user)) paste0(self$user, "@", self$host) else self$host
    },

    get_job_record = function(job_id) {
      sp_assert_safe_id(job_id, arg = "job_id")
      rec <- private$jobs[[job_id]]
      if (is.null(rec)) {
        cli::cli_abort("Unknown SLURM SSH job ID: {.val {job_id}}.")
      }
      rec
    },

    ssh_args = function(remote_cmd) {
      build_ssh_args(
        host = self$host,
        user = self$user,
        port = self$port,
        ssh_key = self$ssh_key,
        ssh_options = self$ssh_options,
        remote_cmd = remote_cmd
      )
    },

    scp_args = function(src, dest, recursive = FALSE) {
      build_scp_args(
        src = src,
        dest = dest,
        port = self$port,
        ssh_key = self$ssh_key,
        ssh_options = self$ssh_options,
        recursive = recursive
      )
    },

    is_transient_ssh_error = function(res) {
      status <- suppressWarnings(as.integer(res$status %||% 1L))
      if (identical(status, 0L)) return(FALSE)
      err <- as.character(res$stderr %||% "")
      # Never retry permanent authentication or permission errors
      if (grepl("Permission denied|Authentication failed|Host key verification failed|No such file", err, ignore.case = TRUE)) {
        return(FALSE)
      }
      identical(status, 255L) || grepl(
        "Connection reset|Broken pipe|Connection timed out|Temporary failure|kex_exchange_identification|ssh_exchange_identification|Connection closed|Operation timed out",
        err,
        ignore.case = TRUE
      )
    },

    run_with_backoff = function(cmd, args) {
      max_tries <- 1L + as.integer(self$ssh_max_retries %||% 0L)
      res <- NULL
      for (attempt in seq_len(max_tries)) {
        res <- self$command_runner(cmd, args)
        if (identical(as.integer(res$status %||% 1L), 0L)) {
          return(res)
        }
        if (attempt < max_tries && private$is_transient_ssh_error(res)) {
          delay <- min(self$ssh_retry_max_sec, self$ssh_retry_base_sec * (2^(attempt - 1L)))
          if (delay > 0) Sys.sleep(delay)
          next
        }
        break
      }
      res
    },

    exec_ssh = function(remote_cmd, allow_error = FALSE) {
      args <- private$ssh_args(remote_cmd)
      res <- private$run_with_backoff("ssh", args)
      if (!isTRUE(allow_error) && !identical(as.integer(res$status), 0L)) {
        cli::cli_abort(c(
          "SSH command failed (exit {res$status}): {.code {remote_cmd}}",
          "x" = "{res$stderr}"
        ))
      }
      res
    },

    exec_scp = function(src, dest, recursive = FALSE) {
      args <- private$scp_args(src, dest, recursive = recursive)
      res <- private$run_with_backoff("scp", args)
      if (!identical(as.integer(res$status), 0L)) {
        cli::cli_abort(c(
          "SCP transfer failed (exit {res$status}) -> {.val {dest}}",
          "x" = "{res$stderr}"
        ))
      }
      res
    }
  )
)

#' Create an SSH/SLURM Scheduler Backend
#'
#' Convenience constructor wrapping [SlurmSshBackend]`$new(...)`.
#'
#' @param host Remote SLURM cluster hostname.
#' @param user Optional SSH username.
#' @param remote_dir Base remote workspace directory. Default `"~/slurmpilot_jobs"`.
#' @param local_stage_dir Local staging directory. Defaults to a temporary directory.
#' @param port SSH port integer. Default `22L`.
#' @param ssh_key Optional private SSH key path.
#' @param ssh_options Optional extra SSH options.
#' @param partition Optional default SLURM `--partition`.
#' @param account Optional default SLURM `--account`.
#' @param qos Optional default SLURM `--qos`.
#' @param container_sif Optional remote path to Apptainer `.sif` image.
#' @param container_binds Optional character vector of Apptainer bind mounts.
#' @param modules Optional character vector of HPC modules to load.
#' @param dry_run Logical; record commands without making network calls. Default `FALSE`.
#' @param ssh_max_retries Non-negative integer retries on transient SSH/SCP transport errors. Default `2L`.
#' @param ssh_retry_base_sec Base backoff delay in seconds. Default `0.5`.
#' @param ssh_retry_max_sec Maximum backoff delay cap in seconds. Default `8.0`.
#' @param command_runner Optional runner `function(cmd, args)` overriding `processx::run`.
#' @return A [SlurmSshBackend] R6 object.
#' @export
#' @examples
#' ssh_be <- slurm_ssh_backend(host = "hpc.example.edu", user = "researcher", dry_run = TRUE)
#' print(ssh_be)
#' unlink(ssh_be$local_stage_dir, recursive = TRUE)
slurm_ssh_backend <- function(
  host,
  user = NULL,
  remote_dir = "~/slurmpilot_jobs",
  local_stage_dir = NULL,
  port = 22L,
  ssh_key = NULL,
  ssh_options = character(),
  partition = NULL,
  account = NULL,
  qos = NULL,
  container_sif = NULL,
  container_binds = character(),
  modules = character(),
  dry_run = FALSE,
  ssh_max_retries = 2L,
  ssh_retry_base_sec = 0.5,
  ssh_retry_max_sec = 8.0,
  command_runner = NULL
) {
  SlurmSshBackend$new(
    host = host,
    user = user,
    remote_dir = remote_dir,
    local_stage_dir = local_stage_dir,
    port = port,
    ssh_key = ssh_key,
    ssh_options = ssh_options,
    partition = partition,
    account = account,
    qos = qos,
    container_sif = container_sif,
    container_binds = container_binds,
    modules = modules,
    dry_run = dry_run,
    ssh_max_retries = ssh_max_retries,
    ssh_retry_base_sec = ssh_retry_base_sec,
    ssh_retry_max_sec = ssh_retry_max_sec,
    command_runner = command_runner
  )
}
