import Foundation
import Testing
@testable import RisubsCore

@Suite("LocalStore")
struct LocalStoreTests {
    @Test("Atomic save, load, merge, replaceAll backup, and corrupt JSON rejection")
    func persistenceAndBackupRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("risubs-store-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalStore(baseDirectoryURL: tempDir)
        let sub1 = Subscription(
            name: "ChatGPT Plus",
            category: .ai,
            price: 20,
            currency: "USD",
            convertedPrice: 330_000,
            convertedCurrency: "IDR",
            exchangeRateUsed: 16_500,
            nextBillingDate: LocalDate(year: 2026, month: 12, day: 15),
            websiteURL: "https://chatgpt.com",
            iconDomain: "chatgpt.com",
            accountEmail: "personal@gmail.com"
        )
        let db1 = RisubsDatabase(
            settings: AppSettings(displayCurrency: "IDR", savedEmails: ["personal@gmail.com"]),
            subscriptions: [sub1]
        )
        try store.save(db1)

        let loaded = try store.load()
        #expect(loaded.subscriptions.count == 1)
        #expect(loaded.subscriptions[0].convertedPrice == 330_000)
        #expect(loaded.subscriptions[0].exchangeRateUsed == 16_500)
        #expect(loaded.subscriptions[0].iconDomain == "chatgpt.com")
        #expect(loaded.subscriptions[0].accountEmail == "personal@gmail.com")
        #expect(loaded.settings.savedEmails == ["personal@gmail.com"])

        // Corrupt backup must throw without touching existing file
        #expect(throws: LocalStoreError.self) {
            _ = try store.decodeBackup(Data("{broken json".utf8))
        }
        #expect(try store.load().subscriptions.count == 1)

        // Merge adds new subscription while keeping existing
        let sub2 = Subscription(
            name: "Gemini AI Pro",
            category: .ai,
            price: Decimal(string: "19.99")!,
            currency: "USD",
            nextBillingDate: LocalDate(year: 2026, month: 12, day: 20)
        )
        let backupData = try store.exportJSON(RisubsDatabase(subscriptions: [sub2]))
        let decodedBackup = try store.decodeBackup(backupData)
        let mergeResult = try store.applyImport(decodedBackup, into: loaded, mode: .merge)
        #expect(mergeResult.added == 1)
        #expect(mergeResult.database.subscriptions.count == 2)

        // ReplaceAll writes .bak before overwriting
        let replaceResult = try store.applyImport(decodedBackup, into: mergeResult.database, mode: .replaceAll)
        #expect(replaceResult.database.subscriptions.count == 1)
        #expect(FileManager.default.fileExists(atPath: store.backupFileURL.path))
    }

    @Test("Backward-compatible decoding when legacy JSON omits accountEmail and savedEmails")
    func decodesLegacySchemaWithoutEmails() throws {
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "settings": {
            "defaultCurrency": "USD",
            "displayCurrency": "IDR",
            "reminderHour": 9,
            "reminderMinute": 0,
            "defaultLeadDays": [3, 1, 0],
            "trialLeadDays": [3, 1, 0]
          },
          "subscriptions": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "name": "ChatGPT Plus",
              "category": "ai",
              "price": 20,
              "currency": "USD",
              "billingCycle": { "type": "monthly" },
              "nextBillingDate": "2026-12-20",
              "billingAnchorDay": 20,
              "status": "active",
              "autoRenew": true,
              "remindersEnabled": true,
              "notes": "",
              "symbolName": "sparkles",
              "accentHex": "#10A37F",
              "createdAt": "2026-12-04T00:00:00Z",
              "updatedAt": "2026-12-04T00:00:00Z"
            }
          ]
        }
        """
        let store = LocalStore()
        let decoded = try store.decodeBackup(Data(legacyJSON.utf8))
        #expect(decoded.settings.savedEmails.isEmpty)
        #expect(decoded.subscriptions.count == 1)
        #expect(decoded.subscriptions[0].accountEmail == nil)
    }

    @Test("Public host validation blocks localhost, private IPs, and non-HTTP schemes")
    func hostValidationSecurity() {
        #expect(LocalStore.normalizedPublicHost(from: "chatgpt.com") == "chatgpt.com")
        #expect(LocalStore.normalizedPublicHost(from: "https://www.gemini.google.com/app") == "gemini.google.com")
        #expect(LocalStore.normalizedPublicHost(from: "HTTP://Claude.AI/settings") == "claude.ai")

        // Blocked local / private / unsafe inputs
        #expect(LocalStore.normalizedPublicHost(from: "localhost") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "http://localhost:8080") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "http://127.0.0.1/admin") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "http://192.168.1.1") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "http://10.0.0.5") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "http://169.254.169.254/latest") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "http://172.16.0.1") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "file:///etc/passwd") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "myhost.local") == nil)
        #expect(LocalStore.normalizedPublicHost(from: "http://[::1]/") == nil)
    }
}
