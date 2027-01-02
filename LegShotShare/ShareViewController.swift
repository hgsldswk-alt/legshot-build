import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private var started = false
    private let status = UILabel()
    private let done = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.numberOfLines = 0
        status.textAlignment = .center
        status.text = "正在收进长腿帮拍…"
        done.setTitle("关闭", for: .normal)
        done.addTarget(self, action: #selector(close), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [status, done])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)])
        preferredContentSize = CGSize(width: 360, height: 210)
        done.isHidden = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        Task {
            do {
                let book = try await collect()
                let provider = (extensionContext?.inputItems as? [NSExtensionItem])?.flatMap { $0.attachments ?? [] }.first
                let completeBook = provider?.hasItemConformingToTypeIdentifier(UTType.poseBook.identifier) == true
                try SharedInbox.receive(book, loose: !completeBook)
                if book.items.allSatisfy({ $0.link != nil }) {
                    status.text = "已收下网页链接。平台没有提供原图，可在素材夹补图。"
                    done.isHidden = false
                } else { close() }
            } catch {
                status.text = error.localizedDescription
                done.isHidden = false
            }
        }
    }

    @objc private func close() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    private func collect() async throws -> PosePack {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let sources = items.flatMap { $0.attachments ?? [] }
        guard sources.count <= PosePack.countLimit else { throw PackIssue.tooLarge }
        var cards: [PoseCard] = []
        var size = 0
        for provider in sources {
            func offers(_ type: UTType) -> Bool { provider.hasItemConformingToTypeIdentifier(type.identifier) }
            if offers(.poseBook) {
                guard sources.count == 1 else { throw PackIssue.unsupported }
                return try PosePack.decode(try await data(provider, type: .poseBook))
            }
            if offers(.image) {
                let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }.filter { $0.conforms(to:.image) && $0 != .image }
                var image: Data?
                for type in Array(types.prefix(3)) + [.image] {
                    guard let raw = try? await data(provider,type:type) else { continue }
                    if let clean = try? autoreleasepool(invoking:{ try PoseCard.cleanImage(raw) }) { image = clean; break }
                }
                guard let bytes = image else {
                    if let link = await webCard(provider) {
                        if !cards.contains(link) { cards.append(link) }
                        continue
                    }
                    throw PackIssue.unsupported
                }
                size += bytes.count
                guard size <= PosePack.limit * 3/4 else { throw PackIssue.tooLarge }
                cards.append(PoseCard(title: "参考图 \(cards.count + 1)", jpeg: bytes))
            } else if let c = await webCard(provider), !cards.contains(c) {
                cards.append(c)
            }
        }
        if cards.isEmpty, let link = items.compactMap({ $0.attributedContentText?.string }).compactMap(PoseCard.sharedText).first {
            cards.append(link)
        }
        guard !cards.isEmpty else { throw PackIssue.unsupported }
        return PosePack(name: "分享收件箱", items: cards)
    }

    private func webCard(_ provider: NSItemProvider) async -> PoseCard? {
        for type in [UTType.url, .plainText] where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            guard let value = try? await provider.loadItem(forTypeIdentifier:type.identifier,options:nil) else { continue }
            let text: String?
            if let url = value as? URL { text = url.absoluteString }
            else if let data = value as? Data, data.count <= 32768 { text = String(data:data,encoding:.utf8) }
            else { text = (value as? String) ?? (value as? NSAttributedString)?.string }
            if let text, let card = PoseCard.sharedText(text) { return card }
        }
        return nil
    }

    private func data(_ provider: NSItemProvider, type: UTType) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { bytes, _ in
                if let bytes { continuation.resume(returning: bytes) }
                else { continuation.resume(throwing: PackIssue.unsupported) }
            }
        }
    }
}
