# Sources/IntentSupport

- What SiriIntents and WatchSiriIntents share, holding no intent and no AppIntents type, as those must be in the one module the build reads (outside the umbrella): IntentGate (Container.intentGate, .cached), which every intent waits at until its app has registered its stores and opens it;
- SpokenTime, a past time as Siri says it ("yesterday at 3:44 PM");
- SpokenPressure, the pressure, its trend and its 3-hour change in the person's unit as Siri says them;
- and WeatherAge, "The newest weather is 5 hours old." once it is over 3 hours old, in days from two on
