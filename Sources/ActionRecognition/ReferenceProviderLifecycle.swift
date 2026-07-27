actor ReferenceProviderLifecycle {
    private var isShutDown = false

    func requireActive() throws(ActionRecognitionError) {
        guard !isShutDown else { throw .providerUnavailable }
    }

    func shutdown() {
        isShutDown = true
    }
}
