/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
`DrawingViewController` is the primary view controller for showing drawings.
*/

///`PKCanvasView` is the main drawing view that you will add to your view hierarchy.
/// The drawingPolicy dictates whether drawing with a finger is allowed.  If it's set to default and if the tool picker is visible,
/// then it will respect the global finger pencil toggle in Settings or as set in the tool picker.  Otherwise, only drawing with
/// a pencil is allowed.

/// You can add your own class as a delegate of PKCanvasView to receive notifications after a user
/// has drawn or the drawing was updated. You can also set the tool or toggle the ruler on the canvas.

/// There is a shared tool picker for each window. The tool picker floats above everything, similar
/// to the keyboard. The tool picker is moveable in a regular size class window, and fixed to the bottom
/// in compact size class. To listen to tool picker notifications, add yourself as an observer.

/// Tool picker visibility is based on first responders. To make the tool picker appear, you need to
/// associate the tool picker with a `UIResponder` object, such as a view, by invoking the method
/// `UIToolpicker.setVisible(_:forResponder:)`, and then by making that responder become the first

/// Best practices:
///
/// -- Because the tool picker palette is floating and moveable for regular size classes, but fixed to the
/// bottom in compact size classes, make sure to listen to the tool picker's obscured frame and adjust your UI accordingly.

/// -- For regular size classes, the palette has undo and redo buttons, but not for compact size classes.
/// Make sure to provide your own undo and redo buttons when in a compact size class.

import UIKit
import PencilKit
import MessageUI

class DrawingViewController: UIViewController, PKCanvasViewDelegate, PKToolPickerObserver, UIScreenshotServiceDelegate, UIDocumentPickerDelegate, MFMailComposeViewControllerDelegate, UIGestureRecognizerDelegate {

    @IBOutlet weak var canvasView: PKCanvasView!
    @IBOutlet var undoBarButtonitem: UIBarButtonItem!
    @IBOutlet var redoBarButtonItem: UIBarButtonItem!

    var toolPicker: PKToolPicker!
    var moreBarButtonItem: UIBarButtonItem!
    
    /// On iOS 14.0, this is no longer necessary as the finger vs pencil toggle is a global setting in the toolpicker
    var pencilFingerBarButtonItem: UIBarButtonItem!

    /// Standard amount of overscroll allowed in the canvas.
    static let canvasOverscrollHeight: CGFloat = 500
    
    /// Data model for the drawing displayed by this view controller.
    var dataModelController: DataModelController!
    
    /// Private drawing state.
    var drawingIndex: Int = 0
    var hasModifiedDrawing = false
    
    // MARK: View Life Cycle
    
    /// Set up the drawing initially.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        // Set up the canvas view with the first drawing from the data model.
        canvasView.delegate = self
        canvasView.drawing = dataModelController.drawings[drawingIndex]
        canvasView.alwaysBounceVertical = true
        
        // Set up the tool picker
        if #available(iOS 14.0, *) {
            toolPicker = PKToolPicker()
        } else {
            // Set up the tool picker, using the window of our parent because our view has not
            // been added to a window yet.
            let window = parent?.view.window
            toolPicker = PKToolPicker.shared(for: window!)
        }
        
        toolPicker.setVisible(true, forFirstResponder: canvasView)
        toolPicker.addObserver(canvasView)
        toolPicker.addObserver(self)
        updateLayout(for: toolPicker)
        canvasView.becomeFirstResponder()
        
        // Add a single ellipsis button that exposes Sign / Export / Email / Share via a pull-down menu.
        moreBarButtonItem = UIBarButtonItem(title: nil,
                                            image: UIImage(systemName: "ellipsis.circle"),
                                            primaryAction: nil,
                                            menu: makeMoreMenu())
        navigationItem.rightBarButtonItems?.append(moreBarButtonItem)

        // Pinch-in to navigate back to the thumbnail grid (mirrors Photos-app behavior).
        if !(view.gestureRecognizers?.contains(where: { $0 is UIPinchGestureRecognizer }) ?? false) {
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinchToClose(_:)))
            pinch.delegate = self
            view.addGestureRecognizer(pinch)
        }
        
        // Before iOS 14, add a button to toggle finger drawing.
        if #available(iOS 14.0, *) { } else {
            pencilFingerBarButtonItem = UIBarButtonItem(title: "Enable Finger Drawing",
                                                        style: .plain,
                                                        target: self,
                                                        action: #selector(toggleFingerPencilDrawing(_:)))
            navigationItem.rightBarButtonItems?.append(pencilFingerBarButtonItem)
            canvasView.allowsFingerDrawing = false
        }
        
        // Always show a back button.
        navigationItem.leftItemsSupplementBackButton = true
        
        // Set this view controller as the delegate for creating full screenshots.
        parent?.view.window?.windowScene?.screenshotService?.delegate = self
    }
    
    /// When the view is resized, adjust the canvas scale so that it is zoomed to the default `canvasWidth`.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        
        let canvasScale = canvasView.bounds.width / DataModel.canvasWidth
        canvasView.minimumZoomScale = canvasScale
        canvasView.maximumZoomScale = canvasScale
        canvasView.zoomScale = canvasScale
        
        // Scroll to the top.
        updateContentSizeForDrawing()
        canvasView.contentOffset = CGPoint(x: 0, y: -canvasView.adjustedContentInset.top)
    }
    
    /// When the view is removed, save the modified drawing, if any.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        // Update the drawing in the data model, if it has changed.
        if hasModifiedDrawing {
            dataModelController.updateDrawing(canvasView.drawing, at: drawingIndex)
        }
        
        // Remove this view controller as the screenshot delegate.
        view.window?.windowScene?.screenshotService?.delegate = nil
    }
    
    /// Hide the home indicator, as it will affect latency.
    override var prefersHomeIndicatorAutoHidden: Bool {
        return true
    }
    
    // MARK: Actions
    
    /// Action method: Turn finger drawing on or off, but only on devices before iOS 14.0
    @IBAction func toggleFingerPencilDrawing(_ sender: Any) {
        if #available(iOS 14.0, *) { } else {
            canvasView.allowsFingerDrawing.toggle()
            let title = canvasView.allowsFingerDrawing ? "Disable Finger Drawing" : "Enable Finger Drawing"
            pencilFingerBarButtonItem.title = title
        }
    }
    
    /// Helper method to set a new drawing, with an undo action to go back to the old one.
    func setNewDrawingUndoable(_ newDrawing: PKDrawing) {
        let oldDrawing = canvasView.drawing
        undoManager?.registerUndo(withTarget: self) {
            $0.setNewDrawingUndoable(oldDrawing)
        }
        canvasView.drawing = newDrawing
    }
    
    /// Place the saved signature in the bottom right corner of the current drawing.
    private func applySignatureToDrawing() {
        var signature = dataModelController.signature
        let signatureBounds = signature.bounds
        let loc = CGPoint(x: canvasView.bounds.maxX, y: canvasView.bounds.maxY)
        let scaledLoc = CGPoint(x: loc.x / canvasView.zoomScale, y: loc.y / canvasView.zoomScale)
        signature.transform(using: CGAffineTransform(translationX: scaledLoc.x - signatureBounds.maxX, y: scaledLoc.y - signatureBounds.maxY))
        setNewDrawingUndoable(canvasView.drawing.appending(signature))
    }

    // MARK: More Menu

    /// Build the pull-down menu attached to the ellipsis bar button.
    private func makeMoreMenu() -> UIMenu {
        let signAction = UIAction(title: "Sign Drawing",
                                  image: UIImage(systemName: "signature")) { [weak self] _ in
            self?.applySignatureToDrawing()
        }

        let savePDF = UIAction(title: "PDF",
                               image: UIImage(systemName: "doc.richtext")) { [weak self] _ in
            self?.exportCurrentDrawingAsPDF()
        }
        let savePNG = UIAction(title: "PNG image",
                               image: UIImage(systemName: "photo")) { [weak self] _ in
            self?.exportCurrentDrawingAsPNG()
        }
        let savePK = UIAction(title: "PencilKit (.pkdrawing)",
                              image: UIImage(systemName: "pencil.tip")) { [weak self] _ in
            self?.exportCurrentDrawingAsPencilKit()
        }
        let saveSubmenu = UIMenu(title: "Save to Files / iCloud Drive",
                                 image: UIImage(systemName: "icloud.and.arrow.up"),
                                 children: [savePDF, savePNG, savePK])

        let emailAction = UIAction(title: "Send via Email",
                                   image: UIImage(systemName: "envelope")) { [weak self] _ in
            self?.emailCurrentDrawing()
        }

        let shareAction = UIAction(title: "Share…",
                                   image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
            self?.shareCurrentDrawing()
        }

        return UIMenu(children: [signAction, saveSubmenu, emailAction, shareAction])
    }

    // MARK: Export

    private var hasSomethingToExport: Bool {
        !canvasView.drawing.bounds.isNull
    }

    private func showEmptyDrawingAlert() {
        let alert = UIAlertController(
            title: "Empty Drawing",
            message: "There is nothing to export yet.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    /// Render the current drawing as PDF data with a small margin around the strokes.
    private func generatePDFData() -> Data {
        let drawing = canvasView.drawing
        let bounds = drawing.bounds.insetBy(dx: -20, dy: -20)
        let pdfBounds = CGRect(origin: .zero, size: bounds.size)

        let mutableData = NSMutableData()
        UIGraphicsBeginPDFContextToData(mutableData, pdfBounds, nil)
        UIGraphicsBeginPDFPage()
        let image = drawing.image(from: bounds, scale: 2)
        image.draw(in: pdfBounds)
        UIGraphicsEndPDFContext()
        return mutableData as Data
    }

    private func exportCurrentDrawingAsPDF() {
        guard hasSomethingToExport else { showEmptyDrawingAlert(); return }
        presentExportPicker(data: generatePDFData(), fileExtension: "pdf")
    }

    private func exportCurrentDrawingAsPNG() {
        guard hasSomethingToExport else { showEmptyDrawingAlert(); return }
        let drawing = canvasView.drawing
        let bounds = drawing.bounds.insetBy(dx: -20, dy: -20)
        let image = drawing.image(from: bounds, scale: UIScreen.main.scale)
        guard let data = image.pngData() else { return }
        presentExportPicker(data: data, fileExtension: "png")
    }

    private func exportCurrentDrawingAsPencilKit() {
        guard hasSomethingToExport else { showEmptyDrawingAlert(); return }
        presentExportPicker(data: canvasView.drawing.dataRepresentation(), fileExtension: "pkdrawing")
    }

    /// Write the data to a temporary file and let the user pick a Files / iCloud Drive destination.
    private func presentExportPicker(data: Data, fileExtension: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "Drawing-\(formatter.string(from: Date())).\(fileExtension)"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        do {
            try data.write(to: tempURL, options: .atomic)
        } catch {
            let alert = UIAlertController(
                title: "Export Failed",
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

    // MARK: Email

    private func emailCurrentDrawing() {
        guard hasSomethingToExport else { showEmptyDrawingAlert(); return }

        guard MFMailComposeViewController.canSendMail() else {
            let alert = UIAlertController(
                title: "Mail Not Available",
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
        mail.addAttachmentData(generatePDFData(), mimeType: "application/pdf", fileName: "Drawing.pdf")
        present(mail, animated: true)
    }

    func mailComposeController(_ controller: MFMailComposeViewController,
                               didFinishWith result: MFMailComposeResult,
                               error: Error?) {
        controller.dismiss(animated: true)
    }

    // MARK: Share

    private func shareCurrentDrawing() {
        guard hasSomethingToExport else { showEmptyDrawingAlert(); return }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "Drawing-\(formatter.string(from: Date())).pdf"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        do {
            try generatePDFData().write(to: tempURL, options: .atomic)
        } catch {
            let alert = UIAlertController(
                title: "Share Failed",
                message: error.localizedDescription,
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        let activity = UIActivityViewController(activityItems: [tempURL], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = moreBarButtonItem
        present(activity, animated: true)
    }

    // MARK: UIDocumentPickerDelegate

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        // The exported file has been copied to the chosen destination — nothing more to do.
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        // User cancelled — leave the temp file; the system cleans the temporary directory.
    }

    // MARK: Pinch to close

    /// Pinch fingers together to pop back to the thumbnail grid. Live scaling during
    /// the gesture, commit on release if the scale crossed the threshold, otherwise
    /// spring back to full size.
    @objc private func handlePinchToClose(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            // Don't engage on a zoom-in (which would be the canvas's own gesture).
            if gesture.scale > 1.0 {
                gesture.state = .cancelled
            }

        case .changed:
            // Only react to pinch-IN (scale < 1). Map [0.3, 1.0] → visible scale, with
            // a slight cross-fade as the view shrinks so it feels lighter.
            let raw = min(1.0, max(0.3, gesture.scale))
            view.transform = CGAffineTransform(scaleX: raw, y: raw)
            view.alpha = 0.4 + (raw - 0.3) * (0.6 / 0.7)

        case .ended:
            if gesture.scale < 0.75 {
                // Commit: continue shrinking, then pop without animation since the
                // user has already seen the close-down.
                UIView.animate(
                    withDuration: 0.22,
                    delay: 0,
                    options: [.curveEaseOut],
                    animations: {
                        self.view.transform = CGAffineTransform(scaleX: 0.25, y: 0.25)
                        self.view.alpha = 0
                    },
                    completion: { _ in
                        self.view.transform = .identity
                        self.view.alpha = 1
                        self.navigationController?.popViewController(animated: false)
                    }
                )
            } else {
                // Snap back to full size with a little spring.
                UIView.animate(
                    withDuration: 0.4,
                    delay: 0,
                    usingSpringWithDamping: 0.7,
                    initialSpringVelocity: 0.6,
                    options: [.curveEaseOut],
                    animations: {
                        self.view.transform = .identity
                        self.view.alpha = 1
                    }
                )
            }

        case .cancelled, .failed:
            view.transform = .identity
            view.alpha = 1

        default:
            break
        }
    }

    /// Allow our pinch to coexist with the canvas's built-in scroll/zoom recognizers.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    // MARK: Navigation
    
    /// Set up the signature view controller.
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        (segue.destination as? SignatureViewController)?.dataModelController = dataModelController
    }
    
    // MARK: Canvas View Delegate
    
    /// Delegate method: Note that the drawing has changed.
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        hasModifiedDrawing = true
        updateContentSizeForDrawing()
    }
    
    /// Helper method to set a suitable content size for the canvas view.
    func updateContentSizeForDrawing() {
        // Update the content size to match the drawing.
        let drawing = canvasView.drawing
        let contentHeight: CGFloat
        
        // Adjust the content size to always be bigger than the drawing height.
        if !drawing.bounds.isNull {
            contentHeight = max(canvasView.bounds.height, (drawing.bounds.maxY + DrawingViewController.canvasOverscrollHeight) * canvasView.zoomScale)
        } else {
            contentHeight = canvasView.bounds.height
        }
        canvasView.contentSize = CGSize(width: DataModel.canvasWidth * canvasView.zoomScale, height: contentHeight)
    }
    
    // MARK: Tool Picker Observer
    
    /// Delegate method: Note that the tool picker has changed which part of the canvas view
    /// it obscures, if any.
    func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
        updateLayout(for: toolPicker)
    }
    
    /// Delegate method: Note that the tool picker has become visible or hidden.
    func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
        updateLayout(for: toolPicker)
    }
    
    /// Helper method to adjust the canvas view size when the tool picker changes which part
    /// of the canvas view it obscures, if any.
    ///
    /// Note that the tool picker floats over the canvas in regular size classes, but docks to
    /// the canvas in compact size classes, occupying a part of the screen that the canvas
    /// could otherwise use.
    func updateLayout(for toolPicker: PKToolPicker) {
        let obscuredFrame = toolPicker.frameObscured(in: view)
        
        // If the tool picker is floating over the canvas, it also contains
        // undo and redo buttons.
        if obscuredFrame.isNull {
            canvasView.contentInset = .zero
            navigationItem.leftBarButtonItems = []
        }
        
        // Otherwise, the bottom of the canvas should be inset to the top of the
        // tool picker, and the tool picker no longer displays its own undo and
        // redo buttons.
        else {
            canvasView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: view.bounds.maxY - obscuredFrame.minY, right: 0)
            navigationItem.leftBarButtonItems = [undoBarButtonitem, redoBarButtonItem]
        }
        canvasView.scrollIndicatorInsets = canvasView.contentInset
    }
    
    // MARK: Screenshot Service Delegate
    
    /// Delegate method: Generate a screenshot as a PDF.
    func screenshotService(
        _ screenshotService: UIScreenshotService,
        generatePDFRepresentationWithCompletion completion:
        @escaping (_ PDFData: Data?, _ indexOfCurrentPage: Int, _ rectInCurrentPage: CGRect) -> Void) {
        
        // Find out which part of the drawing is actually visible.
        let drawing = canvasView.drawing
        let visibleRect = canvasView.bounds
        
        // Convert to PDF coordinates, with (0, 0) at the bottom left hand corner,
        // making the height a bit bigger than the current drawing.
        let pdfWidth = DataModel.canvasWidth
        let pdfHeight = drawing.bounds.maxY + 100
        let canvasContentSize = canvasView.contentSize.height - DrawingViewController.canvasOverscrollHeight
        
        let xOffsetInPDF = pdfWidth - (pdfWidth * visibleRect.minX / canvasView.contentSize.width)
        let yOffsetInPDF = pdfHeight - (pdfHeight * visibleRect.maxY / canvasContentSize)
        let rectWidthInPDF = pdfWidth * visibleRect.width / canvasView.contentSize.width
        let rectHeightInPDF = pdfHeight * visibleRect.height / canvasContentSize
        
        let visibleRectInPDF = CGRect(
            x: xOffsetInPDF,
            y: yOffsetInPDF,
            width: rectWidthInPDF,
            height: rectHeightInPDF)
        
        // Generate the PDF on a background thread.
        DispatchQueue.global(qos: .background).async {
            
            // Generate a PDF.
            let bounds = CGRect(x: 0, y: 0, width: pdfWidth, height: pdfHeight)
            let mutableData = NSMutableData()
            UIGraphicsBeginPDFContextToData(mutableData, bounds, nil)
            UIGraphicsBeginPDFPage()
            
            // Generate images in the PDF, strip by strip.
            var yOrigin: CGFloat = 0
            let imageHeight: CGFloat = 1024
            while yOrigin < bounds.maxY {
                let imgBounds = CGRect(x: 0, y: yOrigin, width: DataModel.canvasWidth, height: min(imageHeight, bounds.maxY - yOrigin))
                let img = drawing.image(from: imgBounds, scale: 2)
                img.draw(in: imgBounds)
                yOrigin += imageHeight
            }
            
            UIGraphicsEndPDFContext()
            
            // Invoke the completion handler with the generated PDF data.
            completion(mutableData as Data, 0, visibleRectInPDF)
        }
    }
}
