import AVFoundation
import Observation
import Speech

@MainActor @Observable
final class Dictation {
  private var run = UUID()
  private var engine: AVAudioEngine?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var recognition: SFSpeechRecognitionTask?
  private(set) var listening = false

  func start(update: @escaping (String) -> Void, failure: @escaping (String) -> Void) {
    guard !listening else { return }
    let id = UUID()
    run = id
    listening = true
    Task {
      let permission = await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
      }
      guard run == id else { return }
      guard permission == .authorized, await AVAudioApplication.requestRecordPermission(),
        let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition,
        recognizer.isAvailable
      else {
        if run == id {
          stop()
          failure(
            String(
              localized:
                "Allow microphone and speech access and use a language with on-device dictation."))
        }
        return
      }
      guard run == id else { return }
      do {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement)
        try audio.setActive(true)
        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
          throw NSError(domain: "Microphone", code: 1)
        }
        let buffer = SFSpeechAudioBufferRecognitionRequest()
        buffer.requiresOnDeviceRecognition = true
        request = buffer
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { samples, _ in
          buffer.append(samples)
        }
        recognition = recognizer.recognitionTask(with: buffer) { [weak self] result, error in
          let text = result?.bestTranscription.formattedString
          let finished = result?.isFinal == true
          Task { @MainActor in
            guard let self, self.run == id else { return }
            if let text { update(text) }
            if let error { failure(error.localizedDescription) }
            if finished || error != nil { self.stop() }
          }
        }
        try engine.start()
      } catch {
        stop()
        failure(error.localizedDescription)
      }
    }
  }

  func stop() {
    guard listening else { return }
    run = UUID()
    listening = false
    engine?.stop()
    if request != nil { engine?.inputNode.removeTap(onBus: 0) }
    engine = nil
    request?.endAudio()
    request = nil
    recognition?.cancel()
    recognition = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
