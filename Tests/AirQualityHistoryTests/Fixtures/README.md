Answers recorded from Open-Meteo's air quality API on 2026-12-18, with
`hourly=pm2_5,pm10,ozone,nitrogen_dioxide,us_aqi,alder_pollen,birch_pollen,grass_pollen,mugwort_pollen,olive_pollen,ragweed_pollen&timezone=GMT`:

- `denver-2026-12-14.json`: latitude 39.74, longitude -104.99, `start_date=2026-12-14&end_date=2026-12-15`.
  The source models no pollen in the US, so every pollen value is `null`.
- `berlin-2026-12-14.json`: latitude 52.52, longitude 13.41, `start_date=2026-12-14&end_date=2026-12-14`,
  where the pollen is modelled (all 0 in December).
- `denver-2026-12-14-missing-hours.json`: the Denver answer above with values set to `null`, as the
  source writes an hour it has no value for: the PM2.5 at 03:00 on 2026-12-14, the US AQI at 04:00,
  and every value at 05:00.
