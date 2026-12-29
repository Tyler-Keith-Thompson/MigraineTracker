# Sources/CrashReportingDrawer

- CrashReportingPlugin: the debug drawer's Send a test crash report entry, a non-fatal error "Sentry test error <ISO 8601 time>" through Container.crashReporter, held in a TestCrashReportModel whose send outlives the drawer, saying it was sent or that crash reporting is off;
- linked into debug builds only;
- outside IOS_MODULES and the umbrella, as DebugDrawer and Sentry build on the Mac, so its tests run there
