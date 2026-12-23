import OSLogClient

// OSLogClient's polling belongs to the process: one instance, set up once, that traps when it is
// used before it is set up, which the composition root does only when the build carries a token
// (and the debug drawer's console does in debug builds). So every call here first asks whether it
// was set up, and does nothing when it wasn't.
//
// Stopping takes the driver off rather than stopping the polling, which the debug drawer's console
// may share. OSLogClient pauses the polling once no driver is left (shouldPauseIfNoRegisteredDrivers,
// on by default), so in a release build, where the shipper's driver is the only one, the polling
// stops, and it starts again as the driver comes back.
/// The polling of OSLogClient's one client.
struct _LogPolling: LogPolling {
    func start(_ driver: LogDriver) async {
        guard await OSLogClient.isInitialized else { return }
        if await !OSLogClient.isDriverRegistered(withId: driver.id) {
            await OSLogClient.registerDriver(driver)
        }
        await OSLogClient.startPolling()
    }

    func stop(_ driver: LogDriver) async {
        guard await OSLogClient.isInitialized else { return }
        await OSLogClient.deregisterDriver(withId: driver.id)
    }
}
