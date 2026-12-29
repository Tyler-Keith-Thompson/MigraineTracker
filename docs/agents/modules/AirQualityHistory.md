# Sources/AirQualityHistory

- The air quality source's hourly air (Open-Meteo's air quality API, over RESTService): a @Mockable service asking for PM2.5, PM10, ozone, NO2, US AQI and six pollens at a rough location (two decimals), checking each series' unit (μg/m³ or µg/m³, USAQI, grains/m³) and length, a value or series the answer leaves out nil, an hour of nothing an empty AirQuality;
- AirQualityForecastService (@Mockable, Container.airQualityForecastService, the same transport, query, decoding, checks and AirQualityHistoryError translation): hourlyAirQualityForecast(at:from:), the air for each hour from the one holding `now` through Open-Meteo's five forecast days (forecast_days=5, GMT);
- and carrying(airQuality:) on a sequence of PressureReadings, each `.forecast` reading carrying the air of its GMT hour
