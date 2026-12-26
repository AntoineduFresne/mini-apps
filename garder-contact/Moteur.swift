// Garder contact, version 2.2 : le moteur.
// Il choisit qui contacter aujourd'hui, compte les rappels restés sans suite et garde les carnets.
// Il ne connaît ni fenêtre ni notification : essai/MoteurEssai.swift peut donc le vérifier seul.

import Foundation

// MARK: - Dates

// Un jour du calendrier, sans heure ni fuseau : « numero » compte les jours depuis le 1er janvier 1970.
struct Jour: Comparable, Codable {
    let numero: Int

    static let nomsDesMois = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet",
                              "août", "septembre", "octobre", "novembre", "décembre"]

    init(numero: Int) {
        self.numero = numero
    }

    // Renvoie nil si la date n'existe pas : 31 avril, 29 février d'une année ordinaire.
    init?(_ annee: Int, _ mois: Int, _ jour: Int) {
        guard (1...9999).contains(annee), (1...12).contains(mois),
              jour >= 1, jour <= Jour.longueur(mois: mois, annee: annee) else { return nil }
        let a = mois <= 2 ? annee - 1 : annee
        let ere = a / 400
        let anneeDeLere = a - ere * 400
        let jourDeLannee = (153 * (mois + (mois > 2 ? -3 : 9)) + 2) / 5 + jour - 1
        let jourDeLere = anneeDeLere * 365 + anneeDeLere / 4 - anneeDeLere / 100 + jourDeLannee
        numero = ere * 146_097 + jourDeLere - 719_468
    }

    init(_ date: Date, fuseau: TimeZone = .current) {
        var calendrier = Calendar(identifier: .gregorian)
        calendrier.timeZone = fuseau
        let c = calendrier.dateComponents([.year, .month, .day], from: date)
        self = Jour(c.year ?? 1970, c.month ?? 1, c.day ?? 1) ?? Jour(numero: 0)
    }

    var composantes: (annee: Int, mois: Int, jour: Int) {
        let z = numero + 719_468
        let ere = z / 146_097
        let jourDeLere = z - ere * 146_097
        let anneeDeLere = (jourDeLere - jourDeLere / 1460 + jourDeLere / 36_524 - jourDeLere / 146_096) / 365
        let jourDeLannee = jourDeLere - (365 * anneeDeLere + anneeDeLere / 4 - anneeDeLere / 100)
        let m = (5 * jourDeLannee + 2) / 153
        let mois = m < 10 ? m + 3 : m - 9
        return (anneeDeLere + ere * 400 + (mois <= 2 ? 1 : 0), mois, jourDeLannee - (153 * m + 2) / 5 + 1)
    }

    var annee: Int { composantes.annee }

    // Midi, heure locale : aucun changement d'heure ne peut faire glisser la date.
    func date(fuseau: TimeZone = .current) -> Date {
        var calendrier = Calendar(identifier: .gregorian)
        calendrier.timeZone = fuseau
        let c = composantes
        return calendrier.date(from: DateComponents(year: c.annee, month: c.mois, day: c.jour, hour: 12))
            ?? Date(timeIntervalSince1970: Double(numero) * 86_400 + 43_200)
    }

    // « 25 décembre 2026 »
    var texte: String {
        let c = composantes
        return "\(c.jour == 1 ? "1er" : String(c.jour)) \(Jour.nomsDesMois[c.mois - 1]) \(c.annee)"
    }

    // « aujourd'hui », « demain », « il y a 22 jours », « dans 3 mois »
    func relatif(a aujourdhui: Jour) -> String {
        let ecart = numero - aujourdhui.numero
        switch ecart {
        case 0: return "aujourd’hui"
        case 1: return "demain"
        case -1: return "hier"
        default:
            let jours = abs(ecart)
            let duree: String
            if jours < 60 {
                duree = "\(jours) jours"
            } else if jours < 700 {
                duree = "\(Int((Double(jours) / 30.44).rounded())) mois"
            } else {
                duree = "\(Int((Double(jours) / 365.25).rounded())) ans"
            }
            return ecart > 0 ? "dans " + duree : "il y a " + duree
        }
    }

    static func longueur(mois: Int, annee: Int) -> Int {
        switch mois {
        case 2: return annee % 4 == 0 && (annee % 100 != 0 || annee % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    static func < (a: Jour, b: Jour) -> Bool { a.numero < b.numero }
    static func + (jour: Jour, ecart: Int) -> Jour { Jour(numero: jour.numero + ecart) }
    static func - (a: Jour, b: Jour) -> Int { a.numero - b.numero }

    // Dans le fichier de données, un jour s'écrit « 2026-12-25 ».
    var code: String {
        let c = composantes
        func deux(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return "\(c.annee)-\(deux(c.mois))-\(deux(c.jour))"
    }

    init?(code: String) {
        let parties = code.split(separator: "-").compactMap { Int($0) }
        guard parties.count == 3, let jour = Jour(parties[0], parties[1], parties[2]) else { return nil }
        self = jour
    }

    init(from decoder: Decoder) throws {
        let contenu = try decoder.singleValueContainer()
        let code = try contenu.decode(String.self)
        guard let jour = Jour(code: code) else {
            throw DecodingError.dataCorruptedError(in: contenu, debugDescription: "date illisible : \(code)")
        }
        self = jour
    }

    func encode(to encoder: Encoder) throws {
        var contenu = encoder.singleValueContainer()
        try contenu.encode(code)
    }
}

// Une date de naissance, dont l'année peut être inconnue.
struct Naissance: Codable, Equatable {
    let jour: Int
    let mois: Int
    let annee: Int?

    init?(jour: Int, mois: Int, annee: Int?) {
        // Sans année, le 29 février est accepté : 2000 est bissextile.
        guard Jour(annee ?? 2000, mois, jour) != nil else { return nil }
        self.jour = jour
        self.mois = mois
        self.annee = annee
    }

    // Lecture souple : « 25/12/2003 », « 25.12 », « 25 décembre 2003 », « 1er janv. », « 2003-12-25 ».
    init?(texte: String, aujourdhui: Jour) {
        let morceaux = simplifier(texte)
            .split { !$0.isLetter && !$0.isNumber }
            .map { $0 == "1er" ? "1" : String($0) }
        guard morceaux.count == 2 || morceaux.count == 3 else { return nil }
        var ordre = morceaux
        if morceaux.count == 3, morceaux[0].count == 4 {
            ordre = [morceaux[2], morceaux[1], morceaux[0]]
        }
        guard let jour = Int(ordre[0]), let mois = Naissance.lireMois(ordre[1]) else { return nil }
        var annee: Int?
        if ordre.count == 3 {
            guard let lue = Int(ordre[2]) else { return nil }
            switch ordre[2].count {
            case 4: annee = lue
            case 2: annee = lue <= aujourdhui.annee % 100 ? aujourdhui.annee / 100 * 100 + lue
                                                         : aujourdhui.annee / 100 * 100 - 100 + lue
            default: return nil
            }
            guard let annee, annee >= 1900, let naissance = Jour(annee, mois, jour), naissance <= aujourdhui
            else { return nil }
        }
        self.init(jour: jour, mois: mois, annee: annee)
    }

    // Un numéro, ou le début du nom s'il ne désigne qu'un seul mois.
    private static func lireMois(_ texte: String) -> Int? {
        if let numero = Int(texte) { return numero }
        let possibles = Jour.nomsDesMois.indices.filter { simplifier(Jour.nomsDesMois[$0]).hasPrefix(texte) }
        return possibles.count == 1 ? possibles[0] + 1 : nil
    }

    var texte: String {
        let debut = "\(jour == 1 ? "1er" : String(jour)) \(Jour.nomsDesMois[mois - 1])"
        return annee.map { "\(debut) \($0)" } ?? debut
    }

    // Un 29 février se fête le 28 les années ordinaires.
    func fete(en annee: Int) -> Jour {
        Jour(annee, mois, jour) ?? Jour(annee, 2, 28) ?? Jour(numero: 0)
    }

    // L'âge atteint à la fête de cette année-là, s'il est connu. Le premier anniversaire se dit sans son âge :
    // « ses 1 ans » ne s'écrit pas.
    func age(en annee: Int) -> Int? {
        guard let naissance = self.annee, annee > naissance + 1 else { return nil }
        return annee - naissance
    }

    // La fête la plus proche à partir d'aujourd'hui.
    func prochaineFete(_ aujourdhui: Jour) -> Jour {
        let cetteAnnee = fete(en: aujourdhui.annee)
        return cetteAnnee >= aujourdhui ? cetteAnnee : fete(en: aujourdhui.annee + 1)
    }
}

// Minuscules, sans accents : sert à comparer ce qui est tapé.
func simplifier(_ texte: String) -> String {
    texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        .lowercased()
}

// MARK: - Modèle

// Quatre distances, de la plus proche à la plus lointaine. En veille, seul l'anniversaire est rappelé.
enum Cercle: String, Codable, CaseIterable {
    case proche, regulier, eloigne, veille

    var nom: String {
        switch self {
        case .proche: return "Proche"
        case .regulier: return "Régulier"
        case .eloigne: return "Éloigné"
        case .veille: return "En veille"
        }
    }

    var plusEspace: Cercle {
        switch self {
        case .proche: return .regulier
        case .regulier: return .eloigne
        case .eloigne, .veille: return .veille
        }
    }
}

enum Genre: CaseIterable {
    case appel, facetime, message, rencontre

    var nom: String {
        switch self {
        case .appel: return "Appel"
        case .facetime: return "FaceTime"
        case .message: return "Message"
        case .rencontre: return "En vrai"
        }
    }
}

// La place d'un cercle ou d'un genre d'échange, dans l'ordre où les menus les montrent.
extension CaseIterable where Self: Equatable, AllCases == [Self] {
    var rang: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

// Une fiche de l'app Contacts, réduite à ce que l'application utilise.
struct Fiche: Equatable {
    var id: String              // l'identifiant que macOS lui donne
    var nom: String
    var naissance: Naissance?
    var coordonnees: [String]   // numéros, puis adresses : la première est celle proposée d'office
    var autres: String          // surnom et société, seulement pour la recherche
}

// Les mots d'une fiche, prêts pour la recherche : la feuille d'ajout les prépare une fois, pas à chaque lettre.
struct Reperes {
    let nom: String         // le nom, simplifié
    let mots: [Substring]   // les mots du nom, du surnom et de la société

    init(_ fiche: Fiche) {
        nom = simplifier(fiche.nom)
        mots = Reperes.mots(fiche.nom + " " + fiche.autres)
    }

    static func mots(_ texte: String) -> [Substring] {
        simplifier(texte).split { !$0.isLetter && !$0.isNumber }
    }

    // Vrai si chaque mot tapé commence un mot de la fiche.
    func repondent(a voulus: [Substring]) -> Bool {
        voulus.allSatisfy { voulu in mots.contains { $0.hasPrefix(voulu) } }
    }
}

// Le lien d'une personne avec sa fiche. Le nom permet de la retrouver si macOS change son identifiant.
struct Contact: Codable, Equatable {
    var id: String
    var nom: String
}

struct Personne: Codable, Equatable {
    var id = UUID()
    var nom: String
    var nomTape: String?        // le nom d'avant le lien : il revient si le lien est défait
    var contact: Contact?       // aucun : une personne créée sans Contacts, ou pas encore reliée
    var contactDemande = false  // l'application a déjà demandé quelle est sa fiche
    var cercle = Cercle.regulier
    var groupe = false          // un groupe d'amis plutôt qu'une seule personne
    var numero = ""             // téléphone ou adresse FaceTime
    var naissance: Naissance?
    var ajout: Jour             // jour où la personne est entrée dans la liste
    var dernier: Jour?          // dernier échange
    var prochain: Jour?         // prochain rappel ; aucun en veille
    var sansSuite = 0           // jours de rappel de suite restés sans suite
    var essais = 0              // appels de suite restés sans réponse
    var questionPosee: Jour?    // dernière fois que l'app a demandé quoi faire
    var feteTraitee: Jour?      // dernière fête souhaitée ou passée
    var carnet = ""
    var brouillon = ""          // note commencée, pas encore dans le carnet
    var brouillonDu: Jour?      // dernier jour où tu y as touché
}

extension Personne {
    // Une donnée absente du fichier prend sa valeur habituelle : une version future pourra en ajouter.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(nom: try c.decode(String.self, forKey: .nom), ajout: try c.decode(Jour.self, forKey: .ajout))
        id = try c.decode(UUID.self, forKey: .id)
        nomTape = try c.decodeIfPresent(String.self, forKey: .nomTape)
        contact = try c.decodeIfPresent(Contact.self, forKey: .contact)
        contactDemande = try c.decodeIfPresent(Bool.self, forKey: .contactDemande) ?? contactDemande
        cercle = try c.decodeIfPresent(Cercle.self, forKey: .cercle) ?? cercle
        groupe = try c.decodeIfPresent(Bool.self, forKey: .groupe) ?? groupe
        numero = try c.decodeIfPresent(String.self, forKey: .numero) ?? numero
        naissance = try c.decodeIfPresent(Naissance.self, forKey: .naissance)
        dernier = try c.decodeIfPresent(Jour.self, forKey: .dernier)
        prochain = try c.decodeIfPresent(Jour.self, forKey: .prochain)
        sansSuite = try c.decodeIfPresent(Int.self, forKey: .sansSuite) ?? sansSuite
        essais = try c.decodeIfPresent(Int.self, forKey: .essais) ?? essais
        questionPosee = try c.decodeIfPresent(Jour.self, forKey: .questionPosee)
        feteTraitee = try c.decodeIfPresent(Jour.self, forKey: .feteTraitee)
        carnet = try c.decodeIfPresent(String.self, forKey: .carnet) ?? carnet
        brouillon = try c.decodeIfPresent(String.self, forKey: .brouillon) ?? brouillon
        brouillonDu = try c.decodeIfPresent(Jour.self, forKey: .brouillonDu)
    }

    // La fête du jour, ou celle des deux derniers jours, tant qu'elle n'est ni souhaitée ni passée.
    func feteEnAttente(_ aujourdhui: Jour) -> Jour? {
        guard let naissance else { return nil }
        for annee in [aujourdhui.annee, aujourdhui.annee - 1] {
            let fete = naissance.fete(en: annee)
            if (0...2).contains(aujourdhui - fete), feteTraitee != fete { return fete }
        }
        return nil
    }

    // Le nom vient de la fiche et la suit toujours. Le numéro aussi, sauf si tu en as choisi un autre parmi
    // ceux de la fiche.
    mutating func reprendre(_ fiche: Fiche) {
        nomTape = nomTape ?? nom
        nom = fiche.nom
        contact = Contact(id: fiche.id, nom: fiche.nom)
        contactDemande = true
        // Une année connue ici et absente de la fiche est gardée.
        if let lue = fiche.naissance, lue.annee != nil || lue.jour != naissance?.jour || lue.mois != naissance?.mois {
            naissance = lue
        }
        if let premiere = fiche.coordonnees.first, !fiche.coordonnees.contains(numero) { numero = premiere }
    }

    // Seule une personne sans fiche se renomme ici : le nom des autres se change dans Contacts.
    mutating func renommer(_ texte: String) {
        let tape = texte.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if contact == nil, !tape.isEmpty { nom = tape }
    }

    // Une personne sans fiche retrouve le nom que tu avais tapé.
    mutating func detacher() {
        nom = nomTape ?? nom
        nomTape = nil
        contact = nil
    }

    // Le numéro et l'anniversaire que cette fiche avait donnés.
    mutating func oublier(_ fiche: Fiche) {
        if fiche.coordonnees.contains(numero) { numero = "" }
        if let lue = fiche.naissance, lue.jour == naissance?.jour, lue.mois == naissance?.mois { naissance = nil }
    }

    // Le genre d'échange proposé d'office au moment d'écrire la note.
    var genreHabituel: Genre {
        groupe ? .rencontre : essais >= 2 ? .message : .appel
    }

    // Une note écrite aujourd'hui ou hier attend sûrement d'être rangée. Plus ancienne, c'est un pense-bête
    // laissé en haut du carnet : il ne compte pas comme un échange en cours.
    func noteRecente(_ aujourdhui: Jour) -> Bool {
        guard let jour = brouillonDu, !brouillon.allSatisfy(\.isWhitespace) else { return false }
        return (0...1).contains(aujourdhui - jour)
    }

    func attendDecision(seuil: Int) -> Bool {
        cercle != .veille && sansSuite >= seuil
    }

    func estAContacter(_ aujourdhui: Jour, seuil: Int) -> Bool {
        guard cercle != .veille, sansSuite < seuil, let prochain else { return false }
        return prochain <= aujourdhui
    }
}

struct Reglages: Codable, Equatable {
    var proche = 14
    var regulier = 30
    var eloigne = 90
    var heures = [480, 720, 960, 1200]  // minutes depuis minuit : 8 h, 12 h, 16 h, 20 h
    var seuil = 3                       // rappels sans suite avant de poser la question
    var pause: Jour?                    // aucun rappel jusqu'à ce jour inclus
    var bienfaits: [String]?            // nil : les textes d'origine

    func rythme(_ cercle: Cercle) -> Int? {
        switch cercle {
        case .proche: return proche
        case .regulier: return regulier
        case .eloigne: return eloigne
        case .veille: return nil
        }
    }

    // « Régulier · tous les 30 jours » : le rythme se lit là où l'on choisit un cercle.
    func titre(_ cercle: Cercle, groupe: Bool = false) -> String {
        let detail = rythme(cercle).map { $0 == 1 ? "tous les jours" : "tous les \($0) jours" }
            ?? (groupe ? "aucun rappel" : "anniversaire seulement") // un groupe n'a pas d'anniversaire
        return "\(cercle.nom) · \(detail)"
    }
}

extension Reglages {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        proche = max(1, try c.decodeIfPresent(Int.self, forKey: .proche) ?? proche)
        regulier = max(1, try c.decodeIfPresent(Int.self, forKey: .regulier) ?? regulier)
        eloigne = max(1, try c.decodeIfPresent(Int.self, forKey: .eloigne) ?? eloigne)
        heures = try c.decodeIfPresent([Int].self, forKey: .heures) ?? heures
        seuil = max(1, try c.decodeIfPresent(Int.self, forKey: .seuil) ?? seuil)
        pause = try c.decodeIfPresent(Jour.self, forKey: .pause)
        bienfaits = try c.decodeIfPresent([String].self, forKey: .bienfaits)
    }
}

enum Motif: String, Codable {
    case anniversaire, question, echange
}

struct Sujet: Codable, Equatable {
    var personne: UUID
    var motif: Motif
}

// Ce qui se passe aujourd'hui : une seule personne à la fois.
struct Journee: Codable, Equatable {
    var jour: Jour
    var sujet: Sujet?
    var rappels = 0             // notifications déjà envoyées aujourd'hui
    var dernierCreneau: Int?    // dernière heure de rappel traitée
    var close = false           // plus rien à rappeler aujourd'hui
}

enum Decision: String {
    case garder, espacer, veille
}

struct Rappel {
    static let questionSansEspacer = "question-sans-espacer"

    var sujet: Sujet
    var categorie: String   // les boutons que macOS montre avec la notification
    var titre: String
    var sousTitre: String
    var corps: String
}

// MARK: - Règles

struct Donnees: Codable, Equatable {
    static let versionActuelle = 1
    var version = Donnees.versionActuelle
    var personnes: [Personne] = []
    var reglages = Reglages()
    var journee: Journee?

    func rang(_ id: UUID) -> Int? { personnes.firstIndex { $0.id == id } }
    func personne(_ id: UUID?) -> Personne? { personnes.first { $0.id == id } }

    // MARK: Choix du jour

    // Dans l'ordre : un anniversaire, une décision à prendre, puis la personne la plus en retard
    // par rapport à son rythme.
    func choisir(_ aujourdhui: Jour) -> Sujet? {
        let fetes = personnes.compactMap { p in
            p.feteEnAttente(aujourdhui).map { (personne: p.id, retard: aujourdhui - $0, cercle: p.cercle.rang) }
        }
        if let fete = fetes.min(by: { ($0.retard, $0.cercle) < ($1.retard, $1.cercle) }) {
            return Sujet(personne: fete.personne, motif: .anniversaire)
        }
        // Une question ignorée n'est reposée qu'une semaine plus tard, et ne bloque personne d'autre.
        if let p = personnes.first(where: { p in
            p.attendDecision(seuil: reglages.seuil)
                && (p.questionPosee.map { $0 == aujourdhui || aujourdhui - $0 >= 7 } ?? true)
        }) {
            return Sujet(personne: p.id, motif: .question)
        }
        let retardataires = personnes.filter { $0.estAContacter(aujourdhui, seuil: reglages.seuil) }
        return retardataires.min { urgence($0, aujourdhui) > urgence($1, aujourdhui) }
            .map { Sujet(personne: $0.id, motif: .echange) }
    }

    // Un appel resté sans réponse la veille passe devant ; ensuite, le retard compte en proportion du rythme.
    private func urgence(_ p: Personne, _ aujourdhui: Jour) -> Double {
        let rythme = Double(reglages.rythme(p.cercle) ?? 1)
        let retard = Double(aujourdhui - (p.prochain ?? aujourdhui) + 1)
        return (p.essais == 1 ? 1_000_000 : 0) + retard / rythme
    }

    // Vrai si le sujet choisi ce matin a encore un sens : la personne existe et reste à contacter.
    private func tient(_ sujet: Sujet?, _ aujourdhui: Jour) -> Bool {
        guard let sujet, let p = personne(sujet.personne) else { return false }
        switch sujet.motif {
        case .anniversaire: return p.feteEnAttente(aujourdhui) != nil
        case .question: return p.attendDecision(seuil: reglages.seuil)
        case .echange: return p.estAContacter(aujourdhui, seuil: reglages.seuil)
        }
    }

    // À appeler avant toute lecture de « journee » : termine le jour précédent et choisit le sujet du jour.
    mutating func preparer(_ aujourdhui: Jour) {
        if var j = journee, j.jour == aujourdhui {
            let choix = choisir(aujourdhui)
            if choix?.motif == .anniversaire {
                // Une fête à souhaiter passe devant, même si la journée était terminée.
                if j.sujet?.motif != .anniversaire || j.close || !tient(j.sujet, aujourdhui) {
                    j.sujet = choix
                    j.close = false
                }
            } else if !j.close, !tient(j.sujet, aujourdhui) {
                j.sujet = choix
            }
            journee = j
            return
        }
        // Le rappel d'hier est resté sans suite s'il a bien été affiché et que rien n'a été fait.
        if let j = journee, j.jour < aujourdhui, !j.close, j.rappels > 0,
           let sujet = j.sujet, sujet.motif == .echange, let i = rang(sujet.personne) {
            personnes[i].sansSuite += 1
        }
        journee = Journee(jour: aujourdhui, sujet: choisir(aujourdhui))
    }

    private mutating func terminer(_ aujourdhui: Jour) {
        journee?.close = true
        preparer(aujourdhui) // une autre fête du jour rouvre la journée
    }

    // MARK: Ce que tu fais

    // Un échange a eu lieu. Un seul geste par jour suffit : la journée est alors terminée.
    mutating func enregistrer(_ id: UUID, _ genre: Genre, _ texte: String, le date: Jour, aujourdhui: Jour) {
        guard let i = rang(id) else { return }
        preparer(aujourdhui)
        let jour = min(date, aujourdhui)
        personnes[i].carnet = Carnet.ajouter(texte, genre, le: jour, a: personnes[i].carnet)
        if jour >= personnes[i].dernier ?? jour {
            personnes[i].dernier = jour
            personnes[i].prochain = reglages.rythme(personnes[i].cercle).map { jour + $0 }
        }
        personnes[i].sansSuite = 0
        personnes[i].essais = 0
        personnes[i].questionPosee = nil
        if let fete = personnes[i].feteEnAttente(aujourdhui), jour >= fete {
            personnes[i].feteTraitee = fete
        }
        if jour == aujourdhui {
            terminer(aujourdhui)
        } else {
            preparer(aujourdhui)
        }
    }

    // Ce que tu as tapé dans le carnet : la note commencée, au-dessus de la première date, et le reste.
    mutating func ecrire(_ id: UUID, note: String, carnet: String, aujourdhui: Jour) {
        guard let i = rang(id) else { return }
        if note != personnes[i].brouillon {
            personnes[i].brouillon = note
            personnes[i].brouillonDu = note.allSatisfy(\.isWhitespace) ? nil : aujourdhui
        }
        personnes[i].carnet = carnet
    }

    // « Noter l'échange » : la note commencée entre dans le carnet, sous sa date.
    mutating func noter(_ id: UUID, _ genre: Genre, le date: Jour, aujourdhui: Jour) {
        guard let i = rang(id), !personnes[i].brouillon.allSatisfy(\.isWhitespace) else { return }
        enregistrer(id, genre, personnes[i].brouillon, le: date, aujourdhui: aujourdhui)
        personnes[i].brouillon = ""
        personnes[i].brouillonDu = nil
    }

    // Les phrases tapées dans une notification. Une note commencée il y a peu dans la fenêtre parle du même
    // échange : elles s'y ajoutent.
    mutating func noterDepuisUneNotification(_ id: UUID, _ texte: String, aujourdhui: Jour) {
        guard let i = rang(id), !texte.allSatisfy(\.isWhitespace) else { return }
        let genre = personnes[i].genreHabituel
        guard personnes[i].noteRecente(aujourdhui) else {
            return enregistrer(id, genre, texte, le: aujourdhui, aujourdhui: aujourdhui)
        }
        personnes[i].brouillon += "\n" + texte
        noter(id, genre, le: aujourdhui, aujourdhui: aujourdhui)
    }

    // L'essai est resté sans réponse : le suivant demain, puis tous les trois jours.
    mutating func sansReponse(_ id: UUID, aujourdhui: Jour) {
        guard let i = rang(id) else { return }
        preparer(aujourdhui)
        personnes[i].sansSuite = 0
        personnes[i].essais += 1
        personnes[i].prochain = aujourdhui + (personnes[i].essais == 1 ? 1 : 3)
        terminer(aujourdhui)
    }

    // « Pas aujourd'hui » : la personne revient demain, et le report compte comme un rappel sans suite.
    mutating func remettre(_ id: UUID, aujourdhui: Jour) {
        guard let i = rang(id) else { return }
        preparer(aujourdhui)
        personnes[i].sansSuite += 1
        terminer(aujourdhui)
    }

    // L'anniversaire est souhaité, ou volontairement passé. Une semaine sépare la fête du rappel suivant.
    mutating func traiterFete(_ id: UUID, souhaitee: Bool, aujourdhui: Jour) {
        guard let i = rang(id), let fete = personnes[i].feteEnAttente(aujourdhui) else { return }
        preparer(aujourdhui)
        personnes[i].feteTraitee = fete
        if souhaitee, let prochain = personnes[i].prochain, prochain < aujourdhui + 7 {
            personnes[i].prochain = aujourdhui + 7
        }
        if souhaitee {
            terminer(aujourdhui)
        } else {
            preparer(aujourdhui)
        }
    }

    // Réponse à la question posée après plusieurs rappels sans suite.
    mutating func decider(_ id: UUID, _ decision: Decision, aujourdhui: Jour) {
        guard let i = rang(id) else { return }
        preparer(aujourdhui)
        personnes[i].sansSuite = 0
        personnes[i].essais = 0
        personnes[i].questionPosee = nil
        switch decision {
        case .garder:
            if personnes[i].cercle != .veille { personnes[i].prochain = aujourdhui + 1 }
        case .espacer:
            personnes[i].cercle = personnes[i].cercle.plusEspace
            personnes[i].prochain = reglages.rythme(personnes[i].cercle).map {
                max((personnes[i].dernier ?? personnes[i].ajout) + $0, aujourdhui + 7)
            }
        case .veille:
            personnes[i].cercle = .veille
            personnes[i].prochain = nil
        }
        preparer(aujourdhui) // répondre ne prend qu'une seconde : la journée continue
    }

    // MARK: Ce que tu changes

    // Une liste de noms séparés par des virgules ou des lignes, sans doublon.
    @discardableResult
    mutating func ajouter(_ texte: String, _ cercle: Cercle, aujourdhui: Jour) -> [UUID] {
        let noms = texte.components(separatedBy: CharacterSet(charactersIn: ",;\n\r"))
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return ajouter(noms.map { Personne(nom: $0, ajout: aujourdhui) }, cercle, aujourdhui: aujourdhui)
    }

    // Des personnes choisies dans Contacts. Une personne du même nom, pas encore reliée, reçoit sa fiche.
    @discardableResult
    mutating func ajouter(_ fiches: [Fiche], _ cercle: Cercle, aujourdhui: Jour) -> [UUID] {
        var concernees: [UUID] = []
        for fiche in fiches where !estReliee(fiche) {
            if let p = personnes.first(where: { $0.contact == nil && simplifier($0.nom) == simplifier(fiche.nom) }) {
                relier(p.id, a: fiche, aujourdhui: aujourdhui)
                concernees.append(p.id)
            }
        }
        let nouvelles = fiches.filter { !estReliee($0) }.map { fiche in
            var p = Personne(nom: fiche.nom, ajout: aujourdhui)
            p.reprendre(fiche)
            return p
        }
        return concernees + ajouter(nouvelles, cercle, aujourdhui: aujourdhui)
    }

    // Les nouvelles sont réparties sur toute la durée du rythme, pour ne pas tomber toutes le même jour.
    private mutating func ajouter(_ candidates: [Personne], _ cercle: Cercle, aujourdhui: Jour) -> [UUID] {
        // Deux homonymes sont admis s'ils ont chacun leur fiche.
        var connus = Set(personnes.map { simplifier($0.nom) })
        let nouvelles = candidates.filter {
            !$0.nom.isEmpty && (connus.insert(simplifier($0.nom)).inserted || $0.contact != nil)
        }
        let libre = !personnes.contains { $0.prochain.map { $0 <= aujourdhui } ?? false }
        let depart = aujourdhui + (libre && journee?.close != true ? 0 : 1)
        for (k, nouvelle) in nouvelles.enumerated() {
            var p = nouvelle
            p.cercle = cercle
            p.prochain = reglages.rythme(cercle).map { depart + k * $0 / nouvelles.count }
            personnes.append(p)
        }
        preparer(aujourdhui)
        return nouvelles.map(\.id)
    }

    mutating func retirer(_ id: UUID, aujourdhui: Jour) {
        personnes.removeAll { $0.id == id }
        preparer(aujourdhui)
    }

    mutating func changerCercle(_ id: UUID, _ cercle: Cercle, aujourdhui: Jour) {
        guard let i = rang(id), personnes[i].cercle != cercle else { return }
        personnes[i].cercle = cercle
        personnes[i].sansSuite = 0
        personnes[i].questionPosee = nil
        personnes[i].prochain = reglages.rythme(cercle).map {
            max((personnes[i].dernier ?? personnes[i].ajout) + $0, aujourdhui + 1)
        }
        preparer(aujourdhui)
    }

    mutating func changerProchain(_ id: UUID, _ jour: Jour, aujourdhui: Jour) {
        guard let i = rang(id), personnes[i].cercle != .veille else { return }
        personnes[i].prochain = max(jour, aujourdhui)
        personnes[i].sansSuite = 0
        personnes[i].essais = 0
        preparer(aujourdhui)
    }

    // Un rythme modifié déplace les rappels des personnes concernées, sans jamais les mettre en retard.
    mutating func changerReglages(_ nouveaux: Reglages, aujourdhui: Jour) {
        let anciens = reglages
        reglages = nouveaux
        for i in personnes.indices {
            guard let avant = anciens.rythme(personnes[i].cercle), let apres = nouveaux.rythme(personnes[i].cercle),
                  avant != apres, let prochain = personnes[i].prochain else { continue }
            personnes[i].prochain = max(prochain + (apres - avant), min(prochain, aujourdhui + 1))
        }
        preparer(aujourdhui)
    }

    // Annule un changement : les personnes et les réglages redeviennent ceux d'« ancien ». Ce qui a bougé
    // depuis « apres », l'état qui suivait le changement, est gardé : notes commencées et rappels affichés.
    mutating func revenir(a ancien: Donnees, apres: Donnees, aujourdhui: Jour) {
        let present = self
        self = ancien
        for i in personnes.indices {
            let id = personnes[i].id
            if let p = present.personne(id), let juste = apres.personne(id), p.brouillon != juste.brouillon {
                // Une note revenue du carnet, avec l'échange annulé, se place au-dessus de celle commencée depuis.
                let rendue = personnes[i].brouillon
                let aReunir = rendue != juste.brouillon && !rendue.allSatisfy(\.isWhitespace) && !p.brouillon.contains(rendue)
                personnes[i].brouillon = aReunir ? rendue + "\n" + p.brouillon : p.brouillon
                personnes[i].brouillonDu = p.brouillonDu ?? personnes[i].brouillonDu
            }
            if personnes[i].contact == nil, present.personne(id)?.contact != nil {
                personnes[i].contactDemande = true // un lien annulé n'est pas refait d'office
            }
        }
        if let j = present.journee, j.jour == journee?.jour {
            journee?.rappels = j.rappels
            journee?.dernierCreneau = j.dernierCreneau
        }
        preparer(aujourdhui)
    }

    // MARK: Contacts

    // Les fiches font foi : ce qu'elles disent remplace ce qui est noté ici, et ce qu'elles taisent est gardé.
    // Une fiche introuvable ne change rien : les contacts reviennent parfois après un moment.
    mutating func synchroniser(_ fiches: [Fiche], aujourdhui: Jour) {
        let parIdentifiant = Dictionary(fiches.map { ($0.id, $0) }, uniquingKeysWith: { premiere, _ in premiere })
        var parNom: [String: [Fiche]]? // préparé seulement si une fiche manque : c'est rare
        for i in personnes.indices {
            guard let contact = personnes[i].contact else { continue }
            if let fiche = parIdentifiant[contact.id] {
                personnes[i].reprendre(fiche)
            } else {
                if parNom == nil { parNom = Dictionary(grouping: fiches) { simplifier($0.nom) } }
                let homonymes = (parNom?[simplifier(contact.nom)] ?? []).filter { !estReliee($0) }
                if homonymes.count == 1 { personnes[i].reprendre(homonymes[0]) }
            }
        }
        preparer(aujourdhui)
    }

    // Relie les personnes qu'une seule fiche peut désigner, et renvoie celles pour qui il faut demander.
    // « toutes » reprend aussi celles pour qui la question a déjà été posée.
    mutating func relierDOffice(_ fiches: [Fiche], toutes: Bool = false, aujourdhui: Jour) -> [UUID] {
        var restantes: [UUID] = []
        // Chaque mot du nom tapé doit se retrouver tel quel dans la fiche : « Max » désigne « Max Martin », mais
        // « Maxime Martin » demande une confirmation. Les mots des fiches ne sont préparés qu'une fois, et
        // seulement si quelqu'un attend la sienne : avec des milliers de contacts, la différence se compte
        // en secondes.
        var mots: [Set<Substring>] = []
        var prises = Set<String>()
        for i in personnes.indices where personnes[i].contact == nil && !personnes[i].groupe {
            guard toutes || !personnes[i].contactDemande else { continue }
            if mots.isEmpty {
                mots = fiches.map { Set(simplifier($0.nom).split { !$0.isLetter }) }
                prises = Set(personnes.compactMap { $0.contact?.id })
            }
            let voulus = simplifier(personnes[i].nom).split { !$0.isLetter }
            let possibles = fiches.indices.filter { k in
                !voulus.isEmpty && voulus.allSatisfy { mots[k].contains($0) } && !prises.contains(fiches[k].id)
            }
            if possibles.count == 1 {
                personnes[i].reprendre(fiches[possibles[0]])
                prises.insert(fiches[possibles[0]].id)
            } else {
                restantes.append(personnes[i].id)
            }
        }
        preparer(aujourdhui)
        return restantes
    }

    // La fiche que tu as désignée, ou aucune. Ce que la précédente, trouvée parmi « fiches », avait donné s'en
    // va avec elle : sinon, l'anniversaire de quelqu'un d'autre resterait.
    mutating func relier(_ id: UUID, a fiche: Fiche?, parmi fiches: [Fiche] = [], aujourdhui: Jour) {
        guard let i = rang(id) else { return }
        if let precedente = fiches.first(where: { $0.id == personnes[i].contact?.id }), precedente.id != fiche?.id {
            personnes[i].oublier(precedente)
        }
        personnes[i].contactDemande = true
        if let fiche { personnes[i].reprendre(fiche) } else { personnes[i].detacher() }
        preparer(aujourdhui)
    }

    // La question « quelle est sa fiche ? » ne sera plus posée d'office pour ces personnes.
    mutating func nePlusDemander(_ ids: [UUID]) {
        for id in ids {
            if let i = rang(id) { personnes[i].contactDemande = true }
        }
    }

    func estReliee(_ fiche: Fiche) -> Bool {
        personnes.contains { $0.contact?.id == fiche.id }
    }

    // MARK: Rappels

    // Appelé par macOS aux heures prévues, et à l'ouverture de la session. Une heure manquée parce que
    // le Mac dormait est rattrapée une seule fois ; une heure déjà traitée ne l'est jamais deux fois.
    mutating func rappelAPoser(minutes: Int, aujourdhui: Jour) -> Rappel? {
        preparer(aujourdhui)
        if let pause = reglages.pause {
            guard aujourdhui > pause else { return nil }
            reglages.pause = nil
        }
        guard let j = journee, !j.close, let sujet = j.sujet, let i = rang(sujet.personne),
              let creneau = reglages.heures.filter({ $0 <= minutes }).max(),
              creneau > j.dernierCreneau ?? -1 else { return nil }
        let rappel = rediger(sujet.motif, personnes[i], aujourdhui, numero: j.rappels)
        journee?.dernierCreneau = creneau
        journee?.rappels += 1
        if sujet.motif == .question { personnes[i].questionPosee = aujourdhui }
        return rappel
    }

    func rediger(_ motif: Motif, _ p: Personne, _ aujourdhui: Jour, numero: Int) -> Rappel {
        let titre: String, sousTitre: String
        var corps: [String] = [], categorie = motif.rawValue
        let souvenir = Carnet.derniereNote(p.carnet).map { ["La dernière fois : « \(abreger($0, a: 110)) »"] } ?? []
        switch motif {
        case .anniversaire:
            (titre, sousTitre) = texteDeLaFete(p, aujourdhui)
            corps = souvenir
        case .question:
            titre = "\(p.nom) : \(joursSansSuite(p.sansSuite))"
            corps = [p.groupe ? "En veille, il n’y a plus aucun rappel." : "En veille, seul son anniversaire est rappelé."]
            if p.cercle.plusEspace == .veille { // au-delà d'« Éloigné », il n'y a que la veille
                categorie = Rappel.questionSansEspacer
                sousTitre = "Garder ce rythme ou mettre en veille ?"
            } else {
                sousTitre = "Garder ce rythme, espacer ou mettre en veille ?"
            }
        case .echange where p.noteRecente(aujourdhui):
            titre = "Note ton échange avec \(p.nom)"
            sousTitre = "Ta note est commencée. Clique ici pour la terminer."
        case .echange:
            titre = titreDeLechange(p)
            sousTitre = p.essais >= 2 ? "\(enLettres(p.essais, majuscule: true)) essais sans réponse." : resume(p, aujourdhui)
            corps = souvenir
        }
        if motif != .question { corps.append(bienfait(aujourdhui, numero)) }
        corps.removeAll(where: \.isEmpty) // la liste des raisons a été vidée dans les réglages
        return Rappel(sujet: Sujet(personne: p.id, motif: motif), categorie: categorie, titre: titre, sousTitre: sousTitre,
                      corps: corps.joined(separator: "\n"))
    }

    func titreDeLechange(_ p: Personne) -> String {
        if p.groupe { return "\(p.nom) : propose-leur un moment ensemble" }
        switch p.essais {
        case 0: return "Appelle \(p.nom) dix minutes"
        case 1: return "Rappelle \(p.nom) dix minutes"
        default: return "Écris plutôt un message à \(p.nom)"
        }
    }

    func texteDeLaFete(_ p: Personne, _ aujourdhui: Jour) -> (String, String) {
        let fete = p.feteEnAttente(aujourdhui) ?? aujourdhui
        let encore = "Il est encore temps de le souhaiter."
        switch aujourdhui - fete {
        case 0:
            let titre = p.naissance?.age(en: fete.annee).map { "\(p.nom) fête ses \($0) ans aujourd’hui" }
            return (titre ?? "C’est l’anniversaire \(de(p))", "Un appel ou un message suffit.")
        case 1: return ("C’était l’anniversaire \(de(p)) hier", encore)
        default: return ("C’était l’anniversaire \(de(p)) avant-hier", encore)
        }
    }

    func resume(_ p: Personne, _ aujourdhui: Jour) -> String {
        p.dernier.map { "Dernier échange \($0.relatif(a: aujourdhui))." } ?? "Aucun échange noté pour l’instant."
    }

    func joursSansSuite(_ nombre: Int, majuscule: Bool = false) -> String {
        "\(enLettres(nombre, majuscule: majuscule)) \(nombre == 1 ? "jour" : "jours") de rappel sans suite"
    }

    // Pendant une pause, une date qui tombe avant sa fin ne sera pas tenue.
    private func attendLaFinDeLaPause(_ prochain: Jour, _ aujourdhui: Jour) -> Bool {
        reglages.pause.map { aujourdhui <= $0 && prochain <= $0 } ?? false
    }

    // Dans la liste, à droite du nom : quand cette personne reviendra.
    func quand(_ p: Personne, _ aujourdhui: Jour) -> String {
        if p.attendDecision(seuil: reglages.seuil) { return "à décider" }
        guard let prochain = p.prochain else { return "" }
        if attendLaFinDeLaPause(prochain, aujourdhui) { return "après la pause" }
        return prochain <= aujourdhui ? "bientôt" : prochain.relatif(a: aujourdhui)
    }

    // Sous le nom d'une personne : d'abord ce qui presse, puis le dernier échange, les essais restés sans
    // réponse, le prochain rappel et, s'il approche, l'anniversaire.
    func situation(_ p: Personne, _ aujourdhui: Jour) -> String {
        var phrases: [String] = []
        let fete = p.feteEnAttente(aujourdhui)
        if fete == nil, p.attendDecision(seuil: reglages.seuil) {
            return "\(joursSansSuite(p.sansSuite, majuscule: true)). Que veux-tu faire ?"
        }
        if let fete {
            switch aujourdhui - fete {
            case 0:
                phrases.append(p.naissance?.age(en: fete.annee).map { "Fête ses \($0) ans aujourd’hui." }
                    ?? "Fête son anniversaire aujourd’hui.")
            case 1: phrases.append("Son anniversaire était hier : il est encore temps de le souhaiter.")
            default: phrases.append("Son anniversaire était avant-hier : il est encore temps de le souhaiter.")
            }
        }
        phrases.append(resume(p, aujourdhui))
        if p.essais > 0 {
            phrases.append("\(enLettres(p.essais, majuscule: true)) \(p.essais == 1 ? "essai" : "essais") sans réponse.")
        }
        if p.cercle == .veille {
            phrases.append("En veille.")
        } else if fete == nil, let prochain = p.prochain {
            if attendLaFinDeLaPause(prochain, aujourdhui) {
                phrases.append("Prochain rappel après la pause.")
            } else if prochain > aujourdhui {
                phrases.append("Prochain rappel \(prochain.relatif(a: aujourdhui)).")
            }
        }
        if fete == nil, let prochaine = p.naissance?.prochaineFete(aujourdhui), prochaine - aujourdhui <= 30 {
            phrases.append("Anniversaire \(prochaine.relatif(a: aujourdhui)).")
        }
        return phrases.joined(separator: " ")
    }

    // Chaque rappel montre un autre bienfait : le pas de 7 fait défiler toute la liste.
    func bienfait(_ aujourdhui: Jour, _ numero: Int) -> String {
        let textes = reglages.bienfaits ?? Textes.bienfaits
        guard !textes.isEmpty else { return "" }
        let rang = (aujourdhui.numero * 7 + numero) % textes.count
        return textes[rang < 0 ? rang + textes.count : rang]
    }
}

extension Donnees {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        guard version <= Donnees.versionActuelle else { throw ErreurDuMagasin.versionPlusRecente }
        personnes = try c.decode([Personne].self, forKey: .personnes)
        reglages = try c.decodeIfPresent(Reglages.self, forKey: .reglages) ?? reglages
        journee = try c.decodeIfPresent(Journee.self, forKey: .journee)
    }
}

// MARK: - Carnet

// Le carnet d'une personne est un texte libre. Chaque échange y ajoute un titre daté, puis tes phrases :
//     25 décembre 2026 · Appel
//     Il commence son nouveau poste le 4 janvier.
enum Carnet {
    static func titre(_ jour: Jour, _ genre: Genre) -> String {
        "\(jour.texte) · \(genre.nom)"
    }

    static func lireTitre(_ ligne: String) -> Jour? {
        let parties = ligne.components(separatedBy: " · ")
        guard parties.count == 2, Genre.allCases.contains(where: { $0.nom == parties[1].trimmingCharacters(in: .whitespacesAndNewlines) })
        else { return nil }
        let mots = parties[0].split(separator: " ").map(String.init)
        guard mots.count == 3, let mois = Jour.nomsDesMois.firstIndex(of: mots[1]), let annee = Int(mots[2]),
              let jour = Int(mots[0] == "1er" ? "1" : mots[0]) else { return nil }
        return Jour(annee, mois + 1, jour)
    }

    // À l'écran, la note commencée et le carnet ne forment qu'un seul texte : ce qui est écrit au-dessus de la
    // première date n'est pas encore noté.
    static func assembler(_ note: String, _ carnet: String) -> String {
        carnet.isEmpty ? note : note + "\n\n" + carnet
    }

    static func separer(_ texte: String) -> (note: String, carnet: String) {
        let lignes = lignes(texte)
        let debut = lignes.firstIndex { lireTitre($0) != nil } ?? lignes.count
        var note = lignes[..<debut]
        if debut < lignes.count || note.allSatisfy({ $0.allSatisfy(\.isWhitespace) }) {
            while note.last?.allSatisfy(\.isWhitespace) == true { note.removeLast() }
        }
        return (note.joined(separator: "\n"), lignes[debut...].joined(separator: "\n"))
    }

    // Vrai si quelque chose est écrit au-dessus de la première date. La lecture s'arrête à la première
    // ligne qui n'est pas vide : la longueur du carnet ne compte pas.
    static func noteCommencee(_ texte: String) -> Bool {
        guard let debut = texte.firstIndex(where: { !$0.isWhitespace }) else { return false }
        return lireTitre(String(premiereLigne(texte[debut...]))) == nil
    }

    // Vrai si la première ligne est vide : l'indication grisée peut s'y afficher.
    static func hautLibre(_ texte: String) -> Bool {
        premiereLigne(texte[...]).allSatisfy(\.isWhitespace)
    }

    // Les lignes se coupent au retour à la ligne lui-même : un texte collé depuis Windows, où il est
    // précédé d'un retour chariot, se lit de la même façon.
    private static func lignes(_ texte: String) -> [String] {
        texte.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
    }

    private static func premiereLigne(_ texte: Substring) -> Substring {
        texte[..<(texte.unicodeScalars.firstIndex(of: "\n") ?? texte.endIndex)]
    }

    // Annuler une correction rend le carnet d'avant. La note du haut, elle, n'est pas une correction : elle
    // reste comme elle est, sauf les phrases passées de l'une à l'autre. Rien ne se perd, rien ne se double.
    static func noteApresAnnulation(avant: (note: String, carnet: String), apres: (note: String, carnet: String)) -> String {
        func phrases(_ texte: String) -> [String] {
            lignes(texte).filter { !$0.allSatisfy(\.isWhitespace) }
        }
        let presentes = phrases(apres.note), anciennes = phrases(avant.note)
        if presentes.isEmpty { return avant.note }
        let duCarnet = Set(phrases(avant.carnet)), auCarnet = Set(phrases(apres.carnet))
        let descendues = anciennes.filter { auCarnet.contains($0) && !duCarnet.contains($0) && !presentes.contains($0) }
        let gardees = presentes.filter { !duCarnet.contains($0) || auCarnet.contains($0) || anciennes.contains($0) }
        if descendues.isEmpty, gardees.count == presentes.count { return apres.note }
        return (descendues + gardees).joined(separator: "\n")
    }

    // La note la plus récente est en haut ; une note antidatée se range à sa place.
    static func ajouter(_ texte: String, _ genre: Genre, le jour: Jour, a carnet: String) -> String {
        let propre = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return carnet }
        let note = [titre(jour, genre), propre, ""]
        guard !carnet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return note.joined(separator: "\n")
        }
        var lignes = lignes(carnet)
        let titres = lignes.indices.filter { lireTitre(lignes[$0]) != nil }
        if let place = titres.first(where: { lireTitre(lignes[$0])! <= jour }) {
            lignes.insert(contentsOf: note, at: place)
        } else if titres.isEmpty {
            lignes = note + lignes
        } else {
            while lignes.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lignes.removeLast() }
            lignes += [""] + note
        }
        return lignes.joined(separator: "\n")
    }

    // Les phrases de l'échange le plus récent, sur une seule ligne.
    static func derniereNote(_ carnet: String) -> String? {
        let lignes = lignes(carnet)
        let debut = lignes.firstIndex { lireTitre($0) != nil }.map { $0 + 1 } ?? 0
        let suite = lignes[debut...]
        let note = suite.prefix { lireTitre($0) == nil }
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return note.isEmpty ? nil : note
    }
}

// MARK: - Petits outils de texte

// Coupe à la fin d'un mot.
func abreger(_ texte: String, a longueur: Int) -> String {
    guard texte.count > longueur else { return texte }
    let debut = texte.prefix(longueur)
    let coupe = debut.lastIndex(of: " ").map { debut[..<$0] } ?? debut
    return coupe.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.")) + "…"
}

// « de Bruno », « d'Oscar », « de Yann », « d'Yves », et pour un groupe « des amis » ou « du club »
func de(_ p: Personne) -> String {
    // L'apostrophe peut avoir été tapée droite ou courbe.
    for (article, forme) in [("les ", "des "), ("le ", "du "), ("la ", "de la "), ("l\u{27}", "de l’"), ("l\u{2019}", "de l’")]
    where p.groupe && simplifier(p.nom).hasPrefix(article) {
        return forme + p.nom.dropFirst(article.count)
    }
    return de(p.nom)
}

// Les prénoms courants dont le h ne se prononce ni ne sépare : « d'Hélène », mais « de Hugo ».
private let prenomsAvecHMuet = ["hadrien", "hector", "helene", "heloise", "henri", "hermine", "herve", "hippolyte",
                                "honore", "hortense", "hubert", "hugues"]

func de(_ nom: String) -> String {
    let simple = simplifier(nom)
    if prenomsAvecHMuet.contains(where: { simple.hasPrefix($0) }) { return "d’\(nom)" }
    let lettres = Array(simple.prefix(2))
    guard let premiere = lettres.first else { return "de \(nom)" }
    let voyelles: Set<Character> = ["a", "e", "i", "o", "u"]
    let elision = voyelles.contains(premiere)
        || (premiere == "y" && lettres.count > 1 && !voyelles.contains(lettres[1]))
    return elision ? "d’\(nom)" : "de \(nom)"
}

func enLettres(_ nombre: Int, majuscule: Bool = false) -> String {
    let mots = ["zéro", "un", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix"]
    let texte = mots.indices.contains(nombre) ? mots[nombre] : String(nombre)
    return majuscule ? texte.prefix(1).uppercased() + texte.dropFirst() : texte
}

// Les heures de rappel, telles qu'on les tape : « 8:00, 12 h, 16h30 ».
enum Heures {
    static func texte(_ heures: [Int]) -> String {
        heures.sorted().map { "\($0 / 60):" + ($0 % 60 < 10 ? "0" : "") + "\($0 % 60)" }.joined(separator: ", ")
    }

    // Renvoie nil si une heure est illisible, ou s'il n'y en a aucune.
    static func lire(_ texte: String) -> [Int]? {
        var heures = Set<Int>()
        for morceau in texte.components(separatedBy: CharacterSet(charactersIn: ",;")) {
            let propre = simplifier(morceau).filter { !$0.isWhitespace }
            if propre.isEmpty { continue }
            let parties = propre.split(separator: propre.contains("h") ? "h" : ":", omittingEmptySubsequences: false)
            guard parties.count <= 2, let h = Int(parties[0]), (0...23).contains(h) else { return nil }
            var m = 0
            if parties.count == 2, !parties[1].isEmpty {
                guard parties[1].count == 2, let lues = Int(parties[1]), (0...59).contains(lues) else { return nil }
                m = lues
            }
            heures.insert(h * 60 + m)
        }
        return heures.isEmpty || heures.count > 12 ? nil : heures.sorted()
    }
}

// Le numéro de téléphone ou l'adresse, sous la forme que FaceTime et Messages attendent.
enum Lien {
    static func appel(_ numero: String) -> URL? {
        numero.contains("@") ? nil : lien("tel:", numero)
    }
    static func facetime(_ numero: String) -> URL? { lien("facetime://", numero) }
    static func message(_ numero: String) -> URL? { lien("sms:", numero) }

    private static func lien(_ debut: String, _ numero: String) -> URL? {
        let propre = numero.trimmingCharacters(in: .whitespacesAndNewlines)
        if propre.contains("@") {
            return propre.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap { URL(string: debut + $0) }
        }
        let chiffres = propre.filter { ("0"..."9").contains($0) }
        guard chiffres.count >= 3 else { return nil }
        return URL(string: debut + (propre.hasPrefix("+") ? "+" : "") + chiffres)
    }
}

// MARK: - Rangement sur le disque

enum ErreurDuMagasin: LocalizedError {
    case versionPlusRecente
    case systeme(String, Int32)

    var errorDescription: String? {
        switch self {
        case .versionPlusRecente:
            return "Tes données viennent d’une version plus récente de l’application. Réinstalle cette version pour les ouvrir."
        case .systeme(let action, let code):
            return "\(action) : erreur \(code)."
        }
    }
}

// Un seul fichier lisible, donnees.json, et une sauvegarde par jour. L'application et le rappel programmé
// peuvent écrire en même temps : un verrou les fait passer l'un après l'autre.
final class Magasin {
    static let sauvegardesGardees = 30

    let dossier: URL
    // Ce qui a été lu ou écrit en dernier. Tant que le fichier n'a pas changé, il n'est ni relu ni décodé :
    // une écriture le remplace par un nouveau fichier, ce que son numéro trahit à coup sûr.
    private struct Empreinte: Equatable {
        var numero: UInt64, taille: UInt64, date: Date
    }
    private var memoire: (empreinte: Empreinte, donnees: Donnees)?

    init(dossier: URL) {
        self.dossier = dossier
    }

    static var dossierHabituel: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Garder contact", isDirectory: true)
    }

    var fichier: URL { dossier.appendingPathComponent("donnees.json") }
    private var sauvegardes: URL { dossier.appendingPathComponent("Sauvegardes", isDirectory: true) }
    private var avis: URL { dossier.appendingPathComponent("avertissement.txt") }

    // Le fichier était abîmé et une sauvegarde l'a remplacé : l'explication attend ici d'être montrée, une
    // seule fois, même si c'est le rappel programmé qui a fait la réparation.
    func prendreLAvertissement() -> String? {
        guard FileManager.default.fileExists(atPath: avis.path) else { return nil }
        return try? sousVerrou {
            let texte = try String(contentsOf: avis, encoding: .utf8)
            try FileManager.default.removeItem(at: avis)
            return texte
        }
    }

    private func empreinte() -> Empreinte? {
        guard let attributs = try? FileManager.default.attributesOfItem(atPath: fichier.path),
              let numero = (attributs[.systemFileNumber] as? NSNumber)?.uint64Value,
              let taille = (attributs[.size] as? NSNumber)?.uint64Value,
              let date = attributs[.modificationDate] as? Date else { return nil }
        return Empreinte(numero: numero, taille: taille, date: date)
    }

    func lire() throws -> Donnees {
        try sousVerrou { try charger() }
    }

    // Relit le fichier, applique le changement, puis écrit. Rien n'est écrit si rien n'a changé.
    @discardableResult
    func modifier<T>(_ changement: (inout Donnees) throws -> T) throws -> (resultat: T, donnees: Donnees) {
        try sousVerrou {
            let avant = try charger()
            var donnees = avant
            let resultat = try changement(&donnees)
            if donnees != avant {
                sauvegarderAvantModification()
                try ecrire(donnees)
            }
            return (resultat, donnees)
        }
    }

    private func charger() throws -> Donnees {
        guard FileManager.default.fileExists(atPath: fichier.path) else {
            return nomsDesSauvegardes().isEmpty ? Donnees() : try reprendreUneSauvegarde()
        }
        let actuelle = empreinte()
        if let memoire, memoire.empreinte == actuelle { return memoire.donnees }
        let contenu = try Data(contentsOf: fichier)
        do {
            let donnees = try JSONDecoder().decode(Donnees.self, from: contenu)
            memoire = actuelle.map { ($0, donnees) }
            return donnees
        } catch ErreurDuMagasin.versionPlusRecente {
            throw ErreurDuMagasin.versionPlusRecente
        } catch {
            return try reprendreUneSauvegarde()
        }
    }

    // Le fichier a disparu, ou il est abîmé : il est alors mis de côté, jamais supprimé.
    private func reprendreUneSauvegarde() throws -> Donnees {
        let present = FileManager.default.fileExists(atPath: fichier.path)
        let decote = dossier.appendingPathComponent("donnees-illisibles-\(Int(Date().timeIntervalSince1970)).json")
        if present { try FileManager.default.moveItem(at: fichier, to: decote) }
        let constat = present ? "Le fichier de données était abîmé" : "Le fichier de données avait disparu"
        let garde = present ? " Le fichier abîmé est gardé à côté, sous le nom \(decote.lastPathComponent)." : ""
        for nom in nomsDesSauvegardes().reversed() {
            let copie = sauvegardes.appendingPathComponent(nom)
            if let contenu = try? Data(contentsOf: copie),
               let donnees = try? JSONDecoder().decode(Donnees.self, from: contenu) {
                try ecrire(donnees)
                let jour = Jour(code: String(nom.dropLast(5)))?.texte ?? nom
                avertir("\(constat). La sauvegarde du \(jour) l’a remplacé.\(garde)")
                return donnees
            }
        }
        avertir("\(constat) et aucune sauvegarde n’est lisible. L’application repart d’une liste vide.\(garde)")
        return Donnees()
    }

    private func avertir(_ texte: String) {
        try? texte.write(to: avis, atomically: true, encoding: .utf8)
    }

    private func ecrire(_ donnees: Donnees) throws {
        let encodeur = JSONEncoder()
        encodeur.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        memoire = nil
        try encodeur.encode(donnees).write(to: fichier, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fichier.path)
        memoire = empreinte().map { ($0, donnees) }
    }

    // La première modification du jour garde une copie de l'état précédent.
    private func sauvegarderAvantModification() {
        let gestionnaire = FileManager.default
        let copie = sauvegardes.appendingPathComponent(Jour(Date()).code + ".json")
        guard gestionnaire.fileExists(atPath: fichier.path), !gestionnaire.fileExists(atPath: copie.path) else { return }
        try? gestionnaire.createDirectory(at: sauvegardes, withIntermediateDirectories: true,
                                          attributes: [.posixPermissions: 0o700])
        try? gestionnaire.copyItem(at: fichier, to: copie)
        for ancienne in nomsDesSauvegardes().dropLast(Magasin.sauvegardesGardees) {
            try? gestionnaire.removeItem(at: sauvegardes.appendingPathComponent(ancienne))
        }
    }

    private func nomsDesSauvegardes() -> [String] {
        let noms = (try? FileManager.default.contentsOfDirectory(atPath: sauvegardes.path)) ?? []
        return noms.filter { $0.hasSuffix(".json") && Jour(code: String($0.dropLast(5))) != nil }.sorted()
    }

    private func sousVerrou<T>(_ action: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let chemin = dossier.appendingPathComponent("verrou").path
        let descripteur = open(chemin, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descripteur >= 0 else { throw ErreurDuMagasin.systeme("Le dossier de données n’est pas accessible", errno) }
        defer { _ = close(descripteur) } // fermer le fichier rend aussi le verrou
        while flock(descripteur, LOCK_EX) != 0 {
            guard errno == EINTR else { throw ErreurDuMagasin.systeme("Le verrou des données est refusé", errno) }
        }
        return try action()
    }
}

// MARK: - Rappel programmé

// La fiche lue par macOS (launchd) : elle lance le programme aux heures de rappel et à l'ouverture de la
// session. Une heure manquée pendant que le Mac dormait est rattrapée au réveil.
enum FicheDeLancement {
    static func texte(etiquette: String, application: String, programme: String, heures: [Int]) -> String {
        let creneaux = heures.sorted().map {
            "\t\t<dict><key>Hour</key><integer>\($0 / 60)</integer><key>Minute</key><integer>\($0 % 60)</integer></dict>\n"
        }.joined()
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        \t<key>Label</key>
        \t<string>\(proteger(etiquette))</string>
        \t<key>AssociatedBundleIdentifiers</key>
        \t<string>\(proteger(application))</string>
        \t<key>ProgramArguments</key>
        \t<array>
        \t\t<string>\(proteger(programme))</string>
        \t\t<string>--rappel</string>
        \t</array>
        \t<key>RunAtLoad</key>
        \t<true/>
        \t<key>StartCalendarInterval</key>
        \t<array>
        \(creneaux)\t</array>
        \t<key>LimitLoadToSessionType</key>
        \t<string>Aqua</string>
        </dict>
        </plist>

        """
    }

    private static func proteger(_ texte: String) -> String {
        texte.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

// MARK: - Textes d'origine

// Modifiables dans les réglages de l'application.
enum Textes {
    // « Vont de pair » signale un lien, pas une cause.
    static let bienfaits = [
        "Ceux que tu appelles aujourd’hui seront peut-être à ton mariage.",
        "La surprise joue pour toi : un appel inattendu est plus apprécié que tu ne l’imagines (Liu, 2022).",
        "Plus tard, des amis qui ont chacun une maison peuvent se les prêter pour les vacances.",
        "Une seule vraie conversation avec un ami rend la journée plus heureuse et moins stressante (Hall, 2023).",
        "Devenir des amis proches demande plus de 200 heures ensemble (Hall, 2018). Garder le lien coûte dix minutes.",
        "L’autre y gagne aussi : il se sent soutenu et entouré.",
        "Entre hommes, l’amitié tient surtout par ce que l’on fait ensemble (Roberts et Dunbar, 2015).",
        "De vive voix, on se sent plus proche que par écrit, sans gêne supplémentaire (Kumar et Epley, 2020).",
        "Déménagement, maladie, deuil, perte d’emploi : l’entraide se construit avant qu’on en ait besoin.",
        "Même quand ils en ont envie, moins d’un tiers des gens écrivent à un vieil ami (Aknin et Sandstrom, 2024) : fais le premier pas.",
        "Des liens solides vont de pair avec 50 % de chances de survie en plus (Holt-Lunstad, 2010, 148 études).",
        "Un ami dans une autre ville, c’est une porte ouverte en voyage.",
        "Les connaissances un peu éloignées aident plus à changer d’emploi que les proches, surtout dans le numérique (Rajkumar, 2022).",
        "Un ancien contact donne souvent des conseils plus neufs que l’entourage actuel (Levin, 2011).",
        "Témoin, parrain, associé : ces rôles reviennent à ceux avec qui l’on a gardé contact.",
        "Des appels d’une dizaine de minutes ont fait reculer la solitude en quatre semaines (Kahlon, 2021, 240 personnes).",
        "Se souvenir d’un détail de la dernière fois montre à l’autre qu’il compte."
    ]
}
