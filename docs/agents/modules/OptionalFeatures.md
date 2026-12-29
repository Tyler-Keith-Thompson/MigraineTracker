# Sources/OptionalFeatures

- OptionalFeature, each feature a person can try before it is for everyone, by a stable raw value (allWeatherChart), with its title, its summary and its standing(isOn:) in words;
- OptionalFeaturePreference, a @Mockable preference (Container.optionalFeaturePreference, .cached) over UserDefaults, a key a feature (optionalFeature.<raw value>): turnedOn, turnOn(_:), turnOff(_:) and updates(), each off until turned on, never tracked, logged or sent.
- Optional features, below, says when to use one
