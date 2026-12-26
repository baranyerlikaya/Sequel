#if !SWIFT_PACKAGE
  import CloudKit
  import CryptoKit
  import Security
  import Foundation

  /// CloudKit holds ciphertext in the user's private database. Only the random
  /// workspace key is synchronizable. The local Vault key never leaves the device.
  private enum CloudKey {
    static func key(id: String, create: Bool) throws -> SymmetricKey {
      guard UUID(uuidString: id) != nil else { throw CloudIssue.invalid }
      let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "Sequel.iCloud.workspace.v1",
        kSecAttrAccount as String: id,
        kSecAttrSynchronizable as String: true,
      ]
      var request = query
      request[kSecReturnData as String] = true
      var data: CFTypeRef?
      let status = SecItemCopyMatching(request as CFDictionary, &data)
      if status == errSecSuccess, let bytes = data as? Data, bytes.count == 32 {
        return SymmetricKey(data: bytes)
      }
      guard create, status == errSecItemNotFound else { throw CloudIssue.waitingForKey }
      let key = SymmetricKey(size: .bits256)
      var item = query
      item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
      item[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
      guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
        throw CloudIssue.waitingForKey
      }
      return key
    }
  }

  struct CloudJournal: Codable {
    let account: String
    let tag: String
    let workspace: CloudWorkspace
  }

  actor CloudExchange {
    struct Remote {
      let record: CKRecord
      let account: String
      let workspace: CloudWorkspace
      var journal: CloudJournal? {
        guard let tag = record.recordChangeTag else { return nil }
        return CloudJournal(account: account, tag: tag, workspace: workspace)
      }
    }

    private let id = CKRecord.ID(recordName: "workspace-v1")
    private let type = "SequelWorkspace"
    private let chunkSize = 8 * 1024 * 1024
    private lazy var container = CKContainer.default()
    private var database: CKDatabase { container.privateCloudDatabase }

    private func account(matching expected: String?) async throws -> String {
      guard try await container.accountStatus() == .available else { throw CloudIssue.unavailable }
      let current = try await container.userRecordID().recordName
      guard expected == nil || expected == current else { throw CloudIssue.accountChanged }
      return current
    }

    private func context(_ account: String, _ keyID: String, _ index: Int, _ count: Int) -> Data {
      Data("Sequel.v1.\(account).\(keyID).\(index).\(count)".utf8)
    }

    func loadJournal(_ file: URL) throws -> CloudJournal? {
      guard FileManager.default.fileExists(atPath: file.path) else { return nil }
      return try Vault.read(CloudJournal.self, from: file)
    }

    func saveJournal(_ journal: CloudJournal, file: URL) throws {
      try Vault.write(journal, to: file)
    }

    func fetch(since base: CloudJournal?, owner: String?) async throws -> Remote {
      let user = try await account(matching: owner ?? base?.account)
      guard base == nil || base?.account == user else { throw CloudIssue.accountChanged }
      try Task.checkCancellation()
      // Probe the change tag without transferring attachments on every poll.
      let result = try await database.records(for: [id], desiredKeys: ["keyID"])
      guard let entry = result[id] else { throw CloudIssue.invalid }
      let header: CKRecord
      do { header = try entry.get() } catch let error as CKError where error.code == .unknownItem {
        guard base == nil else { throw CloudIssue.missingRecord }
        return Remote(
          record: CKRecord(recordType: type, recordID: id), account: user,
          workspace: CloudWorkspace())
      }
      guard header.recordType == type else { throw CloudIssue.invalid }
      if let base, base.tag == header.recordChangeTag {
        return Remote(record: header, account: user, workspace: base.workspace)
      }

      let record = try await database.record(for: id)
      guard let keyID = record["keyID"] as? String, let parts = record["parts"] as? [CKAsset],
        !parts.isEmpty
      else { throw CloudIssue.invalid }
      let key = try CloudKey.key(id: keyID, create: false)
      var bytes = Data()
      for (index, asset) in parts.enumerated() {
        try Task.checkCancellation()
        guard let url = asset.fileURL else { throw CloudIssue.invalid }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url, options: .mappedIfSafe))
        bytes.append(
          try AES.GCM.open(
            box, using: key, authenticating: context(user, keyID, index, parts.count)))
      }
      let workspace = try PropertyListDecoder().decode(CloudWorkspace.self, from: bytes)
      try workspace.validate()
      return Remote(record: record, account: user, workspace: workspace)
    }

    func upload(_ workspace: CloudWorkspace, replacing remote: Remote) async throws -> CloudJournal
    {
      try Task.checkCancellation()
      try workspace.validate()
      let record = remote.record
      let creating = record.recordChangeTag == nil
      let keyID = creating ? UUID().uuidString : record["keyID"] as? String
      guard let keyID else { throw CloudIssue.invalid }
      let key = try CloudKey.key(id: keyID, create: creating)
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let encoder = PropertyListEncoder()
      encoder.outputFormat = .binary
      let bytes = try encoder.encode(workspace)
      let count = (bytes.count + chunkSize - 1) / chunkSize
      var parts = [CKAsset]()
      for i in 0..<count {
        try Task.checkCancellation()
        let slice = bytes[(i * chunkSize)..<min(bytes.count, (i + 1) * chunkSize)]
        let box = try AES.GCM.seal(
          slice, using: key, authenticating: context(remote.account, keyID, i, count))
        guard let data = box.combined else { throw CloudIssue.invalid }
        let url = folder.appendingPathComponent(String(i))
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        parts.append(CKAsset(fileURL: url))
      }
      record["keyID"] = keyID
      record["parts"] = parts
      _ = try await account(matching: remote.account)
      try Task.checkCancellation()
      // Upload every part in one record. A competing save forces a fresh read and
      // three-way merge; never replace an unseen version with an unconditional PUT.
      let result = try await database.modifyRecords(
        saving: [record], deleting: [],
        savePolicy: .ifServerRecordUnchanged, atomically: false)
      guard let saved = try result.saveResults[id]?.get(), let tag = saved.recordChangeTag else {
        throw CloudIssue.invalid
      }
      return CloudJournal(account: remote.account, tag: tag, workspace: workspace)
    }
  }
#endif
