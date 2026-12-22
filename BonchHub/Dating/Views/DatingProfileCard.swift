import SwiftUI

struct DatingProfileCard: View {
    let profile: DatingProfile
    var sharedInterestIDs: Set<String> = []
    var onLike: ((DatingLikeTarget) -> Void)?
    var likedTarget: DatingLikeTarget?
    var likesDimmed = false
    var onOpenPhoto: ((Int) -> Void)?
    var photoNamespace: Namespace.ID?
    var heroMenu: AnyView?

    private var blocks: [DatingRules.CardBlock] {
        DatingRules.cardBlocks(
            photoCount: profile.photos.count,
            answerCount: profile.answers.count,
            hasAbout: !profile.about.isEmpty,
            hasFacts: profile.academic?.line != nil || !profile.interestIDs.isEmpty
        )
    }

    var body: some View {
        LazyVStack(spacing: DatingMetrics.blockSpacing) {
            ForEach(blocks, id: \.self) { block in
                switch block {
                case .hero:
                    hero
                case .facts:
                    facts
                case let .prompt(index):
                    if profile.answers.indices.contains(index) {
                        prompt(profile.answers[index])
                    }
                case let .photo(index):
                    if profile.photos.indices.contains(index) {
                        photo(at: index)
                    }
                case .about:
                    about
                }
            }
        }
    }

    private var hero: some View {
        photoFrame(index: 0) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.4),
                        .init(color: .black.opacity(0.4), location: 0.68),
                        .init(color: .black.opacity(0.78), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 8) {
                    Text(nameLine)
                        .font(.largeTitle.bold())
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
                    DatingFlowLayout(spacing: 6, lineSpacing: 6) {
                        if profile.isVerifiedStudent {
                            DatingVerifiedBadge()
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .datingGlass(tint: .blue.opacity(0.35), in: .capsule)
                        }
                        ForEach(profile.modes) { mode in
                            DatingModeLabel(mode: mode)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .datingGlass(in: .capsule)
                        }
                    }
                    .datingGlassGroup(spacing: 0)
                }
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .padding(.leading, 18)
                .padding(.bottom, 18)
                .padding(.trailing, onLike == nil ? 18 : 78)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(heroAccessibilityLabel)
            }
            .overlay(alignment: .topTrailing) {
                if let heroMenu {
                    heroMenu
                        .environment(\.colorScheme, .dark)
                        .padding(12)
                }
            }
        }
    }

    private var nameLine: String { DatingFormat.nameLine(profile) }

    private var heroAccessibilityLabel: String {
        var parts = [profile.firstName]
        if profile.age > 0 { parts.append(DatingFormat.years(profile.age)) }
        if profile.isVerifiedStudent { parts.append("студент СПбГУТ") }
        if !profile.modes.isEmpty { parts.append("ищет: " + profile.modes.map(\.lookingFor).joined(separator: ", ")) }
        return parts.joined(separator: ", ")
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let line = profile.academic?.line {
                Label(line, systemImage: "graduationcap.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            if !profile.interestIDs.isEmpty {
                DatingFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(interests) { interest in
                        DatingInterestChip(interest: interest, isShared: sharedInterestIDs.contains(interest.id))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
    }

    private var interests: [DatingInterest] {
        let all = profile.interestIDs.compactMap(DatingCatalog.interest)
        return all.filter { sharedInterestIDs.contains($0.id) } + all.filter { !sharedInterestIDs.contains($0.id) }
    }

    private func prompt(_ answer: DatingPromptAnswer) -> some View {
        let target = DatingLikeTarget.prompt(id: answer.promptID)
        let question = DatingCatalog.promptText(answer.promptID)
        return VStack(alignment: .leading, spacing: 10) {
            Text(question)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 12) {
                Text(answer.answer)
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if onLike != nil {
                    likeButton(target: target, label: "Лайк на ответ «\(question)»", inset: 0)
                        .padding(.bottom, -8)
                        .padding(.trailing, DatingMetrics.likeInset - 20)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
        .accessibilityElement(children: .contain)
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("О себе")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(profile.about)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
        .accessibilityElement(children: .combine)
    }

    private func photo(at index: Int) -> some View {
        photoFrame(index: index) { EmptyView() }
    }

    private func photoFrame<Overlay: View>(index: Int, @ViewBuilder overlay: () -> Overlay) -> some View {
        let photo = profile.photos.indices.contains(index) ? profile.photos[index] : nil
        let shape = RoundedRectangle(cornerRadius: DatingMetrics.cardRadius, style: .continuous)
        return Color.clear
            .aspectRatio(DatingMetrics.photoAspect, contentMode: .fit)
            .overlay { DatingPhotoView(photo: photo) }
            .overlay { overlay() }
            .clipShape(shape)
            .contentShape(shape)
            .modifier(PhotoTransitionSource(id: photo?.id, namespace: photoNamespace))
            .id(photo?.id ?? "photo-\(index)")
            .onTapGesture { if photo != nil { onOpenPhoto?(index) } }
            .accessibilityAddTraits(onOpenPhoto == nil ? [] : .isButton)
            .accessibilityHint(onOpenPhoto == nil ? "" : "Открыть фото")
            .overlay(alignment: .bottomTrailing) {
                if let photo {
                    likeButton(
                        target: .photo(id: photo.id),
                        label: "Лайк на фото \(index + 1) из \(profile.photos.count)"
                    )
                    .environment(\.colorScheme, .dark)
                }
            }
    }

    @ViewBuilder
    private func likeButton(target: DatingLikeTarget, label: String, inset: CGFloat = DatingMetrics.likeInset) -> some View {
        if let onLike {
            DatingLikeButton(
                isLiked: likedTarget == target,
                isDimmed: likesDimmed,
                accessibilityLabel: label
            ) {
                onLike(target)
            }
            .padding(inset)
        }
    }
}

struct DatingLikeButton: View {
    let isLiked: Bool
    var isDimmed = false
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.title2.weight(.semibold))
                .foregroundStyle(isLiked ? Color.datingAccent : Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isLiked)
                .frame(width: 34, height: 34)
        }
        .datingGlassCircleButtonStyle()
        .controlSize(.large)
        .opacity(isDimmed && !isLiked ? 0.55 : 1)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isLiked ? "Отправлен" : "")
    }
}

private struct PhotoTransitionSource: ViewModifier {
    let id: String?
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let id, let namespace {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}
