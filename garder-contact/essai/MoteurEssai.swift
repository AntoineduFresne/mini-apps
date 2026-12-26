// Les essais du moteur de Garder contact. L'installeur les compile et les lance avant d'installer :
// si un seul échoue, rien n'est installé. Ils écrivent dans un dossier temporaire, jamais dans tes données.

import Foundation

@main
enum Essais {
    nonisolated(unsafe) static var reussis = 0
    nonisolated(unsafe) static var echecs: [String] = []

    static func verifier(_ nom: String, _ condition: Bool) {
        if condition { reussis += 1 } else { echecs.append(nom) }
    }

    static func egal<T: Equatable>(_ nom: String, _ obtenu: T, _ attendu: T) {
        if obtenu == attendu { reussis += 1 } else { echecs.append("\(nom) : obtenu \(obtenu), attendu \(attendu)") }
    }

    static func main() {
        dates()
        naissances()
        carnet()
        textes()
        choixDuJour()
        rappelsSansSuite()
        gestes()
        anniversaires()
        heuresDeRappel()
        changements()
        phrasesDeLaFenetre()
        texteUnique()
        contacts()
        uneAnnee()
        programmation()
        rangement()
        for echec in echecs { print("ÉCHEC  \(echec)") }
        print("Essais du moteur : \(reussis) réussis, \(echecs.count) en échec.")
        exit(echecs.isEmpty ? 0 : 1)
    }

    static let noel = Jour(2026, 12, 25)!

    static func liste(_ noms: String, _ cercle: Cercle = .regulier, le jour: Jour = noel) -> Donnees {
        var d = Donnees()
        d.ajouter(noms, cercle, aujourdhui: jour)
        return d
    }

    static func nomDuJour(_ d: Donnees) -> String? { d.personne(d.journee?.sujet?.personne)?.nom }

    // MARK: Dates

    static func dates() {
        var calendrier = Calendar(identifier: .gregorian)
        calendrier.timeZone = TimeZone(identifier: "UTC")!
        var justes = true
        for n in stride(from: -40_000, through: 60_000, by: 1) {
            let jour = Jour(numero: n)
            let c = jour.composantes
            if Jour(c.annee, c.mois, c.jour) != jour || Jour(code: jour.code) != jour { justes = false }
            if n % 97 == 0 {
                let v = calendrier.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(n) * 86_400))
                if v.year != c.annee || v.month != c.mois || v.day != c.jour { justes = false }
            }
        }
        verifier("les dates concordent avec le calendrier du système de 1860 à 2134", justes)
        egal("premier du mois", Jour(2027, 1, 1)!.texte, "1er janvier 2027")
        verifier("31 avril refusé", Jour(2026, 4, 31) == nil)
        verifier("29 février 2027 refusé", Jour(2027, 2, 29) == nil)
        verifier("29 février 2028 accepté", Jour(2028, 2, 29) != nil)
        egal("aujourd’hui", noel.relatif(a: noel), "aujourd’hui")
        egal("demain", (noel + 1).relatif(a: noel), "demain")
        egal("hier", (noel + -1).relatif(a: noel), "hier")
        egal("22 jours", (noel + -22).relatif(a: noel), "il y a 22 jours")
        egal("3 mois", (noel + 90).relatif(a: noel), "dans 3 mois")
        egal("2 ans", (noel + -730).relatif(a: noel), "il y a 2 ans")
        let paris = TimeZone(identifier: "Europe/Paris")!, tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let instant = Date(timeIntervalSince1970: 1_798_153_200) // 24 décembre 2026, 23 h 00 UTC
        egal("minuit passé à Paris", Jour(instant, fuseau: paris), Jour(2026, 12, 25)!)
        egal("matin à Tokyo", Jour(instant, fuseau: tokyo), Jour(2026, 12, 25)!)
        egal("encore la veille à New York", Jour(instant, fuseau: TimeZone(identifier: "America/New_York")!), Jour(2026, 12, 24)!)
        for fuseau in [paris, tokyo, TimeZone(identifier: "America/New_York")!, TimeZone(identifier: "Pacific/Apia")!] {
            let aller = (0..<800).allSatisfy { Jour((noel + $0).date(fuseau: fuseau), fuseau: fuseau) == noel + $0 }
            verifier("aller-retour des dates, \(fuseau.identifier)", aller)
        }
    }

    static func naissances() {
        func lire(_ t: String) -> String? { Naissance(texte: t, aujourdhui: noel)?.texte }
        egal("25/12/2003", lire("25/12/2003"), "25 décembre 2003")
        egal("25.12", lire("25.12"), "25 décembre")
        egal("25 décembre 2003", lire("25 décembre 2003"), "25 décembre 2003")
        egal("25 DEC. 2003", lire(" 25 DEC. 2003 "), "25 décembre 2003")
        egal("1er janv.", lire("1er janv."), "1er janvier")
        egal("ordre du système", lire("2003-12-25"), "25 décembre 2003")
        egal("année courte récente", lire("3/2/04"), "3 février 2004")
        egal("année courte ancienne", lire("3/2/98"), "3 février 1998")
        egal("aout sans accent", lire("9 aout 1999"), "9 août 1999")
        for refuse in ["", "25", "31/4/2000", "29/2/2001", "12 jui", "3 ma", "25/13", "0/5", "25/12/2030", "26/12/2026", "a/b", "1/2/3/4", "25/12/203"] {
            verifier("« \(refuse) » refusé", lire(refuse) == nil)
        }
        let bissextile = Naissance(jour: 29, mois: 2, annee: 2004)!
        egal("29 février, année ordinaire", bissextile.fete(en: 2027), Jour(2027, 2, 28)!)
        egal("29 février, année bissextile", bissextile.fete(en: 2028), Jour(2028, 2, 29)!)
        egal("âge", bissextile.age(en: 2027), 23)
        verifier("pas d’âge sans année", Naissance(jour: 1, mois: 5, annee: nil)!.age(en: 2027) == nil)
        egal("prochaine fête l’an prochain", Naissance(jour: 24, mois: 12, annee: nil)!.prochaineFete(noel), Jour(2027, 12, 24)!)
        egal("prochaine fête aujourd’hui", Naissance(jour: 25, mois: 12, annee: nil)!.prochaineFete(noel), noel)
    }

    // MARK: Textes

    static func carnet() {
        var c = Carnet.ajouter("  Il commence son poste.\n\nLe 4 janvier. ", .appel, le: noel, a: "")
        egal("première note", c, "25 décembre 2026 · Appel\nIl commence son poste.\n\nLe 4 janvier.\n")
        egal("dernière note", Carnet.derniereNote(c), "Il commence son poste. Le 4 janvier.")
        c = Carnet.ajouter("Un café.", .rencontre, le: noel + 10, a: c)
        egal("note la plus récente en haut", Carnet.derniereNote(c), "Un café.")
        c = Carnet.ajouter("Entre les deux.", .message, le: noel + 5, a: c)
        c = Carnet.ajouter("La plus ancienne.", .facetime, le: noel + -30, a: c)
        let ordre = c.components(separatedBy: "\n").compactMap { Carnet.lireTitre($0) }
        egal("les notes restent dans l’ordre", ordre, [noel + 10, noel + 5, noel, noel + -30])
        c = "Sa sœur s’appelle Léa.\n\n" + c
        egal("un texte libre en tête ne gêne pas", Carnet.derniereNote(c), "Un café.")
        egal("une note vide n’ajoute rien", Carnet.ajouter("  \n ", .appel, le: noel, a: c), c)
        egal("carnet sans titre", Carnet.derniereNote("Juste une phrase."), "Juste une phrase.")
        verifier("carnet vide", Carnet.derniereNote("") == nil && Carnet.derniereNote(" \n") == nil)
        verifier("une phrase n’est pas un titre", Carnet.lireTitre("25 décembre 2026 · une idée") == nil)
        verifier("ajout sous un texte libre", Carnet.ajouter("Bien.", .appel, le: noel, a: "Aime le vélo.").hasPrefix("25 décembre 2026 · Appel\nBien.\n\nAime le vélo."))
        for jour in [Jour(2027, 1, 1)!, Jour(2028, 2, 29)!, Jour(2027, 8, 9)!] {
            for genre in Genre.allCases { egal("titre relu", Carnet.lireTitre(Carnet.titre(jour, genre)), jour) }
        }
    }

    static func textes() {
        func groupe(_ nom: String) -> Personne {
            var p = Personne(nom: nom, ajout: noel)
            p.groupe = true
            return p
        }
        egal("élision", ["Bruno", "Oscar", "Inès", "Éloïse", "Yann", "Yves", "Hugo", ""].map { de($0) },
             ["de Bruno", "d’Oscar", "d’Inès", "d’Éloïse", "de Yann", "d’Yves", "de Hugo", "de "])
        egal("h muet", ["Hélène Roy", "Henriette", "hubert", "Hanna"].map { de($0) }, ["d’Hélène Roy", "d’Henriette", "d’hubert", "de Hanna"])
        egal("un groupe garde son article", ["Les amis", "le club", "La famille", "L’équipe", "L\u{27}atelier", "Léa", "Anciens"].map { de(groupe($0)) },
             ["des amis", "du club", "de la famille", "de l’équipe", "de l’atelier", "de Léa", "d’Anciens"])
        egal("un nom de famille aussi garde le sien", de(Personne(nom: "Le Bihan", ajout: noel)), "de Le Bihan")
        egal("texte court intact", abreger("court", a: 10), "court")
        egal("coupe au mot", abreger("Il commence, enfin, son nouveau poste", a: 20), "Il commence, enfin…")
        verifier("mot trop long coupé", abreger(String(repeating: "a", count: 50), a: 10).count <= 11)
        egal("nombres en lettres", [enLettres(3), enLettres(2, majuscule: true), enLettres(14)], ["trois", "Deux", "14"])
        egal("espacer, cercle après cercle", Cercle.allCases.map(\.plusEspace), [.regulier, .eloigne, .veille, .veille])
        var rythmes = Reglages()
        rythmes.proche = 1
        egal("le rythme à côté du cercle", Cercle.allCases.map { rythmes.titre($0) },
             ["Proche · tous les jours", "Régulier · tous les 30 jours", "Éloigné · tous les 90 jours", "En veille · anniversaire seulement"])
        egal("un groupe n’a pas d’anniversaire", rythmes.titre(.veille, groupe: true), "En veille · aucun rappel")
        egal("ses autres rythmes sont les mêmes", rythmes.titre(.regulier, groupe: true), "Régulier · tous les 30 jours")
        egal("heures lues", Heures.lire("8:00, 12 h; 16h30 , 7"), [420, 480, 720, 990])
        egal("heures écrites", Heures.texte([960, 480, 545]), "8:00, 9:05, 16:00")
        for refuse in ["", "25", "8:5", "8:60", "midi", "8,,x", "8:00:00", "-1"] {
            verifier("heure « \(refuse) » refusée", Heures.lire(refuse) == nil)
        }
        egal("doublon d’heure", Heures.lire("8, 8:00"), [480])
        egal("lien d’appel", Lien.appel("+41 79 123 45 67")?.absoluteString, "tel:+41791234567")
        egal("numéro national", Lien.message("079/123.45.67")?.absoluteString, "sms:0791234567")
        egal("adresse FaceTime", Lien.facetime(" a.b@exemple.ch ")?.absoluteString, "facetime://a.b@exemple.ch")
        verifier("pas d’appel vers une adresse", Lien.appel("a@b.ch") == nil)
        verifier("numéro vide", Lien.appel("") == nil && Lien.facetime("  ") == nil && Lien.message("12") == nil)
        egal("aucun texte en double", Set(Textes.bienfaits).count, Textes.bienfaits.count)
        let d = Donnees()
        let vus = Set((0..<60).flatMap { j in (0..<4).map { d.bienfait(noel + j, $0) } })
        egal("tous les bienfaits défilent", vus.count, Textes.bienfaits.count)
        verifier("deux rappels de suite montrent deux bienfaits différents", d.bienfait(noel, 0) != d.bienfait(noel, 1))
        verifier("bienfaits assez courts pour une notification", Textes.bienfaits.allSatisfy { $0.count <= 135 })
        var vide = Donnees(); vide.reglages.bienfaits = []
        egal("liste de textes vide", vide.bienfait(noel, 3), "")
    }

    // MARK: Choix du jour

    static func choixDuJour() {
        var d = liste("Alice, Bruno ,denis\nElsa;; Farid, alice, ALICE, ")
        egal("doublons et vides écartés", d.personnes.map(\.nom), ["Alice", "Bruno", "denis", "Elsa", "Farid"])
        egal("répartition sur le rythme", d.personnes.map { $0.prochain! - noel }, [0, 6, 12, 18, 24])
        egal("première personne le jour même", nomDuJour(d), "Alice")
        d.ajouter("Blaise", .regulier, aujourdhui: noel)
        egal("un ajout laisse la place du jour", d.personnes.last!.prochain! - noel, 1)
        d.ajouter("Karl", .veille, aujourdhui: noel)
        verifier("en veille, aucun rappel", d.personnes.last!.prochain == nil)
        verifier("liste vide, aucun sujet", Donnees().choisir(noel) == nil)

        var e = liste("Loin", .eloigne)
        e.ajouter("Pres", .proche, aujourdhui: noel)
        e.personnes[0].prochain = noel + -10
        e.personnes[1].prochain = noel + -3
        egal("le retard compte en proportion du rythme", e.personne(e.choisir(noel)?.personne)?.nom, "Pres")
        e.personnes[0].essais = 1
        egal("un appel manqué hier passe devant", e.personne(e.choisir(noel)?.personne)?.nom, "Loin")
        e.personnes[0].sansSuite = 3
        egal("la question passe devant un échange", e.choisir(noel), Sujet(personne: e.personnes[0].id, motif: .question))
        e.personnes[0].questionPosee = noel + -2
        egal("une question ignorée ne bloque personne", e.choisir(noel)?.motif, .echange)
        e.personnes[0].questionPosee = noel + -7
        egal("elle revient après une semaine", e.choisir(noel)?.motif, .question)
        e.personnes[1].naissance = Naissance(jour: 25, mois: 12, annee: 2000)
        egal("un anniversaire passe devant tout", e.choisir(noel)?.motif, .anniversaire)
    }

    static func rappelsSansSuite() {
        var d = liste("Bruno, Karl")
        let bruno = d.personnes[0].id
        // Trois jours de rappels ignorés, puis la question.
        for j in 0..<3 {
            for h in [480, 720, 960, 1200] {
                let r = d.rappelAPoser(minutes: h, aujourdhui: noel + j)
                verifier("jour \(j), \(h / 60) h : rappel pour Bruno", r?.sujet == Sujet(personne: bruno, motif: .echange))
            }
        }
        egal("la veille compte une seule fois par jour", d.personnes[0].sansSuite, 2)
        let question = d.rappelAPoser(minutes: 480, aujourdhui: noel + 3)
        egal("quatrième jour : la question", question?.sujet.motif, .question)
        egal("son titre", question?.titre, "Bruno : trois jours de rappel sans suite")
        verifier("ses trois réponses", question?.sousTitre == "Garder ce rythme, espacer ou mettre en veille ?" && question?.categorie == "question")
        egal("et son explication", question?.corps, "En veille, seul son anniversaire est rappelé.")
        egal("un seul jour s’accorde", [d.joursSansSuite(1), d.joursSansSuite(1, majuscule: true), d.joursSansSuite(12)],
             ["un jour de rappel sans suite", "Un jour de rappel sans suite", "12 jours de rappel sans suite"])
        var eloignee = d
        eloignee.personnes[0].cercle = .eloigne
        let deux = eloignee.rediger(.question, eloignee.personnes[0], noel, numero: 0)
        verifier("au-delà d’« Éloigné », il n’y a que la veille", deux.sousTitre == "Garder ce rythme ou mettre en veille ?" && deux.categorie == Rappel.questionSansEspacer)
        eloignee.personnes[0].groupe = true
        egal("un groupe en veille ne rappelle plus rien", eloignee.rediger(.question, eloignee.personnes[0], noel, numero: 0).corps, "En veille, il n’y a plus aucun rappel.")
        _ = d.rappelAPoser(minutes: 480, aujourdhui: noel + 4)
        verifier("question ignorée : personne n’est rappelé de force", d.journee?.sujet == nil)
        egal("elle ne compte pas comme un rappel de plus", d.personnes[0].sansSuite, 3)
        egal("elle revient une semaine après", d.rappelAPoser(minutes: 480, aujourdhui: noel + 10)?.sujet.motif, .question)

        var garder = d, espacer = d, veille = d
        garder.decider(bruno, .garder, aujourdhui: noel + 10)
        egal("garder", garder.personnes[0].prochain, noel + 11)
        verifier("garder remet le compte à zéro", garder.personnes[0].sansSuite == 0 && garder.personnes[0].cercle == .regulier)
        espacer.decider(bruno, .espacer, aujourdhui: noel + 10)
        egal("espacer change de cercle", espacer.personnes[0].cercle, .eloigne)
        egal("espacer repart du dernier échange", espacer.personnes[0].prochain, noel + 90)
        veille.decider(bruno, .veille, aujourdhui: noel + 10)
        verifier("en veille", veille.personnes[0].cercle == .veille && veille.personnes[0].prochain == nil)
        egal("la journée continue après la réponse", garder.journee?.close, false)
        var loin = liste("Loin", .eloigne)
        loin.personnes[0].sansSuite = 5
        loin.decider(loin.personnes[0].id, .espacer, aujourdhui: noel)
        egal("espacer un éloigné le met en veille", loin.personnes[0].cercle, .veille)

        // Mac éteint : aucun rappel affiché, donc rien n'est compté.
        var absent = liste("Bruno")
        for j in 0..<10 { absent.preparer(noel + j) }
        egal("un Mac éteint ne compte pas", absent.personnes[0].sansSuite, 0)
        // Un report manuel compte.
        for j in 0..<3 { absent.remettre(absent.personnes[0].id, aujourdhui: noel + 10 + j) }
        egal("trois « pas aujourd’hui »", absent.personnes[0].sansSuite, 3)
        absent.preparer(noel + 13)
        egal("mènent à la question", absent.journee?.sujet?.motif, .question)
    }

    // MARK: Gestes

    static func gestes() {
        var d = liste("Bruno, Karl")
        let bruno = d.personnes[0].id, karl = d.personnes[1].id
        _ = d.rappelAPoser(minutes: 480, aujourdhui: noel)
        d.enregistrer(bruno, .appel, "Il va bien.", le: noel, aujourdhui: noel)
        egal("dernier échange", d.personnes[0].dernier, noel)
        egal("prochain rappel après le rythme", d.personnes[0].prochain, noel + 30)
        verifier("journée terminée", d.journee?.close == true)
        verifier("plus de rappel à midi", d.rappelAPoser(minutes: 720, aujourdhui: noel) == nil)
        d.preparer(noel + 1)
        egal("rien n’est compté le lendemain", d.personnes[0].sansSuite, 0)

        var autre = liste("Bruno, Karl")
        _ = autre.rappelAPoser(minutes: 480, aujourdhui: noel)
        autre.enregistrer(autre.personnes[1].id, .rencontre, "Croisé au pub.", le: noel, aujourdhui: noel)
        verifier("un autre échange suffit pour la journée", autre.journee?.close == true)
        autre.preparer(noel + 1)
        egal("et Bruno revient demain sans pénalité", [autre.personnes[0].sansSuite, nomDuJour(autre) == "Bruno" ? 1 : 0], [0, 1])

        var hier = liste("Bruno, Karl")
        hier.enregistrer(hier.personnes[0].id, .appel, "Hier soir.", le: noel + -1, aujourdhui: noel)
        egal("échange noté le lendemain", hier.personnes[0].prochain, noel + 29)
        egal("il ne termine pas la journée d’aujourd’hui", hier.journee?.close, false)
        hier.enregistrer(hier.personnes[0].id, .appel, "Plus ancien.", le: noel + -20, aujourdhui: noel)
        egal("un vieil échange ne recule pas la date", hier.personnes[0].dernier, noel + -1)
        hier.enregistrer(hier.personnes[0].id, .appel, "Futur.", le: noel + 5, aujourdhui: noel)
        egal("une date future est ramenée à aujourd’hui", hier.personnes[0].dernier, noel)

        var muet = liste("Bruno, Karl")
        muet.sansReponse(bruno, aujourdhui: noel)
        egal("identifiant inconnu : rien ne change", muet.personnes[0].essais, 0)
        let id = muet.personnes[0].id
        muet.sansReponse(id, aujourdhui: noel)
        egal("nouvel essai demain", muet.personnes[0].prochain, noel + 1)
        muet.personnes[1].prochain = noel + -20
        muet.preparer(noel + 1)
        egal("devant une personne très en retard", nomDuJour(muet), "Bruno")
        egal("titre du second essai", muet.rappelAPoser(minutes: 480, aujourdhui: noel + 1)?.titre, "Rappelle Bruno dix minutes")
        muet.sansReponse(id, aujourdhui: noel + 1)
        egal("puis tous les trois jours", muet.personnes[0].prochain, noel + 4)
        egal("et plutôt un message", muet.titreDeLechange(muet.personnes[0]), "Écris plutôt un message à Bruno")
        muet.enregistrer(id, .message, "Il a répondu.", le: noel + 4, aujourdhui: noel + 4)
        egal("un échange efface les essais", muet.personnes[0].essais, 0)

        d.enregistrer(karl, .appel, "", le: noel + 1, aujourdhui: noel + 1)
        egal("un échange sans texte garde le carnet vide", d.personnes[1].carnet, "")
        egal("mais compte", d.personnes[1].dernier, noel + 1)
        d.changerCercle(karl, .veille, aujourdhui: noel + 1)
        d.enregistrer(karl, .appel, "Quand même.", le: noel + 2, aujourdhui: noel + 2)
        verifier("en veille, un échange ne crée pas de rappel", d.personnes[1].prochain == nil && d.personnes[1].dernier == noel + 2)
    }

    static func anniversaires() {
        var d = liste("Bruno, Oscar, Karl")
        let oscar = d.personnes[1].id
        d.personnes[1].naissance = Naissance(jour: 25, mois: 12, annee: 2003)
        d.preparer(noel)
        var r = d.rappelAPoser(minutes: 480, aujourdhui: noel)
        egal("titre avec l’âge", r?.titre, "Oscar fête ses 23 ans aujourd’hui")
        d.personnes[1].naissance = Naissance(jour: 25, mois: 12, annee: nil)
        r = d.rappelAPoser(minutes: 720, aujourdhui: noel)
        egal("titre sans l’âge", r?.titre, "C’est l’anniversaire d’Oscar")
        r = d.rappelAPoser(minutes: 480, aujourdhui: noel + 1)
        egal("titre le lendemain", r?.titre, "C’était l’anniversaire d’Oscar hier")
        r = d.rappelAPoser(minutes: 480, aujourdhui: noel + 2)
        egal("titre deux jours après", r?.titre, "C’était l’anniversaire d’Oscar avant-hier")
        egal("ignorer une fête ne pénalise pas", d.personnes[1].sansSuite, 0)
        r = d.rappelAPoser(minutes: 480, aujourdhui: noel + 3)
        egal("trois jours après, on passe à autre chose", r?.sujet.motif, .echange)

        var s = liste("Bruno, Oscar, Karl")
        s.personnes[1].naissance = Naissance(jour: 25, mois: 12, annee: nil)
        s.personnes[2].naissance = Naissance(jour: 25, mois: 12, annee: nil)
        s.personnes[1].prochain = noel + 2
        s.preparer(noel)
        let premier = s.journee!.sujet!.personne
        s.traiterFete(premier, souhaitee: true, aujourdhui: noel)
        egal("deux fêtes le même jour : la seconde suit", s.journee?.sujet?.motif, .anniversaire)
        verifier("ce n’est pas la même personne", s.journee?.sujet?.personne != premier)
        s.traiterFete(s.journee!.sujet!.personne, souhaitee: true, aujourdhui: noel)
        verifier("puis la journée est terminée", s.journee?.close == true)
        egal("une semaine entre la fête et le rappel", s.personnes[1].prochain, noel + 7)
        verifier("la fête n’est pas rappelée deux fois", s.choisir(noel + 1)?.motif != .anniversaire)
        egal("mais elle revient l’an prochain", s.choisir(Jour(2027, 12, 25)!)?.motif, .anniversaire)

        var f = liste("Bruno, Oscar, Karl")
        f.personnes[0].naissance = Naissance(jour: 24, mois: 12, annee: nil)
        for i in [1, 2] { f.personnes[i].naissance = Naissance(jour: 25, mois: 12, annee: nil) }
        f.personnes[2].cercle = .proche
        egal("la fête du jour passe avant celle d’hier, et le cercle le plus proche d’abord", f.choisir(noel)?.personne, f.personnes[2].id)

        var p = liste("Bruno, Oscar")
        p.personnes[1].naissance = Naissance(jour: 25, mois: 12, annee: nil)
        p.preparer(noel)
        p.traiterFete(p.personnes[1].id, souhaitee: false, aujourdhui: noel)
        egal("fête passée : place à la personne du jour", nomDuJour(p), "Bruno")
        p.enregistrer(p.personnes[0].id, .appel, "Bien.", le: noel, aujourdhui: noel)
        p.personnes[0].naissance = Naissance(jour: 25, mois: 12, annee: nil)
        p.preparer(noel)
        egal("une fête ajoutée après coup rouvre la journée", [p.journee!.close, p.journee!.sujet?.motif == .anniversaire], [false, true])

        var v = liste("Vieux", .veille)
        v.personnes[0].naissance = Naissance(jour: 31, mois: 12, annee: 1999)
        let saint = Jour(2026, 12, 31)!
        egal("en veille, la fête est rappelée", v.choisir(saint)?.motif, .anniversaire)
        egal("retard par-dessus le nouvel an", v.choisir(saint + 2)?.motif, .anniversaire)
        egal("âge compté à la bonne année", v.texteDeLaFete(v.personnes[0], saint).0, "Vieux fête ses 27 ans aujourd’hui")
        v.enregistrer(v.personnes[0].id, .appel, "Souhaité.", le: saint, aujourdhui: saint)
        verifier("noter un échange le jour de la fête la règle", v.choisir(saint + 1) == nil)
        verifier("oscar conservé", d.personne(oscar) != nil)
    }

    // MARK: Heures

    static func heuresDeRappel() {
        var d = liste("Bruno")
        verifier("rien avant 8 h", d.rappelAPoser(minutes: 420, aujourdhui: noel) == nil)
        verifier("8 h", d.rappelAPoser(minutes: 480, aujourdhui: noel) != nil)
        verifier("jamais deux fois la même heure", d.rappelAPoser(minutes: 485, aujourdhui: noel) == nil)
        verifier("ouverture de session entre deux heures", d.rappelAPoser(minutes: 700, aujourdhui: noel) == nil)
        verifier("Mac endormi à midi et à 16 h : un seul rattrapage", d.rappelAPoser(minutes: 1000, aujourdhui: noel) != nil
                 && d.rappelAPoser(minutes: 1001, aujourdhui: noel) == nil)
        egal("nombre de rappels", d.journee?.rappels, 2)
        d.reglages.pause = noel + 3
        verifier("en pause, aucun rappel", (1...3).allSatisfy { d.rappelAPoser(minutes: 1200, aujourdhui: noel + $0) == nil })
        verifier("la pause se termine seule", d.rappelAPoser(minutes: 480, aujourdhui: noel + 4) != nil && d.reglages.pause == nil)
        egal("la pause n’est pas comptée comme un oubli", d.personnes[0].sansSuite, 1)
        d.personnes[0].carnet = Carnet.ajouter(String(repeating: "mot ", count: 100), .appel, le: noel, a: "")
        let long = d.rediger(.echange, d.personnes[0], noel, numero: 1)
        verifier("texte de notification borné", long.corps.count < 300 && long.corps.contains("La dernière fois : « mot"))
        var futur = liste("Bruno", le: noel + 10)
        futur.preparer(noel)
        egal("horloge reculée : la journée repart", futur.journee?.jour, noel)
        var premier = liste("Bruno")
        egal("sans note, la notification ne donne qu’une raison", premier.rappelAPoser(minutes: 480, aujourdhui: noel)?.corps,
             premier.bienfait(noel, 0))
        var muettes = liste("Bruno")
        muettes.reglages.bienfaits = []
        egal("une liste de raisons vidée ne laisse rien", muettes.rappelAPoser(minutes: 480, aujourdhui: noel)?.corps, "")
        muettes.personnes[0].carnet = Carnet.ajouter("Il déménage.", .appel, le: noel, a: "")
        for motif in [Motif.echange, .anniversaire] {
            egal("la dernière note seule (\(motif.rawValue))",
                 muettes.rediger(motif, muettes.personnes[0], noel, numero: 0).corps, "La dernière fois : « Il déménage. »")
        }
        var groupe = liste("Les amis")
        groupe.personnes[0].groupe = true
        egal("un groupe", groupe.rappelAPoser(minutes: 480, aujourdhui: noel)?.titre, "Les amis : propose-leur un moment ensemble")
    }

    static func changements() {
        var d = liste("Bruno, Karl")
        let bruno = d.personnes[0].id
        d.enregistrer(bruno, .appel, "Bien.", le: noel, aujourdhui: noel)
        d.changerCercle(bruno, .proche, aujourdhui: noel + 5)
        egal("rapprocher", d.personnes[0].prochain, noel + 14)
        d.changerCercle(bruno, .veille, aujourdhui: noel + 5)
        verifier("mettre en veille", d.personnes[0].prochain == nil)
        d.changerProchain(bruno, noel + 9, aujourdhui: noel + 5)
        verifier("pas de date en veille", d.personnes[0].prochain == nil)
        d.changerCercle(bruno, .regulier, aujourdhui: noel + 200)
        egal("réveiller après longtemps", d.personnes[0].prochain, noel + 201)
        d.changerProchain(bruno, noel, aujourdhui: noel + 200)
        egal("jamais de date passée", d.personnes[0].prochain, noel + 200)
        var r = d.reglages
        r.regulier = 60
        d.changerReglages(r, aujourdhui: noel + 200)
        egal("un rythme plus lent repousse", d.personnes[0].prochain, noel + 230)
        r.regulier = 7
        d.changerReglages(r, aujourdhui: noel + 200)
        egal("un rythme plus rapide ne met pas en retard", d.personnes[0].prochain, noel + 201)

        var e = liste("Bruno, Karl")
        e.personnes[1].prochain = noel
        e.preparer(noel)
        e.retirer(e.personnes[0].id, aujourdhui: noel)
        egal("retirer la personne du jour en choisit une autre", nomDuJour(e), "Karl")
        e.retirer(e.personnes[0].id, aujourdhui: noel)
        verifier("retirer tout le monde", e.personnes.isEmpty && e.journee?.sujet == nil)
        verifier("aucun rappel sans personne", e.rappelAPoser(minutes: 1200, aujourdhui: noel) == nil)

        // Annuler rend les personnes et la journée d'avant, sans renvoyer les rappels déjà affichés.
        var a = liste("Bruno, Karl")
        a.personnes[0].brouillon = "Bien."
        _ = a.rappelAPoser(minutes: 480, aujourdhui: noel)
        let avant = a
        a.enregistrer(a.personnes[0].id, .appel, "Bien.", le: noel, aujourdhui: noel)
        a.personnes[0].brouillon = ""
        let apres = a
        a.revenir(a: avant, apres: apres, aujourdhui: noel)
        verifier("annuler un échange rouvre la journée et rend la note", a == avant && a.journee?.close == false)
        verifier("le même rappel ne revient pas", a.rappelAPoser(minutes: 500, aujourdhui: noel) == nil)
        a.revenir(a: apres, apres: avant, aujourdhui: noel)
        egal("rétablir remet l’échange et vide la note", a, apres)
        a.ecrire(a.personnes[1].id, note: "Commencé depuis.", carnet: "", aujourdhui: noel)
        a.revenir(a: avant, apres: apres, aujourdhui: noel)
        egal("une note commencée entre-temps est gardée", a.personnes.map(\.brouillon), ["Bien.", "Commencé depuis."])
        egal("avec son jour", a.personnes.map(\.brouillonDu), [nil, noel])
        _ = a.rappelAPoser(minutes: 720, aujourdhui: noel)
        a.revenir(a: avant, apres: apres, aujourdhui: noel)
        egal("le compte des rappels est gardé", a.journee?.rappels, 2)
        verifier("celui de midi non plus ne revient pas", a.rappelAPoser(minutes: 730, aujourdhui: noel) == nil)
        a.revenir(a: avant, apres: apres, aujourdhui: noel + 1)
        egal("annuler le lendemain prépare la nouvelle journée", a.journee?.jour, noel + 1)
        egal("et la veille compte comme sans suite", a.personnes[0].sansSuite, 1)
        let avecLui = a
        a.retirer(a.personnes[0].id, aujourdhui: noel + 1)
        a.revenir(a: avecLui, apres: a, aujourdhui: noel + 1)
        egal("une personne retirée revient", a, avecLui)

        var g = Personne(nom: "Les anciens", ajout: noel)
        egal("un appel d’office", g.genreHabituel, .appel)
        g.essais = 2
        egal("un message après deux appels manqués", g.genreHabituel, .message)
        egal("et la notification le dit", Donnees().rediger(.echange, g, noel, numero: 0).sousTitre, "Deux essais sans réponse.")
        g.groupe = true
        egal("en vrai pour un groupe", g.genreHabituel, .rencontre)
    }

    // MARK: Contacts

    // La ligne affichée sous le nom d'une personne.
    static func phrasesDeLaFenetre() {
        var d = liste("Alice")
        func situation(le jour: Jour = noel) -> String { d.situation(d.personnes[0], jour) }
        egal("au départ", situation(), "Aucun échange noté pour l’instant.")
        d.personnes[0].essais = 1
        egal("l’appel manqué est rappelé", situation(), "Aucun échange noté pour l’instant. Un essai sans réponse.")
        d.personnes[0].essais = 3
        d.personnes[0].dernier = noel + -40
        d.personnes[0].naissance = Naissance(jour: 28, mois: 12, annee: 2000)
        egal("tout à la fois", situation(), "Dernier échange il y a 40 jours. Trois essais sans réponse. Anniversaire dans 3 jours.")
        d.personnes[0].essais = 0
        let fete = Jour(2026, 12, 28)!
        egal("le jour de la fête, l’âge passe devant", situation(le: fete), "Fête ses 26 ans aujourd’hui. Dernier échange il y a 43 jours.")
        egal("le lendemain", situation(le: fete + 1), "Son anniversaire était hier : il est encore temps de le souhaiter. Dernier échange il y a 44 jours.")
        egal("le surlendemain", situation(le: fete + 2), "Son anniversaire était avant-hier : il est encore temps de le souhaiter. Dernier échange il y a 45 jours.")
        egal("ensuite, la fête suivante est trop loin pour être dite", situation(le: fete + 3), "Dernier échange il y a 46 jours.")
        egal("elle revient un mois avant", [situation(le: fete + -31), situation(le: fete + -30)],
             ["Dernier échange il y a 12 jours. Prochain rappel dans 28 jours.",
              "Dernier échange il y a 13 jours. Prochain rappel dans 27 jours. Anniversaire dans 30 jours."])
        d.personnes[0].feteTraitee = fete
        egal("une fête souhaitée ne presse plus", situation(le: fete), "Dernier échange il y a 43 jours. Anniversaire aujourd’hui.")
        d.personnes[0].feteTraitee = nil
        d.personnes[0].naissance = Naissance(jour: 28, mois: 12, annee: nil)
        egal("sans année de naissance", situation(le: fete), "Fête son anniversaire aujourd’hui. Dernier échange il y a 43 jours.")
        d.personnes[0].naissance = Naissance(jour: 28, mois: 12, annee: 2025)
        egal("un premier anniversaire se dit sans âge", situation(le: fete), "Fête son anniversaire aujourd’hui. Dernier échange il y a 43 jours.")
        d.personnes[0].naissance = Naissance(jour: 28, mois: 12, annee: nil)
        d.personnes[0].prochain = fete + 9
        egal("le jour de la fête, le prochain rappel attend", situation(le: fete), "Fête son anniversaire aujourd’hui. Dernier échange il y a 43 jours.")
        d.personnes[0].sansSuite = 4
        egal("la fête passe avant une décision à prendre", situation(le: fete), "Fête son anniversaire aujourd’hui. Dernier échange il y a 43 jours.")
        egal("la décision passe avant le reste", situation(), "Quatre jours de rappel sans suite. Que veux-tu faire ?")
        egal("dans la liste aussi", d.quand(d.personnes[0], noel), "à décider")
        d.personnes[0].cercle = .veille
        egal("mais pas en veille", situation(), "Dernier échange il y a 40 jours. En veille. Anniversaire dans 3 jours.")
        d.personnes[0].cercle = .regulier
        d.personnes[0].sansSuite = 0
        d.personnes[0].naissance = nil
        d.personnes[0].prochain = noel + 1
        egal("le prochain rappel, quand il n’est pas pour aujourd’hui", situation(), "Dernier échange il y a 40 jours. Prochain rappel demain.")
        d.personnes[0].essais = 1
        d.personnes[0].prochain = noel + 18
        egal("dans l’ordre", situation(), "Dernier échange il y a 40 jours. Un essai sans réponse. Prochain rappel dans 18 jours.")

        // Pendant une pause, une date qu'elle recouvre ne sera pas tenue, et rien ne la promet.
        func quand() -> String { d.quand(d.personnes[0], noel) }
        d.personnes[0].essais = 0
        egal("dans la liste", quand(), "dans 18 jours")
        d.reglages.pause = noel + 17
        verifier("une date après la pause reste dite", quand() == "dans 18 jours" && situation().hasSuffix("Prochain rappel dans 18 jours."))
        d.reglages.pause = noel + 18
        verifier("une date pendant la pause attend sa fin", quand() == "après la pause" && situation() == "Dernier échange il y a 40 jours. Prochain rappel après la pause.")
        d.personnes[0].prochain = noel
        verifier("un rappel en retard aussi", quand() == "après la pause" && situation().hasSuffix("après la pause."))
        d.reglages.pause = noel + -1
        verifier("une pause finie ne compte plus", quand() == "bientôt" && situation() == "Dernier échange il y a 40 jours.")
        d.changerCercle(d.personnes[0].id, .veille, aujourdhui: noel)
        egal("en veille, rien", quand(), "")
    }

    // À l'écran, la note commencée et le carnet daté ne font qu'un seul texte.
    static func texteUnique() {
        func aller(_ note: String, _ carnet: String) -> Bool { Carnet.separer(Carnet.assembler(note, carnet)) == (note, carnet) }
        let date = "24 novembre 2026 · Appel\nBien.\n"
        verifier("aller-retour", aller("", "") && aller("Une note", "") && aller("", date) && aller("Deux\nlignes", date) && aller("Fin de ligne\n", ""))
        egal("deux lignes libres au-dessus de la première date", Carnet.assembler("", date), "\n\n" + date)
        verifier("les lignes vides sous la note ne comptent pas", Carnet.separer("Note\n \n\n\n" + date) == ("Note", date))
        verifier("un texte vide ne laisse rien", Carnet.separer(" \n\n") == ("", ""))
        verifier("une note collée à la date", Carnet.separer("Note\n" + date) == ("Note", date))
        verifier("une date abîmée redevient du texte", Carnet.separer("Oups" + date) == ("Oups" + date, ""))
        verifier("seule la première date sépare", Carnet.separer("A\n" + date + "\n" + date) == ("A", date + "\n" + date))
        var d = liste("Alice")
        d.enregistrer(d.personnes[0].id, .appel, Carnet.separer("Nouvelle.\n\n" + date).note, le: noel, aujourdhui: noel)
        egal("ce qui est noté reçoit sa date", d.personnes[0].carnet, "25 décembre 2026 · Appel\nNouvelle.\n")
        // Savoir si une note est commencée ne demande pas de lire tout le carnet.
        verifier("note commencée", Carnet.noteCommencee("Une note") && Carnet.noteCommencee("\n  \nPlus bas\n" + date) && Carnet.noteCommencee("Oups" + date))
        verifier("pas de note", !Carnet.noteCommencee("") && !Carnet.noteCommencee(" \n\n") && !Carnet.noteCommencee("\n\n" + date) && !Carnet.noteCommencee(date) && !Carnet.noteCommencee("  " + date))
        for texte in ["", " \n", "A", "\n\n" + date, date, "A\n" + date, "\r\n" + date, "A\r\n" + date, "  \n \nB\n\n" + date + date] {
            egal("même réponse que la séparation complète", Carnet.noteCommencee(texte), !Carnet.separer(texte).note.allSatisfy(\.isWhitespace))
        }
        verifier("première ligne libre", Carnet.hautLibre("") && Carnet.hautLibre("\n\n" + date) && Carnet.hautLibre("  \nNote") && Carnet.hautLibre("\r\n" + date))
        verifier("première ligne prise", !Carnet.hautLibre(date) && !Carnet.hautLibre("Note\n\n" + date))
        // Un texte collé depuis Windows : les dates y sont reconnues, et rien n'est changé à ses retours à la ligne.
        let windows = "Note\r\n\r\n24 novembre 2026 · Appel\r\nBien.\r\n"
        verifier("retours chariot", Carnet.separer(windows) == ("Note\r", "24 novembre 2026 · Appel\r\nBien.\r\n") && Carnet.derniereNote(windows) == "Bien."
                 && Carnet.assembler("", Carnet.separer(windows).carnet).hasSuffix("Appel\r\nBien.\r\n"))

        // Une note écrite mais pas encore notée : le rappel dit ce qu'il reste à faire, tant qu'elle est récente.
        var e = liste("Alice")
        let alice = e.personnes[0].id
        e.ecrire(alice, note: " \n", carnet: "", aujourdhui: noel)
        verifier("une note vide n’a pas de jour", e.personnes[0].brouillonDu == nil && !e.personnes[0].noteRecente(noel))
        egal("et ne change pas le rappel", e.rappelAPoser(minutes: 480, aujourdhui: noel)?.titre, "Appelle Alice dix minutes")
        e.ecrire(alice, note: "Elle déménage.", carnet: "", aujourdhui: noel)
        egal("la note retient son jour", e.personnes[0].brouillonDu, noel)
        let rappel = e.rappelAPoser(minutes: 720, aujourdhui: noel)
        verifier("rappel d’une note à terminer", rappel?.titre == "Note ton échange avec Alice" && rappel?.sousTitre == "Ta note est commencée. Clique ici pour la terminer." && rappel?.corps.isEmpty == false)
        e.ecrire(alice, note: "Elle déménage.", carnet: "Un souvenir.", aujourdhui: noel + 1)
        verifier("corriger le carnet ne rajeunit pas la note", e.personnes[0].brouillonDu == noel && e.personnes[0].carnet == "Un souvenir.")
        verifier("récente le lendemain encore", e.personnes[0].noteRecente(noel + 1) && e.rappelAPoser(minutes: 480, aujourdhui: noel + 1)?.titre == "Note ton échange avec Alice")
        verifier("plus ancienne, c’est un pense-bête", !e.personnes[0].noteRecente(noel + 2) && e.rappelAPoser(minutes: 480, aujourdhui: noel + 2)?.titre == "Appelle Alice dix minutes")
        verifier("un jour reculé ne compte pas", !e.personnes[0].noteRecente(noel + -1))
        var ancienne = liste("Alice")
        ancienne.personnes[0].brouillon = "Écrite avec la version 1.3."
        verifier("une note d’avant la version 2 n’a pas de jour", !ancienne.personnes[0].noteRecente(noel))

        // « Noter l'échange » range la note sous sa date et rend le haut du carnet.
        e.personnes[0].carnet = ""
        e.noter(alice, .facetime, le: noel + 2, aujourdhui: noel + 2)
        verifier("la note est rangée", e.personnes[0].carnet == "27 décembre 2026 · FaceTime\nElle déménage.\n" && e.personnes[0].brouillon.isEmpty && e.personnes[0].brouillonDu == nil)
        verifier("l’échange compte", e.personnes[0].dernier == noel + 2 && e.journee?.close == true)
        let rangee = e
        e.noter(alice, .appel, le: noel + 2, aujourdhui: noel + 2)
        e.noter(UUID(), .appel, le: noel + 2, aujourdhui: noel + 2)
        egal("sans note, rien ne se passe", e, rangee)

        // Une note rendue par une annulation rejoint celle qui a été commencée entre-temps.
        var r = liste("Alice")
        let qui = r.personnes[0].id
        r.ecrire(qui, note: "Première.", carnet: "", aujourdhui: noel)
        let avant = r
        r.noter(qui, .appel, le: noel, aujourdhui: noel)
        let apres = r
        r.ecrire(qui, note: "Seconde.", carnet: r.personnes[0].carnet, aujourdhui: noel)
        let present = r
        r.revenir(a: avant, apres: apres, aujourdhui: noel)
        verifier("aucune des deux n’est perdue", r.personnes[0].brouillon == "Première.\nSeconde." && r.personnes[0].carnet.isEmpty && r.personnes[0].brouillonDu == noel)
        let annulee = r
        r.revenir(a: present, apres: annulee, aujourdhui: noel)
        verifier("rétablir les sépare de nouveau", r.personnes[0].brouillon == "Seconde." && r.personnes[0].carnet.contains("Première."))
        // Annuler une correction du carnet, quand des phrases ont changé de côté.
        func rendue(_ note: String, _ carnet: String, puis fin: (String, String)) -> String { Carnet.noteApresAnnulation(avant: (note, carnet), apres: fin) }
        let corrige = date.replacingOccurrences(of: "Bien.", with: "Très bien.")
        egal("une note commencée pendant la correction reste", rendue("", date, puis: ("Nouvelle.", corrige)), "Nouvelle.")
        egal("une note déjà là aussi, complétée ou non", rendue("Déjà là.", date, puis: ("Déjà là.\n\nEt plus.", corrige)), "Déjà là.\n\nEt plus.")
        egal("ou réécrite", rendue("Déjà là.", date, puis: ("Réécrite.", corrige)), "Réécrite.")
        egal("une note glissée sous une date revient", rendue("Glissée.", date, puis: ("", date + "Glissée.\n")), "Glissée.")
        egal("même retouchée au passage", rendue("Glissée.", date, puis: ("", date + "Glissée plus bas.\n")), "Glissée.")
        egal("avec celle commencée depuis", rendue("Glissée.", date, puis: ("Nouvelle.", date + "Glissée.\n")), "Glissée.\nNouvelle.")
        egal("une date effacée ne double pas ses phrases", rendue("", date, puis: ("Bien.", "")), "")
        egal("même mêlées à une nouvelle", rendue("", date, puis: ("Nouvelle.\nBien.", "")), "Nouvelle.")

        // Des phrases tapées dans une notification complètent la note commencée, sans la laisser derrière elles.
        var n = liste("Alice, Bruno")
        let (lea, max) = (n.personnes[0].id, n.personnes[1].id)
        n.noterDepuisUneNotification(lea, "  ", aujourdhui: noel)
        verifier("rien de tapé, rien de noté", n.personnes[0].carnet.isEmpty)
        n.ecrire(lea, note: "Elle déménage.", carnet: "", aujourdhui: noel + -1)
        n.noterDepuisUneNotification(lea, "En mars, à Berne.", aujourdhui: noel)
        verifier("les deux ensemble", n.personnes[0].carnet == "25 décembre 2026 · Appel\nElle déménage.\nEn mars, à Berne.\n" && n.personnes[0].brouillon.isEmpty && n.personnes[0].dernier == noel)
        n.ecrire(max, note: "Penser au livre.", carnet: "", aujourdhui: noel + -5)
        n.noterDepuisUneNotification(max, "Il va bien.", aujourdhui: noel)
        verifier("un vieux pense-bête reste en haut", n.personnes[1].carnet == "25 décembre 2026 · Appel\nIl va bien.\n" && n.personnes[1].brouillon == "Penser au livre.")
    }

    static func contacts() {
        func fiche(_ id: String, _ nom: String, _ naissance: String = "", _ coordonnees: [String] = [], _ autres: String = "") -> Fiche {
            Fiche(id: id, nom: nom, naissance: Naissance(texte: naissance, aujourdhui: noel), coordonnees: coordonnees, autres: autres)
        }
        let bruno = fiche("B", "Bruno Martin", "3 avril 1998", ["+41 79 000 00 01", "bruno@exemple.ch"], "Nono Escalade")
        func repond(_ fiche: Fiche, _ recherche: String) -> Bool { Reperes(fiche).repondent(a: Reperes.mots(recherche)) }
        verifier("recherche par débuts de mots", repond(bruno, "  Mar,bru ") && repond(bruno, "") && !repond(bruno, "runo"))
        verifier("le surnom et la société aussi", repond(bruno, "nono") && repond(bruno, "esca"))
        verifier("recherche sans accents", repond(fiche("E", "Éloïse Petit"), "eloi") && repond(fiche("E", "Eloise"), "Éloï"))
        egal("le nom simplifié", Reperes(bruno).nom, "bruno martin")

        // Une liste de prénoms déjà là : ce qui est sûr est relié, le reste est demandé.
        var d = liste("Bruno, Karl, Max, Les anciens, Oscar")
        d.personnes[3].groupe = true
        let fiches = [bruno, fiche("K1", "Karl Un", "", ["1111"]), fiche("K2", "Karl Deux", "", ["2222"]), fiche("M", "Maxime Roy"), fiche("A", "Les anciens")]
        let restantes = d.relierDOffice(fiches, aujourdhui: noel)
        egal("à demander", restantes.compactMap { d.personne($0)?.nom }, ["Karl", "Max", "Oscar"])
        verifier("Bruno est relié, et son nom de famille arrive", d.personnes[0].contact == Contact(id: "B", nom: "Bruno Martin") && d.personnes[0].nom == "Bruno Martin")
        verifier("avec son anniversaire et son numéro", d.personnes[0].naissance?.texte == "3 avril 1998" && d.personnes[0].numero == "+41 79 000 00 01")
        verifier("un groupe n’est jamais relié", d.personnes[3].contact == nil && !d.personnes[3].contactDemande)
        d.relier(restantes[0], a: fiches[2], aujourdhui: noel)
        d.relier(restantes[1], a: nil, aujourdhui: noel)
        verifier("la fiche désignée, avec son nom complet", d.personnes[1].contact?.id == "K2" && d.personnes[1].nom == "Karl Deux")
        egal("sans fiche, le nom tapé reste", d.personnes[2].nom, "Max")
        egal("la question n’est posée qu’une fois", d.relierDOffice(fiches, aujourdhui: noel).compactMap { d.personne($0)?.nom }, ["Oscar"])
        egal("sauf si tu le demandes", d.relierDOffice(fiches, toutes: true, aujourdhui: noel).compactMap { d.personne($0)?.nom }, ["Max", "Oscar"])

        var accents = liste("éloise  Petit")
        egal("sans accents et dans l’autre ordre, c’est la même fiche",
             accents.relierDOffice([bruno, fiche("E", "Petit Éloïse")], aujourdhui: noel), [])

        var parent = liste("Bruno Roy")
        egal("un seul mot en commun ne suffit pas", parent.relierDOffice([bruno], aujourdhui: noel), [parent.personnes[0].id])

        // Une fiche ne sert qu'à une personne : déjà prise, ou prise à l'instant par la précédente.
        var u = liste("Bruno, Martin")
        egal("la seconde attend", u.relierDOffice([bruno], aujourdhui: noel), [u.personnes[1].id])
        verifier("la fiche est à la première", u.personnes.map { $0.contact?.id } == ["B", nil])
        egal("et le reste", u.relierDOffice([bruno], aujourdhui: noel), [u.personnes[1].id])
        verifier("même au lancement suivant", u.personnes[1].contact == nil)
        u.relier(u.personnes[1].id, a: fiche("X", "Bruno Martin"), aujourdhui: noel)
        u.synchroniser([bruno], aujourdhui: noel)
        verifier("une fiche disparue n’est pas remplacée par celle d’une autre personne", u.personnes.map { $0.contact?.id } == ["B", "X"])

        // Une mauvaise fiche ne laisse rien derrière elle.
        var m = liste("Nina, Karl")
        let fausse = fiche("N1", "Nina Autre", "2 mai 1990", ["5555", "6666"])
        m.relier(m.personnes[0].id, a: fausse, parmi: [fausse], aujourdhui: noel)
        m.personnes[0].numero = "6666"
        m.relier(m.personnes[0].id, a: fiche("N2", "Nina Juste"), parmi: [fausse], aujourdhui: noel)
        verifier("la bonne fiche, sans numéro ni anniversaire", m.personnes[0].contact?.id == "N2" && m.personnes[0].numero.isEmpty && m.personnes[0].naissance == nil)
        egal("le nom devient celui de la bonne fiche", m.personnes[0].nom, "Nina Juste")
        m.relier(m.personnes[0].id, a: fausse, parmi: [fausse], aujourdhui: noel)
        m.relier(m.personnes[0].id, a: fausse, parmi: [fausse], aujourdhui: noel)
        verifier("désigner deux fois la même ne change rien", m.personnes[0].numero == "5555" && m.personnes[0].naissance?.annee == 1990)
        m.personnes[0].numero = "7777"
        m.relier(m.personnes[0].id, a: nil, parmi: [fausse], aujourdhui: noel)
        verifier("sans fiche, seul ce que tu as tapé reste", m.personnes[0].contact == nil && m.personnes[0].numero == "7777" && m.personnes[0].naissance == nil && m.personnes[0].nom == "Nina")
        m.relier(m.personnes[1].id, a: fausse, parmi: [fausse], aujourdhui: noel)
        m.relier(m.personnes[1].id, a: nil, parmi: [], aujourdhui: noel)
        verifier("une fiche supprimée de Contacts laisse ses données", m.personnes[1].numero == "5555" && m.personnes[1].naissance != nil)

        // Un lien annulé ne revient pas de lui-même.
        var n = liste("Bruno, Karl")
        let sansLien = n
        _ = n.relierDOffice(fiches, aujourdhui: noel)
        let relie = n
        n.revenir(a: sansLien, apres: relie, aujourdhui: noel)
        verifier("annuler un lien le refuse", n.personnes[0].contact == nil && n.personnes[0].contactDemande && !n.personnes[1].contactDemande)
        egal("il n’est pas refait d’office", n.relierDOffice(fiches, aujourdhui: noel).compactMap { n.personne($0)?.nom }, ["Karl"])
        verifier("Bruno reste sans fiche, sous le nom tapé", n.personnes[0].contact == nil && n.personnes[0].nom == "Bruno")
        n.revenir(a: relie, apres: n, aujourdhui: noel)
        verifier("rétablir rend le lien et le nom complet", n.personnes[0].contact?.id == "B" && n.personnes[0].nom == "Bruno Martin")

        // La version 1.1 gardait le prénom tapé, même relié : la mise à jour apporte le nom complet.
        n.personnes[0].nom = "Bruno"; n.personnes[0].nomTape = nil
        n.synchroniser(fiches, aujourdhui: noel)
        egal("nom complet après la mise à jour", n.personnes[0].nom, "Bruno Martin")
        // Le nom d'une personne reliée vient toujours de sa fiche : pas de surnom à entretenir ici.
        n.personnes[0].renommer("  Nono   B. ")
        egal("une personne reliée ne se renomme pas ici", n.personnes[0].nom, "Bruno Martin")
        n.personnes[0].nom = "Nono"
        n.synchroniser(fiches, aujourdhui: noel)
        egal("un ancien surnom laisse la place au nom de la fiche", n.personnes[0].nom, "Bruno Martin")
        n.relier(n.personnes[0].id, a: fiche("B9", "Bruno Neuf"), parmi: fiches, aujourdhui: noel)
        egal("le nom suit la nouvelle fiche", n.personnes[0].nom, "Bruno Neuf")
        n.relier(n.personnes[0].id, a: nil, aujourdhui: noel)
        verifier("sans fiche, le nom tapé au départ revient", n.personnes[0].nom == "Bruno" && n.personnes[0].nomTape == nil)
        n.relier(n.personnes[0].id, a: bruno, aujourdhui: noel)
        egal("relier de nouveau ramène le nom complet", n.personnes[0].nom, "Bruno Martin")
        n.personnes[1].renommer(" Karl  Seul "); n.personnes[1].renommer("  ")
        verifier("sans fiche, le nom se tape ici, et un nom vide est refusé", n.personnes[1].nom == "Karl Seul" && n.personnes[1].nomTape == nil)

        // Un changement dans Contacts arrive ici.
        var change = bruno
        change.nom = "Bruno Martin-Roy"; change.naissance = Naissance(jour: 4, mois: 4, annee: nil); change.coordonnees = ["+49 170 1", "+41 79 000 00 01"]
        d.synchroniser([change, fiches[2]], aujourdhui: noel)
        verifier("le nom de famille suit", d.personnes[0].nom == "Bruno Martin-Roy" && d.personnes[0].contact?.nom == "Bruno Martin-Roy")
        egal("l’anniversaire suit", d.personnes[0].naissance?.texte, "4 avril")
        egal("un numéro toujours présent reste", d.personnes[0].numero, "+41 79 000 00 01")
        d.personnes[0].naissance = Naissance(jour: 4, mois: 4, annee: 1998)
        d.synchroniser([change], aujourdhui: noel)
        egal("une année connue ici est gardée", d.personnes[0].naissance?.annee, 1998)
        change.coordonnees = ["+49 170 1"]
        d.synchroniser([change], aujourdhui: noel)
        egal("un numéro disparu est remplacé", d.personnes[0].numero, "+49 170 1")
        change.coordonnees = []; change.naissance = nil
        d.synchroniser([change], aujourdhui: noel)
        verifier("ce que la fiche tait est gardé", d.personnes[0].numero == "+49 170 1" && d.personnes[0].naissance?.annee == 1998)
        let avant = d
        d.synchroniser([], aujourdhui: noel)
        egal("des contacts absents ne changent rien", d, avant)
        change.id = "B-nouveau"; change.coordonnees = ["+49 170 2"]
        d.synchroniser([change], aujourdhui: noel)
        verifier("une fiche dont l’identifiant a changé est retrouvée par son nom", d.personnes[0].contact?.id == "B-nouveau" && d.personnes[0].numero == "+49 170 2")
        var double = change; double.id = "B1"; var autre = change; autre.id = "B2"
        d.synchroniser([double, autre], aujourdhui: noel)
        egal("deux homonymes : aucun n’est choisi au hasard", d.personnes[0].contact?.id, "B-nouveau")

        // Ajouter depuis Contacts.
        var a = liste("Paula Sol, Quentin")
        let ajoutes = a.ajouter([fiche("P", "Paula Sol", "", ["3333"]), bruno, fiche("X1", "Léa Roc"), fiche("X2", "Léa Roc")], .proche, aujourdhui: noel)
        egal("une personne du même nom reçoit sa fiche", a.personnes.map { "\($0.nom) \($0.contact?.id ?? "-") \($0.cercle.rawValue)" },
             ["Paula Sol P regulier", "Quentin - regulier", "Bruno Martin B proche", "Léa Roc X1 proche", "Léa Roc X2 proche"])
        egal("toutes sont rendues", ajoutes.count, 4)
        egal("les nouvelles sont réparties", a.personnes[2...].map { $0.prochain! - noel }, [1, 5, 10])
        verifier("une fiche déjà reliée n’est pas ajoutée deux fois", a.ajouter([bruno], .proche, aujourdhui: noel).isEmpty && a.personnes.count == 5)
        change = bruno; change.nom = "Bruno Roy"
        a.synchroniser([change], aujourdhui: noel)
        egal("le nom venu de la fiche la suit", a.personnes[2].nom, "Bruno Roy")
        change.nom = "Bruno R."
        a.synchroniser([change], aujourdhui: noel)
        egal("et la suit encore", a.personnes[2].nom, "Bruno R.")
        change.naissance = Naissance(jour: 25, mois: 12, annee: 1990)
        a.synchroniser([change], aujourdhui: noel)
        verifier("un anniversaire ajouté dans Contacts est rappelé le jour même", nomDuJour(a) == "Bruno R." && a.journee?.sujet?.motif == .anniversaire)
        let copie = try? JSONDecoder().decode(Donnees.self, from: JSONEncoder().encode(a))
        egal("le lien survit à l’enregistrement", copie, a)
    }

    // MARK: Simulation d'une année

    static func uneAnnee() {
        let noms = (1...14).map { "Personne \($0)" }.joined(separator: ", ")
        var d = liste(noms)
        var appels: [UUID: Int] = [:]
        for j in 0..<365 {
            if d.rappelAPoser(minutes: 480, aujourdhui: noel + j) != nil {
                let id = d.journee!.sujet!.personne
                appels[id, default: 0] += 1
                d.enregistrer(id, .appel, "Appel \(j).", le: noel + j, aujourdhui: noel + j)
            }
        }
        egal("tout le monde est appelé", appels.count, 14)
        verifier("environ une fois par mois (\(appels.values.min()!) à \(appels.values.max()!))", appels.values.allSatisfy { (12...13).contains($0) })

        // Une personne sur deux est ignorée : l'outil finit par les mettre en veille, sans bloquer les autres.
        var m = liste(noms)
        var faits: Set<UUID> = []
        for j in 0..<365 {
            guard let r = m.rappelAPoser(minutes: 480, aujourdhui: noel + j) else { continue }
            let i = m.rang(r.sujet.personne)!
            if r.sujet.motif == .question {
                m.decider(r.sujet.personne, .espacer, aujourdhui: noel + j)
            } else if i % 2 == 0 {
                m.enregistrer(r.sujet.personne, .appel, "Fait.", le: noel + j, aujourdhui: noel + j)
                faits.insert(r.sujet.personne)
            }
        }
        egal("les autres restent contactés", faits.count, 7)
        verifier("les ignorés s’espacent", m.personnes.enumerated().filter { $0.offset % 2 == 1 }.allSatisfy { $0.element.cercle.rang >= Cercle.eloigne.rang })
        verifier("les suivis gardent leur cercle", m.personnes.enumerated().filter { $0.offset % 2 == 0 }.allSatisfy { $0.element.cercle == .regulier })
    }

    static func programmation() {
        let texte = FicheDeLancement.texte(etiquette: "local.essai", application: "local.app",
                                           programme: "/Applications/A & <B>.app/Contents/MacOS/A", heures: [720, 485])
        let fiche = (try? PropertyListSerialization.propertyList(from: Data(texte.utf8), format: nil)) as? [String: Any]
        egal("programme lancé", fiche?["ProgramArguments"] as? [String], ["/Applications/A & <B>.app/Contents/MacOS/A", "--rappel"])
        egal("heures programmées", fiche?["StartCalendarInterval"] as? [[String: Int]], [["Hour": 8, "Minute": 5], ["Hour": 12, "Minute": 0]])
        verifier("lancé à l’ouverture de la session", fiche?["RunAtLoad"] as? Bool == true)
        egal("fiche complète", fiche?.count, 6)
    }

    // MARK: Rangement

    static func rangement() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("essais-garder-contact-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        do {
            let m = Magasin(dossier: base)
            verifier("aucun fichier : liste vide", try m.lire() == Donnees())
            try m.modifier { $0.ajouter("Bruno, Zoé", .regulier, aujourdhui: noel) }
            var relues = try Magasin(dossier: base).lire()
            egal("relecture", relues.personnes.map(\.nom), ["Bruno", "Zoé"])
            let droits = try FileManager.default.attributesOfItem(atPath: m.fichier.path)[.posixPermissions] as? Int
            egal("fichier réservé à son propriétaire", droits, 0o600)
            let dossier = try FileManager.default.attributesOfItem(atPath: base.path)[.posixPermissions] as? Int
            egal("dossier réservé à son propriétaire", dossier, 0o700)

            // Tous les champs survivent à un aller-retour.
            try m.modifier { d in
                d.personnes[0].naissance = Naissance(jour: 29, mois: 2, annee: 2004)
                d.personnes[0].numero = "+41 79 000 00 00"
                d.personnes[1].groupe = true
                d.reglages.pause = noel + 2
                d.reglages.bienfaits = ["Un « seul » texte\n/ avec \"tout\""]
                d.enregistrer(d.personnes[0].id, .rencontre, "Été, café ☕️", le: noel, aujourdhui: noel)
            }
            relues = try m.lire()
            let encore = try JSONDecoder().decode(Donnees.self, from: JSONEncoder().encode(relues))
            verifier("aller-retour complet", encore == relues && relues.personnes[0].carnet.contains("Été, café ☕️"))

            // Rien n'est écrit quand rien ne change.
            let avant = try FileManager.default.attributesOfItem(atPath: m.fichier.path)[.systemFileNumber] as? Int
            try m.modifier { _ in }
            let apres = try FileManager.default.attributesOfItem(atPath: m.fichier.path)[.systemFileNumber] as? Int
            egal("pas d’écriture inutile", avant, apres)

            // Le magasin se souvient de ce qu'il a lu, mais voit toujours ce qu'un autre programme écrit.
            let autre = Magasin(dossier: base)
            let vu = try m.lire()
            try autre.modifier { $0.personnes[0].essais += 1 }
            egal("une écriture venue d’ailleurs est vue", try m.lire().personnes[0].essais, vu.personnes[0].essais + 1)
            try autre.modifier { $0.personnes[0].essais -= 1 }
            egal("même si la taille du fichier ne change pas", try m.lire(), vu)
            try m.modifier { $0.personnes[0].sansSuite = 2 }
            egal("et l’autre voit la nôtre", try autre.lire().personnes[0].sansSuite, 2)
            try m.modifier { $0.personnes[0].sansSuite = 0 }
            egal("relire sans changement rend la même chose", try m.lire(), try autre.lire())

            // Un fichier abîmé est remplacé par la dernière sauvegarde, et gardé à côté.
            try Data("{ abîmé".utf8).write(to: m.fichier)
            let reprise = Magasin(dossier: base)
            egal("reprise d’une sauvegarde", try reprise.lire().personnes.map(\.nom), ["Bruno", "Zoé"])
            verifier("l’explication attend, même pour un autre programme", Magasin(dossier: base).prendreLAvertissement()?.contains("La sauvegarde du") == true)
            verifier("elle n’est donnée qu’une fois", reprise.prendreLAvertissement() == nil)
            egal("la mémoire n’a pas gardé le fichier abîmé", try reprise.lire().personnes.map(\.nom), ["Bruno", "Zoé"])
            let restes = try FileManager.default.contentsOfDirectory(atPath: base.path)
            verifier("le fichier abîmé est conservé", restes.contains { $0.hasPrefix("donnees-illisibles-") })

            // Une sauvegarde abîmée elle aussi est sautée : la précédente sert.
            let double = Magasin(dossier: base.appendingPathComponent("double"))
            try double.modifier { $0.ajouter("Bruno", .regulier, aujourdhui: noel) }
            let sesCopies = double.dossier.appendingPathComponent("Sauvegardes")
            try FileManager.default.createDirectory(at: sesCopies, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: double.fichier, to: sesCopies.appendingPathComponent("2026-12-23.json"))
            try Data("{ abîmé".utf8).write(to: sesCopies.appendingPathComponent("2026-12-24.json"))
            try Data("{ abîmé".utf8).write(to: double.fichier)
            egal("une sauvegarde abîmée est sautée", try Magasin(dossier: double.dossier).lire().personnes.map(\.nom), ["Bruno"])
            verifier("et la bonne date est dite", double.prendreLAvertissement()?.contains("La sauvegarde du 23 décembre 2026") == true)

            // Un fichier disparu revient aussi de la dernière sauvegarde, au lieu d'une liste vide.
            try FileManager.default.removeItem(at: reprise.fichier)
            egal("fichier disparu", try Magasin(dossier: base).lire().personnes.map(\.nom), ["Bruno", "Zoé"])
            verifier("et c’est dit", reprise.prendreLAvertissement()?.hasPrefix("Le fichier de données avait disparu. La sauvegarde du") == true)

            // Sans sauvegarde, l'application repart d'une liste vide mais ne supprime rien.
            let vide = base.appendingPathComponent("vide")
            try FileManager.default.createDirectory(at: vide, withIntermediateDirectories: true)
            let sansCopie = Magasin(dossier: vide)
            try Data("[]".utf8).write(to: sansCopie.fichier)
            verifier("sans sauvegarde", try sansCopie.lire() == Donnees() && sansCopie.prendreLAvertissement()?.contains("aucune sauvegarde") == true)

            // Un fichier d'une version future n'est jamais écrasé.
            let futur = Magasin(dossier: base.appendingPathComponent("futur"))
            _ = try futur.lire()
            let contenu = Data(#"{"version": 99, "personnes": "autre format"}"#.utf8)
            try contenu.write(to: futur.fichier)
            var refuse = false
            do { try futur.modifier { $0.ajouter("X", .proche, aujourdhui: noel) } } catch ErreurDuMagasin.versionPlusRecente { refuse = true }
            verifier("version future refusée et intacte", try refuse && Data(contentsOf: futur.fichier) == contenu)

            // Un fichier minimal, écrit à la main, s'ouvre avec les valeurs habituelles.
            let main = Magasin(dossier: base.appendingPathComponent("main"))
            _ = try main.lire()
            try Data(#"{"version":1,"personnes":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","nom":"Léa","ajout":"2026-01-02"}],"reglages":{"proche":0}}"#.utf8).write(to: main.fichier)
            let minimal = try main.lire()
            verifier("valeurs habituelles", minimal.personnes[0].cercle == .regulier && minimal.reglages.heures == [480, 720, 960, 1200])
            egal("un rythme nul est corrigé", minimal.reglages.proche, 1)

            // Un réglage qui n'existe plus est ignoré, et disparaît à l'écriture suivante.
            let ancien = Magasin(dossier: base.appendingPathComponent("ancien"))
            _ = try ancien.lire()
            try Data(#"{"version":1,"personnes":[],"reglages":{"proche":10,"disparu":["Un texte"],"bienfaits":["Une raison"]}}"#.utf8).write(to: ancien.fichier)
            try ancien.modifier { $0.ajouter("Bruno", .proche, aujourdhui: noel) }
            let repris = try ancien.lire().reglages
            egal("les autres réglages restent", [String(repris.proche)] + (repris.bienfaits ?? []), ["10", "Une raison"])
            verifier("le réglage disparu n’est plus écrit", try !String(contentsOf: ancien.fichier, encoding: .utf8).contains("disparu"))

            // Sauvegardes : une par jour, trente au plus.
            let copies = base.appendingPathComponent("Sauvegardes")
            for j in 1...40 { try Data("{}".utf8).write(to: copies.appendingPathComponent((noel + -j).code + ".json")) }
            try? FileManager.default.removeItem(at: copies.appendingPathComponent(Jour(Date()).code + ".json"))
            try m.modifier { $0.ajouter("Nouveau", .proche, aujourdhui: noel) }
            egal("trente sauvegardes au plus", try FileManager.default.contentsOfDirectory(atPath: copies.path).count, 30)

            // Deux programmes qui écrivent en même temps ne perdent rien.
            let commun = base.appendingPathComponent("commun")
            DispatchQueue.concurrentPerform(iterations: 40) { n in
                _ = try? Magasin(dossier: commun).modifier { $0.ajouter("P\(n)", .regulier, aujourdhui: noel) }
            }
            egal("quarante écritures simultanées", try Magasin(dossier: commun).lire().personnes.count, 40)
        } catch {
            verifier("rangement : \(error)", false)
        }
    }
}
