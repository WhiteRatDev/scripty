import Foundation
import Photos
import PhotosUI
import UIKit

/// Photo library access exposed as `Photos`.
final class PhotosService: NSObject, AsyncBridgeService, PHPickerViewControllerDelegate {
    private let environment: RuntimeEnvironment
    private var pickCompletion: ((Result<Any?, Error>) -> Void)?
    private let lock = NSLock()

    init(environment: RuntimeEnvironment) {
        self.environment = environment
        super.init()
    }

    func handle(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        switch op {
        case "pick":
            DispatchQueue.main.async {
                self.pick(completion: completion)
            }
        case "save":
            save(payload: payload, completion: completion)
        case "latest":
            latest(completion: completion)
        case "count":
            count(completion: completion)
        default:
            completion(.failure(
                ScriptError(name: "BridgeError", message: "Unknown Photos operation “\(op)”.")
            ))
        }
    }

    // MARK: - Picking

    private func pick(completion: @escaping (Result<Any?, Error>) -> Void) {
        guard environment.mode.allowsInteractiveUI else {
            completion(.failure(
                ScriptError(
                    name: "UnsupportedInWidgetError",
                    message: "The photo picker is not available inside a widget."
                )
            ))
            return
        }
        guard let presenter = environment.presenter ?? UIApplication.sx_topViewController() else {
            completion(.failure(
                ScriptError(name: "PhotosError", message: "No window is available to present the picker.")
            ))
            return
        }
        lock.lock()
        guard pickCompletion == nil else {
            lock.unlock()
            completion(.failure(
                ScriptError(name: "PhotosError", message: "The photo picker is already open.")
            ))
            return
        }
        pickCompletion = completion
        lock.unlock()

        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else {
            finishPick(.success(NSNull()))
            return
        }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, error in
            guard let self else { return }
            if let error {
                self.finishPick(.failure(error))
                return
            }
            guard let image = object as? UIImage,
                  let data = image.pngData() else {
                self.finishPick(.failure(
                    ScriptError(name: "PhotosError", message: "The selected image could not be read.")
                ))
                return
            }
            self.finishPick(.success([
                "base64": ServiceSupport.base64(data),
                "width": Double(image.size.width),
                "height": Double(image.size.height),
                "scale": Double(image.scale),
            ]))
        }
    }

    private func finishPick(_ result: Result<Any?, Error>) {
        lock.lock()
        let completion = pickCompletion
        pickCompletion = nil
        lock.unlock()
        completion?(result)
    }

    // MARK: - Saving

    private func save(
        payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        if let base64 = payload.string("image") {
            guard let image = ServiceSupport.image(fromBase64: base64) else {
                completion(.failure(
                    ScriptError(name: "PhotosError", message: "The image data is invalid.")
                ))
                return
            }
            save(image: image, completion: completion)
            return
        }
        if let path = payload.string("path") {
            do {
                let url = try PathGuard.resolve(path, within: AppGroup.documentsURL)
                guard let image = UIImage(contentsOfFile: url.path) else {
                    throw ScriptError(name: "PhotosError", message: "The image file could not be read.")
                }
                save(image: image, completion: completion)
            } catch {
                completion(.failure(error))
            }
            return
        }
        completion(.failure(
            ScriptError(name: "TypeError", message: "Provide “image” or “path” to save a photo.")
        ))
    }

    private func save(
        image: UIImage,
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(.failure(
                    ScriptError(
                        name: "AuthorizationError",
                        message: "Saving photos is not allowed. Enable it in Settings."
                    )
                ))
                return
            }
            var identifier: String?
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetChangeRequest.creationRequestForAsset(from: image)
                identifier = request.placeholderForCreatedAsset?.localIdentifier
            } completionHandler: { success, error in
                if let error {
                    completion(.failure(error))
                } else if success {
                    completion(.success(["id": identifier ?? ""]))
                } else {
                    completion(.failure(
                        ScriptError(name: "PhotosError", message: "The photo could not be saved.")
                    ))
                }
            }
        }
    }

    // MARK: - Reading

    private func latest(completion: @escaping (Result<Any?, Error>) -> Void) {
        requestReadAccess { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success:
                let options = PHFetchOptions()
                options.sortDescriptors = [
                    NSSortDescriptor(key: "creationDate", ascending: false)
                ]
                options.fetchLimit = 1
                guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject else {
                    completion(.success(NSNull()))
                    return
                }
                self.imagePayload(for: asset, completion: completion)
            }
        }
    }

    private func count(completion: @escaping (Result<Any?, Error>) -> Void) {
        requestReadAccess { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success:
                completion(.success(PHAsset.fetchAssets(with: .image, options: nil).count))
            }
        }
    }

    private func requestReadAccess(completion: @escaping (Result<Void, Error>) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            if status == .authorized || status == .limited {
                completion(.success(()))
            } else {
                completion(.failure(
                    ScriptError(
                        name: "AuthorizationError",
                        message: "Photo library access was denied. Enable it in Settings."
                    )
                ))
            }
        }
    }

    private func imagePayload(
        for asset: PHAsset,
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        PHImageManager.default().requestImageDataAndOrientation(
            for: asset,
            options: options
        ) { data, _, _, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard let data else {
                completion(.success(NSNull()))
                return
            }
            completion(.success([
                "base64": ServiceSupport.base64(data),
                "width": Double(asset.pixelWidth),
                "height": Double(asset.pixelHeight),
                "createdAt": asset.creationDate.map(ServiceSupport.iso) ?? "",
                "favorite": asset.isFavorite,
            ]))
        }
    }
}
