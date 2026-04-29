/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
The thumbnail cell for showing thumbnails in ThumbnailCollectionViewController.
*/

import UIKit

class ThumbnailCollectionViewCell: UICollectionViewCell {

    @IBOutlet weak var imageView: UIImageView!

    /// True while the controller is in multi-select mode. The selection checkmark
    /// shows in selection mode; the action (⋯) button shows the rest of the time.
    var isInSelectionMode: Bool = false {
        didSet { updateOverlays() }
    }

    /// The pull-down menu attached to the action button. Set this from the controller
    /// in `cellForItemAt` so the menu items operate on this cell's drawing.
    var actionMenu: UIMenu? {
        didSet { actionButton.menu = actionMenu }
    }

    private let selectionCheckmark: UIImageView = {
        let imageView = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
        imageView.tintColor = .systemBlue
        imageView.backgroundColor = .systemBackground
        imageView.layer.cornerRadius = 14
        imageView.layer.masksToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 28, weight: .bold)
        imageView.isHidden = true
        return imageView
    }()

    private let actionButton: UIButton = {
        let button = UIButton(type: .system)
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold)
        button.setImage(UIImage(systemName: "ellipsis.circle.fill", withConfiguration: symbolConfig), for: .normal)
        button.tintColor = .secondaryLabel
        button.backgroundColor = .systemBackground
        button.layer.cornerRadius = 14
        button.layer.masksToBounds = true
        button.translatesAutoresizingMaskIntoConstraints = false
        button.showsMenuAsPrimaryAction = true
        return button
    }()

    override func awakeFromNib() {
        super.awakeFromNib()

        // Give the view a shadow.
        imageView.layer.shadowPath = UIBezierPath(rect: imageView.bounds).cgPath
        imageView.layer.shadowOpacity = 0.2
        imageView.layer.shadowOffset = CGSize(width: 0, height: 3)
        imageView.clipsToBounds = false

        contentView.addSubview(actionButton)
        contentView.addSubview(selectionCheckmark)

        NSLayoutConstraint.activate([
            actionButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            actionButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            actionButton.widthAnchor.constraint(equalToConstant: 28),
            actionButton.heightAnchor.constraint(equalToConstant: 28),

            selectionCheckmark.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            selectionCheckmark.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            selectionCheckmark.widthAnchor.constraint(equalToConstant: 28),
            selectionCheckmark.heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    override var isSelected: Bool {
        didSet { updateOverlays() }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        actionMenu = nil
        isInSelectionMode = false
        isSelected = false
    }

    private func updateOverlays() {
        actionButton.isHidden = isInSelectionMode
        selectionCheckmark.isHidden = !(isInSelectionMode && isSelected)
    }
}
