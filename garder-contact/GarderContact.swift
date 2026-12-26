// Garder contact, version 2.2 : chaque jour, une personne à qui faire signe.
// Les règles sont dans Moteur.swift ; ici, la fenêtre, les notifications et le rappel programmé.
// Les textes affichés suivent la typographie française : apostrophes courbes et espaces insécables.

import AppKit
import Contacts
import QuartzCore
import UserNotifications

enum Config {
    static let application = "local.garder-contact"
    static let rappels = "local.garder-contact.rappels"
}

@main
enum Lanceur {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--rappel") {
            Veilleur.passer()
            return
        }
        if CommandLine.arguments.contains("--version") { // l'installeur s'assure ainsi que le programme démarre
            print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "")
            return
        }
        let application = NSApplication.shared
        let controleur = Controleur()
        application.delegate = controleur
        withExtendedLifetime(controleur) {
            application.run()
        }
    }
}

// MARK: - Rappel programmé

// Lancé par macOS aux heures de rappel : il envoie la notification, puis s'arrête aussitôt.
// Entre deux rappels, aucun programme ne tourne.
enum Veilleur {
    // Ce que le rappel programmé envoie à la fenêtre, si elle est ouverte, quand il a écrit dans les données.
    static let signal = Notification.Name("local.garder-contact.donnees")

    // Trente secondes de marge : macOS peut lancer le rappel juste avant l'heure prévue.
    static func maintenant() -> (jour: Jour, minutes: Int) {
        let instant = Date().addingTimeInterval(30)
        let heure = Calendar.current.dateComponents([.hour, .minute], from: instant)
        return (Jour(instant), (heure.hour ?? 0) * 60 + (heure.minute ?? 0))
    }

    static func passer() {
        let (jour, minutes) = maintenant()
        // Un anniversaire ajouté sur l'iPhone compte ainsi dès aujourd'hui, même si l'application est fermée.
        let fiches = Repertoire.autorise ? (try? Repertoire.lire()) ?? [] : []
        do {
            let (rappel, donnees) = try Magasin(dossier: Magasin.dossierHabituel).modifier { donnees in
                donnees.synchroniser(fiches, aujourdhui: jour)
                return donnees.rappelAPoser(minutes: minutes, aujourdhui: jour)
            }
            DistributedNotificationCenter.default().postNotificationName(signal, object: nil, userInfo: nil,
                                                                         deliverImmediately: true)
            guard let rappel else {
                if donnees.journee?.close == true { Notifications.retirer(puisAttendre: true) }
                return
            }
            if Notifications.envoyer(rappel) { return }
        } catch {
            // Le fichier de données est inaccessible : la fenêtre expliquera pourquoi.
        }
        // Sans notification possible, la fenêtre s'ouvre d'elle-même : un rappel n'est jamais perdu.
        _ = Systeme.lancer("/usr/bin/open", ["-g", Bundle.main.bundlePath])
    }
}

// Inscrit le rappel auprès de macOS, ou le met à jour si les heures ou l'emplacement ont changé.
enum Planification {
    static var fiche: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Config.rappels).plist")
    }

    // Renvoie nil si tout va bien, sinon un message d'erreur.
    static func verifier(heures: [Int]) -> String? {
        guard Bundle.main.bundleURL.pathExtension == "app", let programme = Bundle.main.executablePath else { return nil }
        let voulue = FicheDeLancement.texte(etiquette: Config.rappels, application: Config.application,
                                            programme: programme, heures: heures)
        let domaine = "gui/\(getuid())"
        let service = "\(domaine)/\(Config.rappels)"
        func inscrit() -> Bool { Systeme.lancer("/bin/launchctl", ["print", service])?.code == 0 }

        if (try? String(contentsOf: fiche, encoding: .utf8)) == voulue, inscrit() { return nil }
        do {
            try FileManager.default.createDirectory(at: fiche.deletingLastPathComponent(), withIntermediateDirectories: true)
            try voulue.write(to: fiche, atomically: true, encoding: .utf8)
        } catch {
            return error.localizedDescription
        }
        _ = Systeme.lancer("/bin/launchctl", ["bootout", service])
        // macOS met un instant à oublier l'ancienne inscription, et refuse la nouvelle entre-temps.
        var attentes = 0
        while attentes < 30, inscrit() {
            Thread.sleep(forTimeInterval: 0.1)
            attentes += 1
        }
        _ = Systeme.lancer("/bin/launchctl", ["enable", service])
        let resultat = Systeme.lancer("/bin/launchctl", ["bootstrap", domaine, fiche.path])
        if resultat?.code == 0 || inscrit() { return nil }
        return "macOS a répondu : \(resultat?.erreurs ?? "launchctl est introuvable")"
    }
}

enum Systeme {
    @MainActor
    static func ouvrirReglages(_ page: String) {
        if let lien = URL(string: "x-apple.systempreferences:" + page) { NSWorkspace.shared.open(lien) }
    }

    static func lancer(_ programme: String, _ arguments: [String]) -> (code: Int32, erreurs: String)? {
        let tache = Process()
        tache.executableURL = URL(fileURLWithPath: programme)
        tache.arguments = arguments
        let erreurs = Pipe()
        tache.standardOutput = FileHandle.nullDevice
        tache.standardError = erreurs
        do {
            try tache.run()
        } catch {
            return nil
        }
        let texte = String(decoding: erreurs.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        tache.waitUntilExit()
        return (tache.terminationStatus, texte.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

// MARK: - Notifications

enum Notifications {
    static let identifiant = "rappel" // toujours le même : un rappel remplace le précédent

    enum Geste: String {
        case fait, sansReponse = "sans-reponse", remettre, souhaite, garder, espacer, veille
    }

    static var categories: Set<UNNotificationCategory> {
        let fait = UNTextInputNotificationAction(identifier: Geste.fait.rawValue, title: "Noter l’échange…",
                                                 options: [], textInputButtonTitle: "Noter",
                                                 textInputPlaceholder: "Deux ou trois phrases sur l’échange")
        func bouton(_ geste: Geste, _ titre: String) -> UNNotificationAction {
            UNNotificationAction(identifier: geste.rawValue, title: titre, options: [])
        }
        func categorie(_ nom: String, _ actions: [UNNotificationAction]) -> UNNotificationCategory {
            UNNotificationCategory(identifier: nom, actions: actions, intentIdentifiers: [], options: [])
        }
        return [
            categorie(Motif.echange.rawValue, [fait, bouton(.sansReponse, "Pas de réponse"), bouton(.remettre, "Pas aujourd’hui")]),
            categorie(Motif.anniversaire.rawValue, [fait, bouton(.souhaite, "C’est souhaité")]),
            categorie(Motif.question.rawValue, [bouton(.garder, "Garder ce rythme"), bouton(.espacer, "Espacer"),
                                  bouton(.veille, "Mettre en veille")]),
            categorie(Rappel.questionSansEspacer, [bouton(.garder, "Garder ce rythme"), bouton(.veille, "Mettre en veille")])
        ]
    }

    // Ces deux fonctions attendent la réponse de macOS : la fenêtre les appelle toujours en arrière-plan.
    static func autorisees() -> Bool {
        let etat = Boite(UNAuthorizationStatus.notDetermined)
        attendre { fini in
            UNUserNotificationCenter.current().getNotificationSettings { reglages in
                etat.valeur = reglages.authorizationStatus
                fini()
            }
        }
        return etat.valeur == .authorized
    }

    static func envoyer(_ rappel: Rappel) -> Bool {
        guard autorisees() else { return false }
        let contenu = UNMutableNotificationContent()
        contenu.title = rappel.titre
        contenu.subtitle = rappel.sousTitre
        contenu.body = rappel.corps
        contenu.sound = .default
        contenu.categoryIdentifier = rappel.categorie
        contenu.userInfo = ["personne": rappel.sujet.personne.uuidString]
        let centre = UNUserNotificationCenter.current()
        centre.setNotificationCategories(categories)
        let demande = UNNotificationRequest(identifier: identifiant, content: contenu, trigger: nil)
        let reussi = Boite(false)
        attendre { fini in
            centre.add(demande) { erreur in
                reussi.valeur = (erreur == nil)
                fini()
            }
        }
        return reussi.valeur
    }

    // Le retrait part vers macOS sans attendre sa réponse. Un programme qui s'arrête aussitôt après lui laisse
    // le temps d'arriver : la question suivante ne reçoit sa réponse qu'une fois le retrait fait.
    static func retirer(puisAttendre: Bool = false) {
        let centre = UNUserNotificationCenter.current()
        centre.removeDeliveredNotifications(withIdentifiers: [identifiant])
        if puisAttendre {
            attendre { fini in centre.getDeliveredNotifications { _ in fini() } }
        }
    }

    private static func attendre(_ action: (@escaping @Sendable () -> Void) -> Void) {
        let signal = DispatchSemaphore(value: 0)
        action { signal.signal() }
        _ = signal.wait(timeout: .now() + 10)
    }

    private final class Boite<Valeur>: @unchecked Sendable {
        var valeur: Valeur
        init(_ valeur: Valeur) { self.valeur = valeur }
    }
}

// Ce que tu as fait d'une notification : un clic simple, un bouton ou des phrases tapées sur place.
struct Reponse {
    let personne: UUID?
    let geste: Notifications.Geste?     // nil : un clic sur la notification elle-même
    let texte: String

    init(_ reponse: UNNotificationResponse) {
        let infos = reponse.notification.request.content.userInfo
        personne = (infos["personne"] as? String).flatMap { UUID(uuidString: $0) }
        geste = Notifications.Geste(rawValue: reponse.actionIdentifier)
        texte = ((reponse as? UNTextInputNotificationResponse)?.userText ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Contacts

// Lit l'app Contacts, que macOS tient à jour avec l'iPhone. Rien n'y est jamais écrit.
enum Repertoire {
    static let refus = "Garder contact n’a pas accès à tes contacts. Autorise-le dans Réglages Système, "
        + "Confidentialité et sécurité, Contacts."
    static let absents = "Les contacts de ton iPhone ne semblent pas être sur ce Mac. Pour les y retrouver, ouvre "
        + "Réglages Système, clique sur ton nom, puis sur iCloud, et active Contacts."

    // Sans les contacts de l'iPhone, un Mac n'a que ta propre fiche, et parfois celle d'Apple.
    static func estPresqueVide(_ fiches: [Fiche]) -> Bool { fiches.count < 5 }

    static var autorise: Bool { CNContactStore.authorizationStatus(for: .contacts) == .authorized }

    // Un seul accès à Contacts pour toute la durée du programme : c'est par lui que macOS prévient quand une
    // fiche change.
    private final class Acces: @unchecked Sendable {
        let contacts = CNContactStore()
    }
    private static let acces = Acces()

    // macOS ne pose la question qu'une fois ; ensuite, il répond tout seul.
    static func demander() async -> Bool {
        if autorise { return true }
        return (try? await acces.contacts.requestAccess(for: .contacts)) ?? false
    }

    // Toutes les fiches qui ont un nom, par ordre alphabétique. La fenêtre l'appelle toujours en arrière-plan.
    static func lire() throws -> [Fiche] {
        let cles = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactOrganizationNameKey,
                    CNContactBirthdayKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey] as [CNKeyDescriptor]
        var fiches: [Fiche] = []
        try acces.contacts.enumerateContacts(with: CNContactFetchRequest(keysToFetch: cles)) { contact, _ in
            if let lue = reduire(contact) { fiches.append(lue) }
        }
        return fiches.sorted { $0.nom.localizedStandardCompare($1.nom) == .orderedAscending }
    }

    private static func reduire(_ contact: CNContact) -> Fiche? {
        let complet = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        guard let nom = [complet, contact.nickname, contact.organizationName].first(where: { !$0.isEmpty }) else { return nil }
        var naissance: Naissance?
        if let date = contact.birthday, let jour = date.day, let mois = date.month {
            // Une année inconnue est parfois remplacée par une année d'avant 1900.
            naissance = Naissance(jour: jour, mois: mois, annee: date.year.flatMap { $0 >= 1900 ? $0 : nil })
        }
        let mobiles = [CNLabelPhoneNumberiPhone, CNLabelPhoneNumberMobile]
        let numeros = contact.phoneNumbers.filter { mobiles.contains($0.label ?? "") }
            + contact.phoneNumbers.filter { !mobiles.contains($0.label ?? "") }
        var coordonnees: [String] = []
        for texte in numeros.map({ $0.value.stringValue }) + contact.emailAddresses.map({ $0.value as String })
        where Lien.message(texte) != nil && !coordonnees.contains(texte) {
            coordonnees.append(texte)
        }
        return Fiche(id: contact.identifier, nom: nom, naissance: naissance, coordonnees: coordonnees,
                     autres: contact.nickname + " " + contact.organizationName)
    }
}

// MARK: - Petits outils d'interface

// Relie un bouton, un champ ou un menu à du code Swift.
@MainActor
final class Action: NSObject, NSMenuItemValidation {
    static let selecteur = #selector(Action.lancer(_:))
    private let bloc: @MainActor () -> Void
    private let valide: (@MainActor (NSMenuItem) -> Bool)?

    init(valide: (@MainActor (NSMenuItem) -> Bool)? = nil, _ bloc: @escaping @MainActor () -> Void) {
        self.valide = valide
        self.bloc = bloc
    }

    @objc func lancer(_ sender: Any?) {
        bloc()
    }

    // macOS pose la question avant de montrer un menu, et avant d'obéir à son raccourci.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        valide?(menuItem) ?? true
    }
}

// Fabrique les boutons et garde leurs actions en vie, ce qu'AppKit ne fait pas.
@MainActor
final class Atelier {
    private var actions: [Action] = []

    func relier(_ controle: NSControl, _ bloc: @escaping @MainActor () -> Void) {
        let action = Action(bloc)
        actions.append(action)
        controle.target = action
        controle.action = Action.selecteur
    }

    func bouton(_ titre: String, symbole: String? = nil, aide: String? = nil,
                _ bloc: @escaping @MainActor () -> Void) -> NSButton {
        let bouton = NSButton(title: titre, target: nil, action: nil)
        if let symbole {
            bouton.image = NSImage(systemSymbolName: symbole, accessibilityDescription: aide)
            bouton.imagePosition = titre.isEmpty ? .imageOnly : .imageLeading
        }
        bouton.toolTip = aide
        relier(bouton, bloc)
        return bouton
    }

    // Un petit signe sans cadre, pour ce qui sert rarement : il se lit par son aide.
    func signe(_ symbole: String, aide: String, _ bloc: @escaping @MainActor () -> Void) -> NSButton {
        let bouton = bouton("", symbole: symbole, aide: aide, bloc)
        bouton.isBordered = false
        bouton.contentTintColor = NSColor.secondaryLabelColor
        bouton.setAccessibilityLabel(aide)
        bouton.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        bouton.widthAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true // assez grand pour la souris
        bouton.heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
        return bouton
    }

    // « valide » dit si l'article du menu peut servir ; il peut aussi y poser une coche.
    func article(_ titre: String, _ touche: String = "", valide: (@MainActor (NSMenuItem) -> Bool)? = nil,
                 _ bloc: @escaping @MainActor () -> Void) -> NSMenuItem {
        let action = Action(valide: valide, bloc)
        actions.append(action)
        let article = NSMenuItem(title: titre, action: Action.selecteur, keyEquivalent: touche)
        article.target = action
        return article
    }
}

@MainActor
enum Vues {
    static func etiquette(_ texte: String, couleur: NSColor = .labelColor, police: NSFont = .systemFont(ofSize: 13)) -> NSTextField {
        let etiquette = NSTextField(labelWithString: texte)
        etiquette.textColor = couleur
        etiquette.font = police
        return etiquette
    }

    static func paragraphe(couleur: NSColor = .labelColor, police: NSFont = .systemFont(ofSize: 13)) -> Paragraphe {
        let paragraphe = Paragraphe(wrappingLabelWithString: "")
        paragraphe.textColor = couleur
        paragraphe.font = police
        etirer(paragraphe)
        return paragraphe
    }

    static func champ(_ indication: String = "", largeur: CGFloat) -> NSTextField {
        let champ = NSTextField(string: "")
        champ.placeholderString = indication
        champ.cell?.sendsActionOnEndEditing = true
        champ.widthAnchor.constraint(equalToConstant: largeur).isActive = true
        return champ
    }

    // « nue » : sans cadre ni fond, le texte posé à même la fenêtre et aligné sur les titres qui l'entourent.
    static func zoneDeTexte(nue: Bool = false) -> (cadre: NSScrollView, texte: NSTextView) {
        let cadre = NSTextView.scrollableTextView()
        cadre.borderType = nue ? .noBorder : .lineBorder
        cadre.autohidesScrollers = true
        guard let texte = cadre.documentView as? NSTextView else { return (cadre, NSTextView()) }
        texte.isRichText = false
        texte.allowsUndo = true
        texte.isContinuousSpellCheckingEnabled = true
        texte.font = NSFont.systemFont(ofSize: 13)
        texte.textColor = NSColor.textColor
        if nue {
            cadre.drawsBackground = false
            texte.drawsBackground = false
            texte.textContainerInset = NSSize(width: 0, height: 2)
            texte.textContainer?.lineFragmentPadding = 0
        } else {
            texte.textContainerInset = NSSize(width: 4, height: 6)
        }
        return (cadre, texte)
    }

    // La vue prend la place libre de sa ligne, et la cède en premier.
    static func etirer(_ vue: NSView) {
        vue.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        vue.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    // Un vide qui pousse à droite ce qui le suit.
    static func ressort() -> NSView {
        let ressort = NSView()
        etirer(ressort)
        return ressort
    }

    static func ligne(_ vues: [NSView]) -> NSStackView {
        let ligne = NSStackView(views: vues)
        ligne.orientation = .horizontal
        ligne.alignment = .centerY
        ligne.distribution = .fill
        ligne.spacing = 8
        return ligne
    }

    // Une colonne dont chaque élément prend toute la largeur. Un élément masqué n'y laisse pas de vide.
    static func colonne(_ vues: [NSView], marge: CGFloat = 0, espace: CGFloat) -> NSStackView {
        let colonne = NSStackView()
        colonne.orientation = .vertical
        colonne.alignment = .leading
        colonne.distribution = .fill
        colonne.spacing = espace
        colonne.edgeInsets = NSEdgeInsets(top: marge, left: marge, bottom: marge, right: marge)
        for vue in vues {
            colonne.addArrangedSubview(vue)
            vue.widthAnchor.constraint(equalTo: colonne.widthAnchor, constant: -2 * marge).isActive = true
        }
        return colonne
    }

    // Les intitulés à gauche, alignés contre leur champ.
    static func grille(_ lignes: [[NSView]]) -> NSGridView {
        let grille = NSGridView(views: lignes)
        grille.rowSpacing = 8
        grille.columnSpacing = 10
        grille.rowAlignment = .none
        grille.yPlacement = .center
        grille.column(at: 0).xPlacement = .trailing
        return grille
    }

    // Une liste d'une seule colonne, sans en-tête. Sans hauteur donnée, macOS choisit celle des lignes.
    static func liste(_ table: NSTableView, hauteur: CGFloat? = nil) -> NSScrollView {
        let colonne = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("colonne"))
        colonne.resizingMask = .autoresizingMask
        table.addTableColumn(colonne)
        table.headerView = nil
        if let hauteur {
            table.rowSizeStyle = .custom
            table.rowHeight = hauteur
        } else {
            table.rowSizeStyle = .default // la taille des barres latérales choisie dans Réglages Système
        }
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let cadre = NSScrollView()
        cadre.documentView = table
        cadre.hasVerticalScroller = true
        cadre.autohidesScrollers = true
        return cadre
    }

    static func separateur() -> NSBox {
        let trait = NSBox()
        trait.boxType = .separator
        return trait
    }

    // Vrai pendant le second clic d'un double-clic. Seul un clic a un compteur : ailleurs, AppKit s'arrête net.
    static var secondClic: Bool {
        guard let evenement = NSApp.currentEvent, evenement.type == .leftMouseDown || evenement.type == .leftMouseUp
        else { return false }
        return evenement.clickCount > 1
    }

    static func remplir(_ parent: NSView, avec vue: NSView, marge: CGFloat = 0) {
        vue.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(vue)
        NSLayoutConstraint.activate([
            vue.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: marge),
            vue.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -marge),
            vue.topAnchor.constraint(equalTo: parent.topAnchor, constant: marge),
            vue.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -marge)
        ])
    }
}

// Un texte qui va à la ligne au lieu d'élargir la fenêtre : sa hauteur suit la largeur qu'on lui donne.
final class Paragraphe: NSTextField {
    override func setFrameSize(_ taille: NSSize) {
        super.setFrameSize(taille)
        let largeur = alignmentRect(forFrame: frame).width
        if largeur > 0, largeur != preferredMaxLayoutWidth { preferredMaxLayoutWidth = largeur }
    }
}

// Un fond arrondi et discret, pour ce qui sort de l'ordinaire : une pause, des notifications bloquées.
final class Carte: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.quaternarySystemFill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
}

// La ligne choisie d'une liste reste grise, même quand la liste a le clavier : la couleur est réservée au bouton
// du geste suivant.
final class RangeeNeutre: NSTableRowView {
    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}

// Dans le carnet, les dates se font discrètes et tes phrases ressortent. Seule l'apparence change : le texte
// enregistré reste un texte simple.
final class MiseEnForme: NSObject, NSTextStorageDelegate {
    private let phrase: [NSAttributedString.Key: Any] = MiseEnForme.style(.systemFont(ofSize: 13), .textColor)
    private let date: [NSAttributedString.Key: Any] = MiseEnForme.style(.systemFont(ofSize: 11, weight: .semibold), .secondaryLabelColor)

    private static func style(_ police: NSFont, _ couleur: NSColor) -> [NSAttributedString.Key: Any] {
        let paragraphe = NSMutableParagraphStyle()
        paragraphe.lineSpacing = 2
        return [.font: police, .foregroundColor: couleur, .paragraphStyle: paragraphe]
    }

    private var touchee: NSRange?   // ce qui a changé depuis la dernière mise en forme

    // Retient seulement où le texte a changé : toucher ici à son apparence ferait sauter le curseur au bout de
    // la ligne.
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        touchee = touchee.map { NSUnionRange($0, editedRange) } ?? editedRange
    }

    // Revoit les lignes touchées et leurs voisines, et elles seules.
    func appliquer(a texte: NSTextStorage) {
        guard let zone = touchee else { return }
        touchee = nil
        let contenu = texte.string as NSString
        var debut = max(0, zone.location - 1)
        let fin = min(contenu.length, NSMaxRange(zone) + 1)
        texte.beginEditing()
        while debut < fin {
            let ligne = contenu.paragraphRange(for: NSRange(location: debut, length: 0))
            let estUneDate = Carnet.lireTitre(contenu.substring(with: ligne)) != nil
            texte.addAttributes(estUneDate ? date : phrase, range: ligne)
            debut = NSMaxRange(ligne)
        }
        texte.endEditing()
    }
}

// Une bulle s'ouvre d'un clic et se ferme d'un clic, où qu'il tombe : sur le bouton qui l'a ouverte, il ne la
// rouvre pas. Elle vient sous un bouton, et au-dessus d'une vue ordinaire.
@MainActor
final class Bulle: NSObject, NSPopoverDelegate {
    var quandFermee: @MainActor () -> Void = {}
    private let popover = NSPopover()
    private var fermeture = Date.distantPast

    init(_ contenu: NSView) {
        super.init()
        let controleur = NSViewController()
        controleur.view = contenu
        popover.contentViewController = controleur
        popover.behavior = .transient
        popover.delegate = self
    }

    var ouverte: Bool { popover.isShown }

    func basculer(sur ancre: NSView, taille: NSSize) {
        if ouverte { return fermer() }
        guard Date().timeIntervalSince(fermeture) > 0.3 else { return } // ce même clic vient de la fermer
        popover.contentSize = taille
        popover.show(relativeTo: ancre.bounds, of: ancre, preferredEdge: .maxY)
    }

    func fermer() {
        if ouverte { popover.close() }
    }

    func popoverWillClose(_ notification: Notification) {
        fermeture = Date()
    }

    func popoverDidClose(_ notification: Notification) {
        quandFermee()
    }
}

// Dans la bulle des informations, Commande + Z annule la frappe en cours ; les gestes s'annulent depuis la fenêtre.
final class ControleurDeBulle: NSViewController {
    private let frappes = UndoManager()

    override var undoManager: UndoManager? { frappes }
}

// Le texte grisé de la première ligne du carnet, tant que rien n'y est écrit. Il laisse passer les clics.
final class Indication: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

// Une phrase qui laisse la place à la suivante en glissant. Le cadre a toujours la hauteur de deux lignes :
// rien ne bouge autour de lui quand une phrase plus longue arrive.
final class Carrousel: NSView {
    let surface = Surface(frame: .zero)         // toute la phrase se clique
    private let phrase = Vues.paragraphe(couleur: .secondaryLabelColor, police: .systemFont(ofSize: 11))

    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true
        phrase.wantsLayer = true
        phrase.translatesAutoresizingMaskIntoConstraints = false
        addSubview(phrase)
        let hauteur = heightAnchor.constraint(equalToConstant: 30)
        hauteur.priority = .defaultLow
        NSLayoutConstraint.activate([
            hauteur,
            heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
            heightAnchor.constraint(greaterThanOrEqualTo: phrase.heightAnchor),
            phrase.leadingAnchor.constraint(equalTo: leadingAnchor),
            phrase.trailingAnchor.constraint(equalTo: trailingAnchor),
            phrase.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        Vues.remplir(self, avec: surface)
        Vues.etirer(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("cette vue n’est créée que par le code")
    }

    // « sens » vaut 1 pour la phrase suivante, -1 pour la précédente et 0 pour changer sans glisser.
    func montrer(_ texte: String, sens: Int) {
        guard texte != phrase.stringValue else { return }
        if sens != 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let glissement = CATransition()
            glissement.type = .push
            glissement.subtype = sens > 0 ? .fromRight : .fromLeft
            glissement.duration = 0.4
            glissement.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            phrase.layer?.add(glissement, forKey: "glissement")
        }
        phrase.stringValue = texte
    }
}

// Un bouton invisible posé sur un texte. Il ne sert qu'à la souris : un vrai bouton, à côté, fait la même chose.
final class Surface: NSButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        title = ""
        isBordered = false
        isTransparent = true
        refusesFirstResponder = true
        setAccessibilityElement(false)
        Vues.etirer(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("cette vue n’est créée que par le code")
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

// Toutes les phrases du carrousel à la fois. Les sources se font discrètes, pour que les raisons ressortent.
@MainActor
final class ListeDePhrases {
    let cadre: NSScrollView
    private let texte: NSTextView
    private static let marge = NSSize(width: 16, height: 14)

    init() {
        (cadre, texte) = Vues.zoneDeTexte(nue: true)
        texte.isEditable = false
        texte.isContinuousSpellCheckingEnabled = false
        texte.textContainerInset = Self.marge
        texte.setAccessibilityLabel("Raisons de garder contact")
    }

    // Renvoie la taille qui montre tout. Si elle dépasse la hauteur donnée, la liste défile.
    func montrer(_ phrases: [String], largeur: CGFloat, hauteurMaximale: CGFloat) -> NSSize {
        let source = #/\([^()\n]*\d{4}[^()\n]*\)/# // « (Hall, 2018) » ne se coupe pas en bout de ligne
        let contenu = phrases.joined(separator: "\n").replacing(source) { $0.output.replacing(" ", with: "\u{a0}") }
        let paragraphe = NSMutableParagraphStyle()
        paragraphe.minimumLineHeight = 16
        paragraphe.maximumLineHeight = 16 // une hauteur fixe : la mesure et l'affichage tombent d'accord
        paragraphe.paragraphSpacing = 8
        let liste = NSMutableAttributedString(string: contenu, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraphe
        ])
        for plage in contenu.ranges(of: source) {
            liste.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: NSRange(plage, in: contenu))
        }
        texte.textStorage?.setAttributedString(liste)
        texte.scrollRangeToVisible(NSRange(location: 0, length: 0))
        let place = NSSize(width: largeur - 2 * Self.marge.width, height: .greatestFiniteMagnitude)
        let hauteur = ceil(liste.boundingRect(with: place, options: .usesLineFragmentOrigin).height) + 2 * Self.marge.height
        cadre.hasVerticalScroller = hauteur > hauteurMaximale
        return NSSize(width: largeur, height: min(hauteur, hauteurMaximale))
    }
}

// Un bouton qui montre une date et ouvre un calendrier : la date change d'un clic, jamais à moitié tapée.
@MainActor
final class BoutonDate {
    let bouton = NSButton(title: "", target: nil, action: nil)
    var quandChoisi: @MainActor (Jour) -> Void = { _ in }
    private(set) var jour = Jour(Date())
    private let calendrier = NSDatePicker()
    private let bulle: Bulle
    private let atelier = Atelier()
    private let enClair: Bool   // « Aujourd'hui » plutôt que la date du jour

    init(enClair: Bool = true) {
        self.enClair = enClair
        let vue = NSView()
        Vues.remplir(vue, avec: calendrier, marge: 10)
        bulle = Bulle(vue)
        bouton.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil)
        bouton.imagePosition = .imageLeading
        calendrier.datePickerStyle = .clockAndCalendar
        calendrier.datePickerElements = .yearMonthDay
        calendrier.locale = Locale(identifier: "fr_FR")
        calendrier.isBezeled = false
        calendrier.drawsBackground = false
        atelier.relier(bouton) { [weak self] in
            guard let self else { return }
            self.bulle.basculer(sur: self.bouton, taille: vue.fittingSize)
        }
        atelier.relier(calendrier) { [weak self] in
            guard let self else { return }
            self.bulle.fermer()
            self.jour = Jour(self.calendrier.dateValue)
            self.bouton.title = self.titre(self.jour)
            self.quandChoisi(self.jour)
        }
    }

    func montrer(_ nouveau: Jour, de minimum: Jour? = nil, a maximum: Jour? = nil) {
        jour = nouveau
        bouton.title = titre(nouveau)
        calendrier.minDate = nil
        calendrier.maxDate = nil
        calendrier.dateValue = max(nouveau, minimum ?? nouveau).date()
        calendrier.minDate = minimum?.date().addingTimeInterval(-12 * 3600)
        calendrier.maxDate = maximum?.date().addingTimeInterval(11 * 3600)
    }

    private func titre(_ jour: Jour) -> String {
        enClair && jour == Jour(Date()) ? "Aujourd’hui" : jour.texte
    }
}

// Une ligne d'une liste : un signe facultatif, un nom à gauche, une précision à droite.
final class Cellule: NSTableCellView {
    let signe = NSImageView()
    let nom = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")

    init(identifiant: NSUserInterfaceItemIdentifier, avecSigne: Bool) {
        super.init(frame: .zero)
        identifier = identifiant
        if avecSigne { textField = nom } // ailleurs, macOS remplacerait la police des titres par la sienne
        nom.lineBreakMode = .byTruncatingTail
        nom.allowsExpansionToolTips = true // un nom coupé s'affiche en entier sous la souris
        nom.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detail.font = NSFont.systemFont(ofSize: 11)
        detail.textColor = NSColor.secondaryLabelColor
        for vue in avecSigne ? [signe, nom, detail] : [nom, detail] {
            vue.translatesAutoresizingMaskIntoConstraints = false
            addSubview(vue)
            vue.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        if avecSigne {
            signe.widthAnchor.constraint(equalToConstant: 18).isActive = true
            signe.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4).isActive = true
        }
        NSLayoutConstraint.activate([
            nom.leadingAnchor.constraint(equalTo: leadingAnchor, constant: avecSigne ? 28 : 4),
            detail.leadingAnchor.constraint(greaterThanOrEqualTo: nom.trailingAnchor, constant: 8),
            detail.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("cette vue n’est créée que par le code")
    }

    static func pour(_ table: NSTableView, avecSigne: Bool) -> Cellule {
        let identifiant = NSUserInterfaceItemIdentifier("cellule")
        return table.makeView(withIdentifier: identifiant, owner: nil) as? Cellule
            ?? Cellule(identifiant: identifiant, avecSigne: avecSigne)
    }
}

// MARK: - Application

@MainActor
final class Controleur: NSObject, NSApplicationDelegate {
    private let magasin = Magasin(dossier: Magasin.dossierHabituel)
    private var donnees = Donnees()
    private var aujourdhui: Jour { Jour(Date()) }
    private var choisie: UUID?                  // la personne affichée
    private var courante: Personne? { donnees.personne(choisie) }
    private var aChoisirEnsuite: UUID?          // la voisine d'une personne qu'on supprime
    private var pageRemplie: UUID?              // celle dont le carnet est à l'écran
    // Le genre et la date choisis pour une note commencée, si tu regardes quelqu'un d'autre avant de la noter.
    private var choixEnCours: [UUID: (genre: Int, date: Jour?)] = [:]
    // Le champ dont la frappe n'est pas encore enregistrée, et la personne à qui elle est destinée.
    private var saisie: (champ: NSTextField, personne: UUID)?
    private var jourAffiche: Jour?
    private var carnetModifie = false           // le texte attend d'être enregistré
    private var echecSignale = false            // le disque refuse d'écrire, et c'est déjà dit
    private var avantCorrections: Personne?     // le carnet et la note d'avant les corrections en cours
    private var ecriture = false                // le curseur est dans le carnet, et on y a tapé
    private var attente: Task<Void, Never>?
    private var autresBienfaits = 0             // phrases passées dans le carrousel
    private var defilement: Task<Void, Never>?
    private var fiches: [Fiche] = []            // la dernière lecture de Contacts
    private var contactsARelire = false         // Contacts a changé depuis cette lecture
    private var contactsLus = false             // une lecture a déjà réussi depuis le lancement
    private var lecturesEnCours = 0
    private var derniereLecture = 0             // numéro de la dernière lecture lancée…
    private var lectureAffichee = 0             // … et de celle qui est à l'écran
    private var relecture: Task<Void, Never>?
    private var temoins: [NSObjectProtocol] = []
    private var notificationsAutorisees: Bool?  // nil tant que macOS n'a pas ta réponse
    private var rappelsProgrammes = false
    private var questionsPosees = false         // l'accès aux contacts, puis aux notifications
    private var liensEnAttente = false          // des personnes à relier, dès que tu auras fini d'écrire

    private let atelier = Atelier()
    private var atelierDuMenu = Atelier()
    private let annulations = UndoManager()
    private let annulationsDuCarnet = UndoManager()

    private var fenetre: NSWindow?
    private var feuille: Feuille?

    // Liste : la personne du jour, puis les cercles
    private struct Ligne: Equatable {
        enum Sorte: Equatable {
            case titre, personne(UUID), mention
        }
        var sorte: Sorte
        var cercle: Cercle?                     // nil : la partie « Aujourd'hui »
        var texte: String
        var detail = ""

        var personne: UUID? {
            if case .personne(let id) = sorte { return id }
            return nil
        }
    }
    private var lignes: [Ligne] = []
    private let table = NSTableView()
    private var listeEnCoursDeMiseAJour = false
    private var listeFigee = false              // la bulle se ferme : un clic est peut-être en route vers la liste
    private var listeARanger = false
    private static let glisse = NSPasteboard.PasteboardType("local.garder-contact.personne")

    // Avis : ce qui sort de l'ordinaire s'annonce au-dessus de la page
    private let avisPause = Vues.paragraphe()
    private var cartePause: NSView?
    private var carteNotifications: NSView?

    // Page d'une personne : son nom, de quoi la joindre, son carnet
    private enum Proposition: CaseIterable {
        case ajouterNumero, garder, espacer, veille, sansReponse, remettre, souhaite, passer
    }
    private var page: NSView?
    private var accueil: NSView?                // à la place de la page tant que la liste est vide
    private var boutonAccueil: NSButton?
    private var basDeLaListe: [NSView] = []
    private let nom = Vues.etiquette("", police: .systemFont(ofSize: 26, weight: .bold))
    private var boutonInfos: NSButton?
    private let situation = Vues.paragraphe(couleur: .secondaryLabelColor)
    // Les trois façons de la joindre, dans la page et dans le menu Personne.
    private static let contacter: [(titre: String, symbole: String, aide: String, genre: Genre, lien: (String) -> URL?)] = [
        ("Appeler", "phone", "Appeler avec ton iPhone", .appel, Lien.appel),
        ("FaceTime", "video", "Lancer un appel FaceTime", .facetime, Lien.facetime),
        ("Message", "message", "Ouvrir la conversation dans Messages", .message, Lien.message)
    ]
    private var boutonsDeContact: [(bouton: NSButton, genre: Genre, lien: (String) -> URL?)] = []
    private var propositions: [Proposition: NSButton] = [:]
    private var ligneDesBoutons: NSView?
    private let dateEchange = BoutonDate()
    private let menuGenre = NSPopUpButton(frame: .zero, pullsDown: false)
    private var boutonNoter: NSButton?
    private let zoneCarnet = Vues.zoneDeTexte(nue: true)
    private let miseEnForme = MiseEnForme()
    private let indication = Indication(labelWithString: "Deux ou trois phrases sur l’échange…")
    private let pied = Carrousel(frame: .zero)
    private var rangeeDuPied: NSView?
    private var signesDuPied: [NSButton] = []
    private let listeDesPhrases = ListeDePhrases()
    private lazy var bulleDesPhrases = Bulle(listeDesPhrases.cadre)

    // Infos d'une personne : ce qui se règle une fois, rangé dans une bulle
    private let bulle = NSPopover()
    private var contenuDesInfos: NSView?
    private var grilleDesInfos: NSGridView?
    private var fermetureDesInfos = Date.distantPast
    private static let largeurDesInfos: CGFloat = 264
    private let champNom = Vues.champ(largeur: Controleur.largeurDesInfos)
    private let menuCercle = NSPopUpButton(frame: .zero, pullsDown: false)
    private let calendrier = NSDatePicker()
    private var dateEnAttente: (jour: Jour, personne: UUID)? // choisie dans le calendrier, pas encore enregistrée
    private var personneDesInfos: UUID?         // celle dont la bulle est ouverte
    private var saisieRefusee = false           // le clic en cours vient de montrer une erreur de saisie
    private let texteNumero = Vues.etiquette("")                           // le numéro de son contact…
    private let menuNumero = NSPopUpButton(frame: .zero, pullsDown: false) // … ou ses numéros, s'il en a plusieurs…
    private let champNumero = Vues.champ("+41 79…", largeur: Controleur.largeurDesInfos) // … ou celui que tu tapes
    private let texteFete = Vues.etiquette("")
    private let champFete = Vues.champ("25/12/2003 ou 25 décembre", largeur: Controleur.largeurDesInfos)
    private var boutonRelier: NSButton?
    private let caseGroupe = NSButton(checkboxWithTitle: "Groupe d’amis", target: nil, action: nil)
    private let erreurDesInfos = Vues.paragraphe(couleur: .systemRed)

    // MARK: Démarrage et arrêt

    func applicationWillFinishLaunching(_ notification: Notification) {
        let centre = UNUserNotificationCenter.current()
        centre.delegate = self
        centre.setNotificationCategories(Notifications.categories)
        annulations.levelsOfUndo = 100
        construireMenus()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            donnees = try magasin.lire()
        } catch {
            alerter("Tes données ne peuvent pas être ouvertes", error.localizedDescription)
            NSApp.terminate(nil)
            return
        }
        modifier { $0.preparer(self.aujourdhui) }

        // Un bouton de notification peut lancer l'application : elle traite la réponse puis se ferme,
        // sans montrer sa fenêtre.
        let reponse = notification.userInfo?.values.compactMap { $0 as? UNNotificationResponse }.first
        if let reponse, Reponse(reponse).geste != nil {
            Task {
                try? await Task.sleep(for: .seconds(3))
                if fenetre == nil { montrerFenetre() } // la réponse n'est jamais arrivée
            }
        } else {
            montrerFenetre()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        montrerFenetre()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        relire()
        // Contacts a changé, ou vient seulement de devenir lisible : tu reviens peut-être des réglages de macOS.
        if contactsARelire || (!contactsLus && lecturesEnCours == 0 && Repertoire.autorise) {
            relireLesContacts()
        } else if liensEnAttente {
            relierLesPersonnes(toutes: false)
        }
        guard notificationsAutorisees == false else { return }
        Task { // tu reviens peut-être des réglages de macOS
            notificationsAutorisees = await Task.detached { Notifications.autorisees() }.value
            rafraichir()
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // Fermer la fenêtre quitte l'application ; les rappels continuent sans elle.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard fenetre != nil else { return .terminateNow }
        echecSignale = true // un échec se dit plus bas, une seule fois
        terminerLaSaisie()
        rangerLeCarnet()
        if carnetModifie, !quitterQuandMeme() {
            montrerFenetre()
            return .terminateCancel
        }
        if !rappelsProgrammes {
            // La question de macOS sur les notifications est restée sans réponse. Les rappels sont programmés
            // quand même ; celui de cette heure-ci vient d'être vu dans la fenêtre.
            let (jour, minutes) = Veilleur.maintenant()
            modifier { _ = $0.rappelAPoser(minutes: minutes, aujourdhui: jour) }
            _ = Planification.verifier(heures: donnees.reglages.heures)
        }
        return .terminateNow
    }

    // L'enregistrement a échoué : ce qui est tapé dans le carnet n'existe qu'à l'écran.
    private func quitterQuandMeme() -> Bool {
        let alerte = NSAlert()
        alerte.messageText = "Quitter sans enregistrer le carnet ?"
        alerte.informativeText = "Ce que tu viens d’y écrire serait perdu. Tu peux aussi rester, et copier ton texte."
        alerte.addButton(withTitle: "Rester")
        alerte.addButton(withTitle: "Quitter quand même").hasDestructiveAction = true
        return alerte.runModal() == .alertSecondButtonReturn
    }

    private func montrerFenetre() {
        let premiereFois = fenetre == nil
        if premiereFois {
            fenetre = construireFenetre()
            if choisie == nil { choisie = sujetDuJour?.personne } // une notification a pu désigner quelqu'un
        }
        rafraichir()
        if fenetre?.isMiniaturized == true { fenetre?.deminiaturize(nil) }
        fenetre?.makeKeyAndOrderFront(nil)
        fenetre?.orderFrontRegardless() // ouverte par un rappel, elle se montre sans voler le clavier
        guard premiereFois else { return }
        ecouter()
        faireDefiler()
        poserLesQuestions()
    }

    // macOS ne pose qu'une question à la fois : l'accès aux contacts, puis les notifications. Elles attendent
    // qu'il y ait quelqu'un dans la liste : une application vide ne demande rien.
    private func poserLesQuestions() {
        guard !questionsPosees, !donnees.personnes.isEmpty else { return }
        questionsPosees = true
        lecturesEnCours += 1 // dès maintenant : l'activation du lancement n'en ajoute pas une seconde
        Task {
            let lues = await synchroniser(demander: true)
            lecturesEnCours -= 1
            if let lues, Repertoire.estPresqueVide(lues) { signalerLeManque() }
            relierLesPersonnes(toutes: false)
            await preparerLesRappels()
        }
        Task { [weak self] in // si ces questions restent sans réponse, les rappels sont programmés quand même
            try? await Task.sleep(for: .seconds(60))
            if let self, self.notificationsAutorisees == nil { await self.programmer() }
        }
    }

    // L'autorisation d'abord : le premier rappel, qui part dès la programmation, peut alors s'afficher.
    private func preparerLesRappels() async {
        let accord = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        notificationsAutorisees = accord == true
        rafraichir()
        await programmer()
    }

    private func programmer() async {
        let heures = donnees.reglages.heures
        let erreur = await Task.detached { Planification.verifier(heures: heures) }.value
        rappelsProgrammes = erreur == nil
        if let erreur { alerter("Les rappels n’ont pas pu être programmés", erreur) }
    }

    // Fenêtre ouverte, rien ne tourne en boucle : macOS prévient quand le jour change, quand le Mac se
    // réveille, quand le rappel programmé a écrit dans les données et quand Contacts a changé.
    private func ecouter() {
        func suivre(_ centre: NotificationCenter, _ nom: Notification.Name, _ suite: @escaping @MainActor (Controleur) -> Void) {
            temoins.append(centre.addObserver(forName: nom, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor [weak self] in
                    if let self { suite(self) }
                }
            })
        }
        suivre(.default, .NSCalendarDayChanged) { $0.relire() }
        suivre(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { $0.relire() }
        suivre(DistributedNotificationCenter.default(), Veilleur.signal) { $0.relire() }
        suivre(.default, .CNContactStoreDidChange) { controleur in
            controleur.contactsARelire = true
            // Les changements arrivent par rafales : une seule lecture, un instant après le premier.
            if NSApp.isActive { controleur.relireLesContacts(apres: .milliseconds(500)) }
        }
    }

    private func relire() {
        guard fenetre != nil else { return }
        enregistrerLesTextes() // ce qui vient d'être tapé passe d'abord, puis le reste est relu
        guard !carnetModifie else { return }
        let relues = try? magasin.lire()
        // Un fichier abîmé a pu être remplacé par une sauvegarde, ici ou par le rappel programmé.
        if NSApp.isActive, let avertissement = magasin.prendreLAvertissement() {
            alerter("Fichier de données abîmé", avertissement)
        }
        guard let relues, relues != donnees || relues.journee?.jour != aujourdhui else { return }
        donnees = relues
        modifier { $0.preparer(self.aujourdhui) }
    }

    // MARK: Modifications

    // Toute modification passe par ici : elle est écrite sur le disque, puis affichée. Avec un nom, elle
    // s'annule par Commande + Z.
    @discardableResult
    private func modifier(_ nom: String? = nil, _ changement: (inout Donnees) -> Void) -> Bool {
        if nom != nil { // ce qui était en cours passe d'abord : l'annulation remonte ainsi dans l'ordre
            echecSignale = false
            validerLaDate()
            rangerLeCarnet()
        }
        let avant = donnees
        do {
            donnees = try magasin.modifier(changement).donnees
        } catch {
            // Une alerte par geste, et une seule tant que le carnet s'enregistre en vain : elle n'interrompt
            // pas chaque frappe.
            if !echecSignale {
                echecSignale = true
                alerter("L’enregistrement a échoué", error.localizedDescription)
            }
            return false
        }
        echecSignale = false
        if let nom, avant.personnes != donnees.personnes || avant.reglages != donnees.reglages {
            retenir(nom, avant, donnees)
            // Commande + Z doit annuler ce geste, et non la dernière frappe du carnet.
            if fenetre?.firstResponder === zoneCarnet.texte { fenetre?.makeFirstResponder(table) }
        }
        if nom != nil { fondre() }
        // La notification affichée parle peut-être d'un sujet qui n'est plus celui du jour.
        if avant.journee?.sujet != donnees.journee?.sujet || avant.journee?.close != donnees.journee?.close {
            Notifications.retirer()
        }
        if avant.reglages.heures != donnees.reglages.heures, fenetre != nil {
            Task { await programmer() } // aussi quand un réglage est annulé ou rétabli
        }
        rafraichir()
        return true
    }

    // Chaque geste forme sa propre étape d'annulation. Sans cela, deux gestes enregistrés dans le même instant,
    // une correction du carnet puis le clic qui la suit, s'annuleraient d'un seul coup.
    private func retenir(_ nom: String, _ avant: Donnees, _ apres: Donnees) {
        annulations.groupsByEvent = false
        annulations.beginUndoGrouping()
        annulations.registerUndo(withTarget: self) { controleur in
            MainActor.assumeIsolated { controleur.revenir(nom, avant, apres) }
        }
        annulations.setActionName(nom)
        annulations.endUndoGrouping()
        annulations.groupsByEvent = true
    }

    private func revenir(_ nom: String, _ ancien: Donnees, _ apres: Donnees) {
        let present = donnees
        let ecrit = modifier { donnees in
            donnees.revenir(a: ancien, apres: apres, aujourdhui: self.aujourdhui)
            donnees.synchroniser(self.fiches, aujourdhui: self.aujourdhui) // les fiches ont pu changer depuis
        }
        guard ecrit else { return }
        retenir(nom, present, donnees)
        if let p = courante, !carnetModifie, present.personne(p.id)?.brouillon != p.brouillon {
            pageRemplie = nil // la note rendue revient avec son genre et sa date
            rafraichirPage()
        }
        if let revenue = donnees.personnes.first(where: { present.personne($0.id) == nil }) { choisir(revenue.id) }
    }

    private func changer(_ nom: String, _ id: UUID, _ changement: (inout Personne) -> Void) -> Bool {
        modifier(nom) { donnees in
            guard let i = donnees.rang(id) else { return }
            changement(&donnees.personnes[i])
            donnees.preparer(self.aujourdhui)
        }
    }

    private func choisir(_ id: UUID?) {
        echecSignale = false
        terminerLaSaisie()
        rangerLeCarnet()
        // Si l'enregistrement a échoué, ce qui est tapé n'existe qu'à l'écran : la page reste ouverte.
        if !carnetModifie { choisie = id }
        rafraichir()
    }

    // Ce qui est en cours de frappe s'enregistre : dans la bulle des infos, puis dans le carnet.
    private func terminerLaSaisie() {
        bulleDesPhrases.fermer()
        fermerLesInfos()
        if fenetre?.firstResponder === zoneCarnet.texte { fenetre?.makeFirstResponder(table) }
    }

    // MARK: Gestes

    private func noter() {
        carnetModifie = true // un vieux carnet sans date compte aussi comme une note à ranger
        enregistrerLesTextes()
        guard let p = courante, !p.brouillon.allSatisfy(\.isWhitespace) else { return }
        let genre = Genre.allCases[max(0, menuGenre.indexOfSelectedItem)]
        let date = dateEchange.jour
        let ecrit = modifier("Échange avec \(p.nom)") { $0.noter(p.id, genre, le: date, aujourdhui: self.aujourdhui) }
        guard ecrit else { return }
        let choix = (genre: menuGenre.indexOfSelectedItem, date: date == aujourdhui ? nil : date)
        pageRemplie = nil // le genre et la date reviennent à leur valeur d'office…
        rafraichir()
        choixEnCours[p.id] = choix // … mais une annulation rend la note telle qu'elle était
        fenetre?.makeFirstResponder(table)
    }

    // Les boutons de la page et ceux des notifications font exactement la même chose.
    private func appliquer(_ geste: Notifications.Geste, a id: UUID) {
        guard let p = donnees.personne(id) else { return }
        let jour = aujourdhui
        switch geste {
        case .fait:
            choisir(id)
            montrerFenetre()
            NSApp.activate()
            ecrireEnHaut()
        case .sansReponse:
            modifier("Pas de réponse \(de(p))") { $0.sansReponse(id, aujourdhui: jour) }
        case .remettre:
            modifier("Report du rappel \(de(p))") { $0.remettre(id, aujourdhui: jour) }
        case .souhaite:
            modifier("Anniversaire souhaité") { $0.traiterFete(id, souhaitee: true, aujourdhui: jour) }
        case .garder, .espacer, .veille:
            guard let decision = Decision(rawValue: geste.rawValue) else { return }
            modifier("Rythme \(de(p))") { $0.decider(id, decision, aujourdhui: jour) }
        }
    }

    private func traiter(_ reponse: Reponse) {
        rangerLeCarnet()
        let inscriptible = modifier { $0.preparer(self.aujourdhui) }
        guard let p = donnees.personne(reponse.personne), let geste = reponse.geste else {
            if donnees.personne(reponse.personne) != nil { choisir(reponse.personne) }
            montrerFenetre()
            NSApp.activate()
            return
        }
        if geste == .fait, !reponse.texte.isEmpty {
            let ecrit = inscriptible && modifier("Échange avec \(p.nom)") {
                $0.noterDepuisUneNotification(p.id, reponse.texte, aujourdhui: self.aujourdhui)
            }
            if !ecrit { return montrerCeQuiNEstPasEcrit(reponse.texte, a: p.id) }
        } else if repond(geste, a: p) {
            appliquer(geste, a: p.id)
        }
        if fenetre == nil { NSApp.terminate(nil) }
    }

    // Le disque refuse d'écrire : les phrases tapées dans la notification attendent en haut du carnet, à l'écran.
    private func montrerCeQuiNEstPasEcrit(_ texte: String, a id: UUID) {
        choisir(id)
        echecSignale = true // l'alerte vient de le dire
        montrerFenetre()
        guard choisie == id else { return }
        let (note, carnet) = Carnet.separer(zoneCarnet.texte.string)
        remplirLeCarnet(Carnet.assembler([note, texte].filter { !$0.isEmpty }.joined(separator: "\n"), carnet))
        carnetModifie = true
        rafraichirLesBoutons()
    }

    // Une notification peut dater d'hier : son bouton n'agit que s'il a encore un sens.
    private func repond(_ geste: Notifications.Geste, a p: Personne) -> Bool {
        switch geste {
        case .fait: return true
        case .sansReponse, .remettre:
            return donnees.journee?.close == false && donnees.journee?.sujet == Sujet(personne: p.id, motif: .echange)
        case .souhaite: return p.feteEnAttente(aujourdhui) != nil
        case .garder, .espacer, .veille: return p.attendDecision(seuil: donnees.reglages.seuil)
        }
    }

    // Appeler, FaceTime ou Message : l'échange à noter sera de ce genre, et le carnet est prêt à le recevoir.
    private func ouvrir(_ genre: Genre, _ lien: (String) -> URL?) {
        terminerLaSaisie()
        guard let numero = courante?.numero, let adresse = lien(numero) else { return }
        guard NSWorkspace.shared.open(adresse) else {
            alerter("Ce numéro n’a pas pu être ouvert", "Aucune application de ce Mac ne sait qu’en faire. Vérifie-le dans les informations de la personne.")
            return
        }
        menuGenre.selectItem(at: genre.rang)
        ecrireEnHaut()
    }

    private func supprimer(_ id: UUID?) {
        guard let p = donnees.personne(id) else { return }
        terminerLaSaisie()
        let alerte = NSAlert()
        alerte.messageText = "Supprimer \(p.nom), carnet compris ?"
        alerte.informativeText = "Commande + Z annule la suppression tant que l’application reste ouverte."
            + (p.cercle == .veille ? "" : " Pour garder le carnet sans les rappels réguliers, choisis plutôt « En veille ».")
        let confirmer = alerte.addButton(withTitle: "Supprimer")
        confirmer.hasDestructiveAction = true
        confirmer.keyEquivalent = "" // la touche Entrée ne supprime personne
        alerte.addButton(withTitle: "Annuler").keyEquivalent = "\u{1b}"
        guard alerte.runModal() == .alertFirstButtonReturn else { return }
        rangerLeCarnet() // l'annulation doit tout rendre
        // La page montre ensuite la personne suivante de la liste, ou la précédente.
        let voisines = lignes.compactMap(\.personne)
        if let rang = voisines.firstIndex(of: p.id) {
            aChoisirEnsuite = voisines.indices.contains(rang + 1) ? voisines[rang + 1] : rang > 0 ? voisines[rang - 1] : nil
        }
        modifier("Suppression \(de(p))") { $0.retirer(p.id, aujourdhui: self.aujourdhui) }
        aChoisirEnsuite = nil
    }

    private func deplacer(_ id: UUID?, vers cercle: Cercle) {
        guard let p = donnees.personne(id), p.cercle != cercle else { return }
        modifier("Changement de cercle \(de(p))") { $0.changerCercle(p.id, cercle, aujourdhui: self.aujourdhui) }
    }

    // MARK: Carnet

    // Le carnet et la note commencée s'enregistrent seuls, une seconde après la dernière frappe ou dès qu'on
    // quitte le texte.
    private func enregistrerLesTextes() {
        attente?.cancel()
        guard carnetModifie, let p = courante else { return }
        let (note, carnet) = Carnet.separer(zoneCarnet.texte.string)
        if carnet != p.carnet, avantCorrections == nil { avantCorrections = p }
        carnetModifie = false
        let jour = aujourdhui
        let ecrit = modifier { $0.ecrire(p.id, note: note, carnet: carnet, aujourdhui: jour) }
        if !ecrit { carnetModifie = true }
    }

    // Quand on sort du carnet, les corrections qu'on y a faites deviennent une seule étape d'annulation. La
    // note commencée n'en fait pas partie : annuler une correction ne l'efface pas.
    private func rangerLeCarnet() {
        enregistrerLesTextes()
        guard let ancien = avantCorrections else { return }
        avantCorrections = nil
        guard let i = donnees.rang(ancien.id), donnees.personnes[i].carnet != ancien.carnet else { return }
        var avant = donnees
        avant.personnes[i].carnet = ancien.carnet
        avant.personnes[i].brouillon = Carnet.noteApresAnnulation(
            avant: (ancien.brouillon, ancien.carnet), apres: (donnees.personnes[i].brouillon, donnees.personnes[i].carnet))
        avant.personnes[i].brouillonDu = donnees.personnes[i].brouillonDu ?? ancien.brouillonDu
        retenir("Correction du carnet \(de(donnees.personnes[i]))", avant, donnees)
    }

    private func remplirLeCarnet(_ texte: String) {
        zoneCarnet.texte.string = texte
        annulationsDuCarnet.removeAllActions()
        mettreEnForme()
    }

    // Pas au milieu d'un accent : la mise en forme attend que la lettre soit composée.
    private func mettreEnForme() {
        guard !zoneCarnet.texte.hasMarkedText(), let texte = zoneCarnet.texte.textStorage else { return }
        miseEnForme.appliquer(a: texte)
    }

    // Met le curseur là où s'écrit une nouvelle note : en haut du carnet, à la suite de ce qui y est commencé.
    private func ecrireEnHaut() {
        let zone = zoneCarnet.texte
        let (note, carnet) = Carnet.separer(zone.string)
        if note.isEmpty, !carnet.isEmpty, !Carnet.hautLibre(zone.string) {
            remplirLeCarnet(Carnet.assembler("", carnet)) // la première date était remontée tout en haut
        }
        let place = NSRange(location: note.utf16.count, length: 0)
        fenetre?.makeFirstResponder(zone)
        zone.setSelectedRange(place)
        zone.scrollRangeToVisible(place)
        rafraichirLesBoutons()
    }

    private func alerter(_ titre: String, _ detail: String) {
        let alerte = NSAlert()
        alerte.messageText = titre
        alerte.informativeText = detail
        alerte.runModal()
    }
}

// MARK: - Construction de la fenêtre

extension Controleur {
    private func construireMenus() {
        func commande(_ titre: String, _ action: Selector, _ touche: String,
                      _ touches: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
            let article = NSMenuItem(title: titre, action: action, keyEquivalent: touche)
            article.keyEquivalentModifierMask = touches
            return article
        }
        // Un article qui agit sur la personne affichée : il s'éteint quand il n'a pas de sens.
        func pourLaPersonne(_ titre: String, _ touche: String = "",
                            si condition: @escaping @MainActor (Controleur, Personne, NSMenuItem) -> Bool = { _, _, _ in true },
                            _ bloc: @escaping @MainActor (Controleur, Personne) -> Void) -> NSMenuItem {
            atelier.article(titre, touche, valide: { [weak self] article in
                guard let self, self.fenetre != nil, self.feuille == nil, let p = self.courante else { return false }
                return condition(self, p, article)
            }, { [weak self] in
                guard let self, let p = self.courante else { return }
                bloc(self, p)
            })
        }
        var personne = [
            pourLaPersonne("Informations", "i") { controleur, _ in controleur.montrerLesInfos() },
            pourLaPersonne("Noter l’échange", "\r", si: { controleur, _, _ in
                Carnet.noteCommencee(controleur.zoneCarnet.texte.string)
            }) { controleur, _ in controleur.noter() },
            NSMenuItem.separator()
        ]
        for (titre, _, _, genre, lien) in Controleur.contacter {
            personne.append(pourLaPersonne(titre, si: { _, p, _ in lien(p.numero) != nil }) { controleur, _ in
                controleur.ouvrir(genre, lien)
            })
        }
        personne.append(.separator())
        for cercle in Cercle.allCases {
            personne.append(pourLaPersonne(cercle.nom, si: { _, p, article in
                article.state = p.cercle == cercle ? .on : .off
                return true
            }) { controleur, p in controleur.deplacer(p.id, vers: cercle) })
        }
        personne.append(.separator())
        personne.append(pourLaPersonne("Supprimer…") { controleur, p in controleur.supprimer(p.id) })

        let retablir = commande("Rétablir", Selector(("redo:")), "z", [.command, .shift])
        let fenetres: [NSMenuItem] = [
            commande("Réduire", #selector(NSWindow.performMiniaturize(_:)), "m"),
            commande("Zoom", #selector(NSWindow.performZoom(_:)), ""),
            .separator(),
            commande("Tout ramener au premier plan", #selector(NSApplication.arrangeInFront(_:)), "")
        ]
        let menus: [(String, [NSMenuItem])] = [
            ("Garder contact", [
                commande("À propos de Garder contact", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
                .separator(),
                atelier.article("Réglages…", ",") { [weak self] in self?.ouvrirReglages() },
                .separator(),
                commande("Masquer Garder contact", #selector(NSApplication.hide(_:)), "h"),
                commande("Masquer les autres", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                commande("Tout afficher", #selector(NSApplication.unhideAllApplications(_:)), ""),
                .separator(),
                commande("Quitter Garder contact", #selector(NSApplication.terminate(_:)), "q")
            ]),
            ("Fichier", [
                atelier.article("Ajouter des personnes…", "n") { [weak self] in self?.choisirDansContacts() },
                atelier.article("Relier les personnes à Contacts…") { [weak self] in self?.toutRelier() },
                atelier.article("Afficher mes données dans le Finder") { [weak self] in self?.montrerLesDonnees() },
                .separator(),
                commande("Fermer", #selector(NSWindow.performClose(_:)), "w")
            ]),
            ("Édition", [
                commande("Annuler", Selector(("undo:")), "z"),
                retablir,
                .separator(),
                commande("Couper", #selector(NSText.cut(_:)), "x"),
                commande("Copier", #selector(NSText.copy(_:)), "c"),
                commande("Coller", #selector(NSText.paste(_:)), "v"),
                commande("Tout sélectionner", #selector(NSText.selectAll(_:)), "a")
            ]),
            ("Personne", personne),
            ("Fenêtre", fenetres)
        ]
        let barre = NSMenu()
        for (titre, articles) in menus {
            let menu = NSMenu(title: titre)
            articles.forEach { menu.addItem($0) }
            let article = NSMenuItem()
            article.submenu = menu
            barre.addItem(article)
            if titre == "Fenêtre" { NSApp.windowsMenu = menu } // macOS y range la liste des fenêtres
        }
        NSApp.mainMenu = barre
    }

    private func construireFenetre() -> NSWindow {
        func panneau(_ vue: NSView) -> NSViewController {
            let controleur = NSViewController()
            controleur.view = vue
            return controleur
        }
        let gauche = NSSplitViewItem(sidebarWithViewController: panneau(construireListe()))
        gauche.minimumThickness = 280 // un nom complet y tient avec sa date
        gauche.maximumThickness = 400
        gauche.canCollapse = false
        let droite = NSSplitViewItem(viewController: panneau(construireContenu()))
        droite.minimumThickness = 660 // les boutons du jour y tiennent sur une ligne
        let separation = NSSplitViewController()
        separation.addSplitViewItem(gauche)
        separation.addSplitViewItem(droite)

        let nouvelle = NSWindow(contentViewController: separation)
        // Le contenu monte jusqu'en haut de la fenêtre : pas de barre de titre vide au-dessus de la page.
        nouvelle.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        nouvelle.title = "Garder contact"
        nouvelle.titleVisibility = .hidden
        nouvelle.titlebarAppearsTransparent = true
        nouvelle.isReleasedWhenClosed = false
        nouvelle.delegate = self
        nouvelle.contentMinSize = NSSize(width: 941, height: 560)
        nouvelle.setContentSize(NSSize(width: 1000, height: 720))
        nouvelle.center()
        nouvelle.setFrameUsingName("fenetre-2")
        nouvelle.setFrameAutosaveName("fenetre-2")
        nouvelle.initialFirstResponder = table
        nouvelle.autorecalculatesKeyViewLoop = true
        return nouvelle
    }

    private func construireListe() -> NSView {
        let cadre = Vues.liste(table)
        cadre.drawsBackground = false
        table.style = .sourceList
        table.floatsGroupRows = false
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([Controleur.glisse])
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu

        let ajouter = atelier.bouton("Ajouter…", symbole: "plus", aide: "Ajouter des personnes") { [weak self] in
            self?.choisirDansContacts()
        }
        ajouter.isBordered = false
        let bas = Vues.ligne([ajouter, Vues.ressort()])
        bas.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 10, right: 14)
        let trait = Vues.separateur()
        basDeLaListe = [trait, bas]

        let vue = NSView()
        for element in [cadre, trait, bas] as [NSView] {
            element.translatesAutoresizingMaskIntoConstraints = false
            vue.addSubview(element)
            element.leadingAnchor.constraint(equalTo: vue.leadingAnchor).isActive = true
            element.trailingAnchor.constraint(equalTo: vue.trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            cadre.topAnchor.constraint(equalTo: vue.safeAreaLayoutGuide.topAnchor),
            trait.topAnchor.constraint(equalTo: cadre.bottomAnchor),
            bas.topAnchor.constraint(equalTo: trait.bottomAnchor),
            bas.bottomAnchor.constraint(equalTo: vue.bottomAnchor)
        ])
        return vue
    }

    // Une seule colonne, centrée et jamais plus large qu'une page de texte : de haut en bas, les avis, la
    // page de la personne, puis la phrase du pied de page.
    private func construireContenu() -> NSView {
        func carte(_ texte: NSView, _ bouton: NSButton) -> NSView {
            let carte = Carte()
            let ligne = Vues.ligne([texte, bouton])
            ligne.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 8)
            Vues.remplir(carte, avec: ligne)
            return carte
        }
        let reprendre = atelier.bouton("Reprendre") { [weak self] in
            self?.modifier("Fin de la pause") { $0.reglages.pause = nil }
        }
        let autoriser = atelier.bouton("Autoriser…") {
            Systeme.ouvrirReglages("com.apple.Notifications-Settings.extension?id=\(Config.application)")
        }
        let avisNotifications = Vues.paragraphe()
        avisNotifications.stringValue = "Notifications bloquées : cette fenêtre s’ouvrira d’elle-même aux heures de rappel."
        let pause = carte(avisPause, reprendre), notifications = carte(avisNotifications, autoriser)
        (cartePause, carteNotifications) = (pause, notifications)

        let corps = NSView()
        Vues.remplir(corps, avec: construirePage())
        let invitation = construireAccueil()
        invitation.translatesAutoresizingMaskIntoConstraints = false
        corps.addSubview(invitation)

        func fleche(_ symbole: String, _ aide: String, _ sens: Int) -> NSButton {
            atelier.signe(symbole, aide: aide) { [weak self] in
                self?.changerDeBienfait(sens)
                self?.faireDefiler() // l'attente repart de zéro
            }
        }
        let toutes = "Voir toutes les phrases"
        signesDuPied = [
            fleche("chevron.left", "Phrase précédente", -1),
            atelier.signe("list.bullet", aide: toutes) { [weak self] in self?.montrerToutesLesPhrases() },
            fleche("chevron.right", "Phrase suivante", 1)
        ]
        pied.surface.toolTip = toutes
        atelier.relier(pied.surface) { [weak self] in self?.montrerToutesLesPhrases() }
        bulleDesPhrases.quandFermee = { [weak self] in self?.faireDefiler() }
        let rangee = NSView()
        Vues.remplir(rangee, avec: Vues.ligne([pied] + signesDuPied))
        rangeeDuPied = rangee
        let colonne = Vues.colonne([pause, notifications, corps, rangee], espace: 12)
        colonne.setCustomSpacing(20, after: pause)
        colonne.setCustomSpacing(20, after: notifications)
        colonne.translatesAutoresizingMaskIntoConstraints = false
        let vue = NSView()
        vue.addSubview(colonne)
        let large = colonne.widthAnchor.constraint(equalToConstant: 640)
        large.priority = NSLayoutConstraint.Priority(480) // cède quand la fenêtre est plus étroite
        // La place libre est celle que macOS laisse sous la barre de titre et à côté de la barre latérale.
        let libre = vue.safeAreaLayoutGuide
        let sousLaBarre = colonne.topAnchor.constraint(equalTo: libre.topAnchor, constant: 10)
        sousLaBarre.priority = .defaultHigh // en plein écran, la barre de titre s'efface : la marge d'en haut reste
        NSLayoutConstraint.activate([
            large,
            colonne.widthAnchor.constraint(lessThanOrEqualToConstant: 640),
            colonne.centerXAnchor.constraint(equalTo: libre.centerXAnchor),
            colonne.leadingAnchor.constraint(greaterThanOrEqualTo: libre.leadingAnchor, constant: 28),
            sousLaBarre,
            colonne.topAnchor.constraint(greaterThanOrEqualTo: vue.topAnchor, constant: 28),
            colonne.bottomAnchor.constraint(equalTo: vue.bottomAnchor, constant: -16),
            invitation.centerXAnchor.constraint(equalTo: corps.centerXAnchor),
            invitation.centerYAnchor.constraint(equalTo: corps.centerYAnchor, constant: -20)
        ])
        return vue
    }

    private func construirePage() -> NSView {
        nom.lineBreakMode = .byTruncatingTail
        nom.allowsExpansionToolTips = true
        Vues.etirer(nom)
        let infos = atelier.signe("info.circle", aide: "Informations") { [weak self] in
            self?.montrerLesInfos()
        }
        infos.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        boutonInfos = infos
        let entete = Vues.ligne([nom, infos])

        for (titre, symbole, aide, genre, lien) in Controleur.contacter {
            let bouton = atelier.bouton(titre, symbole: symbole, aide: aide) { [weak self] in self?.ouvrir(genre, lien) }
            boutonsDeContact.append((bouton, genre, lien))
        }
        func proposer(_ cle: Proposition, _ titre: String, aide: String? = nil, _ bloc: @escaping @MainActor (Controleur, UUID) -> Void) {
            propositions[cle] = atelier.bouton(titre, aide: aide) { [weak self] in
                guard let self, let id = self.choisie else { return }
                bloc(self, id)
            }
        }
        proposer(.ajouterNumero, "Ajouter un numéro…") { controleur, _ in controleur.montrerLesInfos(pour: controleur.champNumero) }
        proposer(.garder, "Garder ce rythme", aide: "Le rappel revient demain") { $0.appliquer(.garder, a: $1) }
        proposer(.espacer, "Espacer") { $0.appliquer(.espacer, a: $1) }
        proposer(.veille, "Mettre en veille") { $0.appliquer(.veille, a: $1) }
        proposer(.sansReponse, "Pas de réponse", aide: "Nouvel essai demain, puis tous les trois jours") { $0.appliquer(.sansReponse, a: $1) }
        proposer(.remettre, "Pas aujourd’hui", aide: "Le rappel revient demain") { $0.appliquer(.remettre, a: $1) }
        proposer(.souhaite, "C’est souhaité") { $0.appliquer(.souhaite, a: $1) }
        proposer(.passer, "Pas cette année", aide: "Ne plus rappeler cet anniversaire jusqu’à l’an prochain") { controleur, id in
            let jour = controleur.aujourdhui
            controleur.modifier("Anniversaire ignoré") { $0.traiterFete(id, souhaitee: false, aujourdhui: jour) }
        }
        // À gauche, de quoi la joindre ou répondre à la question ; à droite, les issues du jour.
        let gauche: [Proposition] = [.ajouterNumero, .garder, .espacer, .veille], droite: [Proposition] = [.sansReponse, .remettre, .souhaite, .passer]
        var boutons: [NSView] = boutonsDeContact.map { $0.bouton }
        boutons += gauche.compactMap { propositions[$0] as NSView? }
        boutons.append(Vues.ressort())
        boutons += droite.compactMap { propositions[$0] as NSView? }
        let actions = Vues.ligne(boutons)
        ligneDesBoutons = actions

        let titreDuCarnet = Vues.etiquette("Carnet", police: .systemFont(ofSize: 13, weight: .semibold))
        dateEchange.bouton.toolTip = "Date de l’échange"
        menuGenre.addItems(withTitles: Genre.allCases.map(\.nom))
        menuGenre.toolTip = "Genre d’échange"
        menuGenre.setAccessibilityLabel("Genre d’échange")
        let noter = atelier.bouton("Noter l’échange") { [weak self] in self?.noter() }
        boutonNoter = noter
        let enteteDuCarnet = Vues.ligne([titreDuCarnet, Vues.ressort(), dateEchange.bouton, menuGenre, noter])

        let zone = zoneCarnet.texte
        zone.delegate = self
        zone.textStorage?.delegate = miseEnForme
        zone.setAccessibilityLabel("Carnet")
        zone.setAccessibilityPlaceholderValue(indication.stringValue)
        zoneCarnet.cadre.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        // Toute la hauteur libre va au carnet : la demande est plus faible que toutes les autres.
        let ample = zoneCarnet.cadre.heightAnchor.constraint(equalToConstant: 3000)
        ample.priority = NSLayoutConstraint.Priority(40)
        ample.isActive = true
        indication.font = NSFont.systemFont(ofSize: 13)
        indication.textColor = NSColor.placeholderTextColor
        indication.sizeToFit()
        indication.setAccessibilityElement(false) // VoiceOver la lit déjà avec le carnet
        // Une étiquette garde deux points de marge à gauche de son texte.
        indication.setFrameOrigin(NSPoint(x: -2, y: zone.textContainerInset.height))
        zone.addSubview(indication)

        let trait = Vues.separateur()
        let colonne = Vues.colonne([entete, situation, actions, trait, enteteDuCarnet, zoneCarnet.cadre], espace: 0)
        colonne.setCustomSpacing(2, after: entete)
        colonne.setCustomSpacing(16, after: situation)
        colonne.setCustomSpacing(18, after: actions)
        colonne.setCustomSpacing(12, after: trait)
        colonne.setCustomSpacing(6, after: enteteDuCarnet)
        colonne.wantsLayer = true // le fondu d'un état à l'autre
        page = colonne
        return colonne
    }

    // Tant que la liste est vide, la page laisse la place à une invitation.
    private func construireAccueil() -> NSView {
        let signe = NSImageView()
        signe.image = NSImage(systemSymbolName: "person.2", accessibilityDescription: nil)
        signe.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 44, weight: .light)
        signe.contentTintColor = NSColor.tertiaryLabelColor
        let titre = Vues.etiquette("Qui veux-tu garder dans ta vie ?", police: .systemFont(ofSize: 20, weight: .bold))
        let explication = Vues.paragraphe(couleur: .secondaryLabelColor)
        explication.stringValue = "Chaque jour, l’application te propose une seule personne à appeler pendant dix minutes."
        explication.alignment = .center
        explication.preferredMaxLayoutWidth = 300
        explication.widthAnchor.constraint(equalToConstant: 300).isActive = true
        let commencer = atelier.bouton("Ajouter des personnes…") { [weak self] in self?.choisirDansContacts() }
        commencer.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        boutonAccueil = commencer
        let colonne = NSStackView(views: [signe, titre, explication, commencer])
        colonne.orientation = .vertical
        colonne.alignment = .centerX
        colonne.spacing = 10
        colonne.setCustomSpacing(18, after: explication)
        accueil = colonne
        return colonne
    }

    private func construireLesInfos() -> NSView {
        champNom.setAccessibilityLabel("Nom")
        atelier.relier(menuCercle) { [weak self] in
            guard let self, self.menuCercle.indexOfSelectedItem >= 0 else { return }
            self.deplacer(self.choisie, vers: Cercle.allCases[self.menuCercle.indexOfSelectedItem])
        }
        menuCercle.setAccessibilityLabel("Cercle")
        calendrier.datePickerStyle = .textFieldAndStepper
        calendrier.datePickerElements = .yearMonthDay
        calendrier.locale = Locale(identifier: "fr_FR")
        calendrier.setAccessibilityLabel("Prochain rappel")
        // Le calendrier prévient à chaque changement, flèche après flèche : la date ne s'enregistre qu'une
        // fois, à la fermeture de la bulle ou avant le geste suivant.
        atelier.relier(calendrier) { [weak self] in
            guard let self else { return }
            self.dateEnAttente = self.choisie.map { (Jour(self.calendrier.dateValue), $0) }
        }
        atelier.relier(menuNumero) { [weak self] in
            guard let self else { return }
            self.changerLeNumero(self.menuNumero.titleOfSelectedItem ?? "")
        }
        menuNumero.setAccessibilityLabel("Téléphone")
        champNumero.setAccessibilityLabel("Téléphone")
        champFete.setAccessibilityLabel("Anniversaire")
        for texte in [texteNumero, texteFete] {
            texte.toolTip = "Vient de Contacts"
            texte.isSelectable = true // le numéro se copie
        }
        champFete.toolTip = "Par exemple 25/12/2003, ou 25 décembre si tu ignores l’année"
        suivre(champNom) { $0.changerLeNom() }
        suivre(champNumero) { $0.changerLeNumero($0.champNumero.stringValue) }
        suivre(champFete) { $0.changerLaFete() }
        let relier = atelier.bouton("") { [weak self] in
            guard let self, let id = self.choisie else { return }
            self.choisirDansContacts(pour: [id])
        }
        boutonRelier = relier
        caseGroupe.toolTip = "Plusieurs amis à la fois : l’application propose alors un moment ensemble"
        atelier.relier(caseGroupe) { [weak self] in self?.changerLeGroupe() }
        let supprimer = atelier.bouton("Supprimer…") { [weak self] in self?.supprimer(self?.choisie) }

        // L'ordre des lignes est celui de « LigneDInfos ».
        let grille = Vues.grille([
            [Vues.etiquette("Nom"), champNom],
            [Vues.etiquette(""), caseGroupe],
            [Vues.etiquette("Cercle"), menuCercle],
            [Vues.etiquette("Prochain rappel"), calendrier],
            [Vues.etiquette("Téléphone"), Vues.ligne([texteNumero, menuNumero, champNumero])],
            [Vues.etiquette("Anniversaire"), Vues.ligne([texteFete, champFete])]
        ])
        for menu in [menuCercle, menuNumero] { // tous les réglages ont la même largeur
            menu.widthAnchor.constraint(equalToConstant: Controleur.largeurDesInfos).isActive = true
        }
        grilleDesInfos = grille
        erreurDesInfos.preferredMaxLayoutWidth = 380
        let vue = NSView()
        Vues.remplir(vue, avec: Vues.colonne([grille, erreurDesInfos, Vues.ligne([supprimer, Vues.ressort(), relier])], marge: 16, espace: 14))
        vue.widthAnchor.constraint(equalToConstant: 412).isActive = true
        let controleur = ControleurDeBulle()
        controleur.view = vue
        bulle.contentViewController = controleur
        bulle.behavior = .transient
        bulle.delegate = self
        return vue
    }
}

// MARK: - Affichage

extension Controleur {
    // Le dernier jour de la pause en cours ; aucun si les rappels ne sont pas suspendus.
    private var finDeLaPause: Jour? {
        donnees.reglages.pause.flatMap { aujourdhui <= $0 ? $0 : nil }
    }

    // Le sujet du jour tant qu'il reste à faire : ni terminé, ni suspendu par une pause.
    private var sujetDuJour: Sujet? {
        guard let journee = donnees.journee, !journee.close, finDeLaPause == nil else { return nil }
        return journee.sujet
    }

    // Après un geste, la page passe en fondu à son nouvel état, au lieu de sauter.
    private func fondre() {
        guard fenetre?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let fondu = CATransition()
        fondu.type = .fade
        fondu.duration = 0.25
        page?.layer?.add(fondu, forKey: "fondu")
    }

    private func rafraichir() {
        guard fenetre != nil else { return }
        rafraichirListe()
        rafraichirLesAvis()
        rafraichirPage()
        if bulle.isShown {
            // Une annulation peut faire disparaître la personne dont la bulle est ouverte.
            if let p = courante, p.id == personneDesInfos { rafraichirLesInfos(p) } else { fermerLesInfos() }
        }
        montrerLeBienfait()
    }

    private var bienfaits: [String] { donnees.reglages.bienfaits ?? Textes.bienfaits }

    private func montrerLeBienfait(sens: Int = 0) {
        pied.montrer(donnees.bienfait(aujourdhui, (donnees.journee?.rappels ?? 0) + autresBienfaits), sens: sens)
        rangeeDuPied?.isHidden = donnees.personnes.isEmpty
        for bouton in signesDuPied + [pied.surface] { bouton.isHidden = bienfaits.count < 2 }
    }

    // Toutes les phrases d'un coup, dans une bulle au-dessus de celle qui passe. Si l'écran manque de place, elles
    // défilent.
    private func montrerToutesLesPhrases() {
        guard let fenetre, feuille == nil, let rangee = rangeeDuPied else { return }
        let haut = fenetre.convertToScreen(rangee.convert(rangee.bounds, to: nil)).maxY
        let place = (fenetre.screen?.visibleFrame.maxY ?? haut + 600) - haut - 30 // 30 points pour la flèche et le bord
        let taille = listeDesPhrases.montrer(bienfaits, largeur: rangee.bounds.width, hauteurMaximale: max(place, 160))
        bulleDesPhrases.basculer(sur: rangee, taille: taille)
        faireDefiler()
    }

    private func changerDeBienfait(_ sens: Int) {
        autresBienfaits += sens
        montrerLeBienfait(sens: sens)
    }

    // Les bienfaits défilent tout seuls, mais seulement quand la fenêtre se voit, qu'on n'écrit pas et que leur
    // liste n'est pas ouverte.
    // Le reste du temps, rien n'est programmé : l'application ne se réveille pas pour rien.
    private func faireDefiler() {
        defilement?.cancel()
        defilement = nil
        guard fenetre?.occlusionState.contains(.visible) == true, !ecriture, !bulleDesPhrases.ouverte else { return }
        defilement = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(12), tolerance: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                self.changerDeBienfait(1)
            }
        }
    }

    private func rafraichirListe() {
        listeARanger = listeFigee
        if listeFigee { return }
        var nouvelles: [Ligne] = []
        if !donnees.personnes.isEmpty {
            let sujet = sujetDuJour
            let duJour = donnees.personne(sujet?.personne)
            nouvelles.append(Ligne(sorte: .titre, texte: "Aujourd’hui"))
            if let duJour {
                let detail = sujet?.motif == .anniversaire ? "anniversaire" : sujet?.motif == .question ? "à décider" : ""
                nouvelles.append(Ligne(sorte: .personne(duJour.id), texte: duJour.nom, detail: detail))
            } else {
                let mention = finDeLaPause != nil ? "En pause" : donnees.journee?.close == true ? "C’est tout pour aujourd’hui" : "Rien de prévu"
                nouvelles.append(Ligne(sorte: .mention, texte: mention))
            }
            for cercle in Cercle.allCases {
                nouvelles.append(Ligne(sorte: .titre, cercle: cercle, texte: cercle.nom))
                let membres = donnees.personnes.filter { $0.cercle == cercle && $0.id != duJour?.id }.sorted { a, b in
                    (a.prochain?.numero ?? 0, simplifier(a.nom)) < (b.prochain?.numero ?? 0, simplifier(b.nom))
                }
                nouvelles += membres.map {
                    Ligne(sorte: .personne($0.id), cercle: cercle, texte: $0.nom, detail: donnees.quand($0, aujourdhui))
                }
            }
        }
        if courante == nil {
            let souhaitees = [aChoisirEnsuite, sujetDuJour?.personne].compactMap { $0 }
            choisie = souhaitees.first { donnees.personne($0) != nil } ?? nouvelles.compactMap(\.personne).first
        }
        listeEnCoursDeMiseAJour = true
        if nouvelles != lignes {
            let anciennes = lignes
            lignes = nouvelles
            if anciennes.isEmpty || nouvelles.isEmpty || fenetre?.isVisible != true
                || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                table.reloadData()
            } else {
                animerLaListe(depuis: anciennes)
            }
        }
        if let rang = lignes.firstIndex(where: { $0.personne != nil && $0.personne == choisie }) {
            if rang != table.selectedRow {
                table.selectRowIndexes(IndexSet(integer: rang), byExtendingSelection: false)
                table.scrollRowToVisible(rang)
            }
        } else {
            table.deselectAll(nil)
        }
        listeEnCoursDeMiseAJour = false
    }

    // Seules les lignes qui changent bougent : on voit une personne quitter « Aujourd'hui » pour son cercle.
    private func animerLaListe(depuis anciennes: [Ligne]) {
        var retirees = IndexSet(), ajoutees = IndexSet()
        for ecart in lignes.difference(from: anciennes) {
            switch ecart {
            case .remove(let rang, _, _): retirees.insert(rang)
            case .insert(let rang, _, _): ajoutees.insert(rang)
            }
        }
        table.beginUpdates()
        table.removeRows(at: retirees, withAnimation: .effectFade)
        table.insertRows(at: ajoutees, withAnimation: .effectFade)
        table.endUpdates()
    }

    private func rafraichirLesAvis() {
        let pause = finDeLaPause
        if let pause { avisPause.stringValue = "Rappels en pause jusqu’au \(pause.texte)." }
        cartePause?.isHidden = pause == nil
        carteNotifications?.isHidden = notificationsAutorisees != false || pause != nil // en pause, rien ne s'ouvrira
    }

    private func rafraichirPage() {
        let vide = donnees.personnes.isEmpty
        accueil?.isHidden = !vide
        for vue in basDeLaListe { vue.isHidden = vide } // l'invitation a déjà son bouton
        boutonAccueil?.keyEquivalent = vide ? "\r" : "" // la touche Entrée ne sert ce bouton que s'il se voit
        page?.isHidden = courante == nil
        guard let p = courante else {
            pageRemplie = nil
            return
        }
        let jour = aujourdhui
        let nouvelle = pageRemplie != p.id
        if nouvelle, let quittee = donnees.personne(pageRemplie), !quittee.brouillon.allSatisfy(\.isWhitespace) {
            choixEnCours[quittee.id] = (menuGenre.indexOfSelectedItem, dateEchange.jour == jourAffiche ? nil : dateEchange.jour)
        }
        pageRemplie = p.id
        nom.stringValue = p.nom
        situation.stringValue = donnees.situation(p, jour)

        if nouvelle {
            let choix = p.brouillon.allSatisfy(\.isWhitespace) ? nil : choixEnCours[p.id]
            choixEnCours[p.id] = nil
            menuGenre.selectItem(at: choix?.genre ?? p.genreHabituel.rang)
            dateEchange.montrer(choix?.date ?? jour, a: jour)
            carnetModifie = false
            annulationsDuCarnet.removeAllActions()
        } else if jourAffiche != jour { // minuit est passé : une date choisie exprès, elle, ne change pas
            dateEchange.montrer(dateEchange.jour == jourAffiche ? jour : dateEchange.jour, a: jour)
        }
        jourAffiche = jour
        // Un texte en cours de frappe n'est jamais réécrit, ni un texte où seules des lignes vides diffèrent.
        let zone = zoneCarnet.texte, texte = Carnet.assembler(p.brouillon, p.carnet)
        if !carnetModifie, zone.string != texte, nouvelle || Carnet.separer(zone.string) != (p.brouillon, p.carnet) {
            remplirLeCarnet(texte)
        }
        if nouvelle {
            zone.setSelectedRange(NSRange(location: 0, length: 0))
            zone.scrollRangeToVisible(NSRange(location: 0, length: 0))
        }
        rafraichirLesBoutons()
    }

    // Les boutons de la page : ce qui se propose dépend du jour, et un seul bouton est mis en avant, celui
    // du geste suivant. Appelé aussi à chaque frappe dans le carnet : rien ici ne relit le carnet entier.
    private func rafraichirLesBoutons() {
        guard let p = courante else { return }
        let jour = aujourdhui, sujet = sujetDuJour
        let fete = p.feteEnAttente(jour) != nil
        let question = !fete && p.attendDecision(seuil: donnees.reglages.seuil)
        situation.textColor = fete || question ? NSColor.labelColor : NSColor.secondaryLabelColor // ce qui presse se lit mieux
        let echange = !question && !fete && sujet == Sujet(personne: p.id, motif: .echange)

        // De quoi la joindre, ou de quoi ajouter son numéro.
        let joignable = Lien.message(p.numero) != nil
        for (bouton, _, lien) in boutonsDeContact {
            bouton.isHidden = question || !joignable
            bouton.isEnabled = lien(p.numero) != nil
        }
        var visibles: Set<Proposition> = []
        if question {
            visibles = [.garder, .veille]
            let suivant = p.cercle.plusEspace
            if let rythme = donnees.reglages.rythme(suivant) { // au-delà d'« Éloigné », il n'y a que la veille
                visibles.insert(.espacer)
                propositions[.espacer]?.title = "Espacer à \(rythme) jours"
                propositions[.espacer]?.toolTip = "Passer au cercle « \(suivant.nom) »"
            }
            propositions[.veille]?.toolTip = p.groupe ? "En veille, il n’y a plus aucun rappel" : "En veille, seul son anniversaire est rappelé"
        } else {
            if !joignable, !p.groupe { visibles.insert(.ajouterNumero) }
            if fete { visibles.formUnion([.souhaite, .passer]) }
            if echange { visibles.formUnion([.sansReponse, .remettre]) }
        }
        for (cle, bouton) in propositions { bouton.isHidden = !visibles.contains(cle) }
        ligneDesBoutons?.isHidden = visibles.isEmpty && (question || !joignable) // un groupe sans numéro, un jour ordinaire

        // Le carnet : l'indication tant que rien n'est écrit en haut, puis de quoi noter l'échange.
        let texte = zoneCarnet.texte.string
        let note = Carnet.noteCommencee(texte)
        indication.isHidden = note || !Carnet.hautLibre(texte)
        dateEchange.bouton.isHidden = !note
        menuGenre.isHidden = !note
        boutonNoter?.isEnabled = note

        // Un seul bouton coloré : noter la note du jour, sinon joindre la personne du jour.
        let aNoter = note && (carnetModifie || p.noteRecente(jour))
        var enAvant: NSButton? = aNoter ? boutonNoter : nil
        if enAvant == nil, fete || echange, joignable {
            let ordre: [Genre] = p.essais >= 2 ? [.message, .facetime, .appel] : [.appel, .facetime, .message]
            enAvant = ordre.compactMap { genre in boutonsDeContact.first { $0.genre == genre && $0.bouton.isEnabled }?.bouton }.first
        }
        for bouton in boutonsDeContact.map({ $0.bouton }) + [boutonNoter].compactMap({ $0 }) {
            let couleur = bouton === enAvant ? NSColor.controlAccentColor : nil
            if (bouton.bezelColor == nil) != (couleur == nil) { bouton.bezelColor = couleur }
        }
    }
}

// MARK: - Infos d'une personne

extension Controleur: NSPopoverDelegate {
    private enum LigneDInfos: Int {
        case nom, groupe, cercle, prochain, telephone, anniversaire
    }

    // « champ » reçoit le curseur : la bulle s'ouvre alors prête à taper.
    private func montrerLesInfos(pour champ: NSTextField? = nil) {
        if saisieRefusee { return } // ce même clic vient de montrer l'erreur : la bulle reste
        if bulle.isShown { return bulle.performClose(nil) } // une saisie refusée la retient aussi
        // Un clic sur le bouton d'une bulle ouverte vient de la fermer : il ne la rouvre pas aussitôt.
        guard champ != nil || Date().timeIntervalSince(fermetureDesInfos) > 0.3 else { return }
        guard fenetre != nil, feuille == nil, let p = courante, let ancre = boutonInfos else { return }
        bulleDesPhrases.fermer()
        let contenu = contenuDesInfos ?? construireLesInfos()
        contenuDesInfos = contenu
        saisie = nil
        dateEnAttente = nil
        personneDesInfos = p.id
        montrerLErreur("")
        rafraichirLesInfos(p)
        bulle.contentViewController?.undoManager?.removeAllActions() // les frappes d'une autre personne
        contenu.layoutSubtreeIfNeeded()
        bulle.contentSize = contenu.fittingSize
        bulle.show(relativeTo: ancre.bounds, of: ancre, preferredEdge: .maxY) // sous le bouton
        if let champ, !champ.isHidden { contenu.window?.makeFirstResponder(champ) }
    }

    private func fermerLesInfos() {
        guard bulle.isShown else { return }
        validerLesInfos()
        bulle.close()
    }

    // Une saisie refusée ne disparaît pas avec la bulle : le premier clic à côté montre l'erreur, le second ferme.
    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        guard saisie != nil else { return true }
        validerLesInfos()
        guard !erreurDesInfos.isHidden else { return true }
        saisieRefusee = true
        apresCeClic { controleur in controleur.saisieRefusee = false }
        return false
    }

    // La bulle se ferme aussi toute seule, d'un clic à côté : ce qui y était en cours s'enregistre.
    func popoverWillClose(_ notification: Notification) {
        validerLesInfos()
        fermetureDesInfos = Date()
    }

    // Le clic qui ferme la bulle vise peut-être une ligne de la liste : elle ne se range à nouveau qu'une fois
    // ce clic traité, sans quoi il tomberait sur une autre personne.
    private func validerLesInfos() {
        listeFigee = true
        defer {
            listeFigee = false
            if listeARanger { apresCeClic { controleur in controleur.rafraichir() } }
        }
        contenuDesInfos?.window?.makeFirstResponder(nil) // ce qui est à moitié tapé, date comprise, est pris en compte
        validerLaDate()
    }

    // La suite attend que le clic en cours soit entièrement traité, bouton de la souris relâché compris.
    private func apresCeClic(_ suite: @escaping @MainActor @Sendable (Controleur) -> Void) {
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                if let self { suite(self) }
            }
        }
    }

    private func validerLaDate() {
        guard let (jour, id) = dateEnAttente else { return }
        dateEnAttente = nil
        guard let p = donnees.personne(id), p.cercle != .veille, jour != p.prochain else { return }
        modifier("Nouvelle date de rappel \(de(p))") { $0.changerProchain(p.id, jour, aujourdhui: self.aujourdhui) }
    }

    // Ce que dit son contact s'affiche tel quel ; ce qu'il ne dit pas peut être tapé ici.
    private func rafraichirLesInfos(_ p: Personne) {
        guard let grille = grilleDesInfos else { return }
        func montrer(_ ligne: LigneDInfos, _ visible: Bool) {
            grille.row(at: ligne.rawValue).isHidden = !visible
        }
        let jour = aujourdhui
        for (champ, texte) in [(champNom, p.nom), (champFete, p.naissance?.texte ?? ""), (champNumero, p.numero)]
        where champ !== saisie?.champ {
            champ.stringValue = texte
        }
        montrer(.nom, p.contact == nil) // le nom d'une personne reliée se change dans Contacts

        let titres = Cercle.allCases.map { donnees.reglages.titre($0, groupe: p.groupe) }
        if menuCercle.itemTitles != titres {
            menuCercle.removeAllItems()
            menuCercle.addItems(withTitles: titres)
        }
        menuCercle.selectItem(at: p.cercle.rang)

        montrer(.prochain, p.prochain != nil)
        if let prochain = p.prochain, dateEnAttente == nil {
            calendrier.minDate = nil
            calendrier.dateValue = max(prochain, jour).date()
            calendrier.minDate = jour.date().addingTimeInterval(-12 * 3600)
        }

        let fiche = fiches.first { $0.id == p.contact?.id }
        let coordonnees = fiche?.coordonnees ?? []
        if menuNumero.itemTitles != coordonnees {
            menuNumero.removeAllItems()
            menuNumero.addItems(withTitles: coordonnees)
        }
        if let rang = coordonnees.firstIndex(of: p.numero) { menuNumero.selectItem(at: rang) }
        texteNumero.stringValue = coordonnees.first ?? ""
        texteNumero.isHidden = coordonnees.count != 1
        menuNumero.isHidden = coordonnees.count < 2
        champNumero.isHidden = !coordonnees.isEmpty
        texteFete.stringValue = p.naissance?.texte ?? ""
        texteFete.isHidden = fiche?.naissance == nil
        champFete.isHidden = fiche?.naissance != nil
        // Un groupe n'a ni numéro, ni anniversaire, ni contact.
        for ligne in [LigneDInfos.telephone, .anniversaire] { montrer(ligne, !p.groupe) }
        boutonRelier?.isHidden = p.groupe
        boutonRelier?.title = p.contact == nil ? "Relier à un contact…" : "Changer de contact…"
        caseGroupe.state = p.groupe ? .on : .off
        montrer(.groupe, p.contact == nil)
        ajusterLaBulle()
    }

    // Une erreur de saisie s'affiche là où l'on tape.
    private func montrerLErreur(_ texte: String) {
        erreurDesInfos.stringValue = texte
        erreurDesInfos.isHidden = texte.isEmpty
        ajusterLaBulle()
    }

    private func ajusterLaBulle() {
        guard bulle.isShown, let contenu = contenuDesInfos else { return }
        contenu.layoutSubtreeIfNeeded()
        let taille = contenu.fittingSize
        if bulle.contentSize != taille { bulle.contentSize = taille }
    }

    // Un champ s'enregistre quand on tape Entrée ou qu'on le quitte, et seulement si on y a tapé quelque chose.
    private func suivre(_ champ: NSTextField, _ enregistrer: @escaping @MainActor (Controleur) -> Void) {
        champ.delegate = self
        atelier.relier(champ) { [weak self] in
            guard let self, let saisie = self.saisie, saisie.champ === champ else { return }
            self.saisie = nil
            if saisie.personne == self.choisie { enregistrer(self) }
        }
    }

    private func changerLeNom() {
        guard let p = courante else { return }
        let texte = champNom.stringValue
        montrerLErreur("")
        _ = changer("Nouveau nom", p.id) { $0.renommer(texte) }
    }

    private func changerLeGroupe() {
        guard let p = courante else { return }
        montrerLErreur("")
        _ = changer("Groupe d’amis", p.id) { $0.groupe = self.caseGroupe.state == .on }
    }

    private func changerLeNumero(_ texte: String) {
        guard let p = courante else { return }
        let numero = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard numero.isEmpty || Lien.message(numero) != nil else {
            montrerLErreur("Ce numéro n’est pas reconnu. Écris par exemple +41 79 123 45 67, ou une adresse FaceTime.")
            return
        }
        montrerLErreur("")
        guard numero != p.numero else { return rafraichir() }
        _ = changer("Numéro \(de(p))", p.id) { $0.numero = numero }
    }

    private func changerLaFete() {
        guard let p = courante else { return }
        let texte = champFete.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let naissance = Naissance(texte: texte, aujourdhui: aujourdhui)
        guard texte.isEmpty || naissance != nil else {
            montrerLErreur("Cette date n’est pas reconnue. Écris par exemple 25/12/2003, ou 25 décembre si tu ignores l’année.")
            return
        }
        montrerLErreur("")
        guard texte != p.naissance?.texte ?? "" else { return rafraichir() }
        _ = changer("Date d’anniversaire \(de(p))", p.id) { $0.naissance = naissance }
    }
}

// MARK: - Lien avec Contacts

extension Controleur {
    // Relit Contacts et met à jour les personnes reliées. Renvoie nil si macOS en refuse l'accès.
    @discardableResult
    private func synchroniser(demander: Bool) async -> [Fiche]? {
        let permis = demander ? await Repertoire.demander() : Repertoire.autorise
        guard permis || demander else { return nil }
        lecturesEnCours += 1
        derniereLecture += 1
        let numero = derniereLecture
        let lues = permis ? await Task.detached { try? Repertoire.lire() }.value : nil
        lecturesEnCours -= 1
        // Une lecture lente a pu être dépassée par une plus récente : ce qu'elle rapporte est périmé.
        guard numero > lectureAffichee else { return fiches }
        if let lues {
            lectureAffichee = numero
            contactsLus = true
            fiches = lues
            modifier { $0.synchroniser(lues, aujourdhui: self.aujourdhui) }
        }
        (feuille as? FeuilleContacts)?.recevoir(lues, reliees: fichesReliees)
        return lues
    }

    // Contacts a changé, sur ce Mac ou sur l'iPhone : une seule lecture à la fois, et une de plus si un autre
    // changement arrive pendant qu'elle se fait.
    private func relireLesContacts(apres delai: Duration = .zero) {
        contactsARelire = true
        guard relecture == nil else { return }
        relecture = Task {
            if delai > .zero { try? await Task.sleep(for: delai) }
            while contactsARelire {
                contactsARelire = false
                await synchroniser(demander: false)
            }
            relecture = nil
            relierLesPersonnes(toutes: false)
        }
    }

    private var fichesReliees: Set<String> { Set(donnees.personnes.compactMap { $0.contact?.id }) }

    // Relie sans rien demander quand un seul contact porte ce nom, puis pose la question pour les autres.
    private func relierLesPersonnes(toutes: Bool) {
        guard fenetre != nil, feuille == nil, toutes || !Repertoire.estPresqueVide(fiches) else { return }
        // Rien ne surgit au milieu d'une phrase : la question attend ton prochain retour dans l'application.
        liensEnAttente = !toutes && (ecriture || bulle.isShown)
        if liensEnAttente { return }
        var restantes: [UUID] = []
        modifier("Lien avec Contacts") {
            restantes = $0.relierDOffice(self.fiches, toutes: toutes, aujourdhui: self.aujourdhui)
        }
        if !restantes.isEmpty { choisirDansContacts(pour: restantes) }
    }

    // Des personnes attendent leur contact, mais ce Mac n'en a presque aucun.
    private func signalerLeManque() {
        let enAttente = donnees.personnes.filter { $0.contact == nil && !$0.contactDemande && !$0.groupe }.map(\.id)
        guard !enAttente.isEmpty else { return }
        let alerte = NSAlert()
        alerte.messageText = "L’application Contacts de ce Mac est presque vide"
        alerte.informativeText = Repertoire.absents + " Garder contact reliera ensuite chaque personne à son contact."
        alerte.addButton(withTitle: "OK")
        alerte.addButton(withTitle: "Ne plus afficher")
        if alerte.runModal() == .alertSecondButtonReturn { modifier { $0.nePlusDemander(enAttente) } }
    }

    private func toutRelier() {
        Task {
            guard let lues = await synchroniser(demander: true) else { return alerter("Contacts n’est pas accessible", Repertoire.refus) }
            guard !lues.isEmpty else { return alerter("Aucun contact", Repertoire.absents) }
            relierLesPersonnes(toutes: true)
            if feuille == nil { alerter("Tout le monde est relié", "Le nom, le numéro et l’anniversaire de chacun viennent de Contacts.") }
        }
    }

    // Avec des personnes à relier, demande le contact de chacune, l'une après l'autre ; sinon, en ajoute.
    private func choisirDansContacts(pour ids: [UUID] = []) {
        guard fenetre != nil, feuille == nil else { return }
        terminerLaSaisie()
        modifier { $0.nePlusDemander(ids) } // une question laissée de côté se retrouve dans les infos, pas à chaque ouverture
        var file = ids.compactMap { donnees.personne($0) }
        let nouvelle = FeuilleContacts(reglages: donnees.reglages)
        nouvelle.fin = { [weak self, weak nouvelle] choix in
            guard let self else { return }
            let jour = self.aujourdhui
            if case .ajouter(let fiches, let noms, let cercle) = choix {
                self.fermerLaFeuille()
                var ajoutees: [UUID] = []
                self.modifier("Ajout") { donnees in
                    ajoutees = donnees.ajouter(fiches, cercle, aujourdhui: jour)
                    let creees = donnees.ajouter(noms.joined(separator: "\n"), cercle, aujourdhui: jour)
                    donnees.nePlusDemander(creees)
                    ajoutees += creees
                }
                if let premiere = ajoutees.first { self.choisir(premiere) }
                self.poserLesQuestions() // les premières personnes viennent d'arriver
                return
            }
            guard let p = file.first else { return self.fermerLaFeuille() }
            file.removeFirst()
            switch choix {
            case .relier(let fiche):
                self.modifier("Lien \(de(p)) avec Contacts") { $0.relier(p.id, a: fiche, parmi: self.fiches, aujourdhui: jour) }
            case .sansContact:
                self.modifier("Lien \(de(p)) avec Contacts") { $0.relier(p.id, a: nil, parmi: self.fiches, aujourdhui: jour) }
            case .ajouter, .abandon: file = []
            }
            guard let suivante = file.first else { return self.fermerLaFeuille() }
            self.choisir(suivante.id)
            nouvelle?.recevoir(self.fiches, reliees: self.fichesReliees)
            nouvelle?.demander(suivante, encore: file.count - 1)
        }
        presenter(nouvelle)
        if let premiere = file.first {
            choisir(premiere.id)
            nouvelle.demander(premiere, encore: file.count - 1)
        }
        if !fiches.isEmpty { nouvelle.recevoir(fiches, reliees: fichesReliees) } // en attendant la relecture
        Task { await synchroniser(demander: true) }
    }
}

// MARK: - Liste des personnes

extension Controleur: NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        lignes.count
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        lignes[row].sorte == .titre
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        lignes[row].personne != nil
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cellule = Cellule.pour(tableView, avecSigne: false)
        let ligne = lignes[row]
        cellule.nom.stringValue = ligne.texte
        cellule.detail.stringValue = ligne.detail
        cellule.detail.textColor = ligne.detail == "à décider" ? NSColor.labelColor : NSColor.secondaryLabelColor
        switch ligne.sorte {
        case .titre:
            cellule.nom.font = NSFont.boldSystemFont(ofSize: 11)
            cellule.nom.textColor = NSColor.secondaryLabelColor
        case .personne:
            cellule.nom.font = NSFont.systemFont(ofSize: 13)
            cellule.nom.textColor = NSColor.labelColor
        case .mention:
            cellule.nom.font = NSFont.systemFont(ofSize: 12)
            cellule.nom.textColor = NSColor.secondaryLabelColor
        }
        return cellule
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        RangeeNeutre()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !listeEnCoursDeMiseAJour else { return }
        // Un clic dans le vide enlève la sélection, et un clic qui vient de montrer une erreur de saisie ne
        // change pas de page : la ligne de la personne affichée est alors choisie de nouveau.
        guard !saisieRefusee, lignes.indices.contains(table.selectedRow), let id = lignes[table.selectedRow].personne else {
            return rafraichirListe()
        }
        if id != choisie { choisir(id) }
    }

    // Glisser une personne sur le titre d'un cercle l'y range. Ce qui est glissé n'a de sens qu'ici : une
    // personne ne se dépose pas dans le carnet comme un texte.
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let id = lignes[row].personne else { return nil }
        let objet = NSPasteboardItem()
        _ = objet.setString(id.uuidString, forType: Controleur.glisse)
        return objet
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        let depart = max(0, min(dropOperation == .above ? row - 1 : row, lignes.count - 1))
        guard info.draggingSource as? NSTableView === tableView, !lignes.isEmpty,
              let titre = lignes[...depart].lastIndex(where: { $0.sorte == .titre }), lignes[titre].cercle != nil
        else { return [] }
        tableView.setDropRow(titre, dropOperation: .on)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard lignes.indices.contains(row), let cercle = lignes[row].cercle,
              let code = info.draggingPasteboard.string(forType: Controleur.glisse), let id = UUID(uuidString: code)
        else { return false }
        deplacer(id, vers: cercle)
        return true
    }

    // Clic droit sur une personne.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        atelierDuMenu = Atelier()
        guard lignes.indices.contains(table.clickedRow), let p = donnees.personne(lignes[table.clickedRow].personne)
        else { return }
        for cercle in Cercle.allCases {
            let article = atelierDuMenu.article(cercle.nom) { [weak self] in self?.deplacer(p.id, vers: cercle) }
            article.state = cercle == p.cercle ? .on : .off
            menu.addItem(article)
        }
        menu.addItem(.separator())
        menu.addItem(atelierDuMenu.article("Supprimer…") { [weak self] in self?.supprimer(p.id) })
    }
}

// MARK: - Saisie, fenêtre et notifications

extension Controleur: NSTextViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    func textDidChange(_ notification: Notification) {
        carnetModifie = true
        mettreEnForme()
        if !ecriture { // la phrase du pied de page ne bouge plus tant qu'on écrit
            ecriture = true
            faireDefiler()
        }
        rafraichirLesBoutons()
        attente?.cancel()
        attente = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { enregistrerLesTextes() }
        }
    }

    func textDidEndEditing(_ notification: Notification) {
        rangerLeCarnet()
        if ecriture {
            ecriture = false
            faireDefiler()
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let champ = obj.object as? NSTextField, let id = choisie else { return }
        saisie = (champ, id)
    }

    // Le carnet a sa propre histoire : annuler une frappe n'annule jamais un échange.
    func undoManager(for view: NSTextView) -> UndoManager? {
        annulationsDuCarnet
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        annulations
    }

    // Réduite, masquée ou recouverte, la fenêtre ne fait plus défiler ses phrases.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        faireDefiler()
    }
}

extension Controleur: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let reponse = Reponse(response)
        Task { @MainActor in self.traiter(reponse) }
        completionHandler()
    }

    // Une notification s'affiche même quand la fenêtre est au premier plan.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

// MARK: - Feuilles : ajouter des personnes, régler l'application

@MainActor
protocol Feuille: AnyObject {
    var fenetre: NSWindow { get }
}

extension Controleur {
    private func presenter(_ nouvelle: Feuille) {
        guard let fenetre, feuille == nil else { return }
        terminerLaSaisie()
        feuille = nouvelle
        fenetre.beginSheet(nouvelle.fenetre)
    }

    private func fermerLaFeuille() {
        guard let ancienne = feuille else { return }
        feuille = nil
        fenetre?.endSheet(ancienne.fenetre)
        Task { // un de ses boutons est encore en train d'agir : elle ne disparaît qu'après
            try? await Task.sleep(for: .seconds(1))
            withExtendedLifetime(ancienne) {}
        }
    }

    private func ouvrirReglages() {
        guard fenetre != nil else { return }
        presenter(FeuilleReglages(donnees.reglages, essai: { [weak self] in
            self?.essayerUneNotification()
        }, fin: { [weak self] reglages in
            guard let self else { return }
            self.fermerLaFeuille()
            guard let reglages, reglages != self.donnees.reglages else { return }
            self.modifier("Réglages") { $0.changerReglages(reglages, aujourdhui: self.aujourdhui) }
        }))
    }

    // La vraie notification du jour, boutons compris.
    private func essayerUneNotification() {
        let sujet = donnees.journee?.sujet
        guard let p = donnees.personne(sujet?.personne) ?? donnees.personnes.first else {
            alerter("Ajoute d’abord une personne", "La notification d’essai parle de quelqu’un de ta liste.")
            return
        }
        let rappel = donnees.rediger(sujet?.motif ?? .echange, p, aujourdhui, numero: autresBienfaits)
        Task {
            let envoyee = await Task.detached { Notifications.envoyer(rappel) }.value
            notificationsAutorisees = envoyee
            rafraichir()
            if !envoyee {
                alerter("macOS bloque les notifications", "Autorise Garder contact dans Réglages Système, Notifications.")
            }
        }
    }

    private func montrerLesDonnees() {
        NSWorkspace.shared.activateFileViewerSelecting([magasin.fichier])
    }
}

@MainActor
private func creerFeuille(_ vues: [NSView], largeur: CGFloat, hauteur: CGFloat? = nil) -> NSWindow {
    let vue = NSView()
    Vues.remplir(vue, avec: Vues.colonne(vues, marge: 20, espace: 12))
    vue.widthAnchor.constraint(equalToConstant: largeur).isActive = true
    if let hauteur { vue.heightAnchor.constraint(equalToConstant: hauteur).isActive = true }
    let controleur = NSViewController()
    controleur.view = vue
    let fenetre = NSWindow(contentViewController: controleur)
    fenetre.styleMask = [.titled]
    fenetre.isReleasedWhenClosed = false
    fenetre.autorecalculatesKeyViewLoop = true
    return fenetre
}

// Pour ajouter, on coche autant de contacts qu'on veut, et un nom absent de Contacts se crée quand même.
// Pour relier une personne déjà dans la liste, un clic sur son contact suffit.
@MainActor
final class FeuilleContacts: NSObject, Feuille {
    enum Choix {
        case ajouter([Fiche], [String], Cercle)
        case relier(Fiche)
        case sansContact
        case abandon
    }

    private enum Ligne: Equatable {
        case fiche(Fiche)
        case creer(String)
    }

    private(set) lazy var fenetre = construire()
    var fin: @MainActor (Choix) -> Void = { _ in }
    private let reglages: Reglages
    private var personne: Personne?             // celle à relier ; nil pour un ajout
    private var encore = 0                      // combien d'autres attendent après elle
    private var fiches: [Fiche]?                // nil tant que Contacts n'a pas été lu
    private var reperes: [Reperes] = []         // les mots de chaque fiche, préparés une fois pour la recherche
    private var refus = false
    private var rechercheTapee = false          // le nom cherché vient de toi, et non de la question
    private var reliees: Set<String> = []       // contacts déjà dans la liste
    private var cochees: [Ligne] = []
    private var lignes: [Ligne] = []

    private let atelier = Atelier()
    private let titre = Vues.paragraphe(police: .systemFont(ofSize: 15, weight: .bold))
    private let champ = NSSearchField()
    private let table = NSTableView()
    private let etat = Vues.paragraphe(couleur: .secondaryLabelColor)
    private let menuCercle = NSPopUpButton(frame: .zero, pullsDown: false)
    private var boutonAjouter: NSButton?
    private var boutonAbsente: NSButton?
    private var boutonReglages: NSButton?
    private var ligneDEtat: NSView?

    init(reglages: Reglages) {
        self.reglages = reglages
        super.init()
    }

    private func construire() -> NSWindow {
        champ.delegate = self
        atelier.relier(champ) { [weak self] in self?.actualiser() } // la croix du champ l'efface sans rien taper
        let cadre = Vues.liste(table, hauteur: 28)
        cadre.borderType = .lineBorder
        // La liste prend ce que le reste laisse : un message apparaît sans agrandir la feuille.
        cadre.heightAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        let ample = cadre.heightAnchor.constraint(equalToConstant: 3000)
        ample.priority = NSLayoutConstraint.Priority(40)
        ample.isActive = true
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        atelier.relier(table) { [weak self] in
            // Le second clic d'un double-clic ne compte pas : il répondrait déjà à la question suivante.
            guard let self, !Vues.secondClic else { return }
            self.choisir(self.table.clickedRow)
            self.champ.selectText(nil) // on peut taper le nom suivant aussitôt
        }
        menuCercle.addItems(withTitles: Cercle.allCases.map { reglages.titre($0) })
        menuCercle.selectItem(at: Cercle.regulier.rang)
        menuCercle.setAccessibilityLabel("Cercle")
        let reglagesSysteme = atelier.bouton("Ouvrir Réglages Système…") {
            Systeme.ouvrirReglages("com.apple.preference.security?Privacy_Contacts")
        }
        let absente = atelier.bouton("Pas dans Contacts") { [weak self] in self?.fin(.sansContact) }
        let annuler = atelier.bouton("Annuler") { [weak self] in self?.fin(.abandon) }
        annuler.keyEquivalent = "\u{1b}"
        let ajouter = atelier.bouton("Ajouter") { [weak self] in self?.ajouter() }
        ajouter.keyEquivalent = "\r"
        (boutonAjouter, boutonAbsente, boutonReglages) = (ajouter, absente, reglagesSysteme)
        let message = Vues.ligne([etat, reglagesSysteme])
        ligneDEtat = message
        let feuille = creerFeuille([
            titre, champ, cadre,
            message,
            Vues.ligne([menuCercle, absente, Vues.ressort(), annuler, ajouter])
        ], largeur: 600, hauteur: 460)
        feuille.initialFirstResponder = champ
        actualiser()
        return feuille
    }

    // Cherche le contact d'une personne déjà dans la liste, en commençant par son nom.
    func demander(_ personne: Personne, encore: Int) {
        self.personne = personne
        self.encore = encore
        champ.stringValue = personne.nomTape ?? personne.nom
        rechercheTapee = false
        champ.selectText(nil)
        actualiser()
    }

    // « lues » est nil si macOS refuse l'accès à Contacts.
    func recevoir(_ lues: [Fiche]?, reliees: Set<String>) {
        if let lues {
            fiches = lues
            reperes = lues.map(Reperes.init)
        }
        refus = lues == nil
        self.reliees = reliees
        cochees = cochees.map { ligne in // un contact coché a pu changer depuis
            guard case .fiche(let ancienne) = ligne, let relue = fiches?.first(where: { $0.id == ancienne.id })
            else { return ligne }
            return .fiche(relue)
        }
        actualiser()
    }

    private func actualiser() {
        let recherche = champ.stringValue.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let toutes = fiches ?? []
        if recherche.isEmpty {
            // Sans recherche, qui est déjà dans la liste n'est pas proposé, et ce qui est coché reste sous les yeux.
            let libres = toutes.filter { !reliees.contains($0.id) }.map { Ligne.fiche($0) }
            lignes = cochees + libres.filter { !cochees.contains($0) }
        } else {
            // Les noms qui commencent par ce qui est tapé passent devant.
            let voulus = Reperes.mots(recherche), debut = simplifier(recherche)
            var devant: [Ligne] = [], suite: [Ligne] = []
            for (fiche, repere) in zip(toutes, reperes) where repere.repondent(a: voulus) {
                if repere.nom.hasPrefix(debut) { devant.append(.fiche(fiche)) } else { suite.append(.fiche(fiche)) }
            }
            lignes = devant + suite
            if personne == nil { lignes.append(.creer(recherche)) }
        }
        table.reloadData()
        ecrireLesTextes()
    }

    private func ecrireLesTextes() {
        titre.stringValue = personne.map { "Qui est \($0.nomTape ?? $0.nom) dans Contacts ?" } ?? "Ajouter des personnes"
        champ.placeholderString = personne == nil ? "Cherche un contact, ou tape un nouveau nom" : "Cherche un contact"
        var message = ""
        if refus {
            message = Repertoire.refus + (personne == nil ? " Tu peux quand même ajouter quelqu’un en tapant son nom." : "")
        } else if fiches == nil {
            message = "Lecture de tes contacts…"
        } else if let fiches, Repertoire.estPresqueVide(fiches) {
            message = Repertoire.absents
        } else if personne != nil {
            let reste = encore == 0 ? nil : encore == 1 ? "Il restera une personne à relier." : "Il restera \(encore) personnes à relier."
            message = [lignes.isEmpty ? "Aucun contact trouvé." : nil, reste].compactMap { $0 }.joined(separator: " ")
        } else if lignes.isEmpty {
            message = "Tous tes contacts sont déjà dans ta liste. Tape un nom pour ajouter quelqu’un d’autre."
        }
        etat.stringValue = message
        ligneDEtat?.isHidden = message.isEmpty
        boutonReglages?.isHidden = !refus
        boutonAjouter?.isEnabled = !cochees.isEmpty
        boutonAjouter?.title = cochees.count < 2 ? "Ajouter" : "Ajouter \(cochees.count) personnes"
        menuCercle.isHidden = personne != nil
        boutonAjouter?.isHidden = personne != nil
        boutonAbsente?.isHidden = personne == nil
    }

    // Un clic sur une ligne, ou la touche Entrée pour la première. Renvoie vrai si la ligne a répondu.
    @discardableResult
    private func choisir(_ rang: Int) -> Bool {
        guard lignes.indices.contains(rang) else { return false }
        let ligne = lignes[rang]
        if case .fiche(let fiche) = ligne {
            guard !reliees.contains(fiche.id) else { return false }
            if personne != nil {
                fin(.relier(fiche))
                return true
            }
        }
        if let place = cochees.firstIndex(of: ligne) { cochees.remove(at: place) } else { cochees.append(ligne) }
        table.reloadData()
        ecrireLesTextes()
        return true
    }

    private func ajouter() {
        var choisies: [Fiche] = [], noms: [String] = []
        for ligne in cochees {
            switch ligne {
            case .fiche(let fiche): choisies.append(fiche)
            case .creer(let nom): noms.append(nom)
            }
        }
        fin(.ajouter(choisies, noms, Cercle.allCases[max(0, menuCercle.indexOfSelectedItem)]))
    }
}

extension FeuilleContacts: NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        lignes.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cellule = Cellule.pour(tableView, avecSigne: true)
        let ligne = lignes[row]
        let cochee = cochees.contains(ligne)
        var texte = "", detail = "", signe = cochee ? "checkmark.circle.fill" : "circle"
        var lecture = cochee ? "Cochée" : "Pas cochée"
        var presente = false
        switch ligne {
        case .fiche(let fiche):
            presente = reliees.contains(fiche.id)
            texte = fiche.nom
            detail = presente ? "déjà dans ta liste" : fiche.coordonnees.first ?? fiche.naissance?.texte ?? ""
            if personne != nil || presente { (signe, lecture) = ("person.crop.circle", "Contact") }
        case .creer(let nom):
            (texte, detail) = (cochee ? nom : "Créer « \(nom) »", "pas dans Contacts")
            if !cochee { signe = "plus.circle" }
        }
        cellule.signe.image = NSImage(systemSymbolName: signe, accessibilityDescription: lecture)
        cellule.signe.contentTintColor = cochee ? NSColor.controlAccentColor : NSColor.secondaryLabelColor
        cellule.nom.stringValue = texte
        cellule.nom.textColor = presente ? NSColor.secondaryLabelColor : NSColor.labelColor
        cellule.detail.stringValue = detail
        return cellule
    }

    func controlTextDidChange(_ obj: Notification) {
        rechercheTapee = true
        actualiser()
        if !lignes.isEmpty { table.scrollRowToVisible(0) }
    }

    // Avec quelques lettres tapées, Entrée répond par la première ligne, puis vide le champ pour le nom
    // suivant. Sur un champ vide, Entrée vaut le bouton « Ajouter ». Tant que rien n'a été tapé, Entrée ne
    // choisit pas à ta place entre plusieurs contacts du même nom.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        if champ.stringValue.allSatisfy(\.isWhitespace) {
            if personne == nil, !cochees.isEmpty { ajouter() }
        } else if personne == nil || rechercheTapee || lignes.count == 1, choisir(0), personne == nil {
            champ.stringValue = ""
            actualiser()
        }
        return true
    }
}

@MainActor
final class FeuilleReglages: Feuille {
    private(set) lazy var fenetre = construire()
    private let depart: Reglages
    private let essai: @MainActor () -> Void
    private let fin: @MainActor (Reglages?) -> Void
    private let atelier = Atelier()
    private let heures = Vues.champ(largeur: 260)
    private let nombres: [NSTextField]          // proche, régulier, éloigné, seuil
    private let pause = NSButton(checkboxWithTitle: "jusqu’au", target: nil, action: nil)
    private let datePause = BoutonDate(enClair: false)
    private let raisons = Vues.zoneDeTexte()
    private let erreur = Vues.paragraphe(couleur: .systemRed)

    // « fin » reçoit nil si rien ne doit changer.
    init(_ reglages: Reglages, essai: @escaping @MainActor () -> Void, fin: @escaping @MainActor (Reglages?) -> Void) {
        depart = reglages
        self.essai = essai
        self.fin = fin
        nombres = [reglages.proche, reglages.regulier, reglages.eloigne, reglages.seuil].map { valeur in
            let champ = Vues.champ(largeur: 48)
            champ.stringValue = String(valeur)
            champ.alignment = .right
            return champ
        }
    }

    private func construire() -> NSWindow {
        heures.stringValue = Heures.texte(depart.heures)
        func ligneDeNombre(_ avant: String, _ rang: Int, _ apres: String) -> [NSView] {
            [Vues.etiquette(avant), Vues.ligne([nombres[rang], Vues.etiquette(apres)])]
        }
        let grille = Vues.grille([
            [Vues.etiquette("Heures des rappels"), heures],
            ligneDeNombre("Proche, tous les", 0, "jours"),
            ligneDeNombre("Régulier, tous les", 1, "jours"),
            ligneDeNombre("Éloigné, tous les", 2, "jours"),
            ligneDeNombre("Proposer d’espacer après", 3, "jours de rappel sans suite"),
            [Vues.etiquette("Rappels en pause"), Vues.ligne([pause, datePause.bouton])]
        ])

        let aujourdhui = Jour(Date())
        let enCours = depart.pause.flatMap { $0 >= aujourdhui ? $0 : nil }
        pause.state = enCours == nil ? .off : .on
        datePause.montrer(enCours ?? aujourdhui + 14, de: aujourdhui)
        datePause.quandChoisi = { [weak self] _ in self?.pause.state = .on }

        raisons.texte.string = (depart.bienfaits ?? Textes.bienfaits).joined(separator: "\n")
        raisons.texte.setAccessibilityLabel("Raisons de garder contact")
        raisons.cadre.heightAnchor.constraint(equalToConstant: 170).isActive = true
        erreur.isHidden = true
        let origine = atelier.bouton("Rétablir les phrases d’origine") { [weak self] in
            self?.raisons.texte.string = Textes.bienfaits.joined(separator: "\n")
        }

        let tester = atelier.bouton("Essayer une notification", essai)
        let annuler = atelier.bouton("Annuler") { [weak self] in self?.fin(nil) }
        annuler.keyEquivalent = "\u{1b}"
        let enregistrer = atelier.bouton("Enregistrer") { [weak self] in self?.enregistrer() }
        enregistrer.keyEquivalent = "\r"
        return creerFeuille([
            Vues.etiquette("Réglages", police: .systemFont(ofSize: 15, weight: .bold)),
            Vues.ligne([grille, Vues.ressort()]),
            Vues.ligne([Vues.etiquette("Raisons de garder contact"), Vues.etiquette("une phrase par ligne", couleur: .secondaryLabelColor),
                        Vues.ressort(), origine]),
            raisons.cadre,
            erreur,
            Vues.ligne([tester, Vues.ressort(), annuler, enregistrer])
        ], largeur: 640)
    }

    private func montrerLErreur(_ texte: String) {
        erreur.stringValue = texte
        erreur.isHidden = false
    }

    private func enregistrer() {
        guard let lues = Heures.lire(heures.stringValue) else {
            montrerLErreur("Les heures ne sont pas reconnues. Écris par exemple 8:00, 12:00, 16:00, 20:00.")
            return
        }
        let valeurs = nombres.compactMap { Int($0.stringValue.trimmingCharacters(in: .whitespaces)) }
        guard valeurs.count == 4, valeurs[0..<3].allSatisfy({ (1...730).contains($0) }), (1...30).contains(valeurs[3]) else {
            montrerLErreur("Les rythmes vont de 1 à 730 jours, et espacer se propose après 1 à 30 jours de rappel sans suite.")
            return
        }
        var nouveaux = depart
        nouveaux.heures = lues
        (nouveaux.proche, nouveaux.regulier, nouveaux.eloigne, nouveaux.seuil) = (valeurs[0], valeurs[1], valeurs[2], valeurs[3])
        nouveaux.pause = pause.state == .on ? datePause.jour : nil
        let textes = raisons.texte.string.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        // Des textes identiques à ceux d'origine ne sont pas recopiés : ils suivront les mises à jour.
        nouveaux.bienfaits = textes == Textes.bienfaits ? nil : textes
        fin(nouveaux)
    }
}
