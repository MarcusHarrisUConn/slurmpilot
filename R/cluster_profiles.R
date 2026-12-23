# Built-in SLURM cluster profiles, GPU/GRES validation, and cost/carbon estimation

sp_cluster_profile_registry <- function() {
  list(
    generic_cpu = list(
      name = "generic_cpu",
      label = "Generic CPU Compute Node",
      partition = "general",
      max_mem_mb = 262144L,
      max_time_minutes = 4320,
      max_cpus = 64L,
      max_array_size = 1000L,
      max_gpus = 0L,
      gres = NULL,
      cost_per_cpu_hour = 0.04,
      cost_per_gpu_hour = 0,
      cpu_watts = 10,
      gpu_watts = 0,
      co2_grams_per_kwh = 380,
      pue = 1.2
    ),
    gpu_a100 = list(
      name = "gpu_a100",
      label = "NVIDIA A100 80GB GPU Node",
      partition = "gpu",
      max_mem_mb = 524288L,
      max_time_minutes = 2880,
      max_cpus = 32L,
      max_array_size = 256L,
      max_gpus = 4L,
      gres = "gpu:a100:1",
      cost_per_cpu_hour = 0.05,
      cost_per_gpu_hour = 1.60,
      cpu_watts = 10,
      gpu_watts = 400,
      co2_grams_per_kwh = 380,
      pue = 1.2
    ),
    gpu_h100 = list(
      name = "gpu_h100",
      label = "NVIDIA H100 80GB GPU Node",
      partition = "gpu-h100",
      max_mem_mb = 1048576L,
      max_time_minutes = 1440,
      max_cpus = 64L,
      max_array_size = 128L,
      max_gpus = 8L,
      gres = "gpu:h100:1",
      cost_per_cpu_hour = 0.06,
      cost_per_gpu_hour = 3.20,
      cpu_watts = 12,
      gpu_watts = 700,
      co2_grams_per_kwh = 380,
      pue = 1.2
    ),
    high_mem = list(
      name = "high_mem",
      label = "High-Memory Large-RAM Node",
      partition = "highmem",
      max_mem_mb = 1572864L,
      max_time_minutes = 10080,
      max_cpus = 64L,
      max_array_size = 200L,
      max_gpus = 0L,
      gres = NULL,
      cost_per_cpu_hour = 0.09,
      cost_per_gpu_hour = 0,
      cpu_watts = 14,
      gpu_watts = 0,
      co2_grams_per_kwh = 380,
      pue = 1.2
    ),
    short_dev = list(
      name = "short_dev",
      label = "Short Interactive / Dev Partition",
      partition = "dev",
      max_mem_mb = 32768L,
      max_time_minutes = 120,
      max_cpus = 8L,
      max_array_size = 100L,
      max_gpus = 0L,
      gres = NULL,
      cost_per_cpu_hour = 0.03,
      cost_per_gpu_hour = 0,
      cpu_watts = 9,
      gpu_watts = 0,
      co2_grams_per_kwh = 380,
      pue = 1.2
    )
  )
}

#' Construct a Validated SLURM Cluster Hardware Profile
#'
#' Creates a `slurmpilot_cluster_profile` object describing partition defaults,
#' hardware ceilings (`max_mem_mb`, `max_time_minutes`, `max_cpus`,
#' `max_array_size`, `max_gpus`), default generic resource requests (`gres`,
#' e.g. `"gpu:a100:1"`), hourly compute pricing, and electrical carbon
#' intensity (`co2_grams_per_kwh`). Pass a profile to [resource_spec()],
#' [estimate_resources()], [slurm_cost_estimate()], or [as_targets_resources()]
#' to inherit partition/GPU defaults and enforce cluster ceilings automatically.
#'
#' @param name Built-in profile preset: `"generic_cpu"` (default),
#'   `"gpu_a100"`, `"gpu_h100"`, `"high_mem"`, or `"short_dev"`.
#' @param partition Optional override for SLURM `--partition`.
#' @param max_mem_mb Optional positive integer ceiling on per-task memory in MB.
#' @param max_time_minutes Optional positive numeric ceiling on per-task
#'   walltime in minutes.
#' @param max_cpus Optional positive integer ceiling on `--cpus-per-task`.
#' @param max_array_size Optional positive integer ceiling on SLURM array
#'   indices (`MaxArraySize`).
#' @param max_gpus Optional non-negative integer ceiling on GPUs per task.
#' @param gres Optional SLURM `--gres` string (e.g. `"gpu:a100:1"`). Pass `""`
#'   to clear a preset default `gres`.
#' @param cost_per_cpu_hour Optional non-negative numeric USD rate per CPU-hour.
#' @param cost_per_gpu_hour Optional non-negative numeric USD rate per GPU-hour.
#' @param co2_grams_per_kwh Optional non-negative numeric grid carbon intensity
#'   in grams of CO2e per kWh (default `380`).
#' @param cpu_watts Optional non-negative numeric power draw in watts per CPU
#'   core.
#' @param gpu_watts Optional non-negative numeric power draw in watts per GPU.
#' @param pue Optional numeric data center Power Usage Effectiveness multiplier
#'   (`>= 1.0`, default `1.2`).
#'
#' @return An S3 object of class `"slurmpilot_cluster_profile"`.
#' @seealso [list_cluster_profiles()], [slurm_cost_estimate()],
#'   [resource_spec()], [estimate_resources()]
#' @export
#' @examples
#' prof <- cluster_profile("gpu_a100")
#' print(prof)
#' custom <- cluster_profile("generic_cpu", partition = "stat_lab", co2_grams_per_kwh = 120)
#' custom$partition
cluster_profile <- function(
  name = c("generic_cpu", "gpu_a100", "gpu_h100", "high_mem", "short_dev"),
  partition = NULL,
  max_mem_mb = NULL,
  max_time_minutes = NULL,
  max_cpus = NULL,
  max_array_size = NULL,
  max_gpus = NULL,
  gres = NULL,
  cost_per_cpu_hour = NULL,
  cost_per_gpu_hour = NULL,
  co2_grams_per_kwh = NULL,
  cpu_watts = NULL,
  gpu_watts = NULL,
  pue = NULL
) {
  name <- match.arg(name)
  base <- sp_cluster_profile_registry()[[name]]

  if (!is.null(partition)) {
    sp_assert_safe_slurm_token(partition, arg = "partition")
    base$partition <- partition
  }
  if (!is.null(max_mem_mb)) {
    checkmate::assert_number(max_mem_mb, lower = 16, finite = TRUE)
    base$max_mem_mb <- as.integer(ceiling(max_mem_mb))
  }
  if (!is.null(max_time_minutes)) {
    checkmate::assert_number(max_time_minutes, lower = 1 / 60, finite = TRUE)
    base$max_time_minutes <- as.numeric(max_time_minutes)
  }
  if (!is.null(max_cpus)) {
    checkmate::assert_int(max_cpus, lower = 1L)
    base$max_cpus <- as.integer(max_cpus)
  }
  if (!is.null(max_array_size)) {
    checkmate::assert_int(max_array_size, lower = 1L)
    base$max_array_size <- as.integer(max_array_size)
  }
  if (!is.null(max_gpus)) {
    checkmate::assert_int(max_gpus, lower = 0L)
    base$max_gpus <- as.integer(max_gpus)
  }
  if (!is.null(gres)) {
    checkmate::assert_string(gres)
    if (!nzchar(gres)) {
      base$gres <- NULL
    } else {
      sp_assert_safe_slurm_gres(gres, arg = "gres")
      base$gres <- gres
      n_g <- sp_parse_gres_gpu_count(gres)
      if (n_g > base$max_gpus) {
        base$max_gpus <- as.integer(n_g)
      }
    }
  }
  if (!is.null(cost_per_cpu_hour)) {
    checkmate::assert_number(cost_per_cpu_hour, lower = 0, finite = TRUE)
    base$cost_per_cpu_hour <- as.numeric(cost_per_cpu_hour)
  }
  if (!is.null(cost_per_gpu_hour)) {
    checkmate::assert_number(cost_per_gpu_hour, lower = 0, finite = TRUE)
    base$cost_per_gpu_hour <- as.numeric(cost_per_gpu_hour)
  }
  if (!is.null(co2_grams_per_kwh)) {
    checkmate::assert_number(co2_grams_per_kwh, lower = 0, finite = TRUE)
    base$co2_grams_per_kwh <- as.numeric(co2_grams_per_kwh)
  }
  if (!is.null(cpu_watts)) {
    checkmate::assert_number(cpu_watts, lower = 0, finite = TRUE)
    base$cpu_watts <- as.numeric(cpu_watts)
  }
  if (!is.null(gpu_watts)) {
    checkmate::assert_number(gpu_watts, lower = 0, finite = TRUE)
    base$gpu_watts <- as.numeric(gpu_watts)
  }
  if (!is.null(pue)) {
    checkmate::assert_number(pue, lower = 1.0, finite = TRUE)
    base$pue <- as.numeric(pue)
  }

  structure(base, class = "slurmpilot_cluster_profile")
}

#' List Built-In SLURM Cluster Profiles
#'
#' Returns a summary tibble of all built-in cluster hardware profiles supported
#' by [cluster_profile()].
#'
#' @return A [tibble::tibble()] with one row per built-in profile.
#' @seealso [cluster_profile()], [slurm_cost_estimate()]
#' @export
#' @examples
#' list_cluster_profiles()
list_cluster_profiles <- function() {
  reg <- sp_cluster_profile_registry()
  rows <- lapply(reg, function(p) {
    tibble::tibble(
      name = p$name,
      label = p$label,
      partition = p$partition,
      max_mem_mb = as.integer(p$max_mem_mb),
      max_time_minutes = as.numeric(p$max_time_minutes),
      max_cpus = as.integer(p$max_cpus),
      max_array_size = as.integer(p$max_array_size),
      max_gpus = as.integer(p$max_gpus),
      gres = if (is.null(p$gres)) NA_character_ else p$gres,
      cost_per_cpu_hour = as.numeric(p$cost_per_cpu_hour),
      cost_per_gpu_hour = as.numeric(p$cost_per_gpu_hour),
      co2_grams_per_kwh = as.numeric(p$co2_grams_per_kwh)
    )
  })
  do.call(rbind, rows)
}

sp_resolve_cluster_profile <- function(profile) {
  if (is.null(profile)) {
    return(NULL)
  }
  if (inherits(profile, "slurmpilot_cluster_profile")) {
    return(profile)
  }
  if (is.character(profile) && length(profile) == 1L && !is.na(profile)) {
    return(cluster_profile(profile))
  }
  cli::cli_abort(
    "{.arg profile} must be NULL, a profile name string, or a {.cls slurmpilot_cluster_profile} object."
  )
}

sp_build_gres_with_gpu_count <- function(base_gres, gpus_per_task) {
  n_g <- as.integer(gpus_per_task)
  if (n_g <= 0L) {
    return(NULL)
  }
  if (!is.null(base_gres) && nzchar(base_gres)) {
    items <- strsplit(base_gres, ",", fixed = TRUE)[[1L]]
    updated <- FALSE
    for (i in seq_along(items)) {
      parts <- strsplit(trimws(items[[i]]), ":", fixed = TRUE)[[1L]]
      if (length(parts) >= 1L && tolower(parts[[1L]]) == "gpu") {
        if (length(parts) >= 3L) {
          parts[[length(parts)]] <- as.character(n_g)
          items[[i]] <- paste(parts, collapse = ":")
        } else if (length(parts) == 2L && grepl("^[0-9]+$", parts[[2L]])) {
          items[[i]] <- paste0("gpu:", n_g)
        } else if (length(parts) == 2L) {
          items[[i]] <- paste0(parts[[1L]], ":", parts[[2L]], ":", n_g)
        } else {
          items[[i]] <- paste0("gpu:", n_g)
        }
        updated <- TRUE
        break
      }
    }
    if (updated) {
      return(paste(items, collapse = ","))
    }
    return(paste0(base_gres, ",gpu:", n_g))
  }
  paste0("gpu:", n_g)
}

sp_validate_against_profile <- function(resources, profile) {
  if (is.null(profile)) {
    return(invisible(TRUE))
  }
  violations <- character(0L)
  if (resources$mem_mb > profile$max_mem_mb) {
    violations <- c(
      violations,
      sprintf(
        "Requested memory %d MB (%s) exceeds profile '%s' ceiling of %d MB (%s).",
        resources$mem_mb, resources$mem_slurm, profile$name,
        profile$max_mem_mb, format_slurm_mem(profile$max_mem_mb)
      )
    )
  }
  req_min <- resources$time_sec / 60
  if (req_min > profile$max_time_minutes + 1e-9) {
    violations <- c(
      violations,
      sprintf(
        "Requested walltime %.1f min (%s) exceeds profile '%s' ceiling of %.1f min.",
        req_min, resources$time_slurm, profile$name, profile$max_time_minutes
      )
    )
  }
  if (resources$cpus_per_task > profile$max_cpus) {
    violations <- c(
      violations,
      sprintf(
        "Requested cpus_per_task (%d) exceeds profile '%s' ceiling of %d.",
        resources$cpus_per_task, profile$name, profile$max_cpus
      )
    )
  }
  if (resources$n_chunks > profile$max_array_size) {
    violations <- c(
      violations,
      sprintf(
        "Requested array size (%d chunks) exceeds profile '%s' MaxArraySize ceiling of %d.",
        resources$n_chunks, profile$name, profile$max_array_size
      )
    )
  }
  req_gpus <- as.integer(resources$gpus_per_task %||% 0L)
  if (req_gpus > profile$max_gpus) {
    violations <- c(
      violations,
      sprintf(
        "Requested GPUs per task (%d) exceeds profile '%s' ceiling of %d.",
        req_gpus, profile$name, profile$max_gpus
      )
    )
  }
  if (length(violations) > 0L) {
    bullets <- stats::setNames(
      vapply(seq_along(violations), function(i) paste0("{violations[[", i, "]]}"), character(1L)),
      rep("x", length(violations))
    )
    cli::cli_abort(c(
      "Resource specification violates limits of cluster profile {.val {profile$name}}:",
      bullets,
      "i" = "Adjust chunking/limits or select a larger profile via {.fn cluster_profile}."
    ))
  }
  invisible(TRUE)
}

#' Estimate Compute Footprint, USD Cost, and Carbon Emissions for a SLURM Plan
#'
#' Projects total CPU-hours, GPU-hours, wallclock queue footprint, dollar cost,
#' energy consumption (kWh), and greenhouse-gas emissions (grams of CO2e) for a
#' `slurmpilot_resources` plan under a specified [cluster_profile()]. When
#' `resources` originates from [estimate_resources()], expected cost and carbon
#' use the empirical micro-pilot expected chunk runtime while also reporting
#' upper-bound ceiling values if every chunk runs until `--time`.
#'
#' @param resources A `slurmpilot_resources` object from [resource_spec()] or
#'   [estimate_resources()].
#' @param profile A `slurmpilot_cluster_profile` object or profile preset name
#'   string. Default `cluster_profile("generic_cpu")`.
#' @param utilization Numeric fraction in `(0, 1]` representing expected fraction
#'   of `--time` consumed when `resources` is manual (without pilot runtime
#'   estimates). Default `1.0`.
#'
#' @return An S3 object of class `"slurmpilot_cost_estimate"` containing
#'   `profile`, `n_chunks`, `cpus_per_task`, `gpus_per_task`, `gres`,
#'   `expected_cpu_hours`, `max_cpu_hours`, `expected_gpu_hours`,
#'   `max_gpu_hours`, `wallclock_footprint_hours`, `estimated_usd`, `max_usd`,
#'   `energy_kwh`, `max_energy_kwh`, `co2e_grams`, and `max_co2e_grams`.
#' @seealso [cluster_profile()], [list_cluster_profiles()],
#'   [estimate_resources()], [resource_spec()]
#' @export
#' @examples
#' res <- resource_spec(
#'   n_tasks = 80L, chunk_size = 10L, mem_mb = 4096,
#'   time_minutes = 30, cpus_per_task = 2L
#' )
#' slurm_cost_estimate(res, profile = cluster_profile("generic_cpu"))
#' gpu_res <- resource_spec(
#'   n_tasks = 16L, chunk_size = 4L, mem_mb = 16384,
#'   time_minutes = 60, profile = "gpu_a100"
#' )
#' slurm_cost_estimate(gpu_res, profile = "gpu_a100")
slurm_cost_estimate <- function(
  resources,
  profile = cluster_profile("generic_cpu"),
  utilization = 1.0
) {
  checkmate::assert_class(resources, "slurmpilot_resources")
  prof <- sp_resolve_cluster_profile(profile)
  checkmate::assert_number(utilization, lower = 1e-4, upper = 1.0, finite = TRUE)

  n_chunks <- as.integer(resources$n_chunks)
  cpus <- as.integer(resources$cpus_per_task)
  gpus <- as.integer(resources$gpus_per_task %||% sp_parse_gres_gpu_count(resources$gres))
  max_chunk_hr <- as.numeric(resources$time_sec) / 3600

  exp_chunk_sec <- resources$estimates$expected_chunk_sec %||% NULL
  exp_chunk_hr <- if (!is.null(exp_chunk_sec) && is.finite(exp_chunk_sec) && exp_chunk_sec > 0) {
    min(max_chunk_hr, as.numeric(exp_chunk_sec) / 3600)
  } else {
    max_chunk_hr * utilization
  }

  max_cpu_hr <- n_chunks * cpus * max_chunk_hr
  exp_cpu_hr <- n_chunks * cpus * exp_chunk_hr
  max_gpu_hr <- n_chunks * gpus * max_chunk_hr
  exp_gpu_hr <- n_chunks * gpus * exp_chunk_hr

  conc <- resources$max_concurrent %||% n_chunks
  waves <- ceiling(n_chunks / max(1L, as.integer(conc)))
  wallclock_hr <- waves * exp_chunk_hr

  est_usd <- exp_cpu_hr * prof$cost_per_cpu_hour + exp_gpu_hr * prof$cost_per_gpu_hour
  max_usd <- max_cpu_hr * prof$cost_per_cpu_hour + max_gpu_hr * prof$cost_per_gpu_hour

  pue <- prof$pue %||% 1.2
  energy_kwh <- ((exp_cpu_hr * prof$cpu_watts + exp_gpu_hr * prof$gpu_watts) / 1000) * pue
  max_energy_kwh <- ((max_cpu_hr * prof$cpu_watts + max_gpu_hr * prof$gpu_watts) / 1000) * pue
  co2e_g <- energy_kwh * prof$co2_grams_per_kwh
  max_co2e_g <- max_energy_kwh * prof$co2_grams_per_kwh

  structure(
    list(
      profile = prof$name,
      partition = resources$partition %||% prof$partition,
      n_chunks = n_chunks,
      cpus_per_task = cpus,
      gpus_per_task = gpus,
      gres = resources$gres,
      expected_cpu_hours = exp_cpu_hr,
      max_cpu_hours = max_cpu_hr,
      expected_gpu_hours = exp_gpu_hr,
      max_gpu_hours = max_gpu_hr,
      wallclock_footprint_hours = wallclock_hr,
      estimated_usd = est_usd,
      max_usd = max_usd,
      energy_kwh = energy_kwh,
      max_energy_kwh = max_energy_kwh,
      co2e_grams = co2e_g,
      max_co2e_grams = max_co2e_g,
      co2_grams_per_kwh = prof$co2_grams_per_kwh
    ),
    class = "slurmpilot_cost_estimate"
  )
}

#' @export
print.slurmpilot_cluster_profile <- function(x, ...) {
  cli::cli_h3("slurmpilot Cluster Profile: {x$name} ({x$label})")
  gres_str <- if (is.null(x$gres)) "none (CPU only)" else x$gres
  cli::cli_bullets(c(
    "*" = "Partition: {x$partition} | Max array: {x$max_array_size} | Default GRES: {gres_str}",
    "*" = "Ceilings: {format_slurm_mem(x$max_mem_mb)} RAM, {x$max_time_minutes} min walltime, {x$max_cpus} CPUs, {x$max_gpus} GPUs",
    "*" = "Rates: ${sprintf('%.3f', x$cost_per_cpu_hour)}/CPU-hr, ${sprintf('%.2f', x$cost_per_gpu_hour)}/GPU-hr | Grid carbon: {x$co2_grams_per_kwh} gCO2e/kWh"
  ))
  invisible(x)
}

#' @export
print.slurmpilot_cost_estimate <- function(x, ...) {
  cli::cli_h3("slurmpilot Compute Cost & Carbon Estimate [{x$profile}]")
  gpu_line <- if (x$gpus_per_task > 0L) {
    sprintf("%.2f expected (%.2f max) GPU-hours [%s]", x$expected_gpu_hours, x$max_gpu_hours, x$gres %||% paste0("gpu:", x$gpus_per_task))
  } else {
    "0 GPU-hours (CPU only)"
  }
  cli::cli_bullets(c(
    "*" = "Footprint: {x$n_chunks} chunk(s) x {x$cpus_per_task} CPU(s) | Wallclock waves: {sprintf('%.2f hr', x$wallclock_footprint_hours)}",
    "*" = "Compute: {sprintf('%.2f expected (%.2f max) CPU-hours', x$expected_cpu_hours, x$max_cpu_hours)} | {gpu_line}",
    "*" = "Estimated cost: ${sprintf('%.2f', x$estimated_usd)} USD (ceiling ${sprintf('%.2f', x$max_usd)})",
    "*" = "Estimated emissions: {sprintf('%.1f g CO2e', x$co2e_grams)} ({sprintf('%.3f kWh', x$energy_kwh)} @ {x$co2_grams_per_kwh} g/kWh; ceiling {sprintf('%.1f g', x$max_co2e_grams)})"
  ))
  invisible(x)
}
