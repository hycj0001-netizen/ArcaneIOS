import SwiftUI

/// 浅灰磨砂圆角确认弹窗（对应 beta134：删除站点确认窗与下载/删缓存弹窗统一）。
/// 风格：浅灰底 + 细白边 + 圆角；取消是灰底钮，确认（删除/恢复）是蓝底白字钮。
struct FrostedConfirmDialog: View {
    let title: String
    let message: String?
    var confirmTitle: String = "删除"
    var cancelTitle: String = "取消"
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { onCancel() }
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let message = message, !message.isEmpty {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Button(action: onCancel) {
                        Text(cancelTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    Button(action: onConfirm) {
                        Text(confirmTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .frame(maxWidth: 320)
            .background(Color(uiColor: .systemGray5).opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.6), lineWidth: 0.8)
            )
            .padding(.horizontal, 36)
        }
    }
}

extension View {
    /// 在当前视图上叠加浅灰磨砂确认弹窗。
    func frostedConfirm(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        confirmTitle: String = "删除",
        cancelTitle: String = "取消",
        onConfirm: @escaping () -> Void,
        onCancel: (() -> Void)? = nil
    ) -> some View {
        ZStack {
            self
            if isPresented.wrappedValue {
                FrostedConfirmDialog(
                    title: title,
                    message: message,
                    confirmTitle: confirmTitle,
                    cancelTitle: cancelTitle,
                    onCancel: {
                        isPresented.wrappedValue = false
                        onCancel?()
                    },
                    onConfirm: {
                        isPresented.wrappedValue = false
                        onConfirm()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(100)
            }
        }
        .animation(.easeOut(duration: 0.16), value: isPresented.wrappedValue)
    }
}
