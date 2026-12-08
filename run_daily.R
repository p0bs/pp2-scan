# Add

cat("Start run_daily script", "\n")

is_file_unchanged <- PremPredict2::calc_unchanged(
  value_url = "https://www.football-data.co.uk/mmz4281/2627/E0.csv",
  file_local = "data/results_latest.csv"
)

force_build <- identical(Sys.getenv("FORCE_BUILD"), "true")
build <- !is_file_unchanged || force_build

cat("Is the csv unchanged? ", is_file_unchanged, "\n")

# Heartbeat: changes every run, so the repo always shows activity
writeLines(
  format(Sys.time(), tz = "UTC", usetz = TRUE),
  "data/last_checked.txt"
)

cat("Main routine", "\n")

# Main routine; only run if the csv has changed
if (build) {
  dir.create("out", showWarnings = FALSE)
  library(PremPredict2)
  n_sims <- 100000
  test_year <- 2027L

  test_teams <- get_teams(year_season_end = test_year)

  # Get data ----
  test_schedule <- get_openData_schedule(
    value_path = "https://raw.githubusercontent.com/openfootball/football.json/refs/heads/master/2026-27/en.1.json",
    table_teams = test_teams,
    value_yearEnd = test_year
  )

  test_football <- get_footballData(
    value_link = "https://www.football-data.co.uk/mmz4281/2627/E0.csv",
    table_schedule = test_schedule,
    table_teams = test_teams,
    value_yearEnd = test_year
  )

  test_previousSeasons <- get_data_previous(
    year_season_end = test_year,
    number_seasons = 2
  )

  test_results <- get_results(
    results_thisSeason = test_football,
    results_previousSeasons = test_previousSeasons
  )

  test_game_latest <- calc_game_latest(results = test_results)

  test_results_filtered <- get_results_filtered(
    results = test_results,
    index_game_latest = test_game_latest,
    lookback_rounds = 82L
  )

  test_table_current <- test_football |>
    calc_table_current()

  # Model the data ----
  test_results_BT2 <- get_results_BT2(
    results = test_results_filtered,
    teams = test_teams,
    expanded = FALSE
  )

  test_results_BT2_tri <- get_results_BT2(
    results = test_results_filtered,
    teams = test_teams,
    expanded = TRUE
  )

  test_model <- get_model(results_expanded = test_results_BT2_tri)

  # Project remaining games ----
  test_predictions <- get_predictions(
    object_model = test_model,
    results_thin = test_results_BT2
  )

  # readr::write_csv(
  #   x = test_predictions,
  #   file = "data/predictions.csv",
  #   append = FALSE
  # )

  # Simulate entire season ----
  test_simulations <- get_simulations(
    predictions = test_predictions,
    n_sims = n_sims,
    current_points = test_table_current$Points,
    current_gd = test_table_current$GD
  )

  # Importantance of next game ----
  test_games_next <- calc_games_next(
    teams = test_teams,
    predictions = test_predictions
  )

  test_scenarios <- get_scenarios(
    teams = test_teams,
    games_next = test_games_next,
    table_current = test_table_current,
    results_filtered = test_results_filtered,
    value_yearEnd = test_year,
    n_sims = n_sims,
    n_daemons = 3L
  )

  # Charts ----

  data_detail <- get_data_dotty(
    simulations = test_simulations,
    scenarios = test_scenarios,
    games_next = test_games_next,
    n_sims = n_sims,
    teams = test_teams
  )

  output_chart <- generate_chart_dotty(data_dotty = data_detail)

  ggplot2::ggsave(
    plot = output_chart,
    filename = "out/chart.svg"
  )

  output_echart <- generate_echart_dotty(data_dotty = data_detail)

  htmlwidgets::saveWidget(
    output_echart,
    "out/echart.html",
    selfcontained = TRUE
  )

  # Tables ----

  data_table <- PremPredict2::get_data_table(
    simulations = test_simulations,
    scenarios = test_scenarios,
    games_next = test_games_next,
    teams = test_teams
  )

  output_table <- generate_etable(data_table = data_table, save_html = F)

  htmlwidgets::saveWidget(
    output_table,
    "out/table.html",
    selfcontained = TRUE
  )

  reactable_to_png <- function(
    widget,
    png_file,
    zoom = 2,
    width = 1200,
    delay = 1
  ) {
    html_temp <- tempfile(fileext = ".html")

    htmlwidgets::saveWidget(widget, html_temp, selfcontained = TRUE)

    webshot2::webshot(
      html_temp,
      png_file,
      selector = ".Reactable", # crop tightly to the table
      vwidth = width,
      zoom = zoom, # 2 = retina, 3 = very crisp
      delay = delay # let React finish rendering
    )
    invisible(png_file)
  }

  options(chromote.timeout = 60) # give Chrome longer than 10s to start

  reactable_to_png(output_table, "out/table.png")

  coefficients_table <- PremPredict2::print_model_coefficients(
    object_model = test_model,
    teams = test_teams
  )

  htmlwidgets::saveWidget(
    coefficients_table,
    "out/table_coefficients.html",
    selfcontained = TRUE
  )

  cat("Get Bluesky auth", "\n")

  # Send Bluesky post ----

  user <- bskyr::bs_get_user()
  pass <- bskyr::bs_get_pass()

  auth <- bskyr::bs_auth(
    user = user,
    pass = pass
  )

  bskyr::bs_post(
    text = "Has your team's last result changed its chances in the #PremierLeague this season? And how important is their next game? Answers at https://www.p0bs.com and in the table below. \n #EPL #Football #Soccer",
    images = "out/table.png",
    images_alt = "In each cell of the table below, the large number in bold is the current chance of a season-long event happening. Of Arsenal being the winner, for example, or of Liverpool finishing in the top 5. The small numbers below it show what that chance will become if the team loses, draws or wins its next game. Below each team's name, you'll also find its opponent in this next game.",
    embed = FALSE,
    auth = auth
  )

  # Finalise ----

  cat("Finalise", "\n")

  # README.md for the repo's main page (also writes README_files/ if there are figures)
  rmarkdown::render(
    "README.Rmd",
    output_format = "github_document",
    quiet = TRUE
  )

  # Same content as a web page for github.io
  rmarkdown::render(
    "README.md",
    output_format = "html_document",
    output_file = "index.html",
    output_dir = "out",
    quiet = TRUE
  )

  file.create("out/.nojekyll")

  # Add new csv file if it is changed
  # Do this at the end of this long if statement in case anything else breaks
  if (!is_file_unchanged) {
    results_latest_data <- readr::read_csv(
      "https://www.football-data.co.uk/mmz4281/2627/E0.csv"
    )

    readr::write_csv(
      x = results_latest_data,
      file = "data/results_latest.csv"
    )
  }
}

# Tell the workflow whether to deploy (just prints when run locally)
cat(
  "build=",
  tolower(build),
  "\n",
  sep = "",
  file = Sys.getenv("GITHUB_OUTPUT"),
  append = TRUE
)
