import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

extension FileHandle {
    // A child can exit before reading its input. Don't change SIGPIPE policy app-wide.
    func writeToPipe(_ bytes: Data) throws {
        #if canImport(Darwin)
            _ = fcntl(fileDescriptor, F_SETNOSIGPIPE, 1)
        #elseif canImport(Glibc)
            var signals = sigset_t()
            var previous = sigset_t()
            sigemptyset(&signals)
            sigaddset(&signals, SIGPIPE)
            pthread_sigmask(SIG_BLOCK, &signals, &previous)
            defer {
                var timeout = timespec()
                _ = sigtimedwait(&signals, nil, &timeout)
                pthread_sigmask(SIG_SETMASK, &previous, nil)
            }
        #endif
        try write(contentsOf: bytes)
    }
}
