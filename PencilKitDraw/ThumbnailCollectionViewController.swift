/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
`ThumbnailCollectionViewController` shows a set of thumbnails of all drawings.
*/

import UIKit
import PencilKit
import MessageUI

class ThumbnailCollectionViewController: UICollectionViewController, DataModelControllerObserver, MFMailComposeViewControllerDelegate, UIDocumentPickerDelegate, UINavigationControllerDelegate {

    /// Data model for the drawings displayed by this view controller.
    var dataModelController = DataModelController()

    /// The "+" button installed in the storyboard, captured so we can restore it
    /// when leaving multi-select mode.
    private var addBarButtonItem: UIBarButtonItem?

    /// The ⋯ pull-down menu next to the "+" button, used to enter multi-select mode.
    private var moreBarButtonItem: UIBarButtonItem?

    /// Window-coordinate frame of the thumbnail being opened. Captured at open time so
    /// the zoom transition animator can grow the destination view from there.
    private var pendingTransitionFrame: CGRect?

    // MARK: View Life Cycle

    /// Set up the view initially.
    override func viewDidLoad() {
        super.viewDidLoad()

        // Inform the data model of the current thumbnail traits.
        dataModelController.thumbnailTraitCollection = traitCollection

        // Observe changes to the data model.
        dataModelController.observers.append(self)

        // Capture the storyboard "+" button and add a ⋯ menu next to it.
        addBarButtonItem = navigationItem.rightBarButtonItem
        moreBarButtonItem = UIBarButtonItem(title: nil,
                                            image: UIImage(systemName: "ellipsis.circle"),
                                            primaryAction: nil,
                                            menu: makeListMenu())
        rebuildBarButtonsForEditingState()

        // Pinch-out on a thumbnail to open the drawing (Photos-app style).
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinchToOpen(_:)))
        collectionView.addGestureRecognizer(pinch)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Take ownership of the navigation controller's delegate so push/pop transitions
        // between the grid and the drawing detail use the zoom animator.
        navigationController?.delegate = self
    }

    /// Cell currently tracking a pinch gesture. Captured at `.began` so subsequent
    /// `.changed` updates apply the live scale even if the fingers drift.
    private var pinchedCell: UICollectionViewCell?

    /// Spread two fingers apart on a thumbnail: live scaling, commit when the user
    /// releases past the threshold, otherwise spring back.
    @objc private func handlePinchToOpen(_ gesture: UIPinchGestureRecognizer) {
        guard !isEditing else { return }

        switch gesture.state {
        case .began:
            let location = gesture.location(in: collectionView)
            guard let indexPath = collectionView.indexPathForItem(at: location),
                  let cell = collectionView.cellForItem(at: indexPath) else {
                gesture.state = .cancelled
                return
            }
            pinchedCell = cell
            // Lift the pinched cell above its neighbours so its scaled-up version
            // isn't clipped by other thumbnails.
            cell.superview?.bringSubviewToFront(cell)
            cell.layer.zPosition = 100

        case .changed:
            guard let cell = pinchedCell else { return }
            // Clamp so it can't shrink below its real size or balloon unboundedly.
            let scale = max(1.0, min(2.6, gesture.scale))
            cell.transform = CGAffineTransform(scaleX: scale, y: scale)

        case .ended:
            guard let cell = pinchedCell, let indexPath = collectionView.indexPath(for: cell) else {
                pinchedCell = nil
                return
            }
            pinchedCell = nil

            if gesture.scale > 1.3 {
                // Hand off to the zoom animator using the cell's current (transformed)
                // window frame so the destination view continues growing from exactly
                // where the user's fingers left it — no visible snap.
                pendingTransitionFrame = cell.convert(cell.bounds, to: nil)
                cell.transform = .identity
                cell.layer.zPosition = 0
                openDrawingWithoutCapturingFrame(at: indexPath.item)
            } else {
                // Not far enough — spring back.
                UIView.animate(withDuration: 0.35, delay: 0,
                               usingSpringWithDamping: 0.65, initialSpringVelocity: 0.5,
                               options: [.curveEaseOut],
                               animations: { cell.transform = .identity },
                               completion: { _ in cell.layer.zPosition = 0 })
            }

        case .cancelled, .failed:
            if let cell = pinchedCell {
                cell.transform = .identity
                cell.layer.zPosition = 0
            }
            pinchedCell = nil

        default:
            break
        }
    }

    /// Push the drawing controller without overwriting `pendingTransitionFrame` —
    /// used when the gesture handler has already set a custom (transformed) frame.
    private func openDrawingWithoutCapturingFrame(at index: Int) {
        guard let drawingViewController = storyboard?.instantiateViewController(withIdentifier: "DrawingViewController") as? DrawingViewController,
              let navigationController = navigationController else { return }
        drawingViewController.dataModelController = dataModelController
        drawingViewController.drawingIndex = index
        navigationController.pushViewController(drawingViewController, animated: true)
    }

    /// Inform the data model of the current thumbnail traits.
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        dataModelController.thumbnailTraitCollection = traitCollection
    }

    // MARK: Data Model Observer

    func dataModelChanged() {
        collectionView.reloadData()
    }

    // MARK: Actions

    /// Action method: Create a new drawing.
    @IBAction func newDrawing(_ sender: Any) {
        dataModelController.newDrawing()
    }

    // MARK: List-level "More" menu

    private func makeListMenu() -> UIMenu {
        let select = UIAction(title: "Select Drawings",
                              image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in
            self?.setEditing(true, animated: true)
        }
        return UIMenu(children: [select])
    }

    // MARK: Multi-Select / Edit Mode

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)

        // Set both flags so multi-select works whether or not the collection view
        // itself is in editing mode (the active flag depends on `collectionView.isEditing`).
        collectionView.allowsMultipleSelection = editing
        collectionView.allowsMultipleSelectionDuringEditing = editing

        // When leaving selection mode, clear any active selection.
        if !editing {
            collectionView.indexPathsForSelectedItems?.forEach {
                collectionView.deselectItem(at: $0, animated: animated)
            }
        }

        // Refresh visible cells so the selection overlay appears/disappears correctly.
        for case let cell as ThumbnailCollectionViewCell in collectionView.visibleCells {
            cell.isInSelectionMode = editing
            if !editing { cell.isSelected = false }
        }

        rebuildBarButtonsForEditingState()
    }

    private func rebuildBarButtonsForEditingState() {
        if isEditing {
            let count = collectionView.indexPathsForSelectedItems?.count ?? 0
            let title = count > 0 ? "Delete (\(count))" : "Delete"
            let deleteItem = UIBarButtonItem(title: title,
                                             style: .plain,
                                             target: self,
                                             action: #selector(deleteSelectedDrawings))
            deleteItem.tintColor = .systemRed
            deleteItem.isEnabled = count > 0
            navigationItem.rightBarButtonItems = [deleteItem]

            let cancelItem = UIBarButtonItem(barButtonSystemItem: .cancel,
                                             target: self,
                                             action: #selector(cancelSelectionMode))
            navigationItem.leftBarButtonItem = cancelItem
        } else {
            navigationItem.leftBarButtonItem = nil
            navigationItem.rightBarButtonItems = [addBarButtonItem, moreBarButtonItem].compactMap { $0 }
        }
    }

    @objc private func cancelSelectionMode() {
        setEditing(false, animated: true)
    }

    @objc private func deleteSelectedDrawings() {
        guard let selected = collectionView.indexPathsForSelectedItems, !selected.isEmpty else { return }
        let count = selected.count

        let alert = UIAlertController(
            title: "Delete \(count) Drawing\(count == 1 ? "" : "s")?",
            message: "These drawings will be permanently removed.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            self?.performBulkDelete(at: selected)
        })
        present(alert, animated: true)
    }

    private func performBulkDelete(at indexPaths: [IndexPath]) {
        // Delete from the model in descending order so indices don't shift mid-loop.
        let descendingIndexes = indexPaths.map { $0.item }.sorted(by: >)
        for index in descendingIndexes {
            dataModelController.deleteDrawing(at: index)
        }
        collectionView.performBatchUpdates({
            collectionView.deleteItems(at: indexPaths)
        }, completion: { [weak self] _ in
            self?.refreshActionMenusForVisibleCells()
        })
        setEditing(false, animated: true)
    }

    /// After a deletion, the captured indices inside the visible cells' action menus
    /// are stale — rebuild each visible cell's menu against its current indexPath.
    private func refreshActionMenusForVisibleCells() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath) as? ThumbnailCollectionViewCell else { continue }
            cell.actionMenu = makeDrawingActionMenu(forIndex: indexPath.item)
        }
    }

    // MARK: Collection View Data Source

    override func numberOfSections(in collectionView: UICollectionView) -> Int {
        return 1
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return dataModelController.drawings.count
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: "ThumbnailCell",
            for: indexPath) as? ThumbnailCollectionViewCell
        else {
            fatalError("Unexpected cell type.")
        }

        if let index = indexPath.last, index < dataModelController.thumbnails.count {
            cell.imageView.image = dataModelController.thumbnails[index]
        }
        cell.isInSelectionMode = isEditing
        cell.actionMenu = makeDrawingActionMenu(forIndex: indexPath.item)

        return cell
    }

    /// Build the same per-drawing action menu that's used by both the in-cell ⋯ button
    /// and the long-press context menu.
    private func makeDrawingActionMenu(forIndex index: Int) -> UIMenu {
        let open = UIAction(title: "Open",
                            image: UIImage(systemName: "doc.text")) { [weak self] _ in
            self?.openDrawing(at: index)
        }

        let savePDF = UIAction(title: "PDF",
                               image: UIImage(systemName: "doc.richtext")) { [weak self] _ in
            self?.exportDrawing(at: index, format: .pdf)
        }
        let savePNG = UIAction(title: "PNG image",
                               image: UIImage(systemName: "photo")) { [weak self] _ in
            self?.exportDrawing(at: index, format: .png)
        }
        let savePK = UIAction(title: "PencilKit (.pkdrawing)",
                              image: UIImage(systemName: "pencil.tip")) { [weak self] _ in
            self?.exportDrawing(at: index, format: .pencilKit)
        }
        let saveSubmenu = UIMenu(title: "Save to Files / iCloud Drive",
                                 image: UIImage(systemName: "icloud.and.arrow.up"),
                                 children: [savePDF, savePNG, savePK])

        let email = UIAction(title: "Send via Email",
                             image: UIImage(systemName: "envelope")) { [weak self] _ in
            self?.emailDrawing(at: index)
        }

        let share = UIAction(title: "Share…",
                             image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
            self?.shareDrawing(at: index)
        }

        let delete = UIAction(title: "Delete",
                              image: UIImage(systemName: "trash"),
                              attributes: .destructive) { [weak self] _ in
            self?.confirmDeleteDrawing(at: index)
        }

        return UIMenu(children: [open, saveSubmenu, email, share, delete])
    }

    // MARK: Collection View Delegate

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if isEditing {
            // Update the "Delete (n)" counter.
            rebuildBarButtonsForEditingState()
            return
        }
        openDrawing(at: indexPath.item)
    }

    override func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        if isEditing {
            rebuildBarButtonsForEditingState()
        }
    }

    /// Long-press / right-click context menu offering per-drawing actions.
    override func collectionView(_ collectionView: UICollectionView,
                                 contextMenuConfigurationForItemAt indexPath: IndexPath,
                                 point: CGPoint) -> UIContextMenuConfiguration? {
        // Don't show the context menu while we're in selection mode.
        guard !isEditing else { return nil }

        let index = indexPath.item
        return UIContextMenuConfiguration(identifier: indexPath as NSCopying, previewProvider: nil) { [weak self] _ in
            self?.makeDrawingActionMenu(forIndex: index) ?? UIMenu()
        }
    }

    // MARK: Open

    private func openDrawing(at index: Int) {
        guard let drawingViewController = storyboard?.instantiateViewController(withIdentifier: "DrawingViewController") as? DrawingViewController,
            let navigationController = navigationController else { return }
        drawingViewController.dataModelController = dataModelController
        drawingViewController.drawingIndex = index

        // Capture the cell's window-coordinate frame so the zoom animator grows from it.
        if let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0)) {
            pendingTransitionFrame = cell.convert(cell.bounds, to: nil)
        } else {
            pendingTransitionFrame = nil
        }

        navigationController.pushViewController(drawingViewController, animated: true)
    }

    // MARK: UINavigationControllerDelegate

    func navigationController(_ navigationController: UINavigationController,
                              animationControllerFor operation: UINavigationController.Operation,
                              from fromVC: UIViewController,
                              to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        if operation == .push, fromVC === self {
            let frame = pendingTransitionFrame
            pendingTransitionFrame = nil
            return ZoomTransitionAnimator(direction: .push, sourceFrameInWindow: frame)
        }
        if operation == .pop, toVC === self, let drawingVC = fromVC as? DrawingViewController {
            // Look up the destination thumbnail so we can shrink back into it.
            let indexPath = IndexPath(item: drawingVC.drawingIndex, section: 0)
            let frame = collectionView.cellForItem(at: indexPath).map { $0.convert($0.bounds, to: nil) }
            return ZoomTransitionAnimator(direction: .pop, sourceFrameInWindow: frame)
        }
        return nil
    }

    // MARK: Per-drawing Export

    private enum ExportFormat {
        case pdf, png, pencilKit
        var fileExtension: String {
            switch self {
            case .pdf: return "pdf"
            case .png: return "png"
            case .pencilKit: return "pkdrawing"
            }
        }
    }

    private func exportDrawing(at index: Int, format: ExportFormat) {
        guard let drawing = drawing(at: index), !drawing.bounds.isNull else {
            showEmptyDrawingAlert(); return
        }

        let data: Data
        switch format {
        case .pdf:
            data = generatePDFData(from: drawing)
        case .png:
            let bounds = drawing.bounds.insetBy(dx: -20, dy: -20)
            let image = drawing.image(from: bounds, scale: UIScreen.main.scale)
            guard let pngData = image.pngData() else { return }
            data = pngData
        case .pencilKit:
            data = drawing.dataRepresentation()
        }
        presentExportPicker(data: data, fileExtension: format.fileExtension)
    }

    private func emailDrawing(at index: Int) {
        guard let drawing = drawing(at: index), !drawing.bounds.isNull else {
            showEmptyDrawingAlert(); return
        }
        guard MFMailComposeViewController.canSendMail() else {
            let alert = UIAlertController(title: "Mail Not Available",
                                          message: "There is no email account configured on this device.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = self
        mail.setSubject("My Drawing")
        mail.setMessageBody("Here is the drawing I made with PencilKit.", isHTML: false)
        mail.addAttachmentData(generatePDFData(from: drawing), mimeType: "application/pdf", fileName: "Drawing.pdf")
        present(mail, animated: true)
    }

    private func shareDrawing(at index: Int) {
        guard let drawing = drawing(at: index), !drawing.bounds.isNull else {
            showEmptyDrawingAlert(); return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "Drawing-\(formatter.string(from: Date())).pdf"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try generatePDFData(from: drawing).write(to: tempURL, options: .atomic)
        } catch {
            return
        }

        let activity = UIActivityViewController(activityItems: [tempURL], applicationActivities: nil)
        if let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0)) {
            activity.popoverPresentationController?.sourceView = cell
            activity.popoverPresentationController?.sourceRect = cell.bounds
        }
        present(activity, animated: true)
    }

    private func drawing(at index: Int) -> PKDrawing? {
        guard dataModelController.drawings.indices.contains(index) else { return nil }
        return dataModelController.drawings[index]
    }

    private func generatePDFData(from drawing: PKDrawing) -> Data {
        let bounds = drawing.bounds.insetBy(dx: -20, dy: -20)
        let pdfBounds = CGRect(origin: .zero, size: bounds.size)

        let mutableData = NSMutableData()
        UIGraphicsBeginPDFContextToData(mutableData, pdfBounds, nil)
        UIGraphicsBeginPDFPage()
        drawing.image(from: bounds, scale: 2).draw(in: pdfBounds)
        UIGraphicsEndPDFContext()
        return mutableData as Data
    }

    private func presentExportPicker(data: Data, fileExtension: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "Drawing-\(formatter.string(from: Date())).\(fileExtension)"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: tempURL, options: .atomic)
        } catch {
            let alert = UIAlertController(title: "Export Failed",
                                          message: error.localizedDescription,
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        let picker = UIDocumentPickerViewController(forExporting: [tempURL], asCopy: true)
        picker.delegate = self
        picker.shouldShowFileExtensions = true
        present(picker, animated: true)
    }

    private func showEmptyDrawingAlert() {
        let alert = UIAlertController(title: "Empty Drawing",
                                      message: "There is nothing to export yet.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    // MARK: Single-item Delete

    private func confirmDeleteDrawing(at index: Int) {
        guard dataModelController.drawings.indices.contains(index) else { return }

        let alert = UIAlertController(title: "Delete Drawing?",
                                      message: "This drawing will be permanently removed.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.dataModelController.deleteDrawing(at: index)
            self.collectionView.performBatchUpdates({
                self.collectionView.deleteItems(at: [IndexPath(item: index, section: 0)])
            }, completion: { [weak self] _ in
                self?.refreshActionMenusForVisibleCells()
            })
        })
        present(alert, animated: true)
    }

    // MARK: MFMailComposeViewControllerDelegate

    func mailComposeController(_ controller: MFMailComposeViewController,
                               didFinishWith result: MFMailComposeResult,
                               error: Error?) {
        controller.dismiss(animated: true)
    }

    // MARK: UIDocumentPickerDelegate

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {}
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
}
