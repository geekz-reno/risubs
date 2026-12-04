import Foundation

public struct SubscriptionPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let category: SubscriptionCategory
    public let defaultPrice: Decimal
    public let defaultCurrency: String
    public let defaultCycle: BillingCycle
    public let websiteURL: String
    public let symbolName: String
    public let accentHex: String

    public init(
        id: String,
        name: String,
        category: SubscriptionCategory,
        defaultPrice: Decimal,
        defaultCurrency: String = "USD",
        defaultCycle: BillingCycle = .monthly,
        websiteURL: String,
        symbolName: String,
        accentHex: String
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.defaultPrice = defaultPrice
        self.defaultCurrency = defaultCurrency
        self.defaultCycle = defaultCycle
        self.websiteURL = websiteURL
        self.symbolName = symbolName
        self.accentHex = accentHex
    }
}

public enum SubscriptionPresets {
    public static let all: [SubscriptionPreset] = [
        // AI
        SubscriptionPreset(
            id: "chatgpt-plus",
            name: "ChatGPT Plus",
            category: .ai,
            defaultPrice: 20,
            websiteURL: "https://chatgpt.com",
            symbolName: "sparkles",
            accentHex: "#10A37F"
        ),
        SubscriptionPreset(
            id: "chatgpt-pro",
            name: "ChatGPT Pro",
            category: .ai,
            defaultPrice: 200,
            websiteURL: "https://chatgpt.com",
            symbolName: "sparkles",
            accentHex: "#0D8A6A"
        ),
        SubscriptionPreset(
            id: "gemini-ai-pro",
            name: "Gemini AI Pro",
            category: .ai,
            defaultPrice: Decimal(string: "19.99")!,
            websiteURL: "https://gemini.google.com",
            symbolName: "sparkle",
            accentHex: "#4285F4"
        ),
        SubscriptionPreset(
            id: "gemini-ai-ultra",
            name: "Gemini AI Ultra",
            category: .ai,
            defaultPrice: Decimal(string: "249.99")!,
            websiteURL: "https://gemini.google.com",
            symbolName: "sparkle",
            accentHex: "#1A73E8"
        ),
        SubscriptionPreset(
            id: "claude-pro",
            name: "Claude Pro",
            category: .ai,
            defaultPrice: 20,
            websiteURL: "https://claude.ai",
            symbolName: "brain.head.profile",
            accentHex: "#D97757"
        ),
        SubscriptionPreset(
            id: "claude-max",
            name: "Claude Max",
            category: .ai,
            defaultPrice: 100,
            websiteURL: "https://claude.ai",
            symbolName: "brain.head.profile",
            accentHex: "#C25D3B"
        ),
        SubscriptionPreset(
            id: "cursor-pro",
            name: "Cursor Pro",
            category: .ai,
            defaultPrice: 20,
            websiteURL: "https://cursor.com",
            symbolName: "cursorarrow.rays",
            accentHex: "#3B82F6"
        ),
        SubscriptionPreset(
            id: "github-copilot",
            name: "GitHub Copilot",
            category: .dev,
            defaultPrice: 10,
            websiteURL: "https://github.com",
            symbolName: "chevron.left.forwardslash.chevron.right",
            accentHex: "#24292F"
        ),
        SubscriptionPreset(
            id: "perplexity-pro",
            name: "Perplexity Pro",
            category: .ai,
            defaultPrice: 20,
            websiteURL: "https://perplexity.ai",
            symbolName: "magnifyingglass.circle.fill",
            accentHex: "#20808D"
        ),
        SubscriptionPreset(
            id: "midjourney",
            name: "Midjourney",
            category: .ai,
            defaultPrice: 10,
            websiteURL: "https://midjourney.com",
            symbolName: "paintbrush.pointed.fill",
            accentHex: "#5865F2"
        ),
        // Dev & Cloud
        SubscriptionPreset(
            id: "icloud-plus",
            name: "Apple iCloud+",
            category: .cloud,
            defaultPrice: Decimal(string: "2.99")!,
            websiteURL: "https://icloud.com",
            symbolName: "icloud.fill",
            accentHex: "#007AFF"
        ),
        SubscriptionPreset(
            id: "vercel-pro",
            name: "Vercel Pro",
            category: .cloud,
            defaultPrice: 20,
            websiteURL: "https://vercel.com",
            symbolName: "triangle.fill",
            accentHex: "#171717"
        ),
        SubscriptionPreset(
            id: "jetbrains",
            name: "JetBrains",
            category: .dev,
            defaultPrice: Decimal(string: "28.90")!,
            websiteURL: "https://jetbrains.com",
            symbolName: "hammer.fill",
            accentHex: "#FE315D"
        ),
        SubscriptionPreset(
            id: "cloudflare",
            name: "Cloudflare",
            category: .cloud,
            defaultPrice: 20,
            websiteURL: "https://cloudflare.com",
            symbolName: "network",
            accentHex: "#F38020"
        ),
        // Media & Productivity
        SubscriptionPreset(
            id: "spotify",
            name: "Spotify",
            category: .media,
            defaultPrice: Decimal(string: "11.99")!,
            websiteURL: "https://spotify.com",
            symbolName: "music.note",
            accentHex: "#1DB954"
        ),
        SubscriptionPreset(
            id: "youtube-premium",
            name: "YouTube Premium",
            category: .media,
            defaultPrice: Decimal(string: "13.99")!,
            websiteURL: "https://youtube.com",
            symbolName: "play.rectangle.fill",
            accentHex: "#FF0000"
        ),
        SubscriptionPreset(
            id: "netflix",
            name: "Netflix",
            category: .media,
            defaultPrice: Decimal(string: "15.49")!,
            websiteURL: "https://netflix.com",
            symbolName: "film.fill",
            accentHex: "#E50914"
        ),
        SubscriptionPreset(
            id: "notion-plus",
            name: "Notion Plus",
            category: .productivity,
            defaultPrice: 10,
            websiteURL: "https://notion.so",
            symbolName: "doc.text.fill",
            accentHex: "#2F3437"
        ),
        SubscriptionPreset(
            id: "1password",
            name: "1Password",
            category: .utilities,
            defaultPrice: Decimal(string: "2.99")!,
            websiteURL: "https://1password.com",
            symbolName: "key.fill",
            accentHex: "#0572EC"
        ),
        SubscriptionPreset(
            id: "raycast-pro",
            name: "Raycast Pro",
            category: .productivity,
            defaultPrice: 8,
            websiteURL: "https://raycast.com",
            symbolName: "bolt.fill",
            accentHex: "#FF6363"
        )
    ]
}
