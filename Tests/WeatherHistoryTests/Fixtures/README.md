Answers recorded from Open-Meteo on 2026-12-17, at latitude 39.74, longitude -104.99, with
`hourly=pressure_msl,temperature_2m,relative_humidity_2m,dew_point_2m,apparent_temperature,precipitation,cloud_cover,wind_speed_10m,wind_gusts_10m&temperature_unit=celsius&wind_speed_unit=kmh&precipitation_unit=mm&timezone=GMT`:

- `forecast-2026-12-14.json`: the forecast API, `start_date=2026-12-14&end_date=2026-12-15`.
- `archive-2026-06-01.json`: the historical archive, `start_date=2026-06-01&end_date=2026-06-01`.
- `forecast-2026-12-14-missing-hours.json`: the forecast answer above with values set to `null`, as
  the source writes an hour it has no value for: the pressure at 03:00 and 04:00 on 2026-12-14, the
  temperature and apparent temperature at 05:00, the wind gusts at 06:00, and every value but the
  pressure at 07:00.
- `forecast-ahead-2026-12-17.json`: made by hand in the shape of the forecast API's answer to the
  forecast service's request (`forecast_days=7`), cut to the first six hours of 2026-12-17, with the
  pressure at 03:00 set to `null`.
- `forecast-past-day-2026-12-17.json`: made by hand in the shape of the forecast API's answer to the
  forecast service's request (`forecast_days=7&past_days=1`), cut to the six hours from 21:00 on
  2026-12-16 to 02:00 on 2026-12-17, so it crosses midnight GMT; its hours of 2026-12-17 are
  `forecast-ahead-2026-12-17.json`'s.
