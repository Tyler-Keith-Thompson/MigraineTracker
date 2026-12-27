# ``MigraineTracker``

<One sentence on what the package is.>

## Overview

<A paragraph on the package's shape: its value types, its errors, how its modules divide.>

`import MigraineTracker` imports every module. Each module also has its own documentation and can be
imported on its own.

```swift
import Afluent
import DependencyInjection
import MigraineTracker

let reading = PressureReading(
    pressure: Measurement(value: 101.325, unit: .kilopascals),
    timestamp: .now,
    source: .barometer
)
try await Container.pressureHistoryStore().append([reading]).execute()
```

## Topics

### Modules

- ``/BarometerService``
- ``/Onboarding``
- ``/OptionalFeatures``
- ``/PressureUnits``
- ``/PressureTrend``
- ``/PressureHistogramModule``
- ``/CalloutPlacementModule``
- ``/PressureTimelineModule``
- ``/EnvelopeEncryption``
- ``/KeySharing``
- ``/PressureHistory``
- ``/MigraineLog``
- ``/Hunches``
- ``/CloudSync``
- ``/HealthService``
- ``/HealthTimelineModule``
- ``/MigraineLogging``
- ``/CalendarService``
- ``/WatchMovement``
- ``/TrainingSetModule``
- ``/InsightsModule``
- ``/SummaryWriting``
- ``/MigrainePrediction``
- ``/LocalNotificationsModule``
- ``/RiskQuestionModule``
- ``/RiskWords``
- ``/MigraineRiskService``
- ``/LocationService``
- ``/WeatherHistory``
- ``/AirQualityHistory``
- ``/HistoryBackfill``
- ``/WatchTransfer``
- ``/SharingRecord``
- ``/UsageAnalytics``
- ``/PostHogFlags``
- ``/RemoteLogging``
- ``/CrashReporting``
- ``/Telemetry``
- ``/TelemetryExport``
- ``/Announcements``
- ``/WatchHomeFeature``
- ``/PressureWidgetFeature``
- ``/SampleData``
- ``/UsageAnalyticsDrawer``
- ``/CrashReportingDrawer``
- ``/SiriIntents``
- ``/WatchSiriIntents``
- ``/IntentSupport``
