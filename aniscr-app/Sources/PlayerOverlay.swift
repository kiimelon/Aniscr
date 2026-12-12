import AppKit

@MainActor
final class PlayerOverlay: NSView {
    let openButton = NSButton(title: "Open File…", target: nil, action: nil)
    let playButton = NSButton()
    let stopButton = NSButton()
    let seekSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    let volumeSlider = NSSlider(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)
    let muteButton = NSButton()
    let fullscreenButton = NSButton()

    private let playImage = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Play")
    private let pauseImage = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: "Pause")
    private let volumeImage = NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: "Mute")
    private let mutedImage = NSImage(systemSymbolName: "speaker.slash.fill", accessibilityDescription: "Unmute")
    private let fullImage = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: "Enter Full Screen")
    private let restoreImage = NSImage(systemSymbolName: "arrow.down.right.and.arrow.up.left", accessibilityDescription: "Exit Full Screen")
    private let time = NSTextField(labelWithString: "–:––")
    private let hint = NSTextField(labelWithString: "Drop a media file here")
    private let error = NSTextField(wrappingLabelWithString: "")
    private let empty = NSStackView()
    private let bar = NSVisualEffectView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = NSAppearance(named: .darkAqua)
        openButton.bezelStyle = .rounded
        openButton.controlSize = .large
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 13)
        empty.orientation = .vertical
        empty.alignment = .centerX
        empty.spacing = 10
        empty.addArrangedSubview(openButton)
        empty.addArrangedSubview(hint)

        bar.material = .hudWindow
        bar.blendingMode = .withinWindow
        bar.state = .active
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 10
        bar.layer?.masksToBounds = true

        configure(playButton, image: playImage)
        configure(stopButton, image: NSImage(systemSymbolName: "stop.fill", accessibilityDescription: "Stop"))
        configure(muteButton, image: volumeImage)
        configure(fullscreenButton, image: fullImage)
        time.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        time.textColor = .secondaryLabelColor
        time.alignment = .center
        time.setContentHuggingPriority(.required, for: .horizontal)
        time.setContentCompressionResistancePriority(.required, for: .horizontal)
        seekSlider.controlSize = .small
        seekSlider.isContinuous = false
        seekSlider.setAccessibilityLabel("Playback position")
        volumeSlider.controlSize = .small
        volumeSlider.isContinuous = true
        volumeSlider.setAccessibilityLabel("Volume")

        let controls = NSStackView(views: [
            playButton, stopButton, seekSlider, time, muteButton, volumeSlider, fullscreenButton,
        ])
        controls.orientation = .horizontal
        controls.spacing = 8
        controls.alignment = .centerY
        bar.addSubview(controls)
        error.alignment = .center
        error.textColor = .white
        error.maximumNumberOfLines = 2
        error.isHidden = true

        for view in [empty, bar, controls, error] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        addSubview(empty)
        addSubview(bar)
        addSubview(error)
        NSLayoutConstraint.activate([
            empty.centerXAnchor.constraint(equalTo: centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: centerYAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
            bar.heightAnchor.constraint(equalToConstant: 46),
            controls.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            controls.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -10),
            controls.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            seekSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 70),
            volumeSlider.widthAnchor.constraint(equalToConstant: 64),
            error.centerXAnchor.constraint(equalTo: centerXAnchor),
            error.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40),
            error.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -10),
        ])
        update(PlaybackState())
    }

    required init?(coder: NSCoder) { nil }

    // The video view receives input wherever there is no Aniscr control.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit is NSControl, hit !== hint, hit !== time, hit !== error { return hit }
        return nil
    }

    // OPT-005-G01: semantic UI updates.
    private struct TimeKey: Equatable {
        let idle: Bool
        let position: Int?
        let duration: Int?
    }

    private var lastTimeKey: TimeKey?

    var trackingSlider: NSSlider?

    private func clockSecond(_ seconds: Double?) -> Int? {
        guard let seconds,
              seconds.isFinite,
              seconds >= 0,
              seconds < Double(Int32.max)
        else { return nil }
        return Int(seconds)
    }

    func update(_ state: PlaybackState) {
        let active = !state.idle

        if bar.isHidden != state.idle {
            bar.isHidden = state.idle
        }

        if empty.isHidden != active {
            empty.isHidden = active
        }
        if playButton.isEnabled != active {
            playButton.isEnabled = active
        }
        if stopButton.isEnabled != active {
            stopButton.isEnabled = active
        }

        let seekEnabled = active && state.seekable
            && (state.duration ?? 0) > 0
        if seekSlider.isEnabled != seekEnabled {
            seekSlider.isEnabled = seekEnabled
        }

        let nextMaximum: Double
        if let duration = state.duration, duration > 0 {
            nextMaximum = duration
        } else {
            nextMaximum = 1
        }
        if seekSlider.maxValue != nextMaximum {
            seekSlider.maxValue = nextMaximum
        }

        let nextPosition = max(0, state.position ?? 0)
        if trackingSlider !== seekSlider,
           seekSlider.doubleValue != nextPosition {
            seekSlider.doubleValue = nextPosition
        }

        let timeKey = TimeKey(
            idle: state.idle,
            position: active ? clockSecond(state.position) : nil,
            duration: active ? clockSecond(state.duration) : nil
        )

        if lastTimeKey != timeKey {
            let nextTime = state.idle ? "–:––" :
                "\(clock(state.position)) / \(clock(state.duration))"
            if time.stringValue != nextTime {
                time.stringValue = nextTime
            }
            lastTimeKey = timeKey
        }

        if trackingSlider !== volumeSlider,
           volumeSlider.doubleValue != state.volume {
            volumeSlider.doubleValue = state.volume
        }

        setImage(state.paused || state.idle ? playImage : pauseImage, on: playButton)
        setImage(state.muted ? mutedImage : volumeImage, on: muteButton)
    }

    func setFullscreen(_ fullscreen: Bool) {
        setImage(fullscreen ? restoreImage : fullImage, on: fullscreenButton)
    }

    func showError(_ message: String?) {
        error.stringValue = message ?? ""
        error.isHidden = message == nil
    }

    private func configure(_ button: NSButton, image: NSImage?) {
        button.bezelStyle = .texturedRounded
        button.controlSize = .small
        button.imagePosition = .imageOnly
        button.widthAnchor.constraint(equalToConstant: 30).isActive = true
        setImage(image, on: button)
    }

    private func setImage(_ image: NSImage?, on button: NSButton) {
        guard button.image !== image else { return }
        button.image = image
        button.toolTip = image?.accessibilityDescription
        button.setAccessibilityLabel(image?.accessibilityDescription)
    }

    private func clock(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0, seconds < Double(Int32.max) else { return "–:––" }
        let value = Int(seconds)
        let hours = value / 3600
        let minutes = value / 60 % 60
        let remainder = value % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, remainder) }
        return String(format: "%d:%02d", minutes, remainder)
    }
}
