import ContactsUI
import EventKit
import EventKitUI
import MessageUI
import SwiftUI

// Native pickers retain control of contact selection, sending, saving and sharing.
struct SystemActionView: UIViewControllerRepresentable {
  let request: ActionRequest
  let store: Workspace
  @Environment(\.dismiss) private var dismiss
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeUIViewController(context: Context) -> UIViewController {
    let delegate = context.coordinator
    switch request.payload.action {
    case .pickContact:
      let picker = CNContactPickerViewController()
      picker.delegate = delegate
      picker.displayedPropertyKeys = [CNContactGivenNameKey, CNContactFamilyNameKey]
      return picker
    case .draftEvent:
      let editor = EKEventEditViewController()
      editor.eventStore = delegate.calendar
      let event = EKEvent(eventStore: delegate.calendar)
      event.title = request.name
      event.notes = request.text
      event.startDate = Date().addingTimeInterval(3600)
      event.endDate = event.startDate.addingTimeInterval(3600)
      editor.event = event
      editor.editViewDelegate = delegate
      return editor
    case .draftEmail where MFMailComposeViewController.canSendMail():
      let mail = MFMailComposeViewController()
      if !request.name.isEmpty { mail.setToRecipients([request.name]) }
      mail.setMessageBody(request.text, isHTML: false)
      mail.mailComposeDelegate = delegate
      return mail
    case .draftSMS where MFMessageComposeViewController.canSendText():
      let message = MFMessageComposeViewController()
      if !request.name.isEmpty { message.recipients = [request.name] }
      message.body = request.text
      message.messageComposeDelegate = delegate
      return message
    case .shareText:
      let sheet = UIActivityViewController(
        activityItems: [request.text], applicationActivities: nil)
      sheet.completionWithItemsHandler = { _, _, _, _ in delegate.finish() }
      return sheet
    default:
      return UIHostingController(
        rootView: ContentUnavailableView(
          "Unavailable on this device", systemImage: "exclamationmark.circle",
          description: Text("Check your Mail or Messages account.")))
    }
  }
  func updateUIViewController(_ controller: UIViewController, context: Context) {}
  @MainActor
  final class Coordinator: NSObject, @preconcurrency CNContactPickerDelegate, @preconcurrency
    EKEventEditViewDelegate, @preconcurrency MFMailComposeViewControllerDelegate, @preconcurrency
    MFMessageComposeViewControllerDelegate
  {
    let owner: SystemActionView
    lazy var calendar = EKEventStore()
    init(_ owner: SystemActionView) { self.owner = owner }
    func finish() { owner.dismiss() }
    func contactPickerDidCancel(_ picker: CNContactPickerViewController) { finish() }
    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
      if owner.store.current.id == owner.request.source,
        let name = CNContactFormatter.string(from: contact, style: .fullName)
      {
        owner.store.draft += (owner.store.draft.isEmpty ? "" : " ") + name
      }
      finish()
    }
    func eventEditViewController(
      _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
    ) { finish() }
    func mailComposeController(
      _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult,
      error: Error?
    ) { finish() }
    func messageComposeViewController(
      _ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult
    ) { finish() }
  }
}
