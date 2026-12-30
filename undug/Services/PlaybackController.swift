import AVFoundation
import Foundation
import Observation

@Observable
final class PlaybackController {
    var isPlaying = false
    var currentTrackID: String?
    var progress: Double = 0
    var duration: Double = 30
    var activeSeconds: Double = 0
    var failed = false

    private let audioQueue = DispatchQueue(label: "app.undug.playback")
    private var player: AVAudioPlayer?
    private var progressTimer: DispatchSourceTimer?
    private var lastTick: Date?
    private var generation = 0
    private let intentLock = NSLock()
    private var shouldPlay = false

    init() {}

    func play(track: Track, url: URL?) {
        if currentTrackID == track.id {
            resume()
            return
        }
        generation += 1
        let token = generation
        setWantsPlayback(true)
        currentTrackID = track.id
        failed = false
        activeSeconds = 0
        progress = 0
        isPlaying = false
        duration = Double(track.durationSeconds)
        guard let url else {
            failed = true
            setWantsPlayback(false)
            return
        }
        audioQueue.async { [weak self] in
            guard let self else { return }
            self.stopPlayerLocked()
            self.activateSession()
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                self.player = player
                let started = self.wantsPlayback() ? player.play() : false
                let length = player.duration > 0 ? player.duration : Double(track.durationSeconds)
                if started {
                    self.startProgressTimerLocked()
                }
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.duration = length
                    self.isPlaying = started && self.wantsPlayback()
                    self.failed = self.wantsPlayback() && !started
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.failed = true
                    self.isPlaying = false
                    self.setWantsPlayback(false)
                }
            }
        }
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
                self.progress = value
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
            let started = player.play()
            if started {
                self.startProgressTimerLocked()
            }
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.isPlaying = started && self.wantsPlayback()
            }
        }
    }

    func stop(resetProgress: Bool) {
        generation += 1
        setWantsPlayback(false)
        isPlaying = false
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
            self.progress = finished ? 1 : nextProgress
            if added > 0 {
                self.activeSeconds += added
            }
            if finished {
                self.isPlaying = false
                self.setWantsPlayback(false)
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
        guard let player, player.duration > 0 else { return 0 }
        return min(1, player.currentTime / player.duration)
    }
}
