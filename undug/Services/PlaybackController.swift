import AVFoundation
import Foundation
import Observation

@Observable
final class PlaybackController {
    var isPlaying = false
    var currentTrackID: String?
    var progress: Double = 0
    var volume: Double = 1 {
        didSet {
            let level = Float(volume)
            audioQueue.async { [weak self] in
                self?.outputLevel = level
                self?.player?.volume = level
            }
        }
    }
    private var outputLevel: Float = 1
    var duration: Double = 30
    var activeSeconds: Double = 0
    var failed = false
    var isPrepared = false
    var onClipFinished: (() -> Void)?

    private let audioQueue = DispatchQueue(label: "app.undug.playback")
    private var player: AVAudioPlayer?
    private var prepared: [String: PreparedClip] = [:]
    private var progressTimer: DispatchSourceTimer?
    private var lastTick: Date?
    private var generation = 0
    private let intentLock = NSLock()
    private var shouldPlay = false
    private var scrubbing = false
    private var excerptStart: Double = 0
    private var clipDuration: Double = 30

    private struct PreparedClip {
        var player: AVAudioPlayer
        var start: Double
        var duration: Double
    }

    init() {}

    func observeInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let type = typeValue.flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            if type == .began {
                self.pause()
            } else if type == .ended {
                let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
                if options.contains(.shouldResume) {
                    self.resume()
                }
            }
        }
    }

    func preload(track: Track, url: URL?) {
        guard let url else { return }
        if !url.isFileURL {
            Task { @MainActor in
                if let file = await RemoteMediaCache.ensureClip(named: track.clip, remote: url.absoluteString) {
                    preload(track: track, url: file)
                }
            }
            return
        }
        let start = max(0, track.excerptStartSeconds)
        audioQueue.async { [weak self] in
            guard let self else { return }
            if self.prepared[track.id] != nil { return }
            if self.currentTrackID == track.id, self.player != nil { return }
            guard let clip = self.makePlayer(url: url, start: start) else { return }
            self.prepared[track.id] = clip
            self.trimPreparedLocked(keeping: track.id)
        }
    }

    func play(track: Track, url: URL?) {
        if currentTrackID == track.id, player != nil || isPrepared {
            setWantsPlayback(true)
            resume()
            return
        }
        load(track: track, url: url, startPlaying: true)
    }

    func toggle() {
        if isPlaying || wantsPlayback() {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        setWantsPlayback(false)
        isPlaying = false
        lastTick = nil
        audioQueue.async { [weak self] in
            guard let self else { return }
            self.player?.pause()
            let value = self.currentProgressLocked()
            DispatchQueue.main.async {
                if !self.scrubbing {
                    self.progress = value
                }
            }
        }
    }

    func resume() {
        guard currentTrackID != nil else { return }
        setWantsPlayback(true)
        let token = generation
        audioQueue.async { [weak self] in
            guard let self else { return }
            guard let player = self.player else { return }
            guard self.wantsPlayback() else { return }
            let started = player.play()
            if started {
                self.startProgressTimerLocked()
            }
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.isPlaying = started && self.wantsPlayback()
                self.isPrepared = true
            }
        }
    }

    func seek(to progress: Double) {
        let clamped = min(1, max(0, progress))
        self.progress = clamped
        let token = generation
        audioQueue.async { [weak self] in
            guard let self, let player = self.player else { return }
            let span = max(0.1, self.clipDuration - self.excerptStart)
            player.currentTime = self.excerptStart + clamped * span
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.progress = clamped
            }
        }
    }

    func setScrubbing(_ active: Bool) {
        scrubbing = active
    }

    func stop(resetProgress: Bool) {
        generation += 1
        setWantsPlayback(false)
        isPlaying = false
        isPrepared = false
        lastTick = nil
        audioQueue.async { [weak self] in
            self?.stopPlayerLocked()
        }
        if resetProgress {
            progress = 0
            activeSeconds = 0
            currentTrackID = nil
        }
    }

    private func load(track: Track, url: URL?, startPlaying: Bool) {
        generation += 1
        let token = generation
        setWantsPlayback(startPlaying)
        currentTrackID = track.id
        failed = false
        activeSeconds = 0
        progress = 0
        isPlaying = false
        isPrepared = false
        excerptStart = max(0, track.excerptStartSeconds)
        duration = Double(track.durationSeconds)
        clipDuration = Double(track.durationSeconds)
        guard let url else {
            failed = true
            setWantsPlayback(false)
            return
        }
        if !url.isFileURL {
            audioQueue.async { [weak self] in self?.stopPlayerLocked() }
            Task { @MainActor in
                let local = await RemoteMediaCache.ensureClip(named: track.clip, remote: url.absoluteString)
                guard generation == token else { return }
                load(track: track, url: local, startPlaying: wantsPlayback())
            }
            return
        }
        let start = excerptStart
        audioQueue.async { [weak self] in
            guard let self else { return }
            self.stopPlayerLocked()
            self.activateSession()
            let clip: PreparedClip?
            if let cached = self.prepared.removeValue(forKey: track.id) {
                clip = cached
            } else {
                clip = self.makePlayer(url: url, start: start)
            }
            guard let clip else {
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.failed = true
                    self.isPlaying = false
                    self.isPrepared = false
                    self.setWantsPlayback(false)
                }
                return
            }
            self.player = clip.player
            clip.player.volume = self.outputLevel
            self.excerptStart = clip.start
            self.clipDuration = clip.duration
            let shouldStart = self.wantsPlayback()
            let started = shouldStart ? clip.player.play() : false
            let span = max(0.1, clip.duration - clip.start)
            if started {
                self.startProgressTimerLocked()
            }
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.duration = span
                self.isPrepared = true
                self.isPlaying = started && self.wantsPlayback()
                self.failed = self.wantsPlayback() && !started
            }
        }
    }

    private func makePlayer(url: URL, start: Double) -> PreparedClip? {
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            let length = player.duration > 0 ? player.duration : 30
            let clamped = min(max(0, start), max(0, length - 1))
            player.currentTime = clamped
            return PreparedClip(player: player, start: clamped, duration: length)
        } catch {
            return nil
        }
    }

    private func trimPreparedLocked(keeping id: String) {
        if prepared.count <= 3 { return }
        for key in prepared.keys where key != id {
            prepared.removeValue(forKey: key)
            if prepared.count <= 2 { break }
        }
    }

    private func setWantsPlayback(_ value: Bool) {
        intentLock.lock()
        shouldPlay = value
        intentLock.unlock()
    }

    private func wantsPlayback() -> Bool {
        intentLock.lock()
        defer { intentLock.unlock() }
        return shouldPlay
    }

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func startProgressTimerLocked() {
        progressTimer?.cancel()
        lastTick = Date()
        let timer = DispatchSource.makeTimerSource(queue: audioQueue)
        timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
        timer.setEventHandler { [weak self] in
            self?.tickLocked()
        }
        timer.resume()
        progressTimer = timer
    }

    private func tickLocked() {
        guard let player else { return }
        let nextProgress = currentProgressLocked()
        let playing = player.isPlaying
        let finished = !playing && player.currentTime >= max(0, player.duration - 0.15)
        var added: Double = 0
        if playing, let lastTick {
            added = Date().timeIntervalSince(lastTick)
        }
        lastTick = Date()
        if finished {
            progressTimer?.cancel()
            progressTimer = nil
        }
        DispatchQueue.main.async {
            if !self.scrubbing {
                self.progress = finished ? 1 : nextProgress
            }
            if added > 0 {
                self.activeSeconds += added
            }
            if finished {
                self.isPlaying = false
                self.setWantsPlayback(false)
                self.onClipFinished?()
            }
        }
    }

    private func stopPlayerLocked() {
        progressTimer?.cancel()
        progressTimer = nil
        player?.stop()
        player = nil
        lastTick = nil
    }

    private func currentProgressLocked() -> Double {
        guard let player else { return 0 }
        let span = max(0.1, clipDuration - excerptStart)
        return min(1, max(0, (player.currentTime - excerptStart) / span))
    }
}
