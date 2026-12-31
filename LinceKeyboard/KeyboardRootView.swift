import SwiftUI
import LinceCore

private struct LinceKeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .animation(.easeOut(duration: 0.06), value: configuration.isPressed)
    }
}

private extension View {
    /// Disables iOS 26/27 automatic Liquid Glass scroll-edge blur that otherwise obscures
    /// compact horizontal candidate bars and drawers inside keyboard extensions.
    @ViewBuilder
    func linceDisableScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}

struct KeyboardRootView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var palette: KeyboardThemePalette {
        KeyboardThemePalette.resolve(theme: viewModel.themeId, colorScheme: colorScheme)
    }

    private var roundedContainerShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 26,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 26,
            style: .continuous
        )
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Color.clear.frame(height: 4)

                CandidateOrQuickPunctBarView(viewModel: viewModel, palette: palette)
                    .frame(height: 42)

                ZStack {
                    switch viewModel.panelMode {
                    case .letters:
                        LettersKeyboardView(viewModel: viewModel, palette: palette)
                    case .numbersSymbols:
                        SymbolsKeyboardView(viewModel: viewModel, palette: palette)
                    case .emoji:
                        EmojiKeyboardView(viewModel: viewModel, palette: palette)
                    }

                    if viewModel.isExpandedCandidates {
                        ExpandedCandidateDrawer(viewModel: viewModel, palette: palette)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 212)
            }
            .frame(maxWidth: .infinity)
            .frame(height: KeyboardViewController.totalKeyboardHeight, alignment: .bottom)
            .background {
                if !palette.usesSystemGlassBackground {
                    roundedContainerShape.fill(palette.background)
                }
            }

            if !viewModel.isDeployed {
                NotDeployedOverlayView(viewModel: viewModel, palette: palette)
            }
        }
        .clipShape(roundedContainerShape)
        .animation(.easeOut(duration: 0.16), value: viewModel.isExpandedCandidates)
    }
}

// MARK: - Compact Candidate / Preedit / Quick Punctuation Bar (42pt)

private struct CandidateOrQuickPunctBarView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    private let quickPuncts = ["，", "。", "？", "！", "、", "：", "“", "”"]

    var body: some View {
        let pres = viewModel.presentation
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if pres.snapshot.isComposing {
                    HStack(spacing: 6) {
                        Text(styledPreedit(text: pres.preeditText, correctedRanges: pres.correctedRanges))
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.hintText)
                            .lineLimit(1)
                            .truncationMode(.head)
                        Spacer()
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 4)
                    .frame(height: 14)
                }

                if !pres.candidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(pres.candidates.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 {
                                    Rectangle()
                                        .fill(palette.keyText.opacity(0.12))
                                        .frame(width: 0.5, height: 16)
                                }
                                Button {
                                    viewModel.selectCandidate(at: idx)
                                } label: {
                                    Text(item.text)
                                        .font(.system(size: pres.snapshot.isComposing ? 17 : 18, weight: item.isHighlighted ? .semibold : .regular))
                                        .foregroundStyle(item.isHighlighted ? palette.accent : palette.keyText)
                                        .overlay(alignment: .bottom) {
                                            if item.isCorrection {
                                                DashedUnderline()
                                                    .stroke(
                                                        item.isHighlighted ? palette.accent : palette.keyText,
                                                        style: StrokeStyle(lineWidth: 1.3, dash: [3, 2])
                                                    )
                                                    .frame(height: 1.5)
                                                    .offset(y: 2)
                                            }
                                        }
                                        .padding(.vertical, 2)
                                        .padding(.horizontal, 8)
                                        .background(
                                            item.isHighlighted
                                                ? palette.accent.opacity(0.13)
                                                : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        )
                                }
                                .buttonStyle(LinceKeyPressStyle())
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                    .linceDisableScrollEdgeEffect()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 0) {
                        ForEach(quickPuncts, id: \.self) { sym in
                            Button {
                                viewModel.tapSymbol(sym)
                            } label: {
                                Text(sym)
                                    .font(.system(size: 17))
                                    .foregroundStyle(palette.keyText.opacity(0.85))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .buttonStyle(LinceKeyPressStyle())
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !pres.candidates.isEmpty {
                Rectangle()
                    .fill(palette.keyText.opacity(0.12))
                    .frame(width: 0.5, height: 22)

                if pres.isPredicting {
                    Button {
                        viewModel.dismissPrediction()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(palette.hintText)
                            .frame(width: 48)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(LinceKeyPressStyle())
                } else {
                    Button {
                        viewModel.toggleExpandedCandidates()
                    } label: {
                        Image(systemName: viewModel.isExpandedCandidates ? "chevron.up" : "chevron.down")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(palette.keyText)
                            .frame(width: 48)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(LinceKeyPressStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.candidateBarBackground)
    }

    private func styledPreedit(text: String, correctedRanges: [NSRange]) -> AttributedString {
        var attr = AttributedString(text)
        let nsText = text as NSString
        for nsRange in correctedRanges {
            guard nsRange.location >= 0,
                  nsRange.location + nsRange.length <= nsText.length,
                  let swiftRange = Range(nsRange, in: text),
                  let attrRange = Range(swiftRange, in: attr) else { continue }
            attr[attrRange].inlinePresentationIntent = .emphasized
            attr[attrRange].foregroundColor = palette.accent
        }
        return attr
    }
}

private struct DashedUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// MARK: - Apple-Style Expanded Candidate Grid (Lightweight 120fps LazyVGrid)

private struct ExpandedCandidateDrawer: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0.5), count: 4)

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(palette.keyText.opacity(0.10))
                .frame(height: 0.5)

            HStack(spacing: 0) {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVGrid(columns: columns, spacing: 0.5) {
                        ForEach(Array(viewModel.expandedCandidates.enumerated()), id: \.element.id) { idx, item in
                            Button {
                                viewModel.selectExpandedCandidate(at: item.globalIndex)
                            } label: {
                                Text(item.text)
                                    .font(.system(size: 19, weight: .regular))
                                    .foregroundStyle(palette.keyText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                                    .underline(item.isCorrection, pattern: .dot, color: palette.keyText)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .padding(.horizontal, 6)
                                    .background(palette.drawerBackground)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                viewModel.loadMoreExpandedCandidatesIfNeeded(currentIndex: idx)
                            }
                        }
                    }
                    .background(palette.keyText.opacity(0.10))
                }
                .linceDisableScrollEdgeEffect()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle()
                    .fill(palette.keyText.opacity(0.12))
                    .frame(width: 0.5)

                VStack(spacing: 0) {
                    Button {
                        viewModel.toggleExpandedCandidates()
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(palette.keyText)
                            .frame(width: 52, height: 56)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(LinceKeyPressStyle())

                    Rectangle()
                        .fill(palette.keyText.opacity(0.10))
                        .frame(width: 34, height: 0.5)

                    Spacer()

                    Rectangle()
                        .fill(palette.keyText.opacity(0.10))
                        .frame(width: 34, height: 0.5)

                    Button {
                        viewModel.tapBackspace()
                    } label: {
                        Image(systemName: "delete.left")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(palette.keyText)
                            .frame(width: 52, height: 56)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(LinceKeyPressStyle())
                }
                .frame(width: 52)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.drawerBackground)
    }
}

// MARK: - Zero-Drop Multi-Touch UIKit Key Surface
//
// SwiftUI `Button` fires only on touch-up and cancels/drops rapid overlapping
// two-thumb taps. This lightweight UIKit view uses `touchesBegan` with
// `isMultipleTouchEnabled = true`, `isExclusiveTouch = false`, and edge-to-edge
// hit areas (visual spacing is inset inside the keycap) so fast typing never
// drops letters or hits dead gaps between keys.

private final class MultiTouchKeyUIView: UIView {
    var onTouchDown: (() -> Void)?
    var onLongPressRepeat: (() -> Void)?

    private let capView = UIView()
    private let stackView = UIStackView()
    private let hintLabel = UILabel()
    private let titleLabel = UILabel()
    private let iconView = UIImageView()

    private var capInsets = UIEdgeInsets(top: 3.5, left: 2.5, bottom: 3.5, right: 2.5)
    private var activeTouches = Set<UITouch>()
    private var repeatDelayItem: DispatchWorkItem?
    private var repeatTimer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        isExclusiveTouch = false

        capView.isUserInteractionEnabled = false
        capView.layer.cornerRadius = 9
        capView.layer.cornerCurve = .continuous
        capView.layer.shadowOffset = CGSize(width: 0, height: 1)
        capView.layer.shadowRadius = 0
        capView.layer.shadowOpacity = 1
        addSubview(capView)

        stackView.axis = .vertical
        stackView.alignment = .center
        stackView.distribution = .fill
        stackView.spacing = 0
        stackView.isUserInteractionEnabled = false
        capView.addSubview(stackView)

        hintLabel.textAlignment = .center
        hintLabel.font = .systemFont(ofSize: 8.5, weight: .regular)
        hintLabel.adjustsFontSizeToFitWidth = true
        hintLabel.minimumScaleFactor = 0.6
        hintLabel.setContentHuggingPriority(.required, for: .vertical)
        hintLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        hintLabel.isHidden = true
        stackView.addArrangedSubview(hintLabel)

        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.isHidden = true
        stackView.addArrangedSubview(titleLabel)

        iconView.contentMode = .center
        iconView.isHidden = true
        stackView.addArrangedSubview(iconView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        cancelRepeat()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -3, dy: -3).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let capFrame = bounds.inset(by: capInsets)
        if capView.transform == .identity {
            capView.frame = capFrame
        } else {
            capView.bounds = CGRect(origin: .zero, size: capFrame.size)
            capView.center = CGPoint(x: capFrame.midX, y: capFrame.midY)
        }
        stackView.frame = capView.bounds.insetBy(dx: 2, dy: 1)
    }

    func configure(
        title: String?,
        hint: String?,
        iconName: String?,
        fontSize: CGFloat,
        fontWeight: UIFont.Weight,
        cornerRadius: CGFloat,
        capInsets: UIEdgeInsets,
        backgroundColor: UIColor,
        foregroundColor: UIColor,
        hintColor: UIColor,
        shadowColor: UIColor
    ) {
        if self.capInsets != capInsets {
            self.capInsets = capInsets
            setNeedsLayout()
        }
        capView.layer.cornerRadius = cornerRadius
        capView.backgroundColor = backgroundColor
        capView.layer.shadowColor = shadowColor.cgColor

        if let hint, !hint.isEmpty {
            hintLabel.text = hint
            hintLabel.textColor = hintColor
            hintLabel.isHidden = false
        } else {
            hintLabel.isHidden = true
        }

        if let iconName {
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: fontSize, weight: Self.symbolWeight(fontWeight))
            iconView.image = UIImage(systemName: iconName, withConfiguration: symbolConfig)
            iconView.tintColor = foregroundColor
            iconView.isHidden = false
            titleLabel.isHidden = true
        } else if let title {
            titleLabel.text = title
            titleLabel.font = .systemFont(ofSize: fontSize, weight: fontWeight)
            titleLabel.textColor = foregroundColor
            titleLabel.isHidden = false
            iconView.isHidden = true
        } else {
            titleLabel.isHidden = true
            iconView.isHidden = true
        }
    }

    private static func symbolWeight(_ weight: UIFont.Weight) -> UIImage.SymbolWeight {
        if weight >= .semibold { return .semibold }
        if weight >= .medium { return .medium }
        return .regular
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let wasEmpty = activeTouches.isEmpty
        activeTouches.formUnion(touches)
        if wasEmpty {
            setPressed(true)
        }
        // Fire immediately for every distinct touch-down so rapid alternating taps never drop
        for _ in touches {
            onTouchDown?()
        }
        if wasEmpty, onLongPressRepeat != nil {
            scheduleRepeat()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeTouches.subtract(touches)
        if activeTouches.isEmpty {
            cancelRepeat()
            setPressed(false)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeTouches.subtract(touches)
        if activeTouches.isEmpty {
            cancelRepeat()
            setPressed(false)
        }
    }

    private func setPressed(_ pressed: Bool) {
        if pressed {
            capView.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            capView.alpha = 0.78
        } else {
            UIView.animate(withDuration: 0.06, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.capView.transform = .identity
                self.capView.alpha = 1.0
            }
        }
    }

    private func scheduleRepeat() {
        cancelRepeat()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.activeTouches.isEmpty else { return }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.075, repeats: true) { [weak self] _ in
                guard let self, !self.activeTouches.isEmpty else { return }
                self.onLongPressRepeat?()
            }
        }
        repeatDelayItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    private func cancelRepeat() {
        repeatDelayItem?.cancel()
        repeatDelayItem = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}

private struct InstantTouchKey: UIViewRepresentable {
    var title: String? = nil
    var hint: String? = nil
    var iconName: String? = nil
    var fontSize: CGFloat = 21
    var fontWeight: UIFont.Weight = .regular
    var cornerRadius: CGFloat = 9
    var capInsets: UIEdgeInsets = UIEdgeInsets(top: 3.5, left: 2.5, bottom: 3.5, right: 2.5)
    var backgroundColor: Color
    var foregroundColor: Color
    var hintColor: Color = .secondary
    var shadowColor: Color
    var onTouchDown: () -> Void
    var onLongPressRepeat: (() -> Void)? = nil

    func makeUIView(context: Context) -> MultiTouchKeyUIView {
        let view = MultiTouchKeyUIView()
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ uiView: MultiTouchKeyUIView, context: Context) {
        uiView.onTouchDown = onTouchDown
        uiView.onLongPressRepeat = onLongPressRepeat
        uiView.configure(
            title: title,
            hint: hint,
            iconName: iconName,
            fontSize: fontSize,
            fontWeight: fontWeight,
            cornerRadius: cornerRadius,
            capInsets: capInsets,
            backgroundColor: UIColor(backgroundColor),
            foregroundColor: UIColor(foregroundColor),
            hintColor: UIColor(hintColor),
            shadowColor: UIColor(shadowColor)
        )
    }
}

// MARK: - 26-Key QWERTY Layout

private struct LettersKeyboardView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    private let row1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private let row2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private let row3 = ["z", "x", "c", "v", "b", "n", "m"]

    var body: some View {
        let isUpper = viewModel.shiftState != .off
        let showHints = !viewModel.isAsciiMode && viewModel.showDoublePinyinHints
        let schemaId = viewModel.activeSchemaId

        VStack(spacing: 0) {
            // Row 1: outer edge touches extend to screen left/right/top
            HStack(spacing: 0) {
                ForEach(Array(row1.enumerated()), id: \.element) { idx, key in
                    LetterKeyButton(
                        display: isUpper ? key.uppercased() : key,
                        hint: showHints ? DoublePinyinHints.hint(for: key, schema: schemaId) : nil,
                        capInsets: UIEdgeInsets(
                            top: 6,
                            left: idx == 0 ? 6 : 2.5,
                            bottom: 3.5,
                            right: idx == row1.count - 1 ? 6 : 2.5
                        ),
                        palette: palette
                    ) {
                        viewModel.tapLetter(key)
                    }
                }
            }
            .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

            // Row 2: `a` and `l` extend their touch zones into the 16pt side margins so edge taps always register
            HStack(spacing: 0) {
                ForEach(Array(row2.enumerated()), id: \.element) { idx, key in
                    LetterKeyButton(
                        display: isUpper ? key.uppercased() : key,
                        hint: showHints ? DoublePinyinHints.hint(for: key, schema: schemaId) : nil,
                        capInsets: UIEdgeInsets(
                            top: 3.5,
                            left: idx == 0 ? 20 : 2.5,
                            bottom: 3.5,
                            right: idx == row2.count - 1 ? 20 : 2.5
                        ),
                        palette: palette
                    ) {
                        viewModel.tapLetter(key)
                    }
                }
            }
            .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

            // Row 3
            HStack(spacing: 0) {
                ActionKeyButton(
                    icon: shiftIconName,
                    isActive: viewModel.shiftState != .off,
                    width: 50,
                    capInsets: UIEdgeInsets(top: 3.5, left: 6, bottom: 3.5, right: 2.5),
                    palette: palette
                ) {
                    viewModel.tapShift()
                }

                ForEach(row3, id: \.self) { key in
                    LetterKeyButton(
                        display: isUpper ? key.uppercased() : key,
                        hint: showHints ? DoublePinyinHints.hint(for: key, schema: schemaId) : nil,
                        palette: palette
                    ) {
                        viewModel.tapLetter(key)
                    }
                }

                RepeatingDeleteButton(
                    width: 50,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 3.5, right: 6),
                    palette: palette
                ) {
                    viewModel.tapBackspace()
                }
            }
            .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

            // Row 4 (Bottom: 123 | 中/英 | Emoji | [Globe] | Spacebar | 简/繁 | Return/Send)
            HStack(spacing: 0) {
                ActionKeyButton(
                    title: "123",
                    width: 46,
                    capInsets: UIEdgeInsets(top: 3.5, left: 6, bottom: 6, right: 2.5),
                    palette: palette
                ) {
                    viewModel.panelMode = .numbersSymbols
                }
                .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

                ActionKeyButton(
                    title: viewModel.isAsciiMode ? "英" : "中",
                    isActive: viewModel.isAsciiMode,
                    width: 39,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 2.5),
                    palette: palette
                ) {
                    viewModel.toggleAsciiMode()
                }
                .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

                ActionKeyButton(
                    icon: "face.smiling",
                    isActive: viewModel.panelMode == .emoji,
                    width: 39,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 2.5),
                    palette: palette
                ) {
                    viewModel.panelMode = (viewModel.panelMode == .emoji) ? .letters : .emoji
                }
                .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

                if viewModel.needsGlobeKey {
                    ActionKeyButton(
                        icon: "globe",
                        width: 37,
                        capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 2.5),
                        palette: palette
                    ) {
                        viewModel.advanceToNextInputMode()
                    }
                    .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)
                }

                SpacebarTrackpadKey(viewModel: viewModel, palette: palette)

                ActionKeyButton(
                    title: viewModel.isTraditionalChinese ? "繁" : "简",
                    isActive: viewModel.isTraditionalChinese,
                    width: 39,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 2.5),
                    palette: palette
                ) {
                    viewModel.toggleTraditionalChinese()
                }
                .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

                InstantTouchKey(
                    title: viewModel.presentation.snapshot.isComposing ? "确认" : viewModel.returnKeyTitle,
                    fontSize: 14,
                    fontWeight: .semibold,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 6),
                    backgroundColor: palette.accent,
                    foregroundColor: palette.accentText,
                    shadowColor: palette.keyShadow,
                    onTouchDown: { viewModel.tapReturn() }
                )
                .frame(width: 70)
                .frame(maxHeight: .infinity)
                .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)
            }
        }
    }

    private var shiftIconName: String {
        switch viewModel.shiftState {
        case .off: return "shift"
        case .shifted: return "shift.fill"
        case .capsLock: return "capslock.fill"
        }
    }
}

private struct SpacebarTrackpadKey: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    @State private var isPressed = false
    @State private var holdTask: Task<Void, Never>?
    @State private var lastStepX: CGFloat = 0

    private let stepPoints: CGFloat = 10

    var body: some View {
        Text(viewModel.isTrackpadMode ? "‹ 滑动移动光标 ›" : viewModel.activeSchemaDisplayName)
            .font(.system(size: 14, weight: viewModel.isTrackpadMode ? .semibold : .medium))
            .foregroundStyle(viewModel.isTrackpadMode ? palette.accent : palette.keyText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                viewModel.isTrackpadMode ? palette.accent.opacity(0.18) : palette.keyBackground,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .shadow(color: palette.keyShadow, radius: 0, x: 0, y: 1)
            .scaleEffect(isPressed && !viewModel.isTrackpadMode ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.06), value: isPressed)
            .padding(EdgeInsets(top: 3.5, leading: 2.5, bottom: 6, trailing: 2.5))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isPressed {
                            isPressed = true
                            lastStepX = value.location.x
                            holdTask?.cancel()
                            holdTask = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 150_000_000)
                                guard !Task.isCancelled, isPressed else { return }
                                viewModel.beginTrackpadMode()
                            }
                        }

                        if viewModel.isTrackpadMode {
                            let dx = value.location.x - lastStepX
                            let steps = Int(dx / stepPoints)
                            if steps != 0 {
                                lastStepX += CGFloat(steps) * stepPoints
                                viewModel.moveCursor(byCharacterOffset: steps)
                            }
                        } else if abs(value.translation.width) > 12 {
                            // Fast horizontal swipe on spacebar enters trackpad mode immediately
                            holdTask?.cancel()
                            lastStepX = value.location.x
                            viewModel.beginTrackpadMode()
                        }
                    }
                    .onEnded { _ in
                        holdTask?.cancel()
                        holdTask = nil
                        let wasTrackpad = viewModel.isTrackpadMode
                        isPressed = false
                        if wasTrackpad {
                            viewModel.endTrackpadMode()
                        } else {
                            viewModel.tapSpace()
                        }
                    }
            )
    }
}

private struct LetterKeyButton: View {
    let display: String
    let hint: String?
    var capInsets: UIEdgeInsets = UIEdgeInsets(top: 3.5, left: 2.5, bottom: 3.5, right: 2.5)
    let palette: KeyboardThemePalette
    let onTap: () -> Void

    var body: some View {
        InstantTouchKey(
            title: display,
            hint: hint,
            fontSize: hint == nil ? 21 : 18,
            fontWeight: .regular,
            capInsets: capInsets,
            backgroundColor: palette.keyBackground,
            foregroundColor: palette.keyText,
            hintColor: palette.hintText,
            shadowColor: palette.keyShadow,
            onTouchDown: onTap
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ActionKeyButton: View {
    var title: String? = nil
    var icon: String? = nil
    var isActive: Bool = false
    let width: CGFloat
    var capInsets: UIEdgeInsets = UIEdgeInsets(top: 3.5, left: 2.5, bottom: 3.5, right: 2.5)
    let palette: KeyboardThemePalette
    let action: () -> Void

    var body: some View {
        InstantTouchKey(
            title: title,
            iconName: icon,
            fontSize: icon != nil ? 16 : 14,
            fontWeight: .medium,
            capInsets: capInsets,
            backgroundColor: isActive ? palette.accent : palette.specialKeyBackground,
            foregroundColor: isActive ? palette.accentText : palette.keyText,
            shadowColor: palette.keyShadow,
            onTouchDown: action
        )
        .frame(width: width)
        .frame(maxHeight: .infinity)
    }
}

private struct RepeatingDeleteButton: View {
    var width: CGFloat = 47
    var capInsets: UIEdgeInsets = UIEdgeInsets(top: 3.5, left: 2.5, bottom: 3.5, right: 2.5)
    let palette: KeyboardThemePalette
    let action: () -> Void

    var body: some View {
        InstantTouchKey(
            iconName: "delete.left",
            fontSize: 17,
            fontWeight: .medium,
            capInsets: capInsets,
            backgroundColor: palette.specialKeyBackground,
            foregroundColor: palette.keyText,
            shadowColor: palette.keyShadow,
            onTouchDown: action,
            onLongPressRepeat: action
        )
        .frame(width: width)
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Symbols, Emoji, and NotDeployed Panels

private struct SymbolsKeyboardView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    private let rows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["，", "。", "？", "！", "：", "；", "“", "”", "（", "）"],
        ["-", "/", "@", "#", "%", "&", "*", "、", "《", "》"],
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { sym in
                        InstantTouchKey(
                            title: sym,
                            fontSize: 18,
                            fontWeight: .regular,
                            cornerRadius: 7,
                            backgroundColor: palette.keyBackground,
                            foregroundColor: palette.keyText,
                            shadowColor: palette.keyShadow,
                            onTouchDown: { viewModel.tapSymbol(sym) }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            HStack(spacing: 0) {
                ActionKeyButton(title: "返回", width: 63, palette: palette) {
                    viewModel.panelMode = .letters
                }
                InstantTouchKey(
                    title: "空格",
                    fontSize: 14,
                    fontWeight: .regular,
                    cornerRadius: 7,
                    backgroundColor: palette.keyBackground,
                    foregroundColor: palette.keyText,
                    shadowColor: palette.keyShadow,
                    onTouchDown: { viewModel.tapSymbol(" ") }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                RepeatingDeleteButton(width: 47, palette: palette) {
                    viewModel.tapBackspace()
                }
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 2.5)
    }
}

private struct EmojiKeyboardView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    private let emojis = [
        "😀", "😂", "🥹", "😍", "🤔", "😎", "😭", "👍", "👎", "🙏",
        "❤️", "🔥", "✨", "🎉", "💯", "👀", "👏", "🤝", "🚀", "💡",
        "🐱", "🐶", "🦊", "🐼", "☕️", "🍵", "🍺", "🎂", "🌟", "🌈"
    ]

    var body: some View {
        VStack(spacing: 6) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 8) {
                    ForEach(emojis, id: \.self) { emoji in
                        Button {
                            viewModel.tapSymbol(emoji)
                        } label: {
                            Text(emoji)
                                .font(.system(size: 26))
                                .frame(height: 36)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)
            }
            .linceDisableScrollEdgeEffect()
            HStack {
                ActionKeyButton(title: "返回", width: 64, palette: palette) {
                    viewModel.panelMode = .letters
                }
                Spacer()
                RepeatingDeleteButton(palette: palette) {
                    viewModel.tapBackspace()
                }
            }
            .frame(height: 38)
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
    }
}

private struct NotDeployedOverlayView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: !viewModel.isUsingAppGroupContainer ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 32))
                .foregroundStyle(!viewModel.isUsingAppGroupContainer ? .orange : palette.accent)
            Text(titleText)
                .font(.headline)
                .foregroundStyle(palette.keyText)
            Text(detailText)
                .font(.caption)
                .foregroundStyle(palette.hintText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.drawerBackground)
    }

    private var titleText: String {
        if !viewModel.isUsingAppGroupContainer {
            return "无法读取共享词库容器"
        }
        return "尚未部署猞猁拼音方案"
    }

    private var detailText: String {
        if !viewModel.isUsingAppGroupContainer {
            return "键盘扩展未能访问 App Group（group.cn.llkeys.keys.rimelince）。请确认已在系统设置开启「允许完全访问」并检查 App Group 签名配置。"
        }
        if !viewModel.hasFullAccess {
            return "请先打开「猞猁拼音」App 完成首次离线部署；若已部署仍提示此信息，请在系统键盘设置中开启「允许完全访问」。"
        }
        return "请先打开「猞猁拼音」App 完成首次离线部署（编译词库），完成后即可立即使用。"
    }
}
