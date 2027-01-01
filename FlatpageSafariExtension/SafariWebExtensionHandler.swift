import Foundation
import SafariServices

public final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    public func beginRequest(with context: NSExtensionContext) {
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: ["status": "ok", "app": "Overcast"]]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
