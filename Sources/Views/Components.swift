import SwiftUI

/// 封面组件：AsyncImage 加载 + 占位图，自动裁剪到给定尺寸。
struct PosterImage: View {
    let url: String
    var width: CGFloat? = nil
    var height: CGFloat? = nil

    var body: some View {
        imageContent
            .modifier(PosterFrame(width: width, height: height))
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private var imageContent: some View {
        if let safe = Optional(ImageGuard.normalize(url)), !safe.isEmpty, let u = URL(string: safe) {
            AsyncImage(url: u) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: .fill)
                case .failure:
                    placeholder
                case .empty:
                    ProgressView()
                @unknown default:
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Image(systemName: "film")
            .font(.title2)
            .foregroundStyle(.secondary)
    }
}

private struct PosterFrame: ViewModifier {
    let width: CGFloat?
    let height: CGFloat?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let w = width, let h = height {
            content.frame(width: w, height: h).clipped()
        } else {
            content.frame(maxWidth: .infinity).frame(height: height ?? 150).clipped()
        }
    }
}

struct VideoCard: View {
    let video: CmsVideo
    @AppStorage(PosterStyleKey.storage) private var styleRaw = PosterStyle.rounded.rawValue

    private var style: PosterStyle { PosterStyle.from(styleRaw) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PosterImage(url: video.pic, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: style.cornerRadius))
                .overlay(alignment: .topLeading) {
                    VideoBadgesOverlay(video: video).padding(4)
                }
            Text(video.name)
                .font(.footnote)
                .lineLimit(2)
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var subtitle: String {
        if !video.remark.isEmpty { return video.remark }
        if !video.year.isEmpty { return video.year }
        return video.typeName
    }
}
