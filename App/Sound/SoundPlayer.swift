import AVFoundation
import ChessCore

/// Move sounds, synthesised at launch so no audio files (and licences) are needed.
final class SoundPlayer {
  static let shared = SoundPlayer()

  enum Effect: CaseIterable {
    case move, capture, castle, check, gameEnd
  }

  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private var buffers: [Effect: AVAudioPCMBuffer] = [:]
  private var configured = false

  private init() {}

  func play(for move: PlayedMove, status: GameStatus) {
    if status.isOver {
      play(.gameEnd)
    } else if move.givesCheck {
      play(.check)
    } else if move.isCastle {
      play(.castle)
    } else if move.captured != nil {
      play(.capture)
    } else {
      play(.move)
    }
  }

  func play(_ effect: Effect) {
    guard UserDefaults.standard.bool(forKey: AppSettings.Key.soundEnabled) else { return }
    configureIfNeeded()
    guard let buffer = buffers[effect] else { return }
    if !engine.isRunning {
      try? engine.start()
    }
    player.scheduleBuffer(buffer, at: nil, options: .interrupts)
    if !player.isPlaying {
      player.play()
    }
  }

  private func configureIfNeeded() {
    guard !configured else { return }
    configured = true
    // Ambient: respects the silent switch and mixes with music.
    try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)

    let synth = Synth(format: format)
    let rendered: [Effect: AVAudioPCMBuffer?] = [
      .move: synth.render(duration: 0.09) { t in synth.knock(t, pitch: 320, gain: 0.55) },
      .capture: synth.render(duration: 0.14) { t in
        synth.knock(t, pitch: 240, gain: 0.6) + synth.knock(t - 0.012, pitch: 180, gain: 0.45)
      },
      .castle: synth.render(duration: 0.22) { t in
        synth.knock(t, pitch: 320, gain: 0.5) + synth.knock(t - 0.1, pitch: 300, gain: 0.5)
      },
      .check: synth.render(duration: 0.25) { t in
        synth.knock(t, pitch: 320, gain: 0.45) + synth.tone(t - 0.02, frequency: 880, decay: 0.07, gain: 0.25)
      },
      .gameEnd: synth.render(duration: 0.8) { t in
        synth.tone(t, frequency: 659, decay: 0.25, gain: 0.25) + synth.tone(t - 0.15, frequency: 880, decay: 0.3, gain: 0.25)
      },
    ]
    buffers = rendered.compactMapValues { $0 }
    try? engine.start()
  }
}

/// Tiny additive synthesiser for percussive "wooden" clicks and soft tones.
private struct Synth {
  let format: AVAudioFormat

  func render(duration: Double, _ sample: (Double) -> Double) -> AVAudioPCMBuffer? {
    let rate = format.sampleRate
    let frames = AVAudioFrameCount(duration * rate)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
      let channel = buffer.floatChannelData?[0]
    else { return nil }
    buffer.frameLength = frames
    for i in 0..<Int(frames) {
      let value = sample(Double(i) / rate)
      channel[i] = Float(max(-1, min(1, value)))
    }
    return buffer
  }

  /// Short noise transient plus a quickly decaying low tone.
  func knock(_ t: Double, pitch: Double, gain: Double) -> Double {
    guard t >= 0 else { return 0 }
    let body = sin(2 * .pi * pitch * t) * exp(-t / 0.018)
    let click = noise(t) * exp(-t / 0.0025)
    return gain * (0.8 * body + 0.5 * click)
  }

  func tone(_ t: Double, frequency: Double, decay: Double, gain: Double) -> Double {
    guard t >= 0 else { return 0 }
    let attack = min(1, t / 0.004)
    return gain * attack * sin(2 * .pi * frequency * t) * exp(-t / decay)
  }

  /// Deterministic pseudo-noise in -1...1.
  private func noise(_ t: Double) -> Double {
    let x = sin(t * 129_898.0 + 78.233) * 43_758.5453
    return (x - x.rounded(.down)) * 2 - 1
  }
}
