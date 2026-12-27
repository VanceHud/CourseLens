import Foundation
import Security

// MARK: - Unified Pure-Foundation Shared Snapshot Store (Runner + CourseLensWidgets)
//
// Kept completely free of `WidgetKit` / `PhotosUI` / `UIKit` imports so it compiles
// cleanly into BOTH the host `Runner` target (iOS 15+) and `CourseLensWidgets.appex`
// (`APPLICATION_EXTENSION_API_ONLY = YES`) without triggering `_PhotosUI_WidgetKit`
// cross-import shadowing.
//
// Cross-process persistence uses a two-layer strategy so Home/Lock Screen widgets,
// Live Activity intents, and Siri Shortcuts work across ALL signing pipelines:
//   1. Verified App Group container(s) (atomic JSON file + UserDefaults suite),
//      discovered dynamically from signed Mach-O entitlements, embedded provisioning
//      profiles (both own and host/extension peer), AltStore/SideStore `ALTAppGroups`,
//      `CourseLensAppGroupId`, and host `CFBundleIdentifier`.
//   2. Shared Keychain Access Group fallback (`Security.framework`, non-PII snapshot),
//      enabling widget sync even when signed with wildcard P12 certificates
//      (ESign / Feather / Sideloadly / zsign) or free Personal Teams that omit
//      `com.apple.security.application-groups`.

struct GlanceBundleEntitlements {
  let applicationIdentifier: String?
  let teamIdentifier: String?
  let machOAppGroups: [String]
  let profileAppGroups: [String]
  let machOKeychainGroups: [String]
  let profileKeychainGroups: [String]
  let hasEmbeddedProfile: Bool

  var allAppGroups: [String] {
    GlanceSharedStore.deduplicated(machOAppGroups + profileAppGroups)
  }

  var allKeychainGroups: [String] {
    GlanceSharedStore.deduplicated(machOKeychainGroups + profileKeychainGroups)
  }
}

enum GlanceKeychainTarget: Equatable {
  case explicit(String)
  /// Omits `kSecAttrAccessGroup` only when both host and widget share the exact same
  /// default keychain access group (e.g., `TEAMID.*` written by zsign from a wildcard profile).
  case defaultShared(String)

  var label: String {
    switch self {
    case let .explicit(group):
      return group
    case let .defaultShared(group):
      return "default(\(group))"
    }
  }
}

struct GlanceAccessibleAppGroup {
  let id: String
  let containerURL: URL
}

struct GlanceStorageEnvironment {
  let isExtension: Bool
  let hostBundleId: String
  let teamId: String?
  let accessibleAppGroups: [GlanceAccessibleAppGroup]
  let sharedKeychainTargets: [GlanceKeychainTarget]
  let widgetExtensionFound: Bool
  let hasEmbeddedProvisioningProfile: Bool
}

enum GlanceSharedStore {
  static let snapshotKey = "courselens_glance_snapshot_v1"
  static let isDarkKey = "courselens_glance_is_dark_v1"
  static let snapshotFileName = "courselens_glance_snapshot_v1.json"
  static let localSnapshotKey = "courselens_glance_local_snapshot_v1"
  static let infoPlistKey = "CourseLensAppGroupId"
  static let altAppGroupsKey = "ALTAppGroups"
  static let keychainService = "dev.courselens.glance.shared.v1"

  private static let extensionBundleSuffix = ".CourseLensWidgets"
  private static let zlibMagicPrefix = Data("CLZ1:".utf8)
  private static let maxUncompressedKeychainBytes = 48_000
  private static let maxAppGroupWriteTargets = 4

  private static let lock = NSLock()
  private static var cachedEnvironment: GlanceStorageEnvironment?
  private static var lastSucceededKeychainTarget: GlanceKeychainTarget?

  // MARK: - Public API

  static func environment(forceRefresh: Bool = false) -> GlanceStorageEnvironment {
    lock.lock()
    if !forceRefresh, let existing = cachedEnvironment {
      lock.unlock()
      return existing
    }
    lock.unlock()

    let resolved = resolveEnvironment()

    lock.lock()
    cachedEnvironment = resolved
    lock.unlock()
    return resolved
  }

  /// Returns the highest-priority verified shared App Group identifier (whose sandbox
  /// container URL is actually accessible by this process), or `nil` if none is granted.
  static func primaryAppGroupId() -> String? {
    environment().accessibleAppGroups.first?.id
  }

  /// Returns the `UserDefaults` suite for the primary verified App Group, or `nil` if none.
  static func primarySharedDefaults() -> UserDefaults? {
    guard let groupId = primaryAppGroupId() else { return nil }
    return UserDefaults(suiteName: groupId)
  }

  /// Persists the sanitized 14-day `GlanceSnapshot` JSON to all verified shared storage
  /// channels (App Group container file + UserDefaults suite + shared Keychain group),
  /// plus a host-local fallback for in-app AppIntents when neither shared channel exists.
  static func saveSnapshotJson(_ raw: String, isDark: Bool? = nil) {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let utf8Data = trimmed.data(using: .utf8) else { return }

    let env = environment()

    // 1. Write to every verified accessible App Group container (atomic JSON file + UserDefaults).
    for group in env.accessibleAppGroups.prefix(maxAppGroupWriteTargets) {
      let fileURL = group.containerURL.appendingPathComponent(snapshotFileName)
      try? utf8Data.write(
        to: fileURL,
        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
      )
      if let defaults = UserDefaults(suiteName: group.id) {
        defaults.set(trimmed, forKey: snapshotKey)
        if let isDark {
          defaults.set(isDark, forKey: isDarkKey)
        }
        defaults.synchronize()
      }
    }

    // 2. Mirror to shared Keychain Access Group so wildcard P12 certs / Sideloadly /
    //    ESign / Feather / Personal Teams work even with zero App Group entitlements.
    if let succeededTarget = saveToSharedKeychain(utf8Data: utf8Data, env: env) {
      lock.lock()
      lastSucceededKeychainTarget = succeededTarget
      lock.unlock()
    }

    // 3. Host-only local fallback so in-app Shortcuts/AppIntents remain functional even if
    //    every cross-process entitlement was stripped during re-signing.
    if !env.isExtension {
      UserDefaults.standard.set(trimmed, forKey: localSnapshotKey)
    }
  }

  /// Loads the freshest non-empty `GlanceSnapshot` JSON across all available shared channels
  /// (App Group atomic file -> App Group UserDefaults -> shared Keychain -> host local fallback).
  static func loadSnapshotJson() -> String? {
    let env = environment()
    var candidates: [(json: String, generatedAt: Int64, priority: Int)] = []

    // 1. Verified App Group containers (file first to avoid cfprefsd cross-process lag).
    for (index, group) in env.accessibleAppGroups.enumerated() {
      let basePriority = 1000 - index * 10
      let fileURL = group.containerURL.appendingPathComponent(snapshotFileName)
      if let data = try? Data(contentsOf: fileURL),
         let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
         !text.isEmpty,
         let genAt = extractGeneratedAtEpochSec(from: data)
      {
        candidates.append((json: text, generatedAt: genAt, priority: basePriority))
      }

      if let defaults = UserDefaults(suiteName: group.id),
         let raw = defaults.string(forKey: snapshotKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
         !raw.isEmpty,
         let data = raw.data(using: .utf8),
         let genAt = extractGeneratedAtEpochSec(from: data)
      {
        candidates.append((json: raw, generatedAt: genAt, priority: basePriority - 1))
      }
    }

    // 2. Shared Keychain Access Group fallback.
    for (index, target) in env.sharedKeychainTargets.enumerated() {
      if let raw = readFromSharedKeychain(target: target, env: env),
         let data = raw.data(using: .utf8),
         let genAt = extractGeneratedAtEpochSec(from: data)
      {
        candidates.append((json: raw, generatedAt: genAt, priority: 500 - index))
      }
    }

    // 3. Host-only local fallback (never read in widget extension since sandboxes are isolated).
    if !env.isExtension,
       let raw = UserDefaults.standard.string(forKey: localSnapshotKey)?
         .trimmingCharacters(in: .whitespacesAndNewlines),
       !raw.isEmpty,
       let data = raw.data(using: .utf8),
       let genAt = extractGeneratedAtEpochSec(from: data)
    {
      candidates.append((json: raw, generatedAt: genAt, priority: 100))
    }

    guard !candidates.isEmpty else { return nil }

    let winner = candidates.max { lhs, rhs in
      if lhs.generatedAt != rhs.generatedAt {
        return lhs.generatedAt < rhs.generatedAt
      }
      return lhs.priority < rhs.priority
    }
    return winner?.json
  }

  /// Purges all snapshot copies across every verified App Group container, UserDefaults suite,
  /// shared Keychain Access Group, and host-local fallback so logout/account switching leaves
  /// zero stale schedule residue.
  static func clearSnapshot() {
    let env = environment()
    let fm = FileManager.default

    for group in env.accessibleAppGroups {
      let fileURL = group.containerURL.appendingPathComponent(snapshotFileName)
      try? fm.removeItem(at: fileURL)
      if let defaults = UserDefaults(suiteName: group.id) {
        defaults.removeObject(forKey: snapshotKey)
        defaults.removeObject(forKey: isDarkKey)
        defaults.synchronize()
      }
    }

    for target in env.sharedKeychainTargets {
      deleteFromSharedKeychain(target: target, env: env)
    }

    if !env.isExtension {
      UserDefaults.standard.removeObject(forKey: localSnapshotKey)
    }
  }

  /// Returns non-PII diagnostic telemetry for Settings / troubleshooting widget sync.
  static func diagnosticsDictionary() -> [String: Any] {
    let env = environment()
    let appGroupIds = env.accessibleAppGroups.map(\.id)

    lock.lock()
    let activeKeychainTarget = lastSucceededKeychainTarget
    lock.unlock()

    let readableKeychainTarget = probeReadableKeychainTarget(env: env)
    let detectedKeychainGroup = readableKeychainTarget?.label
      ?? activeKeychainTarget?.label
      ?? ""

    let hasAppGroup = !appGroupIds.isEmpty
    let hasKeychainSnapshot = readableKeychainTarget != nil
    let hasSnapshot = loadSnapshotJson() != nil

    let channel: String
    if hasAppGroup {
      channel = "app_group"
    } else if hasKeychainSnapshot {
      channel = "keychain"
    } else if hasSnapshot && !env.isExtension {
      channel = "local_only"
    } else if !env.sharedKeychainTargets.isEmpty {
      channel = "keychain_ready"
    } else {
      channel = "none"
    }

    return [
      "storageChannel": channel,
      "appGroupId": appGroupIds.first ?? "",
      "accessibleAppGroups": appGroupIds,
      "keychainAccessGroup": detectedKeychainGroup,
      "hasSnapshot": hasSnapshot,
      "widgetExtensionFound": env.widgetExtensionFound,
      "hasEmbeddedProvisioningProfile": env.hasEmbeddedProvisioningProfile,
    ]
  }

  // MARK: - Environment Resolution

  private static func resolveEnvironment() -> GlanceStorageEnvironment {
    let mainBundle = Bundle.main
    let mainURL = mainBundle.bundleURL
    let isExtension = mainURL.pathExtension.lowercased() == "appex"
    let hostURL = resolveHostAppURL(from: mainURL, isExtension: isExtension)

    let hostInfo = readInfoPlist(at: hostURL) ?? (mainBundle.infoDictionary ?? [:])
    let ownInfo = mainBundle.infoDictionary ?? [:]
    let hostBundleId = resolveHostBundleId(
      mainBundle: mainBundle,
      hostInfo: hostInfo,
      isExtension: isExtension
    )

    let ownEntitlements = GlanceEntitlementsInspector.readFromBundle(mainURL)

    let peerURLs: [URL]
    let widgetExtensionFound: Bool
    if isExtension {
      peerURLs = hostURL == mainURL ? [] : [hostURL]
      widgetExtensionFound = true
    } else {
      let extensions = findWidgetExtensionURLs(in: hostURL)
      peerURLs = extensions
      widgetExtensionFound = !extensions.isEmpty
    }

    let peerEntitlementsList = peerURLs.map { GlanceEntitlementsInspector.readFromBundle($0) }
    let primaryPeerEntitlements = peerEntitlementsList.first

    let teamId = ownEntitlements.teamIdentifier
      ?? primaryPeerEntitlements?.teamIdentifier
      ?? extractTeamId(from: ownEntitlements.applicationIdentifier)
      ?? extractTeamId(from: primaryPeerEntitlements?.applicationIdentifier)

    let hasEmbeddedProfile = ownEntitlements.hasEmbeddedProfile
      || peerEntitlementsList.contains(where: \.hasEmbeddedProfile)

    let accessibleAppGroups = resolveAccessibleAppGroups(
      ownInfo: ownInfo,
      hostInfo: hostInfo,
      hostBundleId: hostBundleId,
      ownEntitlements: ownEntitlements,
      peerEntitlementsList: peerEntitlementsList
    )

    let sharedKeychainTargets = resolveSharedKeychainTargets(
      hostBundleId: hostBundleId,
      teamId: teamId,
      ownEntitlements: ownEntitlements,
      peerEntitlementsList: peerEntitlementsList,
      accessibleAppGroups: accessibleAppGroups
    )

    return GlanceStorageEnvironment(
      isExtension: isExtension,
      hostBundleId: hostBundleId,
      teamId: teamId,
      accessibleAppGroups: accessibleAppGroups,
      sharedKeychainTargets: sharedKeychainTargets,
      widgetExtensionFound: widgetExtensionFound,
      hasEmbeddedProvisioningProfile: hasEmbeddedProfile
    )
  }

  private static func resolveAccessibleAppGroups(
    ownInfo: [String: Any],
    hostInfo: [String: Any],
    hostBundleId: String,
    ownEntitlements: GlanceBundleEntitlements,
    peerEntitlementsList: [GlanceBundleEntitlements]
  ) -> [GlanceAccessibleAppGroup] {
    var preferredOrder: [String] = []

    if let configured = normalizedAppGroupCandidate(ownInfo[infoPlistKey] as? String) {
      preferredOrder.append(configured)
    }
    if let hostConfigured = normalizedAppGroupCandidate(hostInfo[infoPlistKey] as? String) {
      preferredOrder.append(hostConfigured)
    }
    if !hostBundleId.isEmpty,
       let derived = normalizedAppGroupCandidate("group.\(hostBundleId)")
    {
      preferredOrder.append(derived)
    }
    for raw in extractStringArray(ownInfo[altAppGroupsKey]) + extractStringArray(hostInfo[altAppGroupsKey]) {
      if let clean = normalizedAppGroupCandidate(raw) {
        preferredOrder.append(clean)
      }
    }

    let ownDeclared = ownEntitlements.allAppGroups.compactMap {
      normalizedAppGroupCandidate($0)
    }
    let peerDeclared = peerEntitlementsList.flatMap { $0.allAppGroups }
      .compactMap { normalizedAppGroupCandidate($0) }

    let allCandidates = deduplicated(preferredOrder + ownDeclared + peerDeclared)
    let fm = FileManager.default

    var verifiedById: [String: URL] = [:]
    for candidate in allCandidates {
      if let url = fm.containerURL(forSecurityApplicationGroupIdentifier: candidate) {
        verifiedById[candidate] = url
      }
    }
    guard !verifiedById.isEmpty else { return [] }

    let peerSet = Set(peerDeclared)
    let preferredSet = Set(preferredOrder)

    // Prioritize groups declared by BOTH host & widget so shared multi-group signing certs
    // deterministically converge on the exact same container across both processes.
    let intersectionIds: [String]
    if !peerSet.isEmpty {
      intersectionIds = verifiedById.keys.filter { peerSet.contains($0) }
    } else {
      intersectionIds = []
    }

    func sortGroupIds(_ ids: [String]) -> [String] {
      let unique = deduplicated(ids)
      let inPreferred = preferredOrder.filter { unique.contains($0) }
      let remaining = unique.filter { !preferredSet.contains($0) }.sorted()
      return inPreferred + remaining
    }

    let orderedShared = sortGroupIds(intersectionIds)
    let orderedRemaining = sortGroupIds(
      verifiedById.keys.filter { !orderedShared.contains($0) }
    )
    let finalIds = deduplicated(orderedShared + orderedRemaining)

    return finalIds.compactMap { id in
      guard let url = verifiedById[id] else { return nil }
      return GlanceAccessibleAppGroup(id: id, containerURL: url)
    }
  }

  private static func resolveSharedKeychainTargets(
    hostBundleId: String,
    teamId: String?,
    ownEntitlements: GlanceBundleEntitlements,
    peerEntitlementsList: [GlanceBundleEntitlements],
    accessibleAppGroups: [GlanceAccessibleAppGroup]
  ) -> [GlanceKeychainTarget] {
    let ownMachOGroups = normalizedKeychainEntries(ownEntitlements.machOKeychainGroups)
    let ownAllGroups = normalizedKeychainEntries(ownEntitlements.allKeychainGroups)
    let peerMachOGroups = normalizedKeychainEntries(
      peerEntitlementsList.flatMap(\.machOKeychainGroups)
    )
    let peerAllGroups = normalizedKeychainEntries(
      peerEntitlementsList.flatMap(\.allKeychainGroups)
    )

    let privateAppIds = Set(
      ([ownEntitlements.applicationIdentifier]
        + peerEntitlementsList.map(\.applicationIdentifier))
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    )

    let effectiveOwn = ownMachOGroups.isEmpty ? ownAllGroups : ownMachOGroups
    let effectivePeer = peerMachOGroups.isEmpty ? peerAllGroups : peerMachOGroups
    let hasPeerInfo = !effectivePeer.isEmpty

    var explicitCandidates: [String] = []
    var wildcardCandidates: [String] = []

    // 1. Concrete shared groups present in both own and peer entitlements (excluding private app IDs).
    let concretePool = deduplicated(effectiveOwn + effectivePeer).filter { entry in
      !entry.contains("*") && !privateAppIds.contains(entry)
    }

    for candidate in concretePool {
      let ownPermits = keychainEntitlement(effectiveOwn, permits: candidate)
      let peerPermits = !hasPeerInfo || keychainEntitlement(effectivePeer, permits: candidate)
      if ownPermits && peerPermits {
        explicitCandidates.append(candidate)
      }
    }

    // Prioritize `.glance` / `courselens` explicit groups first, then lexicographical order.
    explicitCandidates = deduplicated(explicitCandidates).sorted { lhs, rhs in
      let lScore = keychainGroupPriorityScore(lhs)
      let rScore = keychainGroupPriorityScore(rhs)
      if lScore != rScore { return lScore > rScore }
      return lhs < rhs
    }

    // 2. Wildcard keychain entitlements (e.g. `TEAMID.*` written by zsign / Feather / ESign / Sideloadly).
    let ownWildcards = effectiveOwn.filter { $0.hasSuffix(".*") }
    let sharedWildcards: [String] = ownWildcards.filter { wc in
      !hasPeerInfo || effectivePeer.contains(wc)
    }

    if let wildcard = sharedWildcards.first {
      let prefix = String(wildcard.dropLast(1)) // keeps trailing "."
      let cleanHost = hostBundleId.isEmpty ? "dev.courselens.courselens" : hostBundleId
      let derivedConcrete = "\(prefix)\(cleanHost).glance"
      if !explicitCandidates.contains(derivedConcrete) {
        explicitCandidates.append(derivedConcrete)
      }
      wildcardCandidates.append(wildcard)
    } else if ownMachOGroups.isEmpty,
              let teamId,
              !teamId.isEmpty,
              ownAllGroups.contains("\(teamId).*")
    {
      let cleanHost = hostBundleId.isEmpty ? "dev.courselens.courselens" : hostBundleId
      let derivedConcrete = "\(teamId).\(cleanHost).glance"
      if !explicitCandidates.contains(derivedConcrete) {
        explicitCandidates.append(derivedConcrete)
      }
      wildcardCandidates.append("\(teamId).*")
    }

    var targets: [GlanceKeychainTarget] = explicitCandidates.map { .explicit($0) }
    for wc in deduplicated(wildcardCandidates) {
      targets.append(.explicit(wc))
    }

    // 3. When both host and widget binaries have the exact same wildcard/shared FIRST entry
    //    in `keychain-access-groups` (the standard `zsign` wildcard P12 layout), omitting
    //    `kSecAttrAccessGroup` targets that shared default group even on iOS builds that
    //    reject literal `*` inside `kSecAttrAccessGroup`.
    if let ownFirst = effectiveOwn.first,
       !privateAppIds.contains(ownFirst),
       (!hasPeerInfo || effectivePeer.first == ownFirst)
    {
      let defaultTarget = GlanceKeychainTarget.defaultShared(ownFirst)
      if !targets.contains(defaultTarget) {
        targets.append(defaultTarget)
      }
    }

    // 4. On iOS, granted App Groups also act as Keychain Access Groups as an additional backup.
    for group in accessibleAppGroups {
      let target = GlanceKeychainTarget.explicit(group.id)
      if !targets.contains(target) {
        targets.append(target)
      }
    }

    return targets
  }

  private static func keychainGroupPriorityScore(_ group: String) -> Int {
    let lower = group.lowercased()
    if lower.hasSuffix(".glance") { return 300 }
    if lower.contains("courselens") { return 200 }
    return 100
  }

  private static func keychainEntitlement(_ allowed: [String], permits candidate: String) -> Bool {
    for entry in allowed {
      if entry == candidate { return true }
      if entry.hasSuffix(".*") {
        let prefix = String(entry.dropLast(1)) // keeps trailing "."
        if candidate.hasPrefix(prefix) && candidate.count > prefix.count {
          return true
        }
      }
    }
    return false
  }

  private static func normalizedKeychainEntries(_ raw: [String]) -> [String] {
    deduplicated(
      raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty && $0 != "com.apple.token" && !$0.contains("$(") }
    )
  }

  // MARK: - Keychain Persistence Helpers

  private static func keychainAccount(for env: GlanceStorageEnvironment) -> String {
    let cleanHost = env.hostBundleId.isEmpty ? "dev.courselens.courselens" : env.hostBundleId
    return "snapshot.\(cleanHost)"
  }

  private static func encodeForKeychain(_ utf8Data: Data) -> Data {
    if utf8Data.count <= maxUncompressedKeychainBytes {
      return utf8Data
    }
    if let compressed = try? (utf8Data as NSData).compressed(using: .zlib) as Data {
      var out = Data()
      out.reserveCapacity(zlibMagicPrefix.count + compressed.count)
      out.append(zlibMagicPrefix)
      out.append(compressed)
      return out
    }
    return utf8Data
  }

  private static func decodeFromKeychain(_ rawData: Data) -> String? {
    let payload: Data
    if rawData.starts(with: zlibMagicPrefix) {
      let compressed = Data(rawData.dropFirst(zlibMagicPrefix.count))
      guard let decompressed = try? (compressed as NSData).decompressed(using: .zlib) as Data else {
        return nil
      }
      payload = decompressed
    } else {
      payload = rawData
    }
    guard let text = String(data: payload, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines),
      !text.isEmpty
    else {
      return nil
    }
    return text
  }

  private static func baseKeychainQuery(
    target: GlanceKeychainTarget,
    env: GlanceStorageEnvironment
  ) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: keychainAccount(for: env),
    ]
    if case let .explicit(group) = target {
      query[kSecAttrAccessGroup as String] = group
    }
    return query
  }

  private static func saveToSharedKeychain(
    utf8Data: Data,
    env: GlanceStorageEnvironment
  ) -> GlanceKeychainTarget? {
    guard !env.sharedKeychainTargets.isEmpty else { return nil }
    let encoded = encodeForKeychain(utf8Data)

    for target in env.sharedKeychainTargets {
      let query = baseKeychainQuery(target: target, env: env)
      let updateAttrs: [String: Any] = [
        kSecValueData as String: encoded,
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      ]

      let updateStatus = SecItemUpdate(query as CFDictionary, updateAttrs as CFDictionary)
      if updateStatus == errSecSuccess {
        return target
      }

      if updateStatus == errSecItemNotFound {
        var addQuery = query
        addQuery[kSecValueData as String] = encoded
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
          return target
        }
        if addStatus == errSecDuplicateItem {
          _ = SecItemDelete(query as CFDictionary)
          if SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess {
            return target
          }
        }
      }
    }
    return nil
  }

  private static func readFromSharedKeychain(
    target: GlanceKeychainTarget,
    env: GlanceStorageEnvironment
  ) -> String? {
    var query = baseKeychainQuery(target: target, env: env)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne

    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else {
      return nil
    }
    return decodeFromKeychain(data)
  }

  private static func deleteFromSharedKeychain(
    target: GlanceKeychainTarget,
    env: GlanceStorageEnvironment
  ) {
    let query = baseKeychainQuery(target: target, env: env)
    _ = SecItemDelete(query as CFDictionary)
  }

  private static func probeReadableKeychainTarget(
    env: GlanceStorageEnvironment
  ) -> GlanceKeychainTarget? {
    for target in env.sharedKeychainTargets {
      if readFromSharedKeychain(target: target, env: env) != nil {
        return target
      }
    }
    return nil
  }

  // MARK: - Bundle & Snapshot Helpers

  private static func resolveHostAppURL(from bundleURL: URL, isExtension: Bool) -> URL {
    guard isExtension else { return bundleURL }
    let parent = bundleURL.deletingLastPathComponent() // PlugIns
    let hostCandidate = parent.deletingLastPathComponent() // Runner.app
    let infoURL = hostCandidate.appendingPathComponent("Info.plist")
    if FileManager.default.fileExists(atPath: infoURL.path) {
      return hostCandidate
    }
    return bundleURL
  }

  private static func findWidgetExtensionURLs(in hostAppURL: URL) -> [URL] {
    let plugInsURL = hostAppURL.appendingPathComponent("PlugIns")
    guard let contents = try? FileManager.default.contentsOfDirectory(
      at: plugInsURL,
      includingPropertiesForKeys: nil,
      options: [.skipsHiddenFiles]
    ) else {
      return []
    }
    let appex = contents.filter { $0.pathExtension.lowercased() == "appex" }
    return appex.sorted { lhs, rhs in
      let lIsCourseLens = lhs.lastPathComponent.lowercased().contains("courselens")
      let rIsCourseLens = rhs.lastPathComponent.lowercased().contains("courselens")
      if lIsCourseLens != rIsCourseLens { return lIsCourseLens }
      return lhs.lastPathComponent < rhs.lastPathComponent
    }
  }

  private static func resolveHostBundleId(
    mainBundle: Bundle,
    hostInfo: [String: Any],
    isExtension: Bool
  ) -> String {
    if isExtension,
       let hostId = (hostInfo["CFBundleIdentifier"] as? String)?
         .trimmingCharacters(in: .whitespacesAndNewlines),
       !hostId.isEmpty
    {
      return hostId
    }
    guard var bundleId = mainBundle.bundleIdentifier?
      .trimmingCharacters(in: .whitespacesAndNewlines),
      !bundleId.isEmpty
    else {
      return ""
    }
    if isExtension {
      if bundleId.hasSuffix(extensionBundleSuffix) {
        bundleId = String(bundleId.dropLast(extensionBundleSuffix.count))
      } else if let lastDot = bundleId.lastIndex(of: ".") {
        bundleId = String(bundleId[..<lastDot])
      }
    }
    return bundleId
  }

  private static func readInfoPlist(at bundleURL: URL) -> [String: Any]? {
    let plistURL = bundleURL.appendingPathComponent("Info.plist")
    guard let data = try? Data(contentsOf: plistURL),
          let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
          let dict = obj as? [String: Any]
    else {
      return nil
    }
    return dict
  }

  private static func normalizedAppGroupCandidate(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
          !trimmed.isEmpty,
          !trimmed.contains("$("),
          !trimmed.contains("*")
    else {
      return nil
    }
    return trimmed
  }

  private static func extractStringArray(_ value: Any?) -> [String] {
    if let array = value as? [String] {
      return array
    }
    if let single = value as? String {
      return [single]
    }
    return []
  }

  private static func extractTeamId(from appIdentifier: String?) -> String? {
    guard let raw = appIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
          let dot = raw.firstIndex(of: ".")
    else {
      return nil
    }
    let prefix = String(raw[..<dot])
    return prefix.isEmpty ? nil : prefix
  }

  private struct SnapshotHeader: Decodable {
    let generatedAtEpochSec: Int64?
  }

  private static func extractGeneratedAtEpochSec(from data: Data) -> Int64? {
    guard let header = try? JSONDecoder().decode(SnapshotHeader.self, from: data) else {
      return nil
    }
    return header.generatedAtEpochSec ?? 0
  }

  fileprivate static func deduplicated(_ items: [String]) -> [String] {
    var seen = Set<String>()
    var out: [String] = []
    for item in items where !item.isEmpty {
      if seen.insert(item).inserted {
        out.append(item)
      }
    }
    return out
  }
}

// MARK: - Pure-Foundation Entitlements Inspector (Mach-O LC_CODE_SIGNATURE + embedded.mobileprovision)

private enum GlanceEntitlementsInspector {
  private static let mhMagic64: UInt32 = 0xfeedfacf
  private static let mhMagic32: UInt32 = 0xfeedface
  private static let fatMagic: UInt32 = 0xcafebabe
  private static let fatMagic64: UInt32 = 0xcafebabf
  private static let cpuTypeArm64: UInt32 = 0x0100000c
  private static let lcCodeSignature: UInt32 = 0x0000001d
  private static let csMagicEmbeddedSignature: UInt32 = 0xfade0cc0
  private static let csMagicEmbeddedEntitlements: UInt32 = 0xfade7171
  private static let csSlotEntitlements: UInt32 = 5

  static func readFromBundle(_ bundleURL: URL) -> GlanceBundleEntitlements {
    let machODict = readMachOEntitlements(in: bundleURL)
    let profileResult = readMobileProvisionEntitlements(in: bundleURL)
    let profileDict = profileResult.entitlements

    let appId = (machODict?["application-identifier"] as? String)
      ?? (profileDict?["application-identifier"] as? String)
    let teamId = (machODict?["com.apple.developer.team-identifier"] as? String)
      ?? (profileDict?["com.apple.developer.team-identifier"] as? String)
      ?? profileResult.appIdPrefix

    let machOAppGroups = (machODict?["com.apple.security.application-groups"] as? [String]) ?? []
    let profileAppGroups = (profileDict?["com.apple.security.application-groups"] as? [String]) ?? []
    let machOKeychain = (machODict?["keychain-access-groups"] as? [String]) ?? []
    let profileKeychain = (profileDict?["keychain-access-groups"] as? [String]) ?? []

    return GlanceBundleEntitlements(
      applicationIdentifier: appId,
      teamIdentifier: teamId,
      machOAppGroups: machOAppGroups,
      profileAppGroups: profileAppGroups,
      machOKeychainGroups: machOKeychain,
      profileKeychainGroups: profileKeychain,
      hasEmbeddedProfile: profileResult.found
    )
  }

  private static func readMobileProvisionEntitlements(
    in bundleURL: URL
  ) -> (found: Bool, entitlements: [String: Any]?, appIdPrefix: String?) {
    let profileURL = bundleURL.appendingPathComponent("embedded.mobileprovision")
    guard let data = try? Data(contentsOf: profileURL) else {
      return (false, nil, nil)
    }

    let xmlStart = data.range(of: Data("<?xml".utf8))
      ?? data.range(of: Data("<plist".utf8))
    guard let startRange = xmlStart,
          let endRange = data.range(
            of: Data("</plist>".utf8),
            options: .backwards,
            in: startRange.lowerBound..<data.endIndex
          )
    else {
      return (true, nil, nil)
    }

    let plistData = Data(data[startRange.lowerBound..<endRange.upperBound])
    guard let obj = try? PropertyListSerialization.propertyList(
      from: plistData,
      options: [],
      format: nil
    ) as? [String: Any] else {
      return (true, nil, nil)
    }

    let entitlements = obj["Entitlements"] as? [String: Any]
    let prefixes = obj["ApplicationIdentifierPrefix"] as? [String]
    let firstPrefix = prefixes?.first?.trimmingCharacters(in: .whitespacesAndNewlines)
    return (true, entitlements, firstPrefix?.isEmpty == false ? firstPrefix : nil)
  }

  private static func readMachOEntitlements(in bundleURL: URL) -> [String: Any]? {
    let infoURL = bundleURL.appendingPathComponent("Info.plist")
    guard let infoData = try? Data(contentsOf: infoURL),
          let info = try? PropertyListSerialization.propertyList(
            from: infoData,
            options: [],
            format: nil
          ) as? [String: Any],
          let execName = (info["CFBundleExecutable"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
          !execName.isEmpty
    else {
      return nil
    }

    let execURL = bundleURL.appendingPathComponent(execName)
    guard let handle = try? FileHandle(forReadingFrom: execURL) else {
      return nil
    }
    defer { try? handle.close() }

    guard let headerData = readBytes(handle: handle, offset: 0, count: 32),
          let magicBE = readUInt32BE(headerData, at: 0)
    else {
      return nil
    }

    let sliceOffset: UInt64
    if magicBE == fatMagic || magicBE == fatMagic64 {
      guard let nfat = readUInt32BE(headerData, at: 4) else { return nil }
      let count = Int(min(nfat, 16))
      let entrySize = (magicBE == fatMagic64) ? 32 : 20
      guard count > 0,
            let tableData = readBytes(handle: handle, offset: 8, count: count * entrySize)
      else {
        return nil
      }

      var chosenOffset: UInt64?
      var fallbackOffset: UInt64?
      for idx in 0..<count {
        let base = idx * entrySize
        guard let cpuType = readUInt32BE(tableData, at: base) else { continue }
        let offsetVal: UInt64?
        if magicBE == fatMagic64 {
          offsetVal = readUInt64BE(tableData, at: base + 8)
        } else {
          offsetVal = readUInt32BE(tableData, at: base + 8).map(UInt64.init)
        }
        guard let offsetVal else { continue }
        if fallbackOffset == nil { fallbackOffset = offsetVal }
        if cpuType == cpuTypeArm64 {
          chosenOffset = offsetVal
          break
        }
      }
      guard let resolved = chosenOffset ?? fallbackOffset else { return nil }
      sliceOffset = resolved
    } else {
      sliceOffset = 0
    }

    guard let machHeader = readBytes(handle: handle, offset: sliceOffset, count: 32),
          let magicLE = readUInt32LE(machHeader, at: 0)
    else {
      return nil
    }

    let headerSize: UInt64
    if magicLE == mhMagic64 {
      headerSize = 32
    } else if magicLE == mhMagic32 {
      headerSize = 28
    } else {
      return nil
    }

    guard let ncmds = readUInt32LE(machHeader, at: 16),
          let sizeofcmds = readUInt32LE(machHeader, at: 20),
          sizeofcmds > 0,
          sizeofcmds <= 1_048_576,
          let commandsData = readBytes(
            handle: handle,
            offset: sliceOffset + headerSize,
            count: Int(sizeofcmds)
          )
    else {
      return nil
    }

    var cursor = 0
    var codeSigDataOff: UInt32?
    for _ in 0..<min(Int(ncmds), 4096) {
      guard cursor + 8 <= commandsData.count,
            let cmd = readUInt32LE(commandsData, at: cursor),
            let cmdSize = readUInt32LE(commandsData, at: cursor + 4),
            cmdSize >= 8,
            cursor + Int(cmdSize) <= commandsData.count
      else {
        break
      }
      if cmd == lcCodeSignature, cmdSize >= 16 {
        codeSigDataOff = readUInt32LE(commandsData, at: cursor + 8)
        break
      }
      cursor += Int(cmdSize)
    }

    guard let sigOffset = codeSigDataOff else { return nil }
    let superBlobBase = sliceOffset + UInt64(sigOffset)

    guard let superHeader = readBytes(handle: handle, offset: superBlobBase, count: 12),
          readUInt32BE(superHeader, at: 0) == csMagicEmbeddedSignature,
          let blobCountRaw = readUInt32BE(superHeader, at: 8)
    else {
      return nil
    }

    let blobCount = Int(min(blobCountRaw, 64))
    guard blobCount > 0,
          let indexData = readBytes(handle: handle, offset: superBlobBase + 12, count: blobCount * 8)
    else {
      return nil
    }

    var preferredBlobOffset: UInt32?
    var fallbackBlobOffsets: [UInt32] = []
    for idx in 0..<blobCount {
      let base = idx * 8
      guard let slotType = readUInt32BE(indexData, at: base),
            let offset = readUInt32BE(indexData, at: base + 4)
      else {
        continue
      }
      if slotType == csSlotEntitlements {
        preferredBlobOffset = offset
        break
      }
      fallbackBlobOffsets.append(offset)
    }

    let offsetsToCheck = (preferredBlobOffset.map { [$0] } ?? []) + fallbackBlobOffsets
    for relOffset in offsetsToCheck {
      let blobAddr = superBlobBase + UInt64(relOffset)
      guard let blobHeader = readBytes(handle: handle, offset: blobAddr, count: 8),
            readUInt32BE(blobHeader, at: 0) == csMagicEmbeddedEntitlements,
            let blobLength = readUInt32BE(blobHeader, at: 4),
            blobLength > 8,
            blobLength <= 262_144,
            let xmlData = readBytes(handle: handle, offset: blobAddr + 8, count: Int(blobLength - 8)),
            let parsed = try? PropertyListSerialization.propertyList(
              from: xmlData,
              options: [],
              format: nil
            ) as? [String: Any]
      else {
        continue
      }
      return parsed
    }

    return nil
  }

  private static func readBytes(handle: FileHandle, offset: UInt64, count: Int) -> Data? {
    guard count > 0 else { return nil }
    do {
      try handle.seek(toOffset: offset)
      guard let data = try handle.read(upToCount: count), data.count == count else {
        return nil
      }
      return data
    } catch {
      return nil
    }
  }

  private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32? {
    guard offset >= 0, offset + 4 <= data.count else { return nil }
    let i = data.startIndex + offset
    return (UInt32(data[i]) << 24)
      | (UInt32(data[i + 1]) << 16)
      | (UInt32(data[i + 2]) << 8)
      | UInt32(data[i + 3])
  }

  private static func readUInt64BE(_ data: Data, at offset: Int) -> UInt64? {
    guard let hi = readUInt32BE(data, at: offset),
          let lo = readUInt32BE(data, at: offset + 4)
    else {
      return nil
    }
    return (UInt64(hi) << 32) | UInt64(lo)
  }

  private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32? {
    guard offset >= 0, offset + 4 <= data.count else { return nil }
    let i = data.startIndex + offset
    return UInt32(data[i])
      | (UInt32(data[i + 1]) << 8)
      | (UInt32(data[i + 2]) << 16)
      | (UInt32(data[i + 3]) << 24)
  }
}
