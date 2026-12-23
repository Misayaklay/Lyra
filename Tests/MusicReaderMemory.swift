import Foundation

@main enum MusicReaderMemory {
    private static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(capacity)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        precondition(result == KERN_SUCCESS)
        return Int64(info.phys_footprint)
    }

    private static func checkFraming(_ sample: Playback) throws {
        // A long title spans multiple reads. Follow it with a malformed
        // record, two states in the same write, and a truncated EOF.
        let pipe = Pipe()
        let title = String(repeating: "晴天", count: 8192)
        let long = Song(title: title, artist: "", album: "", duration: 269)
        let encoder = JSONEncoder()
        let line = try encoder.encode(sample) + Data([10])
        let batch = try encoder.encode(Playback(song: long)) + Data("\n?\n".utf8)
            + line + line + Data("{".utf8)
        DispatchQueue.global().async {
            pipe.fileHandleForWriting.write(batch)
            pipe.fileHandleForWriting.closeFile()
        }
        var songs: [Song?] = []
        MusicReader.consume(pipe.fileHandleForReading) { songs.append($0.song) }
        precondition(songs == [long, sample.song, sample.song])
    }

    static func main() throws {
        // A regression that loses a frame must fail instead of blocking CI.
        alarm(60)
        defer { alarm(0) }
        let song = Song(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 269)
        let sample = Playback(song: song, position: 42, playing: true)
        try checkFraming(sample)
        let frame = try JSONEncoder().encode(sample) + Data([10])
        let pipe = Pipe()
        let output = pipe.fileHandleForWriting
        // Write only after the previous frame was read. Each sample forces a
        // separate Foundation read, without a producer queue or timer.
        func send() {
            let bytes = frame.withUnsafeBytes { Darwin.write(output.fileDescriptor, $0.baseAddress, $0.count) }
            precondition(bytes == frame.count)
        }
        let warmup = 128, runs = Int(CommandLine.arguments.dropFirst().first ?? "") ?? 8192
        precondition(runs > 0)
        var received = 0, start: Int64 = 0, growth: Int64 = 0
        send()
        MusicReader.consume(pipe.fileHandleForReading) { state in
            precondition(state.song == song && state.position == 42 && state.playing)
            received += 1
            if received == warmup { start = footprint() }
            if received == warmup + runs {
                // Measure *before* EOF drains any outer autorelease pool.
                growth = footprint() - start
                output.closeFile()
            } else {
                send()
            }
        }
        precondition(received == warmup + runs)
        print("MusicReader: \(runs) reads, footprint delta \(growth) bytes")
        if growth > 8 * 1024 * 1024 { exit(1) }
    }
}
