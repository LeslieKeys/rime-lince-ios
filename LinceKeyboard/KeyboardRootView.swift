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
            HStack(spacing: 0) {
                if !viewModel.isPad && viewModel.oneHandMode == .right {
                    OneHandSideRail(viewModel: viewModel, palette: palette, isLeftSide: true)
                }

                VStack(spacing: 0) {
                    if viewModel.showsCandidateBar {
                        Color.clear.frame(height: 4)

                        CandidateOrQuickPunctBarView(viewModel: viewModel, palette: palette)
                            .frame(height: 46)
                    }

                    ZStack {
                        switch viewModel.panelMode {
                        case .letters:
                            if viewModel.isPad {
                                IPadFullKeyboardView(viewModel: viewModel, palette: palette)
                            } else {
                                LettersKeyboardView(viewModel: viewModel, palette: palette)
                            }
                        case .numbersSymbols:
                            SymbolsKeyboardView(viewModel: viewModel, palette: palette)
                        case .emoji:
                            EmojiKeyboardView(viewModel: viewModel, palette: palette)
                        }

                        if viewModel.isExpandedCandidates {
                            ExpandedCandidateDrawer(viewModel: viewModel, palette: palette)
                                .transition(
                                    .asymmetric(
                                        insertion: .move(edge: .top).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)
                                    )
                                )
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: viewModel.keysAreaHeight)
                    .clipped()
                }
                .frame(maxWidth: .infinity)

                if !viewModel.isPad && viewModel.oneHandMode == .left {
                    OneHandSideRail(viewModel: viewModel, palette: palette, isLeftSide: false)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: viewModel.totalKeyboardHeight, alignment: .bottom)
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
        .animation(.spring(response: 0.24, dampingFraction: 0.88), value: viewModel.isExpandedCandidates)
        .animation(.spring(response: 0.25, dampingFraction: 0.88), value: viewModel.oneHandMode)
    }
}

private struct OneHandSideRail: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette
    let isLeftSide: Bool

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Button {
                viewModel.setOneHandMode(isLeftSide ? .left : .right)
            } label: {
                Image(systemName: isLeftSide ? "chevron.left.2" : "chevron.right.2")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.keyText)
                    .frame(width: 44, height: 44)
                    .background(palette.specialKeyBackground, in: Circle())
            }
            .buttonStyle(.plain)

            Button {
                viewModel.setOneHandMode(.off)
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.keyText)
                    .frame(width: 44, height: 44)
                    .background(palette.specialKeyBackground, in: Circle())
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(width: 58)
        .frame(maxHeight: .infinity)
        .allowsHitTesting(!viewModel.isSwipingActive)
    }
}

// MARK: - Apple-Style Single-Row Candidate Bar (46pt; Preedit rendered inline via setMarkedText)

private struct CandidateOrQuickPunctBarView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    private let quickPuncts = ["，", "。", "？", "！", "、", "：", "“", "”"]

    var body: some View {
        let pres = viewModel.presentation
        HStack(spacing: 0) {
            if let toast = viewModel.transientToast {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette.accent)
                    Text(toast)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.keyText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.isEngineLoading {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.75)
                    Text("正在加载输入引擎…")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.hintText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !pres.candidates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(pres.candidates) { item in
                            Button {
                                viewModel.selectCandidate(
                                    item,
                                    generation: pres.snapshot.generation,
                                    revision: pres.snapshot.revision
                                )
                            } label: {
                                Text(item.text)
                                    .font(.system(size: 20, weight: item.isHighlighted ? .medium : .regular))
                                    .foregroundStyle(palette.keyText)
                                    .overlay(alignment: .bottom) {
                                        if item.isCorrection {
                                            DashedUnderline()
                                                .stroke(
                                                    item.isHighlighted ? palette.accent : palette.keyText.opacity(0.7),
                                                    style: StrokeStyle(lineWidth: 1.3, dash: [3, 2])
                                                )
                                                .frame(height: 1.5)
                                                .offset(y: 2)
                                        }
                                    }
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, item.isHighlighted ? 12 : 6)
                                    .background(
                                        item.isHighlighted
                                            ? palette.keyText.opacity(0.14)
                                            : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    viewModel.deleteCandidate(globalIndex: item.globalIndex)
                                } label: {
                                    Label("删除该词频", systemImage: "trash")
                                }
                                Button {
                                    viewModel.addCandidateToCustomDictionary(word: item.text)
                                } label: {
                                    Label("加入自定义词库", systemImage: "plus.circle")
                                }
                                Button(role: .destructive) {
                                    viewModel.dislikeCandidate(word: item.text)
                                } label: {
                                    Label("不再推荐此词", systemImage: "hand.thumbsdown")
                                }
                            }
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 8)
                }
                .linceDisableScrollEdgeEffect()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle()
                    .fill(palette.keyText.opacity(0.14))
                    .frame(width: 0.5, height: 24)

                if pres.isPredicting {
                    CandidateBarActionButton(
                        iconName: "xmark",
                        fontSize: 17,
                        rotated: false,
                        tintColor: palette.hintText,
                        onTap: { viewModel.dismissPrediction() }
                    )
                    .frame(width: 54)
                    .frame(maxHeight: .infinity)
                } else {
                    CandidateBarActionButton(
                        iconName: "chevron.down",
                        fontSize: 20,
                        rotated: viewModel.isExpandedCandidates,
                        tintColor: palette.keyText,
                        onTap: { viewModel.toggleExpandedCandidates() }
                    )
                    .frame(width: 54)
                    .frame(maxHeight: .infinity)
                }
            } else {
                HStack(spacing: 0) {
                    Button {
                        viewModel.toggleManualPrivacyMode()
                    } label: {
                        Image(systemName: viewModel.isManualPrivacyMode ? "lock.shield.fill" : "lock.shield")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(viewModel.isManualPrivacyMode ? .orange : palette.hintText)
                            .frame(width: 36, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if viewModel.isManualPrivacyMode {
                        Text("隐私")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.trailing, 4)
                    }

                    ForEach(quickPuncts, id: \.self) { sym in
                        Button {
                            viewModel.tapSymbol(sym)
                        } label: {
                            Text(sym)
                                .font(.system(size: 19))
                                .foregroundStyle(palette.keyText.opacity(0.88))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.candidateBarBackground)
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

/// Native UIKit touch-down button for the candidate bar's expand/collapse chevron and dismiss icon.
/// Avoids SwiftUI Button touch-up cancellation and ScrollView gesture theft so opening AND closing
/// the candidate drawer always register reliably on the first tap.
private final class CandidateBarActionUIView: UIView {
    var onTap: (() -> Void)?
    private let iconView = UIImageView()
    private let highlightBg = UIView()
    private var lastIconName: String?
    private var lastFontSize: CGFloat = 0
    private var isRotated = false
    private var lastTapTime: CFTimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.001)
        isMultipleTouchEnabled = false
        isExclusiveTouch = true

        highlightBg.isUserInteractionEnabled = false
        highlightBg.layer.cornerRadius = 10
        highlightBg.layer.cornerCurve = .continuous
        highlightBg.backgroundColor = UIColor.label.withAlphaComponent(0.12)
        highlightBg.alpha = 0
        addSubview(highlightBg)

        iconView.contentMode = .center
        iconView.isUserInteractionEnabled = false
        addSubview(iconView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Expand hit area outward by 6pt on left/top/bottom and 8pt on right screen edge
        bounds.inset(by: UIEdgeInsets(top: -6, left: -6, bottom: -6, right: -8)).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        highlightBg.frame = bounds.insetBy(dx: 6, dy: 5)
        iconView.bounds = bounds
        iconView.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    func configure(iconName: String, fontSize: CGFloat, rotated: Bool, tintColor: UIColor) {
        if lastIconName != iconName || lastFontSize != fontSize {
            let cfg = UIImage.SymbolConfiguration(pointSize: fontSize, weight: .semibold)
            iconView.image = UIImage(systemName: iconName, withConfiguration: cfg)
            lastIconName = iconName
            lastFontSize = fontSize
        }
        iconView.tintColor = tintColor
        if isRotated != rotated {
            isRotated = rotated
            UIView.animate(
                withDuration: 0.24,
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0.4,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.iconView.transform = rotated ? CGAffineTransform(rotationAngle: .pi) : .identity
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = CACurrentMediaTime()
        guard now - lastTapTime > 0.12 else { return }
        lastTapTime = now
        highlightBg.layer.removeAllAnimations()
        highlightBg.alpha = 1.0
        onTap?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.highlightBg.alpha = 0
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.highlightBg.alpha = 0
        }
    }
}

private struct CandidateBarActionButton: UIViewRepresentable {
    let iconName: String
    let fontSize: CGFloat
    let rotated: Bool
    let tintColor: Color
    let onTap: () -> Void

    func makeUIView(context: Context) -> CandidateBarActionUIView {
        let view = CandidateBarActionUIView()
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ uiView: CandidateBarActionUIView, context: Context) {
        uiView.onTap = onTap
        uiView.configure(
            iconName: iconName,
            fontSize: fontSize,
            rotated: rotated,
            tintColor: UIColor(tintColor)
        )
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
                            .frame(width: 52, height: 60)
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
    private var lastTitle: String?
    private var lastIconName: String?
    private var lastFontSize: CGFloat = 0
    private var activeTouches = Set<UITouch>()
    private var repeatDelayItem: DispatchWorkItem?
    private var repeatTimer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.001)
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
            if lastIconName != iconName || lastFontSize != fontSize {
                let symbolConfig = UIImage.SymbolConfiguration(pointSize: fontSize, weight: Self.symbolWeight(fontWeight))
                iconView.image = UIImage(systemName: iconName, withConfiguration: symbolConfig)
                lastIconName = iconName
                lastFontSize = fontSize
                lastTitle = nil
            }
            iconView.tintColor = foregroundColor
            iconView.isHidden = false
            titleLabel.isHidden = true
        } else if let title {
            if lastTitle != title || lastFontSize != fontSize {
                titleLabel.text = title
                titleLabel.font = .systemFont(ofSize: fontSize, weight: fontWeight)
                lastTitle = title
                lastFontSize = fontSize
                lastIconName = nil
            }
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
            capView.layer.removeAllAnimations()
            capView.alpha = 0.72
        } else {
            UIView.animate(withDuration: 0.045, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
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

// MARK: - Unified Uniform-Size QWERTY Canvas with Algorithmic Anti-Mistouch
//
// Renders all 26 letter keys at the EXACT same visual width and height across Rows 1–3,
// plus symmetric Shift and Delete keys, inside a single UIKit multi-touch view.
//
// Anti-mistouch & accuracy algorithm:
// 1. Palm / wide-contact rejection (`majorRadius > 32`).
// 2. Micro-bounce debounce (rejects accidental bounce on the same key within 32ms).
// 3. Weighted Voronoi nearest-key resolution: touches in gaps or side margins (e.g. left of `a`
//    or right of `l`) resolve to the nearest key using thumb-ellipse vertical bias (1.18x) and
//    subtle pinyin next-letter gravity (12% distance bonus for valid pinyin continuations).
// 4. Zero SwiftUI diffing of the 26 keys when candidates update during rapid typing.

private final class QWERTYTouchCanvasView: UIView {
    enum KeyKind: Equatable {
        case digit(String)
        case letter(String)
        case shift
        case delete
    }

    private final class KeyNode {
        let kind: KeyKind
        let capView = UIView()
        let highlightView = UIView()
        let stackView = UIStackView()
        let hintLabel = UILabel()
        let titleLabel = UILabel()
        let iconView = UIImageView()
        var frame: CGRect = .zero

        init(kind: KeyKind) {
            self.kind = kind
            capView.isUserInteractionEnabled = false
            capView.layer.cornerRadius = 10
            capView.layer.cornerCurve = .continuous
            capView.layer.shadowOffset = CGSize(width: 0, height: 1)
            capView.layer.shadowRadius = 0
            capView.layer.shadowOpacity = 1

            highlightView.isUserInteractionEnabled = false
            highlightView.layer.cornerRadius = 10
            highlightView.layer.cornerCurve = .continuous
            highlightView.backgroundColor = UIColor.white.withAlphaComponent(0.26)
            highlightView.alpha = 0
            capView.addSubview(highlightView)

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
    }

    var onDigit: ((String) -> Void)?
    var onLetter: ((String) -> Void)?
    var onShift: (() -> Void)?
    var onDelete: (() -> Void)?
    var onSwipeActiveChanged: ((Bool) -> Void)?
    /// Parameters: `(points, keyCenters, keyWidth, needsUndoLeadingTap)`.
    var onSwipeCompleted: (([CGPoint], [String: CGPoint], CGFloat, Bool) -> Void)?

    private let digitsRow = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    private let row1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private let row2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private let row3 = ["z", "x", "c", "v", "b", "n", "m"]

    private var nodes: [KeyNode] = []
    private var showNumberRow: Bool = false
    private var letterKeyWidth: CGFloat = 32
    private var touchToNodeIndex: [ObjectIdentifier: Int] = [:]
    private var pressedCounts: [Int: Int] = [:]
    private var deleteDelayItem: DispatchWorkItem?
    private var deleteRepeatTimer: Timer?
    private var deleteHoldStartTime: CFTimeInterval = 0
    private var lastDeleteRepeatInterval: CFTimeInterval = 0.10

    // Swipe / Glide typing state
    private let swipeTrailLayer = CAShapeLayer()
    private var swipeTouchId: ObjectIdentifier?
    private var swipePoints: [CGPoint] = []
    private var swipeTotalDistance: CGFloat = 0
    private var swipeVisitedKeys = Set<Int>()
    private var swipeDidEngage = false
    private var swipeDidCommitLeadingTap = false
    private var swipeEnabled = true
    private var trailUpdateScheduled = false
    private var postSwipeNonLetterCooldownUntil: CFTimeInterval = 0

    // Deferred first-key commit (55ms): prevents premature Rime input + backspace undo when swiping
    private var pendingFirstKeyTouchId: ObjectIdentifier?
    private var pendingFirstKeyLetter: String?
    private var pendingFirstKeyWorkItem: DispatchWorkItem?

    // Cached visual state to avoid redundant UIKit work on every SwiftUI candidate update
    private var lastIsUpper: Bool?
    private var lastShiftState: ShiftState?
    private var lastShowHints: Bool?
    private var lastSchemaId: String?
    private var lastThemeKey: String?
    private var isAsciiMode: Bool = false
    private var preeditTail: String = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.001)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false

        for d in digitsRow { nodes.append(KeyNode(kind: .digit(d))) }
        for k in row1 { nodes.append(KeyNode(kind: .letter(k))) }
        for k in row2 { nodes.append(KeyNode(kind: .letter(k))) }
        nodes.append(KeyNode(kind: .shift))
        for k in row3 { nodes.append(KeyNode(kind: .letter(k))) }
        nodes.append(KeyNode(kind: .delete))

        for node in nodes {
            addSubview(node.capView)
        }

        swipeTrailLayer.fillColor = UIColor.clear.cgColor
        swipeTrailLayer.lineWidth = 5.5
        swipeTrailLayer.lineCap = .round
        swipeTrailLayer.lineJoin = .round
        swipeTrailLayer.shadowRadius = 4
        swipeTrailLayer.shadowOpacity = 0.45
        swipeTrailLayer.shadowOffset = .zero
        layer.addSublayer(swipeTrailLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        cancelDeleteRepeat()
        cancelPendingFirstKey()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        let outerH: CGFloat = 4
        let gapH: CGFloat = 5
        let gapV: CGFloat = 7
        let topPad: CGFloat = 6
        let botPad: CGFloat = 3.5

        let numberRowH: CGFloat = showNumberRow ? 32 : 0
        let numberRowTotalH: CGFloat = showNumberRow ? (numberRowH + gapV) : 0
        let rowH = max(24, (bounds.height - topPad - botPad - numberRowTotalH - gapV * 2) / 3)
        // Exact uniform width for all 26 letter keys across Rows 1, 2, and 3
        let letterW = max(20, (bounds.width - outerH * 2 - gapH * 9) / 10)
        self.letterKeyWidth = letterW
        swipeTrailLayer.frame = bounds

        var idx = 0

        // Optional Number Row (0...9)
        for col in 0..<10 {
            if showNumberRow {
                let x = outerH + CGFloat(col) * (letterW + gapH)
                nodes[idx].capView.isHidden = false
                setNodeFrame(idx, CGRect(x: x, y: topPad, width: letterW, height: numberRowH))
            } else {
                nodes[idx].capView.isHidden = true
                nodes[idx].frame = .zero
            }
            idx += 1
        }

        // Row 1 (10 uniform keys)
        let y1 = topPad + numberRowTotalH
        for col in 0..<10 {
            let x = outerH + CGFloat(col) * (letterW + gapH)
            setNodeFrame(idx, CGRect(x: x, y: y1, width: letterW, height: rowH))
            idx += 1
        }

        // Row 2 (9 uniform keys, perfectly centered — exact same width as Row 1)
        let y2 = y1 + rowH + gapV
        let row2Width = 9 * letterW + 8 * gapH
        let row2StartX = (bounds.width - row2Width) / 2
        for col in 0..<9 {
            let x = row2StartX + CGFloat(col) * (letterW + gapH)
            setNodeFrame(idx, CGRect(x: x, y: y2, width: letterW, height: rowH))
            idx += 1
        }

        // Row 3 (Shift + 7 uniform letter keys + Delete — exact same letter width as Rows 1 & 2)
        let y3 = y2 + rowH + gapV
        let row3LettersWidth = 7 * letterW + 6 * gapH
        let row3LettersStartX = (bounds.width - row3LettersWidth) / 2
        let row3LettersEndX = row3LettersStartX + row3LettersWidth
        let sideActionGap: CGFloat = gapH + 3

        let shiftW = max(32, row3LettersStartX - outerH - sideActionGap)
        setNodeFrame(idx, CGRect(x: outerH, y: y3, width: shiftW, height: rowH))
        idx += 1

        for col in 0..<7 {
            let x = row3LettersStartX + CGFloat(col) * (letterW + gapH)
            setNodeFrame(idx, CGRect(x: x, y: y3, width: letterW, height: rowH))
            idx += 1
        }

        let deleteX = row3LettersEndX + sideActionGap
        let deleteW = max(32, bounds.width - outerH - deleteX)
        setNodeFrame(idx, CGRect(x: deleteX, y: y3, width: deleteW, height: rowH))
    }

    private func setNodeFrame(_ idx: Int, _ rect: CGRect) {
        let node = nodes[idx]
        node.frame = rect
        node.capView.frame = rect
        node.highlightView.frame = node.capView.bounds
        node.stackView.frame = node.capView.bounds.insetBy(dx: 2, dy: 1)
    }

    func updateState(
        shiftState: ShiftState,
        isAsciiMode: Bool,
        showHints: Bool,
        showNumberRow: Bool,
        swipeEnabled: Bool,
        schemaId: String,
        preeditTail: String,
        themeKey: String,
        keyBg: UIColor,
        specialBg: UIColor,
        accentBg: UIColor,
        keyText: UIColor,
        accentText: UIColor,
        hintText: UIColor,
        shadowColor: UIColor
    ) {
        let numberRowChanged = (self.showNumberRow != showNumberRow)
        if numberRowChanged {
            self.showNumberRow = showNumberRow
            setNeedsLayout()
        }
        self.isAsciiMode = isAsciiMode
        self.swipeEnabled = swipeEnabled
        self.preeditTail = preeditTail
        swipeTrailLayer.strokeColor = accentBg.withAlphaComponent(0.88).cgColor
        swipeTrailLayer.shadowColor = accentBg.cgColor

        let isUpper = shiftState != .off
        if !numberRowChanged &&
           lastIsUpper == isUpper &&
           lastShiftState == shiftState &&
           lastShowHints == showHints &&
           lastSchemaId == schemaId &&
           lastThemeKey == themeKey {
            return
        }
        lastIsUpper = isUpper
        lastShiftState = shiftState
        lastShowHints = showHints
        lastSchemaId = schemaId
        lastThemeKey = themeKey

        let shiftIcon: String = {
            switch shiftState {
            case .off: return "shift"
            case .shifted: return "shift.fill"
            case .capsLock: return "capslock.fill"
            }
        }()

        for node in nodes {
            if case .digit = node.kind, !showNumberRow {
                continue
            }
            node.capView.layer.shadowColor = shadowColor.cgColor
            switch node.kind {
            case .digit(let d):
                node.capView.backgroundColor = keyBg
                node.hintLabel.isHidden = true
                node.titleLabel.text = d
                node.titleLabel.font = .systemFont(ofSize: 17, weight: .regular)
                node.titleLabel.textColor = keyText
                node.titleLabel.isHidden = false
                node.iconView.isHidden = true

            case .letter(let lower):
                node.capView.backgroundColor = keyBg
                let hint = showHints ? DoublePinyinHints.hint(for: lower, schema: schemaId) : nil
                if let hint, !hint.isEmpty {
                    node.hintLabel.text = hint
                    node.hintLabel.textColor = hintText
                    node.hintLabel.isHidden = false
                } else {
                    node.hintLabel.isHidden = true
                }
                node.titleLabel.text = isUpper ? lower.uppercased() : lower
                node.titleLabel.font = .systemFont(ofSize: hint == nil ? 22 : 18, weight: .regular)
                node.titleLabel.textColor = keyText
                node.titleLabel.isHidden = false
                node.iconView.isHidden = true

            case .shift:
                let active = shiftState != .off
                node.capView.backgroundColor = active ? accentBg : specialBg
                let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)
                node.iconView.image = UIImage(systemName: shiftIcon, withConfiguration: cfg)
                node.iconView.tintColor = active ? accentText : keyText
                node.iconView.isHidden = false
                node.titleLabel.isHidden = true
                node.hintLabel.isHidden = true

            case .delete:
                node.capView.backgroundColor = specialBg
                let cfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
                node.iconView.image = UIImage(systemName: "delete.left", withConfiguration: cfg)
                node.iconView.tintColor = keyText
                node.iconView.isHidden = false
                node.titleLabel.isHidden = true
                node.hintLabel.isHidden = true
            }
        }
    }

    // MARK: - Algorithmic Anti-Mistouch & Nearest-Key Touch Resolution

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = CACurrentMediaTime()
        for touch in touches {
            // While an active swipe is in progress, completely ignore stray palm/edge/second-finger
            // touches so they can never accidentally trigger Shift, Delete, Digits, or stray letters.
            if swipeDidEngage { continue }

            let touchId = ObjectIdentifier(touch)
            // Per-UITouch deduplication only (never drop fast intentional same-key double taps)
            guard touchToNodeIndex[touchId] == nil else { continue }
            let pt = touch.location(in: self)
            guard let idx = resolveKeyIndex(at: pt) else { continue }

            // Right after lifting off from a swipe (85ms cooldown), reject accidental edge grazes
            // on non-letter functional keys (Shift / Delete / Number Row) while keeping letters instant.
            if now < postSwipeNonLetterCooldownUntil {
                switch nodes[idx].kind {
                case .digit, .shift, .delete:
                    continue
                case .letter:
                    break
                }
            }

            touchToNodeIndex[touchId] = idx
            let prevCount = pressedCounts[idx, default: 0]
            pressedCounts[idx] = prevCount + 1
            if prevCount == 0 {
                setNodePressed(idx, pressed: true)
            }

            switch nodes[idx].kind {
            case .digit(let d):
                flushPendingFirstKeyIfNeeded()
                resetSwipeState()
                onDigit?(d)
            case .letter(let lower):
                // Track single-finger letter touches as potential swipe/glide strokes
                // with a 55ms deferred first-key commit so swipes never trigger a premature
                // Rime keystroke + marked-text flicker + backspace undo.
                if swipeEnabled && !isAsciiMode && touchToNodeIndex.count == 1 && swipeTouchId == nil {
                    swipeTouchId = touchId
                    swipePoints = [pt]
                    swipeTotalDistance = 0
                    swipeVisitedKeys = [idx]
                    swipeDidEngage = false
                    swipeDidCommitLeadingTap = false
                    clearSwipeTrail(animated: false)
                    schedulePendingFirstKey(touchId: touchId, letter: lower)
                } else {
                    // Second finger touched down before swipe engaged -> normal two-thumb fast typing:
                    // immediately flush pending first key in strict order, then cancel swipe.
                    flushPendingFirstKeyIfNeeded()
                    resetSwipeState()
                    clearSwipeTrail(animated: false)
                    onLetter?(lower)
                }
            case .shift:
                flushPendingFirstKeyIfNeeded()
                resetSwipeState()
                onShift?()
            case .delete:
                flushPendingFirstKeyIfNeeded()
                resetSwipeState()
                onDelete?()
                if prevCount == 0 {
                    scheduleDeleteRepeat()
                }
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard swipeEnabled, !isAsciiMode, let activeSwipeId = swipeTouchId else { return }
        let engageThreshold = min(22, max(15, letterKeyWidth * 0.48))
        var appendedAny = false
        for touch in touches where ObjectIdentifier(touch) == activeSwipeId {
            // Consume all coalesced 120Hz touch samples so fast swipe corners are captured precisely
            let samples = event?.coalescedTouches(for: touch) ?? [touch]
            for sample in samples {
                let pt = sample.location(in: self)
                guard let last = swipePoints.last else { continue }
                let seg = hypot(pt.x - last.x, pt.y - last.y)
                guard seg >= 1.2 else { continue }

                swipePoints.append(pt)
                swipeTotalDistance += seg
                appendedAny = true
                if let idx = resolveLetterCoreForSwipe(at: pt) {
                    swipeVisitedKeys.insert(idx)
                }

                if !swipeDidEngage && swipeTotalDistance >= engageThreshold && swipeVisitedKeys.count >= 2 {
                    swipeDidEngage = true
                    onSwipeActiveChanged?(true)
                    // Cancel deferred first key so it never enters Rime!
                    cancelPendingFirstKey()
                    // Release starting key highlight once glide trail takes over
                    if let startIdx = touchToNodeIndex[activeSwipeId] {
                        setNodePressed(startIdx, pressed: false)
                    }
                }
            }
        }

        if swipeDidEngage && appendedAny {
            scheduleSwipeTrailUpdate()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishSwipeIfNeeded(for: touches, cancelled: false)
        releaseTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishSwipeIfNeeded(for: touches, cancelled: true)
        releaseTouches(touches)
    }

    private func schedulePendingFirstKey(touchId: ObjectIdentifier, letter: String) {
        cancelPendingFirstKey()
        pendingFirstKeyTouchId = touchId
        pendingFirstKeyLetter = letter
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  self.pendingFirstKeyTouchId == touchId,
                  !self.swipeDidEngage else { return }
            self.flushPendingFirstKeyIfNeeded()
        }
        pendingFirstKeyWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.055, execute: work)
    }

    private func flushPendingFirstKeyIfNeeded() {
        pendingFirstKeyWorkItem?.cancel()
        pendingFirstKeyWorkItem = nil
        guard let letter = pendingFirstKeyLetter else { return }
        let flushedTouchId = pendingFirstKeyTouchId
        pendingFirstKeyTouchId = nil
        pendingFirstKeyLetter = nil
        if flushedTouchId == swipeTouchId {
            swipeDidCommitLeadingTap = true
        }
        onLetter?(letter)
    }

    private func cancelPendingFirstKey() {
        pendingFirstKeyWorkItem?.cancel()
        pendingFirstKeyWorkItem = nil
        pendingFirstKeyTouchId = nil
        pendingFirstKeyLetter = nil
    }

    private func finishSwipeIfNeeded(for touches: Set<UITouch>, cancelled: Bool) {
        guard let activeSwipeId = swipeTouchId else { return }
        for touch in touches where ObjectIdentifier(touch) == activeSwipeId {
            let engaged = swipeDidEngage
            let needsUndoLeadingTap = swipeDidCommitLeadingTap
            var points = swipePoints

            if !engaged {
                // Normal tap lifted before 55ms -> fire deferred letter immediately
                if cancelled {
                    cancelPendingFirstKey()
                } else {
                    flushPendingFirstKeyIfNeeded()
                }
                resetSwipeState()
                clearSwipeTrail(animated: false)
                return
            }

            // Always capture the exact lift-off point so the final key is never clipped
            if !cancelled {
                postSwipeNonLetterCooldownUntil = CACurrentMediaTime() + 0.085
                let endPt = touch.location(in: self)
                if let last = points.last, hypot(endPt.x - last.x, endPt.y - last.y) >= 0.5 {
                    points.append(endPt)
                }
            }
            cancelPendingFirstKey()
            resetSwipeState()
            clearSwipeTrail(animated: true)

            if !cancelled && points.count >= 3 {
                var centers: [String: CGPoint] = [:]
                centers.reserveCapacity(26)
                for node in nodes {
                    if case .letter(let ch) = node.kind {
                        centers[ch] = CGPoint(x: node.frame.midX, y: node.frame.midY)
                    }
                }
                onSwipeCompleted?(points, centers, letterKeyWidth, needsUndoLeadingTap)
            }
        }
    }

    /// Pure geometric letter-key core resolver used during swipe tracking: requires entering
    /// the inner 88% of a letter keycap so slightly sloppy single taps grazing a gap do not
    /// prematurely engage swipe mode.
    private func resolveLetterCoreForSwipe(at point: CGPoint) -> Int? {
        for (idx, node) in nodes.enumerated() where !node.capView.isHidden && !node.frame.isEmpty {
            guard case .letter = node.kind else { continue }
            let core = node.frame.insetBy(dx: node.frame.width * 0.06, dy: node.frame.height * 0.06)
            if core.contains(point) { return idx }
        }
        return nil
    }

    private func resetSwipeState() {
        let wasEngaged = swipeDidEngage
        swipeTouchId = nil
        swipePoints.removeAll(keepingCapacity: true)
        swipeTotalDistance = 0
        swipeVisitedKeys.removeAll(keepingCapacity: true)
        swipeDidEngage = false
        swipeDidCommitLeadingTap = false
        trailUpdateScheduled = false
        if wasEngaged {
            onSwipeActiveChanged?(false)
        }
    }

    /// Coalesces trail path rebuilds to at most once per main-runloop frame.
    private func scheduleSwipeTrailUpdate() {
        guard !trailUpdateScheduled else { return }
        trailUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.trailUpdateScheduled = false
            guard self.swipeDidEngage else { return }
            self.updateSwipeTrailPath()
        }
    }

    private func updateSwipeTrailPath() {
        guard swipePoints.count >= 2 else { return }
        let path = UIBezierPath()
        // Show only the latest 32 points as a crisp comet-like glide ribbon
        let visible = swipePoints.suffix(32)
        guard let first = visible.first else { return }
        path.move(to: first)
        var prev = first
        for pt in visible.dropFirst() {
            let mid = CGPoint(x: (prev.x + pt.x) * 0.5, y: (prev.y + pt.y) * 0.5)
            path.addQuadCurve(to: mid, controlPoint: prev)
            prev = pt
        }
        path.addLine(to: prev)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        swipeTrailLayer.opacity = 1.0
        swipeTrailLayer.path = path.cgPath
        CATransaction.commit()
    }

    private func clearSwipeTrail(animated: Bool) {
        if animated && swipeTrailLayer.path != nil {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = swipeTrailLayer.opacity
            fade.toValue = 0.0
            fade.duration = 0.14
            fade.isRemovedOnCompletion = true
            swipeTrailLayer.add(fade, forKey: "fadeTrail")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            swipeTrailLayer.opacity = 0.0
            CATransaction.commit()
        } else {
            swipeTrailLayer.removeAllAnimations()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            swipeTrailLayer.path = nil
            swipeTrailLayer.opacity = 0.0
            CATransaction.commit()
        }
    }

    private func releaseTouches(_ touches: Set<UITouch>) {
        for touch in touches {
            let touchId = ObjectIdentifier(touch)
            guard let idx = touchToNodeIndex.removeValue(forKey: touchId) else { continue }
            let nextCount = max(0, pressedCounts[idx, default: 1] - 1)
            if nextCount == 0 {
                pressedCounts.removeValue(forKey: idx)
                setNodePressed(idx, pressed: false)
                if case .delete = nodes[idx].kind {
                    cancelDeleteRepeat()
                }
            } else {
                pressedCounts[idx] = nextCount
            }
        }
    }

    private func resolveKeyIndex(at point: CGPoint) -> Int? {
        // Fast path: direct hit inside keycap core (inner 76%) has zero ambiguity
        for (idx, node) in nodes.enumerated() where !node.capView.isHidden && !node.frame.isEmpty {
            let insetX = node.frame.width * 0.12
            let insetY = node.frame.height * 0.12
            if node.frame.insetBy(dx: insetX, dy: insetY).contains(point) {
                return idx
            }
        }

        // Algorithmic Voronoi resolution with thumb-ellipse vertical bias (1.18x)
        // and Pinyin next-letter continuation gravity (12% boost for ambiguous gap/edge taps)
        let expectedNext = expectedNextPinyinLetters()
        var bestIdx: Int?
        var bestScore = CGFloat.greatestFiniteMagnitude
        for (idx, node) in nodes.enumerated() where !node.capView.isHidden && !node.frame.isEmpty {
            let r = node.frame
            let nearestX = max(r.minX, min(point.x, r.maxX))
            let nearestY = max(r.minY, min(point.y, r.maxY))
            let edgeDx = point.x - nearestX
            let edgeDy = (point.y - nearestY) * 1.18
            let centerDx = point.x - r.midX
            let centerDy = (point.y - r.midY) * 1.18
            var dist = hypot(edgeDx, edgeDy) + 0.15 * hypot(centerDx, centerDy)
            if case .letter(let ch) = node.kind, expectedNext.contains(ch) {
                dist *= 0.88
            }
            if dist < bestScore {
                bestScore = dist
                bestIdx = idx
            }
        }
        let maxHitDist = max(22, min(36, letterKeyWidth * 1.05))
        return bestScore <= maxHitDist ? bestIdx : nil
    }

    /// Lightweight Pinyin continuation heuristic for ambiguous gap/edge taps.
    private func expectedNextPinyinLetters() -> Set<String> {
        guard !isAsciiMode, !preeditTail.isEmpty else { return [] }
        let tail = preeditTail.lowercased()
        guard let last = tail.last else { return [] }
        switch last {
        case "q", "j", "x":
            return ["i", "u"]
        case "z", "c", "s":
            return ["h", "a", "e", "i", "o", "u"]
        case "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "r", "w", "y":
            return ["a", "e", "i", "o", "u", "v"]
        case "a":
            return ["i", "o", "n"]
        case "e":
            return ["i", "n", "r"]
        case "i":
            return ["a", "e", "n", "o", "u"]
        case "o":
            return ["u", "n"]
        case "u":
            return ["a", "e", "i", "o", "n"]
        case "n":
            return ["g", "a", "e", "i", "o", "u"]
        default:
            return []
        }
    }

    private func setNodePressed(_ idx: Int, pressed: Bool) {
        let hl = nodes[idx].highlightView
        if pressed {
            hl.layer.removeAllAnimations()
            hl.alpha = 1.0
        } else {
            UIView.animate(withDuration: 0.045, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                hl.alpha = 0.0
            }
        }
    }

    /// 3-stage accelerating backspace repeat curve:
    /// 0.35s initial delay -> 100ms (0-1s) -> 60ms (1-2s) -> 35ms (2s+)
    private func scheduleDeleteRepeat() {
        cancelDeleteRepeat()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.deleteHoldStartTime = CACurrentMediaTime()
            self.startDeleteRepeatTimer(interval: 0.10)
        }
        deleteDelayItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    private func startDeleteRepeatTimer(interval: CFTimeInterval) {
        deleteRepeatTimer?.invalidate()
        lastDeleteRepeatInterval = interval
        deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.onDelete?()
            let elapsed = CACurrentMediaTime() - self.deleteHoldStartTime
            let targetInterval: CFTimeInterval = elapsed >= 2.0 ? 0.035 : (elapsed >= 1.0 ? 0.060 : 0.10)
            if abs(targetInterval - self.lastDeleteRepeatInterval) > 0.005 {
                self.startDeleteRepeatTimer(interval: targetInterval)
            }
        }
    }

    private func cancelDeleteRepeat() {
        deleteDelayItem?.cancel()
        deleteDelayItem = nil
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = nil
    }
}

private struct UniformQWERTYTouchSurface: UIViewRepresentable {
    let shiftState: ShiftState
    let isAsciiMode: Bool
    let showHints: Bool
    let showNumberRow: Bool
    let swipeEnabled: Bool
    let schemaId: String
    let preeditTail: String
    let themeKey: String
    let palette: KeyboardThemePalette
    let onDigit: (String) -> Void
    let onLetter: (String) -> Void
    let onShift: () -> Void
    let onDelete: () -> Void
    let onSwipeActiveChanged: (Bool) -> Void
    let onSwipeCompleted: ([CGPoint], [String: CGPoint], CGFloat, Bool) -> Void

    func makeUIView(context: Context) -> QWERTYTouchCanvasView {
        let view = QWERTYTouchCanvasView()
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ uiView: QWERTYTouchCanvasView, context: Context) {
        uiView.onDigit = onDigit
        uiView.onLetter = onLetter
        uiView.onShift = onShift
        uiView.onDelete = onDelete
        uiView.onSwipeActiveChanged = onSwipeActiveChanged
        uiView.onSwipeCompleted = onSwipeCompleted
        uiView.updateState(
            shiftState: shiftState,
            isAsciiMode: isAsciiMode,
            showHints: showHints,
            showNumberRow: showNumberRow,
            swipeEnabled: swipeEnabled,
            schemaId: schemaId,
            preeditTail: preeditTail,
            themeKey: themeKey,
            keyBg: UIColor(palette.keyBackground),
            specialBg: UIColor(palette.specialKeyBackground),
            accentBg: UIColor(palette.accent),
            keyText: UIColor(palette.keyText),
            accentText: UIColor(palette.accentText),
            hintText: UIColor(palette.hintText),
            shadowColor: UIColor(palette.keyShadow)
        )
    }
}

// MARK: - iPad 5-Row Full-Size Desktop Keyboard Layout (Apple iPadOS Style)

private struct IPadFullKeyboardView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette

    private struct DualKeySpec: Identifiable {
        let id: String
        let primary: String
        let secondary: String
    }

    private var row1DualKeys: [DualKeySpec] {
        let cn = !viewModel.isAsciiMode
        return [
            DualKeySpec(id: "grave", primary: cn ? "·" : "`", secondary: "~"),
            DualKeySpec(id: "1", primary: "1", secondary: "!"),
            DualKeySpec(id: "2", primary: "2", secondary: "@"),
            DualKeySpec(id: "3", primary: "3", secondary: "#"),
            DualKeySpec(id: "4", primary: "4", secondary: "$"),
            DualKeySpec(id: "5", primary: "5", secondary: "%"),
            DualKeySpec(id: "6", primary: "6", secondary: cn ? "……" : "^"),
            DualKeySpec(id: "7", primary: "7", secondary: "&"),
            DualKeySpec(id: "8", primary: "8", secondary: "*"),
            DualKeySpec(id: "9", primary: "9", secondary: "("),
            DualKeySpec(id: "0", primary: "0", secondary: ")"),
            DualKeySpec(id: "minus", primary: "-", secondary: cn ? "——" : "_"),
            DualKeySpec(id: "equal", primary: "=", secondary: "+"),
        ]
    }

    private let row2Letters = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private let row3Letters = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private let row4Letters = ["z", "x", "c", "v", "b", "n", "m"]

    var body: some View {
        let isUpper = viewModel.shiftState != .off
        let cn = !viewModel.isAsciiMode
        let showHints = cn && viewModel.showDoublePinyinHints

        GeometryReader { geo in
            let padH: CGFloat = 10
            let padV: CGFloat = 8
            let gapH: CGFloat = max(7, min(11, geo.size.width * 0.008))
            let gapV: CGFloat = max(8, min(12, geo.size.height * 0.025))
            let usableW = max(320, geo.size.width - padH * 2)
            // Native Apple iPad proportions: Row 1 (number/symbol) is ~0.75x the height of Rows 2–5
            let availH = max(240, geo.size.height - padV * 2 - gapV * 4)
            let mainRowH = availH / 4.75
            let numRowH = mainRowH * 0.75
            let letterFontSize = max(23, min(30, mainRowH * 0.35))
            let keyRadius: CGFloat = max(10, min(13, mainRowH * 0.16))

            // Base unit width computed per row matching Apple's iPad key ratios
            let unit1 = (usableW - gapH * 13) / 14.65
            let unit2 = (usableW - gapH * 13) / 14.45
            let unit3 = (usableW - gapH * 12) / 14.60
            let unit4 = (usableW - gapH * 11) / 14.10

            VStack(spacing: gapV) {
                // Row 1: ·/~  1/! ... 0/)  -/——  =/+  Delete (compact ~0.75x height like native iPad)
                HStack(spacing: gapH) {
                    ForEach(row1DualKeys) { spec in
                        IPadDualKey(
                            primary: spec.primary,
                            secondary: spec.secondary,
                            isShifted: isUpper,
                            isCompactRow: true,
                            cornerRadius: keyRadius,
                            rowHeight: numRowH,
                            palette: palette
                        ) { text in
                            viewModel.insertPlainText(text, commitComposition: true)
                        }
                        .frame(width: unit1, height: numRowH)
                    }

                    IPadAlignedActionKey(
                        icon: "delete.left",
                        alignment: .trailing,
                        isAccent: false,
                        isRepeating: true,
                        isCompactRow: true,
                        cornerRadius: keyRadius,
                        rowHeight: numRowH,
                        palette: palette
                    ) {
                        viewModel.tapBackspace()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: numRowH)
                }

                // Row 2: Tab | q..p | 「/『 | 」/』 | 、/|
                HStack(spacing: gapH) {
                    IPadAlignedActionKey(
                        icon: "arrow.right.to.line",
                        alignment: .leading,
                        isAccent: false,
                        cornerRadius: keyRadius,
                        rowHeight: mainRowH,
                        palette: palette
                    ) {
                        viewModel.insertPlainText("\t", commitComposition: true)
                    }
                    .frame(width: unit2 * 1.45, height: mainRowH)

                    ForEach(row2Letters, id: \.self) { lower in
                        let hint = showHints ? DoublePinyinHints.hint(for: lower, schema: viewModel.activeSchemaId) : nil
                        IPadLetterKey(
                            display: isUpper ? lower.uppercased() : lower,
                            hint: hint,
                            fontSize: letterFontSize,
                            cornerRadius: keyRadius,
                            palette: palette
                        ) {
                            viewModel.tapLetter(lower)
                        }
                        .frame(width: unit2, height: mainRowH)
                    }

                    IPadDualKey(primary: cn ? "「" : "[", secondary: cn ? "『" : "{", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(width: unit2, height: mainRowH)

                    IPadDualKey(primary: cn ? "」" : "]", secondary: cn ? "』" : "}", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(width: unit2, height: mainRowH)

                    IPadDualKey(primary: cn ? "、" : "\\", secondary: "|", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: mainRowH)
                }

                // Row 3: abc/中 | a..l | ;/: | '/" | Return/Send
                HStack(spacing: gapH) {
                    IPadAlignedActionKey(
                        title: viewModel.isAsciiMode ? "中" : "abc",
                        alignment: .leading,
                        isAccent: false,
                        cornerRadius: keyRadius,
                        rowHeight: mainRowH,
                        palette: palette
                    ) {
                        viewModel.toggleAsciiMode()
                    }
                    .frame(width: unit3 * 1.65, height: mainRowH)

                    ForEach(row3Letters, id: \.self) { lower in
                        let hint = showHints ? DoublePinyinHints.hint(for: lower, schema: viewModel.activeSchemaId) : nil
                        IPadLetterKey(
                            display: isUpper ? lower.uppercased() : lower,
                            hint: hint,
                            fontSize: letterFontSize,
                            cornerRadius: keyRadius,
                            palette: palette
                        ) {
                            viewModel.tapLetter(lower)
                        }
                        .frame(width: unit3, height: mainRowH)
                    }

                    IPadDualKey(primary: cn ? "；" : ";", secondary: cn ? "：" : ":", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(width: unit3, height: mainRowH)

                    IPadDualKey(primary: cn ? "’" : "'", secondary: cn ? "”" : "\"", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(width: unit3, height: mainRowH)

                    IPadAlignedActionKey(
                        title: viewModel.isSendReturnKey ? nil : viewModel.returnKeyTitle,
                        icon: viewModel.isSendReturnKey ? "arrow.up" : nil,
                        alignment: .trailing,
                        isAccent: viewModel.presentation.snapshot.isComposing || viewModel.isSendReturnKey,
                        cornerRadius: keyRadius,
                        rowHeight: mainRowH,
                        palette: palette
                    ) {
                        viewModel.tapReturn()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: mainRowH)
                }

                // Row 4: Shift | z..m | ，/《 | 。/》 | / / ? | Shift
                HStack(spacing: gapH) {
                    IPadAlignedActionKey(
                        icon: viewModel.shiftState == .capsLock ? "capslock.fill" : (isUpper ? "shift.fill" : "shift"),
                        alignment: .leading,
                        isAccent: isUpper,
                        cornerRadius: keyRadius,
                        rowHeight: mainRowH,
                        palette: palette
                    ) {
                        viewModel.tapShift()
                    }
                    .frame(width: unit4 * 2.05, height: mainRowH)

                    ForEach(row4Letters, id: \.self) { lower in
                        let hint = showHints ? DoublePinyinHints.hint(for: lower, schema: viewModel.activeSchemaId) : nil
                        IPadLetterKey(
                            display: isUpper ? lower.uppercased() : lower,
                            hint: hint,
                            fontSize: letterFontSize,
                            cornerRadius: keyRadius,
                            palette: palette
                        ) {
                            viewModel.tapLetter(lower)
                        }
                        .frame(width: unit4, height: mainRowH)
                    }

                    IPadDualKey(primary: cn ? "，" : ",", secondary: cn ? "《" : "<", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(width: unit4, height: mainRowH)

                    IPadDualKey(primary: cn ? "。" : ".", secondary: cn ? "》" : ">", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(width: unit4, height: mainRowH)

                    IPadDualKey(primary: "/", secondary: cn ? "？" : "?", isShifted: isUpper, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.insertPlainText($0, commitComposition: true)
                    }
                    .frame(width: unit4, height: mainRowH)

                    IPadAlignedActionKey(
                        icon: viewModel.shiftState == .capsLock ? "capslock.fill" : (isUpper ? "shift.fill" : "shift"),
                        alignment: .trailing,
                        isAccent: isUpper,
                        cornerRadius: keyRadius,
                        rowHeight: mainRowH,
                        palette: palette
                    ) {
                        viewModel.tapShift()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: mainRowH)
                }

                // Row 5: Globe | .?123 | Emoji | Spacebar | 简/繁 | .?123 | Dismiss
                HStack(spacing: gapH) {
                    if viewModel.needsGlobeKey {
                        IPadAlignedActionKey(icon: "globe", alignment: .leading, isAccent: false, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                            viewModel.advanceToNextInputMode()
                        }
                        .frame(width: unit1 * 1.35, height: mainRowH)
                    }

                    IPadAlignedActionKey(title: ".?123", alignment: .leading, isAccent: false, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.panelMode = .numbersSymbols
                    }
                    .frame(width: unit1 * 1.35, height: mainRowH)

                    IPadAlignedActionKey(icon: "face.smiling", alignment: .leading, isAccent: false, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.panelMode = .emoji
                    }
                    .frame(width: unit1 * 1.20, height: mainRowH)

                    SpacebarTrackpadKey(viewModel: viewModel, palette: palette)
                        .frame(maxWidth: .infinity)
                        .frame(height: mainRowH + 8)
                        .padding(.vertical, -4)

                    IPadAlignedActionKey(
                        title: viewModel.isTraditionalChinese ? "繁" : "简",
                        alignment: .center,
                        isAccent: viewModel.isTraditionalChinese,
                        cornerRadius: keyRadius,
                        rowHeight: mainRowH,
                        palette: palette
                    ) {
                        viewModel.toggleTraditionalChinese()
                    }
                    .frame(width: unit1 * 1.05, height: mainRowH)

                    IPadAlignedActionKey(title: ".?123", alignment: .trailing, isAccent: false, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.panelMode = .numbersSymbols
                    }
                    .frame(width: unit1 * 1.50, height: mainRowH)

                    IPadAlignedActionKey(icon: "keyboard.chevron.compact.down", alignment: .trailing, isAccent: false, cornerRadius: keyRadius, rowHeight: mainRowH, palette: palette) {
                        viewModel.dismissKeyboard()
                    }
                    .frame(width: unit1 * 1.50, height: mainRowH)
                }
            }
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
        }
    }
}

/// iPad dual-label key supporting tap (primary) and Apple-style downward flick (upper secondary symbol).
private struct IPadDualKey: View {
    let primary: String
    let secondary: String
    let isShifted: Bool
    var isCompactRow: Bool = false
    var cornerRadius: CGFloat = 11
    var rowHeight: CGFloat = 68
    let palette: KeyboardThemePalette
    let onEmit: (String) -> Void

    @State private var isPressed = false
    @State private var isFlicking = false

    var body: some View {
        let secSize = max(13, min(17, rowHeight * (isCompactRow ? 0.24 : 0.21)))
        let priSize = max(18, min(23, rowHeight * (isCompactRow ? 0.34 : 0.28)))
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(isPressed ? palette.keyBackground.opacity(0.75) : palette.keyBackground)
                .shadow(color: palette.keyShadow, radius: 0, x: 0, y: 1)

            VStack(spacing: isCompactRow ? 2 : 4) {
                Text(secondary)
                    .font(.system(size: isFlicking ? secSize + 3 : secSize, weight: isFlicking ? .semibold : .regular))
                    .foregroundStyle(isFlicking ? palette.accent : palette.hintText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(primary)
                    .font(.system(size: priSize, weight: .regular))
                    .foregroundStyle(isFlicking ? palette.hintText : palette.keyText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    isPressed = true
                    isFlicking = value.translation.height >= 14
                }
                .onEnded { value in
                    let flick = value.translation.height >= 14
                    isPressed = false
                    isFlicking = false
                    onEmit((flick || isShifted) ? secondary : primary)
                }
        )
    }
}

private struct IPadLetterKey: View {
    let display: String
    let hint: String?
    var fontSize: CGFloat = 26
    var cornerRadius: CGFloat = 11
    let palette: KeyboardThemePalette
    let onTap: () -> Void

    var body: some View {
        InstantTouchKey(
            title: display,
            hint: hint,
            fontSize: hint == nil ? fontSize : max(20, fontSize - 4),
            fontWeight: .regular,
            cornerRadius: cornerRadius,
            capInsets: .zero,
            backgroundColor: palette.keyBackground,
            foregroundColor: palette.keyText,
            hintColor: palette.hintText,
            shadowColor: palette.keyShadow,
            onTouchDown: onTap
        )
    }
}

private struct IPadAlignedActionKey: View {
    var title: String? = nil
    var icon: String? = nil
    let alignment: HorizontalAlignment
    let isAccent: Bool
    var isRepeating: Bool = false
    var isCompactRow: Bool = false
    var cornerRadius: CGFloat = 11
    var rowHeight: CGFloat = 68
    let palette: KeyboardThemePalette
    let onTap: () -> Void

    @State private var isPressed = false
    @State private var repeatTask: Task<Void, Never>?

    var body: some View {
        let iconSize = max(18, min(24, rowHeight * (isCompactRow ? 0.34 : 0.29)))
        let textSize = max(16, min(20, rowHeight * 0.24))
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(isAccent ? palette.accent : palette.specialKeyBackground)
                .overlay {
                    if isPressed {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color.white.opacity(0.22))
                    }
                }
                .shadow(color: palette.keyShadow, radius: 0, x: 0, y: 1)

            HStack {
                if alignment == .trailing || alignment == .center { Spacer(minLength: 0) }
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: iconSize, weight: .medium))
                        .foregroundStyle(isAccent ? palette.accentText : palette.keyText)
                } else if let title {
                    Text(title)
                        .font(.system(size: textSize, weight: .medium))
                        .foregroundStyle(isAccent ? palette.accentText : palette.keyText)
                }
                if alignment == .leading || alignment == .center { Spacer(minLength: 0) }
            }
            .padding(.horizontal, 16)
            .padding(.top, isCompactRow ? 6 : max(14, rowHeight * 0.26))
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressed else { return }
                    isPressed = true
                    onTap()
                    if isRepeating {
                        repeatTask?.cancel()
                        repeatTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            while !Task.isCancelled && isPressed {
                                onTap()
                                try? await Task.sleep(nanoseconds: 65_000_000)
                            }
                        }
                    }
                }
                .onEnded { _ in
                    isPressed = false
                    repeatTask?.cancel()
                    repeatTask = nil
                }
        )
    }
}

// MARK: - 26-Key QWERTY Layout (iPhone)

private struct LettersKeyboardView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let showHints = !viewModel.isAsciiMode && viewModel.showDoublePinyinHints
        let preedit = viewModel.presentation.preeditText
        let preeditTail = String(preedit.suffix(2))
        let themeKey = "\(viewModel.themeId.rawValue)-\(colorScheme == .dark ? "d" : "l")"
        let bottomRowH: CGFloat = 54
        let canvasH = max(140, viewModel.keysAreaHeight - bottomRowH)

        VStack(spacing: 0) {
            // Rows 1–3 (+ optional top number row): single uniform-size multi-touch UIKit canvas
            UniformQWERTYTouchSurface(
                shiftState: viewModel.shiftState,
                isAsciiMode: viewModel.isAsciiMode,
                showHints: showHints,
                showNumberRow: viewModel.showsNumberRowInCurrentPanel,
                swipeEnabled: viewModel.isSwipeEffectivelyEnabled,
                schemaId: viewModel.activeSchemaId,
                preeditTail: preeditTail,
                themeKey: themeKey,
                palette: palette,
                onDigit: { viewModel.insertPlainText($0, commitComposition: true) },
                onLetter: { viewModel.tapLetter($0) },
                onShift: { viewModel.tapShift() },
                onDelete: { viewModel.tapBackspace() },
                onSwipeActiveChanged: { active in
                    viewModel.setSwipingActive(active)
                },
                onSwipeCompleted: { pts, centers, kw, needsUndo in
                    viewModel.handleSwipe(points: pts, keyCenters: centers, keyWidth: kw, undoLeadingTap: needsUndo)
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: canvasH)
            .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)

            // Row 4 (Bottom: 123 | 中/英 | Emoji | [Globe] | Spacebar | 简/繁 | Return/Send)
            HStack(spacing: 0) {
                ActionKeyButton(
                    title: "123",
                    width: 44,
                    capInsets: UIEdgeInsets(top: 3.5, left: 4, bottom: 6, right: 2.5),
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
                    title: (viewModel.isSendReturnKey && !viewModel.presentation.snapshot.isComposing) ? nil : (viewModel.presentation.snapshot.isComposing ? "确认" : viewModel.returnKeyTitle),
                    iconName: (viewModel.isSendReturnKey && !viewModel.presentation.snapshot.isComposing) ? "arrow.up" : nil,
                    fontSize: (viewModel.isSendReturnKey && !viewModel.presentation.snapshot.isComposing) ? 19 : 15,
                    fontWeight: .semibold,
                    cornerRadius: 10,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 4),
                    backgroundColor: (viewModel.presentation.snapshot.isComposing || viewModel.isSendReturnKey) ? palette.accent : palette.specialKeyBackground,
                    foregroundColor: (viewModel.presentation.snapshot.isComposing || viewModel.isSendReturnKey) ? palette.accentText : palette.keyText,
                    shadowColor: palette.keyShadow,
                    onTouchDown: { viewModel.tapReturn() }
                )
                .frame(width: 74)
                .frame(maxHeight: .infinity)
                .opacity(viewModel.isTrackpadMode ? 0.25 : 1.0)
            }
            .frame(height: 54)
            .allowsHitTesting(!viewModel.isSwipingActive)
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

    private var cornerBadge: String {
        if viewModel.isAsciiMode { return "EN" }
        return viewModel.isTraditionalChinese ? "繁" : "拼"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(viewModel.isTrackpadMode ? palette.accent.opacity(0.20) : palette.keyBackground)
                .shadow(color: palette.keyShadow, radius: 0, x: 0, y: 1)

            if viewModel.isTrackpadMode {
                Text("‹ 滑动移动光标 ›")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
            } else {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(cornerBadge)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.hintText.opacity(0.85))
                            .padding(.trailing, 8)
                            .padding(.bottom, 5)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if isPressed && !viewModel.isTrackpadMode {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.18))
            }
        }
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
                        } else if abs(value.translation.width) > 12 && abs(value.translation.height) <= 36 {
                            // Fast horizontal swipe on spacebar enters trackpad mode immediately
                            // (upstream 36pt vertical threshold avoids mis-triggering on vertical drift)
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
            fontSize: icon != nil ? 17 : 14.5,
            fontWeight: .medium,
            cornerRadius: 10,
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
            fontSize: 18,
            fontWeight: .medium,
            cornerRadius: 10,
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

// MARK: - Apple-Style 3-Page Symbols Panel (Chinese / More / Code + Dynamic Date/Time)

private struct SymbolsKeyboardView: View {
    enum SymbolPage: Int, CaseIterable {
        case standard = 0
        case more = 1
        case code = 2

        var nextButtonTitle: String {
            switch self {
            case .standard: return "#+="
            case .more: return "代码"
            case .code: return "123"
            }
        }
    }

    @ObservedObject var viewModel: KeyboardViewModel
    let palette: KeyboardThemePalette
    @State private var page: SymbolPage = .standard

    private let page1Row1 = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    private let page1Row2 = ["-", "/", ":", ";", "(", ")", "¥", "@", "“", "”"]
    private let page1Row3 = ["。", "，", "、", "？", "！", "."]

    private let page2Row1 = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]
    private let page2Row2 = ["_", "\\", "|", "~", "<", ">", "€", "£", "$", "·"]
    private let page2Row3 = ["。", "，", "、", "？", "！", "'"]

    private let codeRow1 = ["_", "-", "/", "\\", "|", "=", "+", "*", "%", "#"]
    private let codeRow2 = ["(", ")", "[", "]", "{", "}", "<", ">", "@", "`"]
    private let codeRow3 = [";", ":", "'", "\"", "!", "?"]

    var body: some View {
        let r1: [String] = {
            switch page {
            case .standard: return page1Row1
            case .more: return page2Row1
            case .code: return codeRow1
            }
        }()
        let r2: [String] = {
            switch page {
            case .standard: return page1Row2
            case .more: return page2Row2
            case .code: return codeRow2
            }
        }()
        let r3: [String] = {
            switch page {
            case .standard: return page1Row3
            case .more: return page2Row3
            case .code: return codeRow3
            }
        }()

        let topPad: CGFloat = 2.5
        let bottomRowH: CGFloat = 54
        let pillBarH: CGFloat = (page != .standard) ? 28 : 0
        let symbolRowH = max(38, (viewModel.keysAreaHeight - topPad - bottomRowH - pillBarH) / 3)

        VStack(spacing: 0) {
            // Dynamic offline date/time quick pills when on code/more page
            if page != .standard {
                HStack(spacing: 6) {
                    ForEach(DynamicPhraseExpander.builtInTemplates()) { tpl in
                        Button {
                            viewModel.insertDynamicPhrase(trigger: tpl.trigger)
                        } label: {
                            Text(tpl.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.keyText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(palette.specialKeyBackground, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: pillBarH)
            }

            // Row 1
            HStack(spacing: 0) {
                ForEach(r1, id: \.self) { sym in
                    InstantTouchKey(
                        title: sym,
                        fontSize: 20,
                        fontWeight: .regular,
                        cornerRadius: 10,
                        backgroundColor: palette.keyBackground,
                        foregroundColor: palette.keyText,
                        shadowColor: palette.keyShadow,
                        onTouchDown: { viewModel.tapSymbol(sym) }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: symbolRowH)

            // Row 2
            HStack(spacing: 0) {
                ForEach(r2, id: \.self) { sym in
                    InstantTouchKey(
                        title: sym,
                        fontSize: 19,
                        fontWeight: .regular,
                        cornerRadius: 10,
                        backgroundColor: palette.keyBackground,
                        foregroundColor: palette.keyText,
                        shadowColor: palette.keyShadow,
                        onTouchDown: { viewModel.tapSymbol(sym) }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: symbolRowH)

            // Row 3: cycle (#+= / 代码 / 123) | 6 punctuation keys | Delete
            HStack(spacing: 0) {
                ActionKeyButton(
                    title: page.nextButtonTitle,
                    width: 48,
                    capInsets: UIEdgeInsets(top: 3.5, left: 4, bottom: 3.5, right: 2.5),
                    palette: palette
                ) {
                    let nextRaw = (page.rawValue + 1) % SymbolPage.allCases.count
                    page = SymbolPage(rawValue: nextRaw) ?? .standard
                }

                ForEach(r3, id: \.self) { sym in
                    InstantTouchKey(
                        title: sym,
                        fontSize: 20,
                        fontWeight: .regular,
                        cornerRadius: 10,
                        backgroundColor: palette.keyBackground,
                        foregroundColor: palette.keyText,
                        shadowColor: palette.keyShadow,
                        onTouchDown: { viewModel.tapSymbol(sym) }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                RepeatingDeleteButton(
                    width: 48,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 3.5, right: 4),
                    palette: palette
                ) {
                    viewModel.tapBackspace()
                }
            }
            .frame(height: symbolRowH)

            // Row 4: 拼音 | Emoji | Spacebar | Return/Send
            HStack(spacing: 0) {
                ActionKeyButton(
                    title: "拼音",
                    width: 46,
                    capInsets: UIEdgeInsets(top: 3.5, left: 4, bottom: 6, right: 2.5),
                    palette: palette
                ) {
                    viewModel.panelMode = .letters
                }

                ActionKeyButton(
                    icon: "face.smiling",
                    width: 42,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 2.5),
                    palette: palette
                ) {
                    viewModel.panelMode = .emoji
                }

                SpacebarTrackpadKey(viewModel: viewModel, palette: palette)

                InstantTouchKey(
                    title: viewModel.isSendReturnKey ? nil : viewModel.returnKeyTitle,
                    iconName: viewModel.isSendReturnKey ? "arrow.up" : nil,
                    fontSize: viewModel.isSendReturnKey ? 19 : 15,
                    fontWeight: .semibold,
                    cornerRadius: 10,
                    capInsets: UIEdgeInsets(top: 3.5, left: 2.5, bottom: 6, right: 4),
                    backgroundColor: viewModel.isSendReturnKey ? palette.accent : palette.specialKeyBackground,
                    foregroundColor: viewModel.isSendReturnKey ? palette.accentText : palette.keyText,
                    shadowColor: palette.keyShadow,
                    onTouchDown: { viewModel.tapReturn() }
                )
                .frame(width: 74)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 54)
        }
        .padding(.horizontal, 1.5)
        .padding(.top, 2.5)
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
