Answers recorded from Open-Meteo on 2026-12-16, at latitude 39.74, longitude -104.99, with
`hourly=pressure_msl&timezone=GMT`:

- `forecast-2026-12-14.json`: the forecast API, `start_date=2026-12-14&end_date=2026-12-15`.
- `archive-2026-06-01.json`: the historical archive, `start_date=2026-06-01&end_date=2026-06-01`.
- `forecast-2026-12-14-missing-hours.json`: the forecast answer above with the pressure at 03:00
  and 04:00 on 2026-12-14 set to `null`, as the source writes an hour it has no value for.
