import Foundation

/// Images and documents sent with a prompt: `attachments` on the
/// UserPromptSubmit hook, from Claude Code 2.1.348. Files named with `@` are
/// not in it.
///
/// Only the counts are kept. An entry can carry the path of a saved
/// screenshot, which the notch has no use for and should not hold on to.
enum PromptAttachments {
    struct Counts: Equatable { var images = 0; var documents = 0 }

    nonisolated static func counts(_ payload: [String: Any]) -> Counts {
        var c = Counts()
        for item in payload["attachments"] as? [Any] ?? [] {
            switch (item as? [String: Any])?["type"] as? String {
            case "image": c.images += 1
            case "document": c.documents += 1
            default: break
            }
        }
        return c
    }

    /// "2 images", "1 image, 1 document", or empty.
    nonisolated static func summary(_ c: Counts) -> String {
        var parts: [String] = []
        if c.images > 0 {
            parts.append(c.images == 1 ? L("1 image", comment: "Prompt attachments: exactly one image")
                         : String(format: L("%d images", comment: "Prompt attachments: number of images"), c.images))
        }
        if c.documents > 0 {
            parts.append(c.documents == 1 ? L("1 document", comment: "Prompt attachments: exactly one document")
                         : String(format: L("%d documents", comment: "Prompt attachments: number of documents"), c.documents))
        }
        return parts.joined(separator: ", ")
    }
}
