//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

#if canImport(System)
import System
#else
import SystemPackage
#endif

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Android)
import Android
#elseif canImport(Musl)
import Musl
#elseif canImport(WinSDK)
import WinSDK
#endif

import Testing
import Foundation
#if !SUBPROCESS_SINGLE_MODULE
import TestResources
import _SubprocessCShims
#endif
@testable import Subprocess

@Suite("Subprocess Process Monitoring Unit Tests", .serialized)
struct SubprocessProcessMonitoringTests {

    init() {
        _ = globallyIgnoredSIGPIPE
        #if !os(Windows)
        _setupMonitorSignalHandler()
        #endif
    }

    private func immediateExitProcess(withExitCode code: Int) -> Configuration {
        #if os(Windows)
        return Configuration(
            executable: .name("cmd.exe"),
            arguments: ["/c", "exit \(code)"]
        )
        #else
        return Configuration(
            executable: .path("/bin/sh"),
            arguments: ["-c", "exit \(code)"]
        )
        #endif
    }

    private func longRunningProcess(withTimeOutSeconds timeout: Double? = nil) -> Configuration {
        #if os(Windows)
        let waitTime = timeout ?? 99999
        return Configuration(
            executable: .name("powershell.exe"),
            arguments: ["-Command", "Start-Sleep -Seconds \(waitTime)"]
        )
        #else
        let waitTime = timeout.map { "\($0)" } ?? "infinite"
        return Configuration(
            executable: .path("/bin/sleep"),
            arguments: [waitTime]
        )
        #endif
    }

    private func devNullInputPipe() throws -> CreatedPipe {
        #if os(Windows)
        let devnullFd: FileDescriptor = try .openDevNull(withAccessMode: .writeOnly)
        let devnull = try #require(HANDLE(bitPattern: _get_osfhandle(devnullFd.rawValue)))
        #else
        let devnull: FileDescriptor = try .openDevNull(withAccessMode: .readOnly)
        #endif
        return CreatedPipe(
            readFileDescriptor: .init(devnull, closeWhenDone: true),
            writeFileDescriptor: nil
        )
    }

    private func devNullOutputPipe() throws -> CreatedPipe {
        #if os(Windows)
        let devnullFd: FileDescriptor = try .openDevNull(withAccessMode: .writeOnly)
        let devnull = try #require(HANDLE(bitPattern: _get_osfhandle(devnullFd.rawValue)))
        #else
        let devnull: FileDescriptor = try .openDevNull(withAccessMode: .writeOnly)
        #endif
        return CreatedPipe(
            readFileDescriptor: nil,
            writeFileDescriptor: .init(devnull, closeWhenDone: true)
        )
    }

    private func withSpawnedExecution(
        config: Configuration,
        _ body: (Execution<NoInput, DiscardedOutput, DiscardedOutput>) async throws -> Void
    ) async throws {
        let spawnResult = try await config.spawn(
            withInput: self.devNullInputPipe(),
            outputPipe: self.devNullOutputPipe(),
            errorPipe: self.devNullOutputPipe()
        )
        defer {
            spawnResult.processIdentifier.close()
        }
        let execution = Execution<NoInput, DiscardedOutput, DiscardedOutput>(
            processIdentifier: spawnResult.processIdentifier,
            inputWriter: nil,
            outputStream: nil,
            errorStream: nil
        )
        try await body(execution)
    }
}

// MARK: - Basic Functionality Tests
extension SubprocessProcessMonitoringTests {
    @Test func testNormalExit() async throws {
        let config = self.immediateExitProcess(withExitCode: 0)
        try await withSpawnedExecution(config: config) { execution in
            let (monitorResult, _) = try await monitorProcessTermination(
                for: execution.processIdentifier
            )
            #expect(monitorResult.isSuccess)
        }
    }

    @Test func testExitCode() async throws {
        let config = self.immediateExitProcess(withExitCode: 42)
        try await withSpawnedExecution(config: config) { execution in
            let (monitorResult, _) = try await monitorProcessTermination(
                for: execution.processIdentifier
            )
            #expect(monitorResult == .exited(42))
        }
    }

    #if canImport(Darwin) || os(FreeBSD)
    /// Darwin and FreeBSD preserve the full `int` a child passes to `exit` and
    /// report it through `waitid`, whereas a `wait`-family wait status holds
    /// only its low 8 bits. Reading the termination status from the latter
    /// would report `.exited(0x34)` here.
    @Test(.enabled(if: perlPath != nil))
    func testExitCodeWiderThanEightBits() async throws {
        // A shell truncates its own exit status to 8 bits, so this needs an
        // interpreter that hands a wider value to `exit(3)`. Perl keeps the low
        // 16 bits.
        let result = try await run(
            .path(FilePath(try #require(perlPath))),
            arguments: ["-e", "exit 0x1234"],
            output: .discarded
        )
        #expect(result.terminationStatus == .exited(0x1234))
    }
    #endif

    #if !os(Windows)
    @Test func testExitViaSignal() async throws {
        let config = Configuration(
            executable: .name("tail"),
            arguments: ["-f", "/dev/null"]
        )
        try await withSpawnedExecution(config: config) { execution in
            // Send signal to process
            try execution.send(signal: .terminate)

            let (result, _) = try await monitorProcessTermination(
                for: execution.processIdentifier
            )
            #expect(result == .signaled(SIGTERM))
        }
    }
    #endif
}

// MARK: - Edge Cases
extension SubprocessProcessMonitoringTests {
    @Test func testAlreadyTerminatedProcess() async throws {
        let config = self.immediateExitProcess(withExitCode: 0)
        try await withSpawnedExecution(config: config) { execution in
            // Manually wait for the process to make sure it exits
            #if os(Windows)
            WaitForSingleObject(
                execution.processIdentifier.processDescriptor,
                INFINITE
            )
            #else
            var siginfo = siginfo_t()
            waitid(
                P_PID,
                id_t(execution.processIdentifier.value),
                &siginfo,
                WEXITED | WNOWAIT
            )
            #endif
            // Now make sure monitorProcessTermination() can still get the correct result
            let (monitorResult, _) = try await monitorProcessTermination(
                for: execution.processIdentifier
            )
            #expect(monitorResult == TerminationStatus.exited(0))
        }
    }

    @Test func testCanMonitorLongRunningProcess() async throws {
        let config = self.longRunningProcess(withTimeOutSeconds: 1)
        try await withSpawnedExecution(config: config) { execution in
            let (monitorResult, _) = try await monitorProcessTermination(
                for: execution.processIdentifier
            )
            #expect(monitorResult.isSuccess)
        }
    }

    @Test func testInvalidProcessIdentifier() async throws {
        #if os(Windows)
        let underlying = SubprocessError.WindowsError(win32Error: DWORD(ERROR_INVALID_PARAMETER))
        let processIdentifier = ProcessIdentifier(
            value: .max,
            processDescriptor: INVALID_HANDLE_VALUE,
            threadHandle: INVALID_HANDLE_VALUE,
            jobHandle: INVALID_HANDLE_VALUE
        )
        #elseif os(Linux) || os(Android) || os(FreeBSD) || os(OpenBSD)
        let underlying = Errno(rawValue: ECHILD)
        let processIdentifier = ProcessIdentifier(
            value: .max, processDescriptor: -1
        )
        #else
        let underlying = Errno(rawValue: ECHILD)
        let processIdentifier = ProcessIdentifier(value: .max)
        #endif

        let expectedError: SubprocessError = .failedToMonitor(withUnderlyingError: underlying)

        await #expect(throws: expectedError) {
            _ = try await monitorProcessTermination(for: processIdentifier)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func testDoesNotReapUnrelatedChildProcess() async throws {
        // Make sure we don't reap child exit status that we didn't spawn
        let child1 = self.immediateExitProcess(withExitCode: 0)
        let child2 = self.immediateExitProcess(withExitCode: 0)
        try await withSpawnedExecution(config: child1) { child1Execution in
            try await withSpawnedExecution(config: child2) { child2Execution in
                // Monitor child2, but make sure we don't reap child1's status
                let (status, _) = try await monitorProcessTermination(
                    for: child2Execution.processIdentifier
                )
                #expect(status.isSuccess)
                // Make sure we can still fetch child 1
                #if os(Windows)
                let rc = WaitForSingleObject(
                    child1Execution.processIdentifier.processDescriptor,
                    INFINITE
                )
                #expect(rc == WAIT_OBJECT_0)
                var child1Status: DWORD = 0
                let rc2 = GetExitCodeProcess(
                    child1Execution.processIdentifier.processDescriptor,
                    &child1Status
                )
                #expect(rc2 == true)
                #expect(child1Status == 0)
                #else
                var siginfo = siginfo_t()
                let rc = waitid(
                    P_PID,
                    id_t(child1Execution.processIdentifier.value),
                    &siginfo,
                    WEXITED
                )
                #expect(rc == 0)
                #expect(siginfo.si_code == CLD_EXITED)
                #expect(siginfo.si_status == 0)
                #endif
            }
        }
    }
}

// MARK: Concurrency Tests
extension SubprocessProcessMonitoringTests {
    @Test func testCanMonitorProcessConcurrently() async throws {
        let testCount = 100
        try await withThrowingTaskGroup { group in
            for _ in 0..<testCount {
                group.addTask {
                    // Sleep for different random time intervals
                    let config = self.longRunningProcess(
                        withTimeOutSeconds: Double.random(in: 0..<1.0)
                    )

                    try await withSpawnedExecution(config: config) { execution in
                        let (monitorResult, _) = try await monitorProcessTermination(
                            for: execution.processIdentifier
                        )
                        #expect(monitorResult.isSuccess)
                    }
                }
            }

            try await group.waitForAll()
        }
    }

    @Test func testCanMonitorSameProcessConcurrently() async throws {
        // Multiple tasks waiting on the *same* process must all observe its
        // termination. This is the idempotency contract of
        // waitForProcessTermination: registering the same process for
        // monitoring more than once concurrently must succeed on every
        // platform. (On Linux >= 5.4 this specifically guards against
        // double-registering the pidfd with epoll, which fails with EEXIST.)
        let waiterCount = 10
        // Keep the child alive long enough that every waiter registers
        // before it exits, so the concurrent-registration path is exercised.
        let config = self.longRunningProcess(withTimeOutSeconds: 1)
        try await withSpawnedExecution(config: config) { execution in
            try await withThrowingTaskGroup { group in
                for _ in 0..<waiterCount {
                    group.addTask {
                        // Call the monitoring primitive directly instead of
                        // monitorProcessTermination: the zombie must be reaped
                        // exactly once, so we reap only after every waiter has
                        // observed termination.
                        try await waitForProcessTermination(
                            for: execution.processIdentifier
                        )
                    }
                }

                try await group.waitForAll()
            }
            // Every waiter resumed without error; reap the process once.
            let (status, _) = try reapProcess(with: execution.processIdentifier)
            #expect(status.isSuccess)
        }
    }

    @Test func testExitSignalCoalescing() async throws {
        // Spawn many immediately exit processes in a row to trigger
        // signal coalescing. Make sure we can handle this
        let testCount = 100
        var spawnedProcesses: [ProcessIdentifier] = []

        defer {
            for pid in spawnedProcesses {
                pid.close()
            }
        }

        for _ in 0..<testCount {
            let config = self.immediateExitProcess(withExitCode: 0)
            let spawnResult = try await config.spawn(
                withInput: self.devNullInputPipe(),
                outputPipe: self.devNullOutputPipe(),
                errorPipe: self.devNullOutputPipe()
            )
            spawnedProcesses.append(spawnResult.processIdentifier)
        }

        try await withThrowingTaskGroup { group in
            for pid in spawnedProcesses {
                group.addTask {
                    let (status, _) = try await monitorProcessTermination(for: pid)
                    #expect(status.isSuccess)
                }
            }

            try await group.waitForAll()
        }
    }
}

// MARK: - Resource Usage Tests

/// Bounds here are deliberately loose. The failure mode worth catching is a
/// platform that wires `ResourceUsage` up structurally but reports zeros, so
/// these assert orders of magnitude rather than values.
extension SubprocessProcessMonitoringTests {
    /// Burns CPU in-process so `userTime` has something to report.
    private func cpuBoundProcess() -> Configuration {
        #if os(Windows)
        return Configuration(
            executable: .name("powershell.exe"),
            arguments: ["-Command", "$i = 0; while ($i -lt 3000000) { $i++ }"]
        )
        #else
        return Configuration(
            executable: .path("/bin/sh"),
            arguments: ["-c", "i=0; while [ $i -lt 300000 ]; do i=$((i+1)); done"]
        )
        #endif
    }

    /// Allocates a buffer of `bytes` by asking `dd` for it as a single block.
    /// The byte count is spelled out because `dd` suffix syntax isn't portable.
    ///
    /// The block is copied repeatedly so the buffer stays resident for a while
    /// rather than for a single copy. FreeBSD samples resident memory on clock
    /// ticks instead of tracking a high-water mark on every fault, so a child
    /// that touches its buffer once and exits can report a fraction of it.
    private func allocatingProcess(bytes: Int) -> Configuration {
        return Configuration(
            executable: .path("/bin/dd"),
            arguments: ["if=/dev/zero", "of=/dev/null", "bs=\(bytes)", "count=64"]
        )
    }

    @Test func testResourceUsageReportsCPUTime() async throws {
        let result = try await run(self.cpuBoundProcess(), output: .discarded)
        #expect(result.terminationStatus.isSuccess)
        let usage = result.resourceUsage
        // A few hundred thousand shell loop iterations cannot cost zero.
        #expect(try #require(usage.userTime) > .zero)
        #expect(try #require(usage.systemTime) >= .zero)
        #expect(try #require(usage.peakMemoryUsage) > 0)
        #if os(Windows)
        #expect(usage.minorPageFaults == nil)
        #expect(usage.majorPageFaults == nil)
        #expect(usage.voluntaryContextSwitches == nil)
        #expect(usage.involuntaryContextSwitches == nil)
        #else
        // Loading and running any executable faults pages in. Context switches
        // and major faults may legitimately be zero for a short-lived child.
        #expect(try #require(usage.minorPageFaults) > 0)
        #expect(usage.majorPageFaults != nil)
        #expect(usage.voluntaryContextSwitches != nil)
        #expect(usage.involuntaryContextSwitches != nil)
        #endif
    }

    @Test func testResourceUsageChargesOnlyCPUTimeNotWallTime() async throws {
        let result = try await run(self.longRunningProcess(withTimeOutSeconds: 1), output: .discarded)
        #expect(result.terminationStatus.isSuccess)
        // Only that it was reported, not that it is nonzero: a child that sleeps
        // is almost never on the CPU, and FreeBSD samples resident memory on
        // clock ticks, so `sleep` can legitimately report 0.
        #expect(result.resourceUsage.peakMemoryUsage != nil)
        #if !os(Windows)
        // The child slept for a second; almost none of that is its own CPU.
        //
        // Not asserted on Windows, where the only sleeper available without
        // adding a test helper is powershell.exe. Its interpreter startup costs
        // seconds of CPU on its own -- measured at 2.75s against a 1s sleep --
        // so the quantity this is checking isn't observable through it.
        // `testResourceUsageReportsCPUTime` still covers Windows CPU accounting.
        let cpuTime = try #require(result.resourceUsage.userTime) + #require(result.resourceUsage.systemTime)
        #expect(cpuTime < .milliseconds(500))
        #endif
    }

    #if !os(Windows)
    #if !os(Linux) && !os(Android)
    // Not run on Linux or Android, where `peakMemoryUsage` is documented as an
    // upper bound: the kernel carries memory accounting across `exec`, so a
    // child inherits its parent's resident size as a floor. Both children here
    // then report the test runner's own, much larger, peak. The unit scaling
    // this guards is covered independent of the kernel by
    // `testResourceUsageInterpretsRusage`.
    @Test func testResourceUsagePeakMemoryUsageScalesWithAllocation() async throws {
        let allocation = 32 * 1024 * 1024
        let small = try await run(self.allocatingProcess(bytes: 1024), output: .discarded)
        let large = try await run(self.allocatingProcess(bytes: allocation), output: .discarded)
        #expect(small.terminationStatus.isSuccess)
        #expect(large.terminationStatus.isSuccess)
        // `peakMemoryUsage` is documented in bytes on every platform. If a
        // platform's KiB-to-bytes scaling were wrong, this would be off by 1024x.
        let smallPeak = try #require(small.resourceUsage.peakMemoryUsage)
        let largePeak = try #require(large.resourceUsage.peakMemoryUsage)
        #expect(largePeak > allocation / 2)
        #expect(largePeak > smallPeak)
    }
    #endif

    @Test func testResourceUsageIsReportedForSignaledProcess() async throws {
        // The child busies itself first and then kills itself, rather than being
        // spawned idle and signaled from here, for two independent reasons:
        //
        // FreeBSD samples RSS on statclock ticks instead of tracking a
        // high-water mark on every fault, so a child killed the instant it
        // spawns reports ru_maxrss == 0. It has to run long enough to be
        // sampled at least once.
        //
        // SIGKILL cannot be trapped, so the child is guaranteed to die *from*
        // the signal. A shell sent SIGTERM may trap it and exit 128+signum
        // instead, which is what Android's mksh does.
        let config = Configuration(
            executable: .path("/bin/sh"),
            arguments: ["-c", "i=0; while [ $i -lt 200000 ]; do i=$((i+1)); done; kill -s KILL $$"]
        )
        let result = try await run(config, output: .discarded)
        #expect(result.terminationStatus == .signaled(SIGKILL))
        // A child that died on a signal is still accounted for.
        #expect(try #require(result.resourceUsage.userTime) > .zero)
        #expect(try #require(result.resourceUsage.peakMemoryUsage) > 0)
    }

    @Test func testResourceUsageInterpretsRusage() throws {
        var raw = rusage()
        raw.ru_utime.tv_sec = 2
        raw.ru_utime.tv_usec = 250_000
        raw.ru_stime.tv_sec = 0
        raw.ru_stime.tv_usec = 1
        raw.ru_maxrss = 4096
        raw.ru_minflt = 11
        raw.ru_majflt = 12
        raw.ru_nvcsw = 13
        raw.ru_nivcsw = 14
        let usage = ResourceUsage(raw)
        #expect(usage.userTime == .seconds(2) + .milliseconds(250))
        #expect(usage.systemTime == .microseconds(1))
        #if canImport(Darwin)
        #expect(usage.peakMemoryUsage == 4096)
        #else
        // Everywhere but Darwin, the kernel reports `ru_maxrss` in KiB.
        #expect(usage.peakMemoryUsage == 4096 * 1024)
        #endif
        #expect(usage.minorPageFaults == 11)
        #expect(usage.majorPageFaults == 12)
        #expect(usage.voluntaryContextSwitches == 13)
        #expect(usage.involuntaryContextSwitches == 14)
    }
    #endif

    @Test func testResourceUsageInitializerDefaultsToNotReported() {
        let usage = ResourceUsage()
        #expect(usage.userTime == nil)
        #expect(usage.systemTime == nil)
        #expect(usage.peakMemoryUsage == nil)
        #expect(usage.minorPageFaults == nil)
        #expect(usage.majorPageFaults == nil)
        #expect(usage.voluntaryContextSwitches == nil)
        #expect(usage.involuntaryContextSwitches == nil)
    }

    @Test func testExecutionResultEqualityIgnoresResourceUsage() throws {
        func makeResult(_ usage: ResourceUsage) -> ExecutionResult<Int, BytesOutput, BytesOutput> {
            ExecutionResult(
                processIdentifier: currentProcessIdentifier,
                terminationStatus: .exited(0),
                resourceUsage: usage,
                closureResult: 7,
                standardOutput: [1, 2, 3],
                standardError: []
            )
        }
        let fast = makeResult(ResourceUsage(userTime: .milliseconds(1), peakMemoryUsage: 1024))
        let slow = makeResult(ResourceUsage(userTime: .seconds(9), peakMemoryUsage: 1 << 30))
        // Two runs that produced the same results are equal, however
        // differently they performed.
        #expect(fast == slow)
        #expect(Set([fast, slow]).count == 1)
        #expect(slow.resourceUsage.userTime == .seconds(9))
    }
}

internal func monitorProcessTermination(for processIdentifier: ProcessIdentifier) async throws -> (TerminationStatus, ResourceUsage) {
    try await waitForProcessTermination(for: processIdentifier)
    return try reapProcess(with: processIdentifier)
}

#if canImport(Darwin) || os(FreeBSD)
/// The path to a Perl interpreter, or `nil` if none is installed. Darwin ships
/// one in `/usr/bin`; on FreeBSD it comes from ports, in `/usr/local/bin`.
private let perlPath: String? = ["/usr/bin/perl", "/usr/local/bin/perl"].first {
    FileManager.default.isExecutableFile(atPath: $0)
}
#endif

/// A `ProcessIdentifier` for the test process itself, for building values that
/// require one without spawning a child. Never monitored, signaled, or reaped.
private var currentProcessIdentifier: ProcessIdentifier {
    #if os(Windows)
    return ProcessIdentifier(
        value: GetCurrentProcessId(),
        processDescriptor: GetCurrentProcess(),
        threadHandle: GetCurrentThread(),
        jobHandle: INVALID_HANDLE_VALUE
    )
    #elseif canImport(Darwin)
    return ProcessIdentifier(value: getpid())
    #else
    return ProcessIdentifier(value: getpid(), processDescriptor: -1)
    #endif
}
