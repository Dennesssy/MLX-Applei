import Foundation
import CoreData

/// Persistence layer for storage data using Core Data.
class PersistenceStore: ObservableObject {
    @Published private(set) var isReady = false

    private let container: NSPersistentContainer
    private let queue = DispatchQueue(label: "com.wknnview.persistence", qos: .userInitiated)

    init() {
        container = NSPersistentContainer(name: "WkNNviewStorage")

        // Create lightweight schema programmatically
        let managedObjectModel = createManagedObjectModel()
        container = NSPersistentContainer(name: "WkNNviewStorage", managedObjectModel: managedObjectModel)

        // Load from app support directory
        let storeURL = getStoreURL()
        let description = NSPersistentStoreDescription(url: storeURL)
        description.type = NSSQLiteStoreType
        description.setOption(true as NSNumber, forKey: NSMigratePersistentStoresAutomaticallyOption)
        description.setOption(true as NSNumber, forKey: NSInferMappingModelAutomaticallyOption)

        container.persistentStoreDescriptions = [description]

        container.loadPersistentStores { [weak self] _, error in
            if let error = error {
                print("Core Data load failed: \(error)")
            } else {
                self?.isReady = true
            }
        }
    }

    private func getStoreURL() -> URL {
        let urls = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        let appSupport = urls.first ?? FileManager.default.temporaryDirectory
        let wknnviewDir = appSupport.appendingPathComponent("WkNNview", isDirectory: true)

        try? FileManager.default.createDirectory(at: wknnviewDir, withIntermediateDirectories: true)

        return wknnviewDir.appendingPathComponent("Storage.sqlite")
    }

    private func createManagedObjectModel() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        // StorageItem entity
        let storageItem = NSEntityDescription()
        storageItem.name = "StorageItem"
        storageItem.managedObjectClassName = "NSManagedObject"

        let keyAttribute = NSAttributeDescription()
        keyAttribute.name = "key"
        keyAttribute.attributeType = .stringAttributeType
        keyAttribute.isOptional = false

        let valueAttribute = NSAttributeDescription()
        valueAttribute.name = "value"
        valueAttribute.attributeType = .stringAttributeType
        valueAttribute.isOptional = false

        let domainAttribute = NSAttributeDescription()
        domainAttribute.name = "domain"
        domainAttribute.attributeType = .stringAttributeType
        domainAttribute.isOptional = false

        let typeAttribute = NSAttributeDescription()
        typeAttribute.name = "storageType"
        typeAttribute.attributeType = .stringAttributeType
        typeAttribute.isOptional = false

        storageItem.properties = [keyAttribute, valueAttribute, domainAttribute, typeAttribute]

        // Index for fast lookups
        let fetchIndex = NSFetchIndexDescription()
        fetchIndex.name = "KeyDomainIndex"
        fetchIndex.elements = [
            NSFetchIndexElementDescription(keyPath: "key"),
            NSFetchIndexElementDescription(keyPath: "domain")
        ]
        storageItem.indexes = [fetchIndex]

        model.entities = [storageItem]

        return model
    }

    // MARK: - localStorage Operations

    func loadLocalStorage() -> [String: String] {
        var result: [String: String] = [:]

        queue.sync {
            let context = container.viewContext
            let fetchRequest = NSFetchRequest<NSManagedObject>(entityName: "StorageItem")
            fetchRequest.predicate = NSPredicate(format: "storageType == %@", "localStorage")

            do {
                let items = try context.fetch(fetchRequest)
                for item in items {
                    if let key = item.value(forKey: "key") as? String,
                       let value = item.value(forKey: "value") as? String {
                        result[key] = value
                    }
                }
            } catch {
                print("Failed to load localStorage: \(error)")
            }
        }

        return result
    }

    func saveLocalStorage(_ data: [String: String]) throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self = self else {
                    continuation.resume(throwing: NSError(domain: "PersistenceStore", code: -1))
                    return
                }

                let context = self.container.viewContext
                context.perform {
                    do {
                        // Delete existing localStorage items
                        let deleteRequest = NSFetchRequest<NSFetchRequestResult>(entityName: "StorageItem")
                        deleteRequest.predicate = NSPredicate(format: "storageType == %@", "localStorage")

                        let delete = NSBatchDeleteRequest(fetchRequest: deleteRequest)
                        try context.execute(delete)

                        // Insert new items
                        for (key, value) in data {
                            let item = NSEntityDescription.insertNewObject(forEntityName: "StorageItem", into: context)
                            item.setValue(key, forKey: "key")
                            item.setValue(value, forKey: "value")
                            item.setValue("localStorage", forKey: "storageType")

                            // Extract domain from key (format: "domain:key")
                            if let domain = key.split(separator: ":").first {
                                item.setValue(String(domain), forKey: "domain")
                            }
                        }

                        try context.save()
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }

    // MARK: - Session Storage (in-memory only, cleared on restart)

    func loadSessionStorage() -> [String: String] {
        // Session storage is not persisted
        return [:]
    }

    func saveSessionStorage(_ data: [String: String]) {
        // Session storage is not persisted
    }

    // MARK: - Cleanup

    func clearAll() throws {
        let context = container.viewContext
        let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: "StorageItem")

        let delete = NSBatchDeleteRequest(fetchRequest: fetchRequest)
        try context.execute(delete)
        try context.save()
    }

    func clearForDomain(_ domain: String) throws {
        let context = container.viewContext
        let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: "StorageItem")
        fetchRequest.predicate = NSPredicate(format: "domain == %@", domain)

        let delete = NSBatchDeleteRequest(fetchRequest: fetchRequest)
        try context.execute(delete)
        try context.save()
    }
}
